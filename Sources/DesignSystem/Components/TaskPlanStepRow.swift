import SwiftUI

// Строка плана на карточке задачи в списках (макет `task-plan-card.html`,
// решение владельца 19.11.2026). Одна полоса-гант на шаг; телефон ничего не
// считает по существу: шаг, роль, состояние, интервалы, номер шага и доля
// готовых пунктов приходят из `GET /api/coordination/executors?ids=…`.
// Здесь только раскладка по жёсткой сетке `16 | 1fr | 88 | 16`, высота 30 pt
// и формат времени.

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
    /// Номер шага в плане, с 1 — он стоит в пустом кольце ожидания.
    var position: Int = 0
    /// Доля готовых пунктов работы роли 0..1; `nil` — пунктов сервер не знает.
    var progress: Double? = nil
    /// Кого шаг ждёт: имя роли-предшественника по связям плана.
    var waitingFor: String? = nil
    /// Причина блокировки вместо времени в полосе.
    var blockReason: String? = nil
}

/// Пять состояний полосы. «На проверке» здесь нет — решение владельца
/// 19.11.2026: в полосах такого состояния не бывает, текста «На проверке»
/// на карточке не появляется ни при каком ответе сервера.
enum TFPlanStepState {
    case waiting, working, done, blocked, skipped

    init(_ line: TaskPlanStepLine) {
        if line.skipped {
            self = .skipped
        } else if line.done || line.state == "done" {
            self = .done
        } else if line.state == "blocked" {
            self = .blocked
        } else if line.state == "working" {
            self = .working
        } else {
            self = .waiting
        }
    }
}

/// Полосы плана одной карточки: строки как в макете, между строками 3 pt.
struct TFPlanStepRows: View {
    let lines: [TaskPlanStepLine]
    /// Имя роли по ключу — из списка ролей экрана; `nil` — берём `role_title`.
    var roleTitle: (String) -> String? = { _ in nil }

    var body: some View {
        let window = TFPlanStepWindow(lines)
        VStack(spacing: 3) {
            ForEach(lines) { line in
                TFPlanStepRow(
                    line: line,
                    title: TFPlanStepRow.title(for: line, roleTitle: roleTitle),
                    tint: TFPlanStepRow.tint(for: line),
                    bar: window?.bar(line)
                )
            }
            if let window {
                TFPlanStepAxis(window: window)
            }
        }
    }
}

/// Общее окно карточки: от самого раннего начала до «сейчас» (или до самого
/// позднего конца, если ничего не идёт). Шкала снизу и заливки полос — по нему.
struct TFPlanStepWindow {
    let lower: Date
    let upper: Date
    /// Доли начал полос по возрастанию — метки шкалы без наложений.
    let tickFractions: [Double]

    init?(_ lines: [TaskPlanStepLine]) {
        let starts = lines.compactMap { DateFormats.iso8601($0.startedAt) }
        guard let lower = starts.min() else { return nil }
        let ends = lines.compactMap { DateFormats.iso8601($0.endedAt) }
        var upper = ends.max() ?? lower
        // Идущий шаг тянет заливку до «сейчас» — так же, как в макете.
        if lines.contains(where: { TFPlanStepState($0) == .working && $0.endedAt == nil }) {
            upper = max(upper, Date())
        }
        guard upper > lower else { return nil }
        self.lower = lower
        self.upper = upper
        let span = upper.timeIntervalSince(lower)
        var fractions: [Double] = [0]
        var last = 0.0
        for start in starts.sorted() {
            let fraction = max(0, min(1, start.timeIntervalSince(lower) / span))
            if fraction - last >= 0.12 {
                fractions.append(fraction)
                last = fraction
            }
        }
        self.tickFractions = fractions
    }

    var span: TimeInterval { upper.timeIntervalSince(lower) }

    /// Начало и ширина заливки в долях шкалы; `nil` — захода не было.
    func bar(_ line: TaskPlanStepLine) -> (start: Double, width: Double)? {
        guard let start = DateFormats.iso8601(line.startedAt), span > 0 else { return nil }
        let end = DateFormats.iso8601(line.endedAt) ?? Date()
        let offset = max(0, min(1, start.timeIntervalSince(lower) / span))
        // Минимальная ширина 4 pt (≈2 % шкалы), иначе короткий заход не виден.
        let width = max(0.02, min(1 - offset, max(0, end.timeIntervalSince(start)) / span))
        return (offset, width)
    }

    /// Метки шкалы: начало каждой полосы, без наложений; «сейчас» — справа.
    var ticks: [String] {
        tickFractions.map { TFPlanStepTime.clockText(lower.addingTimeInterval(span * $0)) }
    }
}

struct TFPlanStepRow: View {
    let line: TaskPlanStepLine
    let title: String
    let tint: Color
    let bar: (start: Double, width: Double)?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let state = TFPlanStepState(line)
        HStack(spacing: 8) {
            TFPlanRoleDot(title: title, tint: tint)
                .frame(width: 16, height: 16)
            Text(title)
                .tfText(.meta)
                .fontWeight(.semibold)
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(TFPlanStepTime.text(line, state: state))
                .tfText(.caption)
                .monospacedDigit()
                .foregroundStyle(state == .blocked ? Color.tfRed : Color.tfText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 88, alignment: .center)
            TFPlanStepRing(line: line, state: state)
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
                            .fill(fill(state))
                            .frame(width: max(4, proxy.size.width * bar.width))
                            .offset(x: proxy.size.width * bar.start)
                    }
                }
            }
        }
        .opacity(state == .skipped ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(TFPlanStepTime.text(line, state: state))")
    }

    static func title(for line: TaskPlanStepLine, roleTitle: (String) -> String?) -> String {
        if let own = line.roleTitle, !own.isEmpty { return own }
        if let key = line.roleKey, let found = roleTitle(key) { return found }
        return "Без роли"
    }

    /// Цвет кружка роли: у каждой роли плана свой из пяти, ожидание — серое.
    static func tint(for line: TaskPlanStepLine) -> Color {
        let state = TFPlanStepState(line)
        guard state != .waiting, state != .skipped else { return .tfSub }
        let palette: [Color] = [.tfBlue, .tfOrange, .tfPurple, .tfTeal, .tfGreen]
        return palette[(max(1, line.position) - 1) % palette.count]
    }

    private var track: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color.primary.opacity(0.05)
    }

    /// Серая заливка интервала на тёмной дорожке; идущий шаг — зелёная.
    private func fill(_ state: TFPlanStepState) -> Color {
        if state == .working { return Color.tfGreen.opacity(0.22) }
        return colorScheme == .dark ? Color.white.opacity(0.14) : Color.primary.opacity(0.12)
    }
}

/// Кружок роли 16×16: первая буква имени на подложке цвета роли.
struct TFPlanRoleDot: View {
    let title: String
    var tint: Color = .tfSub

    private var letter: String {
        String(title.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
    }

    var body: some View {
        Circle()
            .fill(tint.opacity(0.28))
            .overlay {
                Text(letter)
                    .tfText(.micro)
                    .fontWeight(.bold)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(tint)
            }
    }
}

/// Кольцо состояния 16×16: штрих 2, поворот −90°.
///
/// «В работе» — живое: доля = фактический прогресс шага, а если сервер пунктов
/// не знает — тонкая крутящаяся дуга неопределённого прогресса, не выдуманная
/// половина (владелец 19.11.2026).
struct TFPlanStepRing: View {
    let line: TaskPlanStepLine
    let state: TFPlanStepState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = false

    private var ringTrack: Color {
        colorScheme == .dark ? Color.white.opacity(0.16) : Color.primary.opacity(0.13)
    }

    private var color: Color {
        switch state {
        case .done, .working: .tfGreen
        case .blocked: .tfRed
        case .waiting, .skipped: .tfSub
        }
    }

    var body: some View {
        ZStack {
            Circle().strokeBorder(ringTrack, lineWidth: 2)
            switch state {
            case .done:
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(color)
            case .blocked:
                Image(systemName: "exclamationmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(color)
            case .skipped:
                EmptyView()
            case .waiting:
                // Цифра живёт внутри кольца 16 pt — кегль 8 из макета.
                Text(line.position > 0 ? "\(line.position)" : "")
                    .font(.system(size: 8, weight: .semibold)) // design-system-guard: ignore
                    .foregroundStyle(Color.tfSub)
            case .working:
                if let progress = line.progress, progress > 0 {
                    Circle()
                        .trim(from: 0, to: min(1, max(0.02, progress)))
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                } else {
                    Circle()
                        .trim(from: 0, to: 0.25)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .animation(
                            reduceMotion ? nil : .linear(duration: 1.1).repeatForever(autoreverses: false),
                            value: spin
                        )
                        .onAppear { spin = true }
                }
            }
        }
    }
}

/// Шкала времени под полосами: черта сверху и метки начала шагов; справа —
/// «сейчас» (макет `task-plan-card.html`).
struct TFPlanStepAxis: View {
    let window: TFPlanStepWindow
    @Environment(\.colorScheme) private var colorScheme

    private var stroke: Color {
        colorScheme == .dark ? Color.white.opacity(0.12) : Color.primary.opacity(0.1)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Rectangle().fill(stroke).frame(height: 1)
                ForEach(Array(window.ticks.enumerated()), id: \.offset) { index, tick in
                    Text(tick)
                        .tfText(.micro)
                        .monospacedDigit()
                        .foregroundStyle(Color.tfDim)
                        .fixedSize()
                        .offset(x: offset(index, width: proxy.size.width), y: 3)
                }
                Text("сейчас")
                    .tfText(.micro)
                    .foregroundStyle(Color.tfDim)
                    .fixedSize()
                    .frame(width: proxy.size.width, alignment: .trailing)
                    .offset(y: 3)
            }
        }
        .frame(height: 12)
        .padding(.top, 4)
        .accessibilityHidden(true)
    }

    /// Метки идут в порядке возрастания доли, поэтому смещение — по счёту.
    private func offset(_ index: Int, width: CGFloat) -> CGFloat {
        guard window.span > 0 else { return 0 }
        let fractions = window.tickFractions
        guard index < fractions.count else { return 0 }
        return width * fractions[index]
    }
}

/// Формат времени шага: «21:04 → 21:12 8м», «ждёт Критика», «пропущен».
enum TFPlanStepTime {
    static func text(_ line: TaskPlanStepLine, state: TFPlanStepState) -> String {
        switch state {
        case .skipped: return "пропущен"
        case .blocked: return (line.blockReason?.isEmpty == false ? line.blockReason! : "заблокирован")
        case .waiting:
            if let waitingFor = line.waitingFor, !waitingFor.isEmpty { return "ждёт \(waitingFor)" }
            return "—"
        case .done, .working:
            guard let start = DateFormats.iso8601(line.startedAt) else { return "—" }
            let startText = clockText(start)
            if let end = DateFormats.iso8601(line.endedAt) {
                let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
                return "\(startText) → \(clockText(end)) \(minutes)м"
            }
            let minutes = Int((Date().timeIntervalSince(start) / 60).rounded())
            return "\(startText) → \(minutes)м"
        }
    }

    static func clockText(_ date: Date) -> String { clock.string(from: date) }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        return formatter
    }()
}
