import Foundation
import NewChatCore
import Observation

/// Устойчивая строка ленты v1: идентичность — `messageID`, объект живёт,
/// пока строка есть в снимке базы.
///
/// Содержимое (`message`, `author`) меняется на месте. Родительский список
/// на это не подписывается: его Observation-зависимость — членство ID.
@MainActor
@Observable
final class ChatV1FeedRowState: Identifiable {
    nonisolated let messageID: String
    var message: ChatMessageV1
    var composerMessage: ChatV1ComposerMessage?
    var outgoing: ChatV1Outgoing?
    var author: ChatV1MessageAuthor?
    /// Вложения сохранённой строки — метаданные вида (§4.6), а не сообщение.
    /// Меняются на месте вместе с `message`; у черновика пусто.
    var attachments: [ApiChatAttachment] = []
    /// Вопрос роли из той же сохранённой строки — метаданные вида (§4.9),
    /// а не часть сообщения. `nil` у строки без вопроса и у черновика.
    var question: ChatQuestion?
    /// Поля сохранённой строки сверх живого текста: обращение роли к роли,
    /// чип памяти, служебный ход, сдача этапа, шаги хода, «в ответ на» и
    /// подпись автора (`ChatV1MessageSavedDetails`). `nil` у черновика и у
    /// строки, где таких полей нет.
    var saved: ChatV1MessageSavedDetails?
    var externalFooter: ChatV1ExternalFooter?

    nonisolated var id: String { messageID }

    init(messageID: String, message: ChatMessageV1, author: ChatV1MessageAuthor?) {
        self.messageID = messageID
        self.message = message
        self.author = author
    }
}

/// Presentation metadata from a remote conversation, never a TaskFlow row.
struct ChatV1ExternalFooter: Equatable {
    let name: String
    let driver: String?
    let at: String?
}

struct ChatV1ExternalRow {
    let message: ChatMessageV1
    let author: ChatV1MessageAuthor?
    let text: String?
    let footer: ChatV1ExternalFooter?
}

/// Разбор одной строки снимка: существующие `ChatV1Feed` /
/// `ChatV1HistoryLoading` / `ChatV1MessageAuthor`. Своего JSON-парсера нет.
/// Тест подставляет счётчик вызовов вокруг production-хелперов.
struct ChatV1FeedDecoding {
    var messages: ([LocalStore.FeedRow], String, Set<String>) -> [ChatMessageV1]
    var author: (Data) -> ChatV1MessageAuthor?
    var checklistState: (Data) -> [ChecklistItemState]
    /// Поля сохранённой строки сверх живого текста. Один разбор на строку и
    /// только когда её `payload` изменился.
    var savedDetails: (Data) -> ChatV1MessageSavedDetails? = ChatV1MessageSavedDetails.decode(from:)
    /// Быстрые варианты ответа на всю ленту за один проход (правило —
    /// `ChatQuickReplyPolicy.repliesByMessage`). Один подсчёт на снимок.
    var quickReplies: ([ChatV1ComposerMessage], String?) -> [String: [String]] = {
        ChatQuickReplyPolicy.repliesByMessage(in: $0, ownerID: $1)
    }

    static let production = ChatV1FeedDecoding(
        messages: { ChatV1Feed.messages(from: $0, chatID: $1, roleMemberIDs: $2) },
        author: ChatV1MessageAuthor.decode(from:),
        checklistState: ChatV1HistoryLoading.checklistState(fromStoredPayload:),
        savedDetails: ChatV1MessageSavedDetails.decode(from:)
    )
}

/// Проекция окна базы в устойчивые объекты строк.
///
/// Источник — снимок `LocalStore.v1FeedUpdates` (§4.1). Это не второй feed и
/// не хранилище истории: байты `payload`+`isDraft` — краткоживущий отпечаток
/// показа. SQL и `ValueObservation` сюда не входят.
@MainActor
@Observable
final class ChatV1FeedProjection {
    /// Строки в порядке входного снимка базы. Меняется только при
    /// добавлении, удалении или смене порядка ID.
    private(set) var rows: [ChatV1FeedRowState] = []
    /// Есть ли в окне живой ход. Не каждый текстовый chunk: только смена
    /// членства streaming или переход streaming→terminal.
    private(set) var isWorking = false
    /// Меняется только при изменении серверной связи, не при каждом символе.
    private(set) var activeT3Delegations: [T3StepLink] = []

    /// Только изменения открытых вопросов будят нижнюю панель.
    private(set) var openQuestions: [ChatV1ComposerQuestion] = []

    private let decoding: ChatV1FeedDecoding

    /// Отпечатки и индекс объектов — не Observation-зависимость родителя.
    @ObservationIgnored
    private var fingerprints: [String: Fingerprint] = [:]
    @ObservationIgnored
    private var lookup: [String: ChatV1FeedRowState] = [:]
    @ObservationIgnored
    private var streamingIDs: Set<String> = []
    /// Тексты строк по id — для цитаты «В ответ на». Один проход по снимку,
    /// а не поиск по всей ленте в каждой строке (как в прежней комнате).
    /// Чтение этого словаря не подписывает вид на обновления: цитата
    /// перерисовывается вместе со своей строкой, которая меняется по своему
    /// отпечатку.
    @ObservationIgnored
    private var replyExcerpts: [String: String] = [:]
    /// Быстрые варианты ответа по id строки. Лента спрашивает их в каждой
    /// строке, а правило зависит от всей ленты — поэтому набор считается
    /// один раз на снимок (аудит 19.11.2026: было O(n²)).
    @ObservationIgnored
    private var quickReplyMap: [String: [String]] = [:]
    @ObservationIgnored
    private var quickReplyOwner: String?
    @ObservationIgnored
    private var quickReplyGeneration = -1
    /// Номер применённого снимка. Набор вариантов принадлежит снимку: без
    /// смены снимка он не пересчитывается.
    @ObservationIgnored
    private var snapshotGeneration = 0

    private struct Fingerprint: Equatable {
        let payload: Data
        let isDraft: Bool
    }

    init(decoding: ChatV1FeedDecoding = .production) {
        self.decoding = decoding
    }

    private func refreshWorking(from rows: [ChatV1FeedRowState]) {
        let streaming = rows.filter { $0.message.status == .streaming }
        let links = T3DelegationPresentation.activeLinks(in: streaming.map(\.message))
        if activeT3Delegations != links { activeT3Delegations = links }
        let next = Set(streaming.map(\.messageID))
        guard next != streamingIDs else { return }
        streamingIDs = next
        let working = !next.isEmpty
        if isWorking != working {
            isWorking = working
        }
    }

    /// Текст сообщения для цитаты «В ответ на»: тот же текст, что у прежней
    /// комнаты — сохранённый, без разбора. `nil` — сообщения нет в окне.
    func replyExcerpt(for messageID: String) -> String? {
        replyExcerpts[messageID]
    }

    /// Быстрые варианты ответа для строки. Набор готовится один раз на
    /// снимок ленты и владельца, а не в каждой строке.
    func quickReplies(for messageID: String, ownerID: String?) -> [String]? {
        activeQuickReplies(ownerID: ownerID)[messageID]
    }

    /// Отдельный ряд композера читает только метаданные видимых строк, не
    /// подписываясь на текстовые блоки живых сообщений.
    func latestQuickReplies(ownerID: String) -> (messageID: String, replies: [String])? {
        let ids = rows.reversed().lazy.compactMap { row in
            row.composerMessage == nil ? nil : row.messageID
        }
        return ChatQuickReplyPolicy.latest(inNewestFirst: ids, active: activeQuickReplies(ownerID: ownerID))
    }

    private func activeQuickReplies(ownerID: String?) -> [String: [String]] {
        if quickReplyGeneration != snapshotGeneration || quickReplyOwner != ownerID {
            quickReplyMap = decoding.quickReplies(rows.compactMap(\.composerMessage), ownerID)
            quickReplyOwner = ownerID
            quickReplyGeneration = snapshotGeneration
        }
        return quickReplyMap
    }

    /// Применить снимок окна базы. Порядок — только входной snapshot.
    func apply(
        _ snapshot: [LocalStore.FeedRow],
        chatID: String,
        roleMemberIDs: Set<String>,
        applyChecklist: ((String, [ChecklistItemState]) -> Void)? = nil
    ) {
        // BEGIN APPLY
        var next: [ChatV1FeedRowState] = []
        next.reserveCapacity(snapshot.count)
        var seen = Set<String>()
        seen.reserveCapacity(snapshot.count)

        for row in snapshot {
            if seen.contains(row.id) { continue }
            seen.insert(row.id)
            let stamp = Fingerprint(payload: row.payload, isDraft: row.isDraft)
            if let existing = lookup[row.id], fingerprints[row.id] == stamp {
                next.append(existing)
                continue
            }
            guard let message = decoding.messages([row], chatID, roleMemberIDs).first else {
                lookup[row.id] = nil
                fingerprints[row.id] = nil
                continue
            }
            let author: ChatV1MessageAuthor?
            if row.isDraft {
                author = ChatV1Outgoing.decode(row.payload) == nil ? nil : decoding.author(row.payload)
            } else {
                author = decoding.author(row.payload)
                applyChecklist?(row.id, decoding.checklistState(row.payload))
            }
            // Вложения — метаданные вида от того же `payload` (§4.6). Для
            // черновика до подтверждения их нет. Ошибка разбора даёт пустой
            // список и строку не отбрасывает.
            let attachments = row.isDraft
                ? []
                : ChatV1MessageAttachmentMetadata.decode(from: row.payload).attachments
            // Вопрос роли — тоже метаданные вида от того же `payload` (§4.9).
            // Нет ключа, `null`, чужой тип — вопроса нет; строку это не
            // отбрасывает, канонический текст остаётся на месте.
            let question = row.isDraft
                ? nil
                : ChatV1MessageQuestionMetadata.decode(from: row.payload).question
            // Поля вида (обращение, память, служебный ход, сдача, шаги,
            // «в ответ на», автор) — от того же `payload`. Сравнивать нечего:
            // `RoleChatCoordination` не Equatable, а строка сюда попадает
            // только при смене `payload`, то есть когда эти поля и правда
            // могли измениться (повторный `chat:new` того же id).
            let saved = row.isDraft ? nil : decoding.savedDetails(row.payload)
            let object: ChatV1FeedRowState
            if let existing = lookup[row.id] {
                object = existing
                if existing.message != message { existing.message = message }
                if existing.author != author { existing.author = author }
                if existing.attachments != attachments { existing.attachments = attachments }
                if existing.question != question { existing.question = question }
                existing.saved = saved
            } else {
                object = ChatV1FeedRowState(
                    messageID: row.id,
                    message: message,
                    author: author
                )
                object.attachments = attachments
                object.question = question
                object.saved = saved
                lookup[row.id] = object
            }
            let metadata = ChatV1ComposerMessage.decode(row.payload)
            if object.composerMessage != metadata { object.composerMessage = metadata }
            let outgoing = ChatV1Outgoing.decode(row.payload)
            if object.outgoing != outgoing { object.outgoing = outgoing }
            // Цитата «В ответ на» берёт текст строки из того же `payload`.
            if row.isDraft {
                replyExcerpts[row.id] = nil
            } else if let saved {
                let text = saved.row.text.trimmingCharacters(in: .whitespacesAndNewlines)
                replyExcerpts[row.id] = text.isEmpty ? "Вложение" : text
            } else if let text = metadata?.text?.trimmingCharacters(in: .whitespacesAndNewlines) {
                replyExcerpts[row.id] = text.isEmpty ? "Вложение" : text
            } else {
                replyExcerpts[row.id] = nil
            }
            fingerprints[row.id] = stamp
            next.append(object)
        }

        let kept = Set(next.map(\.messageID))
        for id in Array(lookup.keys) where !kept.contains(id) {
            lookup[id] = nil
            fingerprints[id] = nil
            replyExcerpts[id] = nil
        }

        if next.map(\.messageID) != rows.map(\.messageID) {
            rows = next
        }
        let questions = ChatV1ComposerQuestion.open(in: next.compactMap { row in
            guard row.outgoing == nil, let question = row.question else { return nil }
            return ChatV1ComposerQuestion(messageID: row.messageID, question: question)
        })
        if openQuestions != questions { openQuestions = questions }
        refreshWorking(from: next)
        snapshotGeneration &+= 1
        // END APPLY
    }
    /// Apply an authoritative external presentation. Reuses the same stable row
    /// objects and display metadata; no native database record is manufactured.
    func applyExternal(_ incoming: [ChatV1ExternalRow]) {
        var next: [ChatV1FeedRowState] = []
        var seen = Set<String>()
        for item in incoming {
            let id = item.message.messageID
            guard seen.insert(id).inserted else { continue }
            let object = lookup[id] ?? ChatV1FeedRowState(messageID: id, message: item.message, author: item.author)
            lookup[id] = object
            if object.message != item.message { object.message = item.message }
            if object.author != item.author { object.author = item.author }
            if object.externalFooter != item.footer { object.externalFooter = item.footer }
            // Only confirmed, non-streaming message text participates in the
            // common copy/select/speak interface. No native reply id is invented.
            let metadata = item.text.flatMap { text in
                item.message.status == .streaming ? nil :
                    ChatV1ComposerMessage(id: id, fromUserID: item.author?.userID, text: text,
                                          quickReplies: nil, isSessionMarker: nil)
            }
            if object.composerMessage != metadata { object.composerMessage = metadata }
            next.append(object)
        }
        for id in Array(lookup.keys) where !seen.contains(id) { lookup[id] = nil }
        if rows.map(\.messageID) != next.map(\.messageID) { rows = next }
        refreshWorking(from: next)
    }

}
