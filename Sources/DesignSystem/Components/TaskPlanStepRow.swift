import SwiftUI

// Строка плана на карточке задачи в списках (макет `task-plan-card.html`,
// решение владельца 19.11.2026). Одна полоса-гант на шаг; телефон ничего не
// считает по существу: шаг, роль, состояние, интервалы, номер шага и доля
// готовых пунктов приходят из `GET /api/coordination/executors?ids=…`.
// Здесь только геометрия одной полосы и формат подтверждённых интервалов.
// Пары времени стоят столбиком; минимальная высота строки — 48 pt.
//
// Уточнение того же решения (19.11.2026): строка — на узел плана, а не на заход.
// Повторные заходы узла строк не добавляют: сервер собирает их в `intervals`, а
// число возвратов отдаёт в `rework_count` (жёлтая стрелка назад и число у кольца; доработка — не новый участник). Время
// стоит строго по центру карточки, имя обрезается до него, кольцо — справа.

/// Один заход роли по времени: из этих отрезков рисуется заливка дорожки.
struct TFPlanStepSpan: Equatable {
    let startedAt: String?
    let endedAt: String?
}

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
    var progress: Double?
    /// Кого шаг ждёт: имя роли-предшественника по связям плана.
    var waitingFor: String?
    /// Причина блокировки для доступного описания; время остаётся на полосе.
    var blockReason: String?
    /// Сколько раз роль возвращалась к доработке — стрелка «↩2» у кольца.
    var reworkCount: Int = 0
    /// Текущий возврат подтверждает сервер отдельно от исторического счётчика.
    var isRework: Bool?

    var showsRework: Bool {
        TFPlanStepState(self) != .blocked && isRework == true
    }

    var workSpans: [TFPlanStepSpan] {
        spans.isEmpty ? [TFPlanStepSpan(startedAt: startedAt, endedAt: endedAt)] : spans
    }

    /// Все заходы роли: на дорожке их столько же отрезков заливки.
    var spans: [TFPlanStepSpan] = []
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
        if lines.contains(where: { TFPlanStepState($0) == .working }) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                rows(now: context.date)
            }
        } else {
            rows(now: Date())
        }
    }

    private func rows(now: Date) -> some View {
        let window = TFPlanStepWindow(lines, now: now)
        return VStack(spacing: 3) {
            ForEach(lines) { line in
                TFPlanStepRow(
                    line: line,
                    title: TFPlanStepRow.title(for: line, roleTitle: roleTitle),
                    tint: TFPlanStepRow.tint(for: line),
                    bars: window?.bars(line) ?? []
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
    let now: Date
    let isRunning: Bool

    init?(_ lines: [TaskPlanStepLine], now: Date = Date()) {
        let spans = lines.flatMap(\.workSpans)
        let starts = spans.compactMap { DateFormats.sqliteUTC($0.startedAt) }
        guard let lower = starts.min() else { return nil }
        let ends = spans.compactMap { DateFormats.sqliteUTC($0.endedAt) }
        let isRunning = lines.contains { line in
            TFPlanStepState(line) == .working && line.workSpans.contains { $0.startedAt != nil && $0.endedAt == nil }
        }
        let upper = isRunning ? max(ends.max() ?? lower, now) : ends.max() ?? lower
        self.now = now
        self.isRunning = isRunning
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
        tickFractions = fractions
    }

    var span: TimeInterval {
        upper.timeIntervalSince(lower)
    }

    /// Начало и ширина отрезков заливки в долях шкалы: один отрезок — один
    /// заход роли. Пустой массив — захода не было.
    func bars(_ line: TaskPlanStepLine) -> [(start: Double, width: Double)] {
        guard span > 0 else { return [] }
        let raw: [(start: Double, width: Double)] = line.workSpans.compactMap { segment in
            guard let start = DateFormats.sqliteUTC(segment.startedAt) else { return nil }
            // Неизвестный конец остановленной работы не заменяется текущим временем.
            let end = DateFormats.sqliteUTC(segment.endedAt)
                ?? (TFPlanStepState(line) == .working && segment.endedAt == nil ? now : nil)
            guard let end, end > start else { return nil }
            let offset = max(0, min(1, start.timeIntervalSince(lower) / span))
            let finish = max(0, min(1, end.timeIntervalSince(lower) / span))
            guard finish > offset else { return nil }
            return (offset, finish - offset)
        }
        return Self.mergedBars(raw)
    }

    /// Одна роль не работает за двоих (владелец 20.11.2026): пересекающиеся и
    /// соприкасающиеся отрезки одной строки склеиваются в один, чтобы пилюли не
    /// накладывались друг на друга.
    static func mergedBars(_ bars: [(start: Double, width: Double)]) -> [(start: Double, width: Double)] {
        var result: [(start: Double, width: Double)] = []
        for bar in bars.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, bar.start <= last.start + last.width {
                result[result.count - 1].width = max(last.width, bar.start + bar.width - last.start)
            } else {
                result.append(bar)
            }
        }
        return result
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
    /// Отрезки заливки в долях шкалы — по одному на заход роли.
    let bars: [(start: Double, width: Double)]
    @State private var timeSize = CGSize(width: 88, height: 40)

    var body: some View {
        let state = TFPlanStepState(line)
        GeometryReader { proxy in
            let width = proxy.size.width
            // Время стоит ровно в середине карточки (владелец 19.11.2026):
            // имя обрезается до его начала, поэтому центр не зависит от длины
            // имени, а кольцо всегда справа.
            let nameLimit = max(0, width / 2 - timeSize.width / 2 - 36)
            ZStack {
                ZStack(alignment: .leading) {
                    // Общего фона у строки нет (владелец 20.11.2026): рисуется только
                    // пилюля времени работы роли. Прозрачная область держит размер
                    // строки, иначе пилюли теряют точку отсчёта и уезжают.
                    Color.clear
                    ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                        RoundedRectangle(cornerRadius: TFRadius.md)
                            .fill(fill(state))
                            .frame(width: width * bar.width)
                            .offset(x: width * bar.start)
                    }
                }
                HStack(spacing: 8) {
                    TFPlanRoleDot(title: title, tint: tint)
                        .frame(width: 16, height: 16)
                    Text(title)
                        .tfText(.meta)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: nameLimit, alignment: .leading)
                    Spacer(minLength: 0)
                    if line.showsRework {
                        // Возврат — системная стрелка назад, а не символ «↩»: тот на
                        // iOS рисуется цветным эмодзи (владелец 20.11.2026).
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.uturn.backward") // design-system-guard: ignore
                                .font(.system(size: 10, weight: .semibold))
                            Text("\(line.reworkCount)")
                                .tfText(.caption)
                                .monospacedDigit()
                        }
                        .foregroundStyle(Color.tfYellow)
                        .lineLimit(1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("доработок: \(line.reworkCount)")
                    }
                    TFPlanStepRing(line: line, state: state)
                        .frame(width: 16, height: 16, alignment: .trailing)
                }
                .padding(.horizontal, 8)
                Text(TFPlanStepTime.text(line, state: state))
                    .tfText(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.tfText)
                    .multilineTextAlignment(.center)
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { timeSize = $0 }
                    .frame(width: width, alignment: .center)
            }
        }
        .frame(height: max(48, timeSize.height + 8))
        .opacity(state == .skipped ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, TFPlanStepTime.text(line, state: state), line.blockReason ?? "", line.showsRework ? "доработок: \(line.reworkCount)" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    static func title(for line: TaskPlanStepLine, roleTitle: (String) -> String?) -> String {
        if let own = line.roleTitle, !own.isEmpty {
            return own
        }
        if let key = line.roleKey, let found = roleTitle(key) {
            return found
        }
        return "Без роли"
    }

    /// Цвет кружка роли: у каждой роли плана свой из пяти, ожидание — серое.
    static func tint(for line: TaskPlanStepLine) -> Color {
        let state = TFPlanStepState(line)
        guard state != .waiting, state != .skipped else { return .tfSub }
        let palette: [Color] = [.tfBlue, .tfOrange, .tfPurple, .tfTeal, .tfGreen]
        return palette[(max(1, line.position) - 1) % palette.count]
    }

    /// Серая заливка интервала на тёмной дорожке; идущий шаг — зелёная.
    private func fill(_ state: TFPlanStepState) -> Color {
        if state == .working {
            return Color.tfPlanFillWorking
        }
        return Color.tfPlanFill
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
        case .blocked: .tfOrange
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
                Text(window.isRunning ? "сейчас" : TFPlanStepTime.clockText(window.upper))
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

/// Пары начала и остановки каждого рабочего отрезка, без включения пауз.
enum TFPlanStepTime {
    static func text(_ line: TaskPlanStepLine, state: TFPlanStepState) -> String {
        if state == .skipped {
            return "пропущен"
        }
        let pairs = line.workSpans.compactMap { segment -> String? in
            guard let start = DateFormats.sqliteUTC(segment.startedAt) else { return nil }
            let endText: String = if let end = DateFormats.sqliteUTC(segment.endedAt) {
                clockText(end)
            } else {
                state == .working && segment.endedAt == nil ? "идёт" : "—"
            }
            return "\(clockText(start)) → \(endText)"
        }
        if !pairs.isEmpty {
            return pairs.joined(separator: "\n")
        }
        if state == .blocked {
            return "заблокирован"
        }
        if state == .waiting, let waitingFor = line.waitingFor, !waitingFor.isEmpty {
            return "ждёт \(waitingFor)"
        }
        return "—"
    }

    static func clockText(_ date: Date) -> String {
        clock.string(from: date)
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        return formatter
    }()
}
