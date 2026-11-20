import NewChatCore
import SwiftUI

/// Полоса «Действия» нового чата (владелец 20.11.2026: «так и не сделали
/// действия, как это было в сессиях удалённых — перенеси к нам»).
///
/// Подряд идущие шаги и размышления одного сообщения складываются под одну
/// полосу «Действия · N шагов», тап раскрывает весь перечень, пока ход идёт —
/// под полосой виден текущий шаг. Вид — прежний `RoleActionGroup`, что и в
/// удалённых сессиях (`showsPreview: true`); строки внутри — те же
/// `ChatV1ActivityBlockView`. Порядок строк не меняется, текст их не
/// разделяет: группа — только способ показать уже готовую серверную
/// последовательность (`ARCHITECTURE-v1.md` §5, п. 1 не нарушается: ничего
/// не считается, не сортируется и не выбирается).
enum ChatV1ActionSegment: Equatable {
    case row(ChatMessageV1RenderRow)
    case actions([ChatMessageV1RenderRow])

    /// Подряд идущие `step`/`thinking` — одна группа (даже одиночное
    /// действие: высота живого пузыря постоянна, лента не прыгает,
    /// владелец 25.10.2026); остальные строки — по одной, как были.
    static func split(_ rows: [ChatMessageV1RenderRow]) -> [ChatV1ActionSegment] {
        var result: [ChatV1ActionSegment] = []
        var run: [ChatMessageV1RenderRow] = []
        func flush() {
            if !run.isEmpty { result.append(.actions(run)) }
            run = []
        }
        for row in rows {
            switch row.payload {
            case .step, .thinking:
                run.append(row)
            default:
                flush()
                result.append(.row(row))
            }
        }
        flush()
        return result
    }
}

/// Раскрытие полос живёт у экрана (`RoleFeedExpansion`), а не в `@State`
/// строки: лента пересобирает строки и переиспользует ячейки (владелец
/// 11.11.2026). Без экрана в окружении (превью) группа держит своё.
private struct ChatV1FeedExpansionKey: EnvironmentKey {
    static let defaultValue: RoleFeedExpansion? = nil
}

extension EnvironmentValues {
    var chatV1FeedExpansion: RoleFeedExpansion? {
        get { self[ChatV1FeedExpansionKey.self] }
        set { self[ChatV1FeedExpansionKey.self] = newValue }
    }
}

struct ChatV1ActionsGroupView: View {
    let rows: [ChatMessageV1RenderRow]
    /// Ход ещё идёт и эта группа — последняя в сообщении.
    let isLive: Bool

    @Environment(\.chatV1FeedExpansion) private var shared
    @StateObject private var own = RoleFeedExpansion()

    var body: some View {
        ChatV1ActionsGroupBody(rows: rows, isLive: isLive, store: shared ?? own)
    }
}

private struct ChatV1ActionsGroupBody: View {
    let rows: [ChatMessageV1RenderRow]
    let isLive: Bool
    @ObservedObject var store: RoleFeedExpansion

    var body: some View {
        // Тождество группы — по первому блоку: приход новых шагов в конец
        // группы раскрытие не сбрасывает.
        let first = rows.first
        let key = RoleFeedExpansionKey.actions(
            row: first?.id.messageID ?? "",
            group: "actions:" + (first?.id.blockID ?? "empty")
        )
        // Вибрация при каждой смене действия: новый шаг или смена состояния
        // последнего (владелец 20.11.2026, как в старом чате).
        let pulse = "\(rows.count)|\(rows.last.map { String(describing: $0.status) } ?? "")"
        let byID = Dictionary(rows.map { ($0.id.blockID, $0) }, uniquingKeysWith: { first, _ in first })
        RoleActionGroup(
            items: rows.compactMap(Self.item),
            isLive: isLive,
            showsPreview: true,
            isExpanded: store.isExpanded(key),
            onToggle: { store.toggle(key) }
        ) { item in
            if let row = byID[item.id] {
                ChatV1ActivityBlockView(row: row)
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.55), trigger: pulse) { _, _ in
            isLive
        }
    }

    /// Блок v1 → элемент прежней ленты хода (тот же перевод, что в
    /// `ChatV1ActivityBlockView`).
    private static func item(_ row: ChatMessageV1RenderRow) -> RoleChatLiveItem? {
        switch row.payload {
        case let .step(title, state, detail):
            return .step(RoleChatLiveStep(
                id: row.id.blockID,
                tool: title,
                detail: detail,
                status: ChatV1StepPresentation.resolve(state: state, blockStatus: row.status).legacyStatus
            ))
        case let .thinking(content, _):
            return .thinking(RoleChatThinking(
                id: row.id.blockID,
                text: content,
                isRunning: row.status == .streaming
            ))
        default:
            return nil
        }
    }
}

extension ChatV1StepPresentation {
    /// Состояние блока в состояние прежнего вида шага.
    var legacyStatus: RoleChatLiveStep.Status {
        switch self {
        case .running: .running
        case .done: .done
        case .error: .error
        }
    }
}
