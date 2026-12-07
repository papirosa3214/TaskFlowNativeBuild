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
    @State private var stopping = false
    @State private var error: String?

    /// Вид вызова различается сразу: владелец должен видеть с первого взгляда,
    /// это вызов роли, сообщение роли, помощь по карточке или совещание в теме.
    private var callPresentation: (title: String, icon: String) {
        switch coordination.callKind {
        case "subagent": return ("Вызов роли", "wand.and.stars")
        case "plan_help": return ("Помощь по карточке", "person.badge.shield.checkmark")
        case "topic_meeting": return ("Совещание в теме", "bubble.left.and.bubble.right")
        case "role_message": return ("Сообщение роли", "envelope")
        default: return ("Обращение", "person.2")
        }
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
            if coordination.isAnswered, let answer = coordination.answer, !answer.isEmpty,
               showsDisclosure || isExpanded {
                GroupBox {
                    RoleReplyMarkdown(text: answer, serverBlocks: coordination.answerBlocks)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Label("Ответ: " + coordination.recipientName, systemImage: "arrowshape.turn.up.left")
                }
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

    /// Заголовок: вид вызова, активность, чип состояния и шеврон.
    @ViewBuilder
    private func header(showsChevron: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Label(callPresentation.title + ": " + coordination.requesterName + " → " + coordination.recipientName,
                      systemImage: callPresentation.icon)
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
                                                 showsDisclosure: false)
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
