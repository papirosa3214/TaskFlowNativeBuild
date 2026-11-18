import SwiftUI

// Строка плана под карточкой активной задачи в списке проекта:
// одна полоса-гант на шаг (спецификация `note://2b6bbb9a-4dc3-428c-af46-af4b445f2401`,
// макет — `task-plan-card.html`). Телефон ничего не считает по существу:
// шаг, роль, состояние и интервалы приходят готовыми из
// `GET /api/coordination/executors?ids=…` (тонкий клиент: предметные правила на
// сервере). Здесь только раскладка по жёсткой сетке и формат времени.

/// Один шаг плана в виде строки: столько данных, сколько нужно полосе.
struct TaskPlanStepLine: Identifiable, Equatable {
    let id: String
    /// Ключ роли из плана — по нему берём имя из уже загруженного списка ролей.
    let roleKey: String?
    let roleTitle: String?
    let state: String
    let done: Bool
    let skipped: Bool
    let startedAt: String?
    let endedAt: String?
}

/// Полосы плана одной карточки. Сетка `16 | 1fr | 88 | 16`, высота 30 pt,
/// между строками 3 pt; заливка интервала лежит под содержимым и ни один
/// текст не двигает.
struct TFPlanStepRows: View {
    let lines: [TaskPlanStepLine]
    /// Имя роли по ключу — из списка ролей экрана; `nil` — берём `role_title`.
    var roleTitle: (String) -> String? = { _ in nil }

    var body: some View {
        let window = Self.window(lines)
        VStack(spacing: 3) {
            ForEach(lines) { line in
                TaskPlanStepRow(
                    line: line,
                    title: title(for: line),
                    bar: window.flatMap { Self.bar(line, in: $0) }
                )
            }
        }
    }

    private func title(for line: TaskPlanStepLine) -> String {
        if let own = line.roleTitle, !own.isEmpty { return own }
        if let key = line.roleKey, let found = roleTitle(key) { return found }
        return "Без роли"
    }

    /// Общее окно карточки: от самого раннего начала до самого позднего конца.
    private static func window(_ lines: [TaskPlanStepLine]) -> ClosedRange<Date>? {
        let starts = lines.compactMap { DateFormats.iso8601($0.startedAt) }
        let ends = lines.compactMap { DateFormats.iso8601($0.endedAt) }.isEmpty
            ? starts
            : lines.compactMap { DateFormats.iso8601($0.endedAt) }
        guard let start = starts.min(), let end = ends.max(), end > start else { return nil }
        return start...end
    }

    /// Начало и ширина заливки в долях шкалы карточки; `nil` — захода не было.
    private static func bar(_ line: TaskPlanStepLine, in window: ClosedRange<Date>) -> (start: Double, width: Double)? {
        guard let start = DateFormats.iso8601(line.startedAt) else { return nil }
        let end = DateFormats.iso8601(line.endedAt) ?? start
        let span = window.upperBound.timeIntervalSince(window.lowerBound)
        guard span > 0 else { return nil }
        let offset = max(0, start.timeIntervalSince(window.lowerBound)) / span
        // Минимальная ширина 4 pt (≈2 % шкалы), иначе короткий заход не виден.
        let width = max(0.02, min(1 - offset, end.timeIntervalSince(start) / span))
        return (offset, width)
    }
}

struct TaskPlanStepRow: View {
    let line: TaskPlanStepLine
    let title: String
    let bar: (start: Double, width: Double)?
    @Environment(\.colorScheme) private var colorScheme

    private var live: Bool { line.state == "working" }

    private var track: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color.primary.opacity(0.05)
    }

    private var fill: Color {
        live ? Color.tfGreen.opacity(0.22)
            : (colorScheme == .dark ? Color.white.opacity(0.14) : Color.primary.opacity(0.12))
    }

    var body: some View {
        HStack(spacing: 8) {
            TFPlanRoleDot(title: title)
                .frame(width: 16, height: 16)
            Text(title)
                .tfText(.meta)
                .fontWeight(.semibold)
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(TFPlanStepTime.text(line))
                .tfText(.caption)
                .monospacedDigit()
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: 88, alignment: .center)
            TFPlanStepRing(line: line)
                .frame(width: 16, height: 16, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: TFRadius.md).fill(track)
                    if let bar {
                        RoundedRectangle(cornerRadius: TFRadius.md)
                            .fill(fill)
                            .frame(width: max(4, proxy.size.width * bar.width))
                            .offset(x: proxy.size.width * bar.start)
                    }
                }
            }
        }
        .opacity(line.skipped ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(TFPlanStepTime.text(line))")
    }
}

/// Кружок роли 16×16: первая буква имени на подложке.
struct TFPlanRoleDot: View {
    let title: String

    private var letter: String {
        String(title.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
    }

    var body: some View {
        Circle()
            .fill(Color.tfCard2)
            .overlay {
                Text(letter)
                    .tfText(.caption)
                    .fontWeight(.bold)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Color.tfSub)
            }
    }
}

/// Кольцо состояния 16×16: штрих 2, поворот −90°.
struct TFPlanStepRing: View {
    let line: TaskPlanStepLine
    @Environment(\.colorScheme) private var colorScheme

    private var ringTrack: Color {
        colorScheme == .dark ? Color.white.opacity(0.16) : Color.primary.opacity(0.13)
    }

    private var color: Color {
        if line.skipped { return .tfSub }
        switch line.state {
        case "done": return .tfGreen
        case "blocked": return .tfRed
        case "working": return .tfGreen
        default: return .tfSub
        }
    }

    /// Дуга — доля пройденного времени шага. Точное окно карточки остаётся на
    /// сервере; для значка в списке довольно грубого света: идёт — половина,
    /// закрыт — полное кольцо, ждёт — пусто.
    private var fraction: Double {
        if line.done || line.state == "done" { return 1 }
        if line.state == "working" { return 0.5 }
        return 0
    }

    private var glyph: String? {
        if line.state == "done" { return "checkmark" }
        if line.state == "blocked" { return "exclamationmark" }
        if line.skipped { return nil }
        return line.startedAt == nil ? "–" : nil
    }

    var body: some View {
        ZStack {
            Circle().strokeBorder(ringTrack, lineWidth: 2)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let glyph {
                Image(systemName: glyph)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(color)
            }
        }
    }
}

/// Формат времени шага: «21:04 → 21:12 · 8м»; ноль заходов — прочерк.
enum TFPlanStepTime {
    static func text(_ line: TaskPlanStepLine) -> String {
        guard let start = DateFormats.iso8601(line.startedAt) else { return "—" }
        let startText = clock.string(from: start)
        if let end = DateFormats.iso8601(line.endedAt) {
            let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
            return "\(startText) → \(clock.string(from: end)) · \(minutes)м"
        }
        return "\(startText) → …"
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}
