import SwiftUI

/// Состояние обращения роли — одним словарём на карточку и на пачку.
///
/// Владелец 30.11.2026: состояние должно читаться с первого взгляда, а не
/// только текстом активности. Слово + значок + цвет: цвет не единственный
/// носитель смысла — чип читается и без цвета, и голосом через VoiceOver.
enum RoleCoordinationState {
    case queued, working, done, failed, stopped

    init(_ coordination: RoleChatCoordination) {
        switch coordination.status {
        case "answered": self = .done
        case "error": self = .failed
        case "cancelled", "superseded": self = .stopped
        case "queued", "starting": self = .queued
        default: self = .working
        }
    }

    var title: String {
        switch self {
        case .queued: "Ждёт очереди"
        case .working: "Работает"
        case .done: "Готово"
        case .failed: "Ошибка"
        case .stopped: "Остановлено"
        }
    }

    var icon: String {
        switch self {
        case .queued: "clock"
        case .working: "circle.fill"
        case .done: "checkmark"
        case .failed: "exclamationmark.triangle.fill"
        case .stopped: "slash.circle"
        }
    }

    var color: Color {
        switch self {
        case .queued, .stopped: Color.tfDim
        case .working: Color.tfPurple
        case .done: Color.tfGreen
        case .failed: Color.tfRed
        }
    }
}

/// Чип состояния обращения: значок, слово, у закрытого — сколько шло.
struct RoleCoordinationChip: View {
    let coordination: RoleChatCoordination

    var body: some View {
        let state = RoleCoordinationState(coordination)
        HStack(spacing: TFSpacing.xs) {
            Image(systemName: state.icon) // design-system-guard: ignore — значок состояния в чипе
                .tfTypeFont(size: 9, weight: .bold)
            Text(state.title + durationSuffix)
                .tfText(.caption)
                .lineLimit(1)
        }
        .foregroundStyle(state.color)
        .padding(.horizontal, TFSpacing.sm)
        .padding(.vertical, 2)
        .background(state.color.opacity(0.14), in: Capsule())
        .accessibilityLabel(state.title + durationSuffix)
    }

    /// Время только у закрытого обращения: у идущего его показывает строка
    /// ожидания, дублировать незачем.
    private var durationSuffix: String {
        guard coordination.terminal else { return "" }
        guard let from = RoleCoordinationTime.date(coordination.createdAt),
              let to = RoleCoordinationTime.date(coordination.lastActivityAt),
              to > from else { return "" }
        return " · " + RoleLiveFormat.duration(seconds: Int(to.timeIntervalSince(from)))
    }
}

/// Одна строка из текста вопроса или ответа для свёрнутой карточки: без
/// разметки, без пустых строк. Разметку по-прежнему готовит сервер — здесь
/// только обрезка готового текста для показа.
enum RoleCoordinationPreview {
    static func line(_ text: String, limit: Int = 120) -> String? {
        let first = text
            .split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first, !first.isEmpty else { return nil }
        return first.count > limit ? String(first.prefix(limit)) + "…" : first
    }
}

/// Разбор серверных дат обращения в одном месте: карточка, чип и пачка
/// читают одно и то же, формат разбора не расходится.
enum RoleCoordinationTime {
    static func date(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return parser.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    static func seconds(since value: String, now: Date) -> Int? {
        guard let date = date(value) else { return nil }
        return Int(max(0, now.timeIntervalSince(date)))
    }
}

/// Server events about a particular question; never infers model progress from time alone.
struct RoleCoordinationCard: View {
    let coordination: RoleChatCoordination
    let stop: () async throws -> Void
    /// Раскрытие живёт у экрана (`RoleFeedExpansion`), а не в `@State`
    /// строки: лента пересобирает строку на каждом событии обращения, и
    /// `DisclosureGroup` сам открывался и закрывался (владелец 11.11.2026,
    /// видео: «нездравое поведение у сообщений, которые роли шлют друг другу»).
    var isExpanded = false
    var onToggle: () -> Void = {}
    /// Внутри пачки карточка открыта всегда: сворачивает сама пачка, и второй
    /// шеврон внутри путал бы (владелец 30.11.2026).
    var showsDisclosure = true
    /// Комната, в которой нарисована карточка: у обращения своей комнаты нет,
    /// а `child_chat_id` — комната, где работал получатель. Переход предлагаем
    /// только в другую, существующую сессию.
    var currentChatID = ""
    @Environment(\.openRoute) private var openRoute
    @State private var stopping = false
    @State private var error: String?

    /// Вид вызова различается сразу: владелец должен видеть с первого взгляда,
    /// это вызов роли, сообщение роли, помощь по карточке или совещание в теме.
    /// Название и цвет берутся из одного места — вида вызова; вызов субагента
    /// отделён от вызова роли: у него своя дочерняя сессия (`child_chat_id`).
    private var callPresentation: (title: String, icon: String, tint: Color) {
        switch coordination.callKind {
        // Вид вызова решает сервер (`call_kind`): вызов роли — это и есть
        // отдельная дочерняя сессия, которую сервер заводит всегда. Наличие
        // `child_chat_id` видом вызова не является — оно есть у каждой карточки
        // (`chatCoordination.ts:80,100`), поэтому подпись «Вызов роли» была
        // недостижима (09.12.2026).
        case "subagent":
            return ("Вызов роли", "wand.and.stars", Color.tfBlue)
        case "plan_help": return ("Помощь по карточке", "person.badge.shield.checkmark", Color.tfTeal)
        case "topic_meeting": return ("Совещание в теме", "bubble.left.and.bubble.right", Color.tfCoral)
        case "role_message": return ("Сообщение роли", "envelope", Color.tfDim)
        default: return ("Обращение", "person.2", Color.tfDim)
        }
    }

    /// Ключ роли получателя — из `recipient_id` (`role_builder` → `builder`).
    /// Своего `role_key` в карточке нет: сервер присылает только id.
    private var recipientRole: String? {
        RoleAvatarAsset.role(forUserID: coordination.recipientID)
    }

    /// Подпись на кружке, если вшитого портрета роли нет.
    private var recipientInitials: String {
        let words = coordination.recipientName
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
        let initials = String(words).uppercased()
        return initials.isEmpty ? "?" : initials
    }

    /// Куда вести из карточки: `child_chat_id`, если это отдельная сессия.
    ///
    /// Сервер всегда заполняет `child_chat_id` — при вызове внутри своей же
    /// комнаты там лежит она сама (`chatCoordination.ts:80,99`). Ссылка на
    /// текущую комнату бессмысленна, поэтому она не показывается; и карточка
    /// не выдумывает переход, когда сервер дочерней сессии не назвал.
    private var childSessionID: String? {
        guard let child = coordination.childChatID, !child.isEmpty else { return nil }
        guard child != currentChatID else { return nil }
        return child
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if showsDisclosure {
                Button(action: onToggle) {
                    header(showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isExpanded ? "Свернуть вопрос" : "Показать вопрос")
                if isExpanded {
                    VStack(alignment: .leading, spacing: TFSpacing.sm) {
                        Text("Вопрос").tfText(.meta)
                        RoleReplyMarkdown(text: coordination.question, serverBlocks: coordination.questionBlocks).textSelection(.enabled)
                        if !coordination.isAnswered, let answer = coordination.answer, !answer.isEmpty {
                            Text(coordination.status == "error" ? "Причина ошибки" : "Ответ").tfText(.meta)
                            RoleReplyMarkdown(text: answer, serverBlocks: coordination.answerBlocks).textSelection(.enabled)
                        }
                    }
                } else if let preview = RoleCoordinationPreview.line(coordination.question) {
                    // Свёрнутая карточка: одна строка вопроса, чтобы обращение
                    // не разрасталось в ленте, но было узнаваемо.
                    Text(preview).tfText(.meta).lineLimit(1)
                }
            } else {
                // Строка внутри пачки: вопрос двумя строками, ответ виден сразу
                // после него. Пачка не должна разрастаться (владелец 30.11.2026).
                header(showsChevron: false)
                Text(coordination.question)
                    .tfText(.meta)
                    .lineLimit(2)
            }
            // Ответ роли виден сразу, не под раскрытием (владелец 28.10.2026:
            // «хотелось бы, чтобы он выделялся, этот ответ»).
            // В свёрнутой карточке — одной строкой, целиком — в раскрытой
            // (владелец 09.12.2026: «раскрываемые вопрос и ответ»).
            if coordination.isAnswered, let answer = coordination.answer, !answer.isEmpty {
                if showsDisclosure && !isExpanded {
                    if let preview = RoleCoordinationPreview.line(answer) {
                        GroupBox {
                            Text("Ответ: " + preview).tfText(.meta).lineLimit(1)
                        } label: {
                            Label(coordination.recipientName, systemImage: "arrowshape.turn.up.left")
                        }
                    }
                } else {
                    GroupBox {
                        RoleReplyMarkdown(text: answer, serverBlocks: coordination.answerBlocks)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Label("Ответ: " + coordination.recipientName, systemImage: "arrowshape.turn.up.left")
                    }
                }
            }
            // Внутри пачки карточка не раскрывается, поэтому переход к дочерней
            // сессии — сразу строкой; у одиночной он под раскрытием.
            if !showsDisclosure || isExpanded {
                childSessionRow
            }
            if !coordination.terminal, showsDisclosure {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    if let seconds = RoleCoordinationTime.seconds(since: coordination.createdAt, now: timeline.date) {
                        Text("Ожидание: \(seconds) с").tfText(.meta)
                    }
                    if let idle = RoleCoordinationTime.seconds(since: coordination.lastActivityAt, now: timeline.date), idle >= 45 {
                        Text("Нет новых событий \(idle) с").tfText(.meta)
                    }
                }
                Button(stopping ? "Останавливаю…" : "Остановить обращение") {
                    guard !stopping else { return }
                    stopping = true
                    error = nil
                    Task {
                        defer { stopping = false }
                        do { try await stop() }
                        catch { self.error = error.localizedDescription }
                    }
                }
                .disabled(stopping)
            }
            if let error { Text(error).tfText(.meta) }
        }
        .padding(.vertical, TFSpacing.sm)
        .accessibilityIdentifier("chat.coordination")
    }

    /// Переход в дочернюю сессию — только когда она действительно есть.
    @ViewBuilder
    private var childSessionRow: some View {
        if let child = childSessionID {
            Button {
                openRoute?(.roleChat(id: child))
            } label: {
                Label("Открыть сессию", systemImage: "arrow.up.forward.square")
                    .tfText(.action)
            }
            .buttonStyle(.plain)
            .tint(Color.tfText)
            .accessibilityHint("Сессия, в которой работал " + coordination.recipientName)
        }
    }

    /// Заголовок: аватар получателя, вид вызова, активность, чип состояния и шеврон.
    @ViewBuilder
    private func header(showsChevron: Bool) -> some View {
        HStack(alignment: .top, spacing: TFSpacing.sm) {
            RoleAvatarView(
                initials: recipientInitials,
                tint: roleAccentColor(recipientRole ?? ""),
                size: 28,
                role: recipientRole
            )
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Label {
                    Text(callPresentation.title + ": " + coordination.requesterName + " → " + coordination.recipientName)
                        .tfText(.action)
                        .foregroundStyle(callPresentation.tint)
                } icon: {
                    Image(systemName: callPresentation.icon) // design-system-guard: ignore — значок вида вызова рядом с подписью
                        .tfTypeFont(size: 11, weight: .semibold)
                        .foregroundStyle(callPresentation.tint)
                }
                RoleCoordinationStatusLine(coordination: coordination)
            }
            Spacer(minLength: TFSpacing.xs)
            RoleCoordinationChip(coordination: coordination)
            if showsChevron {
                // Шеврон рядом с подписью, как у пачки «Действия».
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right") // design-system-guard: ignore — раскрывающая пара, как в RoleActionGroup
                    .tfTypeFont(size: 12, weight: .semibold)
                    .foregroundStyle(Color.tfDim)
            }
        }
        .frame(maxWidth: .infinity, minHeight: showsChevron ? TFHitTarget.min : 0, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Активность обращения одной строкой — рядом с чипом состояния.
struct RoleCoordinationStatusLine: View {
    let coordination: RoleChatCoordination

    var body: some View {
        if coordination.terminal {
            Text(coordination.activity).tfText(.meta).lineLimit(2)
        } else {
            // Часы тикают только у идущего обращения и только внутри этой
            // строки: закрытые обращения ничего не перерисовывают каждую секунду.
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                Text(line(now: timeline.date)).tfText(.meta).lineLimit(2)
            }
        }
    }

    private func line(now: Date) -> String {
        guard let seconds = RoleCoordinationTime.seconds(since: coordination.createdAt, now: now) else {
            return coordination.activity
        }
        return coordination.activity + " · " + RoleLiveFormat.duration(seconds: seconds)
    }
}

/// Несколько обращений подряд — одной пачкой, как «Действия» в ходе.
/// Одиночное обращение остаётся карточкой (владелец выбрал вид «б»);
/// от двух подряд они сворачиваются в список («а», владелец 30.11.2026).
struct RoleCoordinationGroup: View {
    let messages: [RoleChatMessage]
    /// Остановка по id сообщения обращения — та же ручка, что у карточки.
    let stop: (String) async throws -> Void
    /// Комната, в которой нарисована пачка: нужна карточкам, чтобы не
    /// предлагать переход в неё же.
    var currentChatID = ""
    var isExpanded = false
    var onToggle: () -> Void = {}

    private var coordinations: [RoleChatCoordination] {
        messages.compactMap(\.coordination)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Button(action: onToggle) {
                HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                    Image(systemName: "square.stack.3d.up") // design-system-guard: ignore — та же пиктограмма, что у пачки действий
                        .tfTypeFont(size: 12, weight: .medium)
                        .foregroundStyle(Color.tfDim)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        Text("Обращения ролей").tfText(.row)
                        Text(summary).tfText(.meta).lineLimit(1)
                    }
                    Spacer(minLength: TFSpacing.xs)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right") // design-system-guard: ignore — раскрывающая пара, как в RoleActionGroup
                        .tfTypeFont(size: 12, weight: .semibold)
                        .foregroundStyle(Color.tfDim)
                }
                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Свернуть обращения" : "Показать обращения")
            if isExpanded {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    ForEach(messages) { message in
                        if let coordination = message.coordination {
                            RoleCoordinationCard(coordination: coordination,
                                                 stop: { try await stop(message.id) },
                                                 isExpanded: true,
                                                 showsDisclosure: false,
                                                 currentChatID: currentChatID)
                        }
                    }
                }
                .padding(.leading, TFSpacing.md)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.tfStroke).frame(width: 1)
                }
            }
        }
        .padding(.vertical, TFSpacing.sm)
        .accessibilityIdentifier("chat.coordinationGroup")
    }

    /// Сводка пачки: сколько всего, что идёт и что уже закрыто.
    private var summary: String {
        let live = coordinations.filter { !$0.terminal }.count
        let done = coordinations.count - live
        var parts = ["\(coordinations.count)"]
        if live > 0 { parts.append("идёт \(live)") }
        if done > 0 { parts.append("готово \(done)") }
        if let last = coordinations.last, !last.terminal {
            parts.append(last.recipientName + ": " + RoleCoordinationState(last).title.lowercased())
        }
        return parts.joined(separator: " · ")
    }
}
