import SwiftUI

/// Данные и действия нового композера Chat V1
/// (`docs/superpowers/plans/2026-12-03-chatv1-composer-menu.md`, Task 3).
///
/// Экран передаёт только серверный замер и свои действия; сам композер один
/// на все чаты, а новый вид включается этим явным параметром (граница плана:
/// «общий `ChatVoiceComposer` подключает новый вид явным параметром»).
struct ChatComposerV1Controls {
    /// Доля занятого окна из серверного замера; nil — замера нет, и тогда
    /// индикатор показывает отсутствие замера, без выдуманного нуля.
    let fraction: Double?
    var context: ChatContextSnapshot? = nil
    /// Открыть шторку с занятым окном и границами сжатия.
    let onOpenContext: () -> Void
    /// Живой звонок. Есть только там, где он был: личный чат Помощника.
    var onCall: (() -> Void)? = nil
    var keyboardVisible = false
    /// Название выбранной модели — рядом со спидометром (владелец 06.12.2026).
    var modelTitle: String? = nil
    /// Окна лимитов подписки Go: 5 часов, неделя, месяц.
    var rateWindows: [ChatComposerRateWindow] = []
}

/// Одно окно лимита подписки для строки над полем ввода.
struct ChatComposerRateWindow: Identifiable, Equatable {
    let id: String
    let percent: Int
    let resetsAt: String?
    var caption: String {
        switch id {
        case "rolling": "5ч"
        case "weekly": "7д"
        case "monthly": "мес"
        default: id
        }
    }
    var usedFraction: Double { min(max(Double(percent) / 100, 0), 1) }
}

/// Строка над полем ввода: модель и проценты окон подписки — там, где спидометр.
struct ChatComposerUsageLine: View {
    let modelTitle: String?
    let windows: [ChatComposerRateWindow]

    private var hasContent: Bool { modelTitle != nil || !windows.isEmpty }

    var body: some View {
        if hasContent {
            HStack(spacing: 8) {
                if let modelTitle {
                    Text(modelTitle)
                        .tfText(.caption)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityIdentifier("chat.model.title")
                }
                ForEach(windows) { w in
                    HStack(spacing: 3) {
                        Text(w.caption)
                            .tfText(.caption)
                            .foregroundStyle(Color.secondary)
                        Text("\(w.percent)%")
                            .tfText(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                    }
                    .accessibilityLabel("Лимит \(w.caption): \(w.percent)%")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .accessibilityIdentifier("chat.usage.line")
        }
    }
}

/// Кольцо замера: серая дорожка и белая дуга по доле. Долю считает сервер,
/// клиент её только рисует.
struct ChatComposerContextRing: View {
    let fraction: Double?
    var lineWidth: CGFloat = 2

    private var clamped: Double? {
        guard let fraction, fraction.isFinite else { return nil }
        return min(max(fraction, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.secondary.opacity(0.28), lineWidth: lineWidth)
            if let clamped {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Только проекция готового серверного замера в геометрию UI.
enum ChatContextGaugeGeometry {
    static func needleAngle(fraction: Double?) -> Double? {
        guard let fraction, fraction.isFinite else { return nil }
        return 135 + 270 * min(1, max(0, fraction))
    }
}

/// Контекст: шкала со стрелкой; неизвестное значение — прочерк без стрелки.
/// Нажатие по-прежнему открывает полный состав контекста.
struct ChatComposerContextDisc: View {
    let fraction: Double?

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = max(0, min(size.width, size.height) / 2 - 1.5)
            let stroke = StrokeStyle(lineWidth: 1.5, lineCap: .round)
            var scale = Path()
            scale.addArc(center: centre, radius: radius, startAngle: .degrees(135),
                         endAngle: .degrees(405), clockwise: false)
            context.stroke(scale, with: .color(Color.tfSub.opacity(0.65)), style: stroke)
            for degree in [135.0, 202.5, 270, 337.5, 405] {
                var tick = Path()
                tick.move(to: point(centre, radius: radius * 0.78, degrees: degree))
                tick.addLine(to: point(centre, radius: radius, degrees: degree))
                context.stroke(tick, with: .color(Color.tfSub), style: stroke)
            }
            if let angle = ChatContextGaugeGeometry.needleAngle(fraction: fraction) {
                var used = Path()
                used.addArc(center: centre, radius: radius, startAngle: .degrees(135),
                            endAngle: .degrees(angle), clockwise: false)
                context.stroke(used, with: .color(Color.tfText), style: stroke)
                var needle = Path()
                needle.move(to: centre)
                needle.addLine(to: point(centre, radius: radius * 0.63, degrees: angle))
                context.stroke(needle, with: .color(Color.tfText), style: stroke)
                context.fill(Path(ellipseIn: CGRect(x: centre.x - 1.2, y: centre.y - 1.2,
                                                   width: 2.4, height: 2.4)), with: .color(Color.tfText))
            } else {
                var unknown = Path()
                unknown.move(to: CGPoint(x: centre.x - 1.5, y: centre.y))
                unknown.addLine(to: CGPoint(x: centre.x + 1.5, y: centre.y))
                context.stroke(unknown, with: .color(Color.tfSub), style: stroke)
            }
        }
        .accessibilityHidden(true)
    }

    private func point(_ centre: CGPoint, radius: CGFloat, degrees: Double) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: centre.x + radius * CGFloat(cos(angle)),
                       y: centre.y + radius * CGFloat(sin(angle)))
    }
}

/// Tap and hold share one recognizer so a hold cannot also open attachments.
struct ChatComposerPlusKnob: View {
    let fraction: Double?
    var size: CGFloat = 50
    let onTap: () -> Void
    let onHold: () -> Void
    @GestureState private var touchActive = false
    @State private var pressedAt: Date?
    @State private var firedHold = false
    @State private var movement: CGFloat = 0
    @State private var holdTimer: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            ChatComposerContextRing(fraction: fraction)
            TFActionIcon(name: "plus", size: 19).foregroundStyle(Color.white)
        }
        .frame(width: size, height: size)
        .voiceCircleSurface()
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($touchActive) { _, active, _ in active = true }
            .onChanged { value in
                movement = max(movement, hypot(value.translation.width, value.translation.height))
                if pressedAt == nil { startPress() }
                if movement > 12 { holdTimer?.cancel() }
            }
            .onEnded { _ in
                guard let pressedAt else { return }
                let decision = ChatComposerPressGesture.decide(held: Date().timeIntervalSince(pressedAt), movement: movement)
                let consumed = firedHold
                reset()
                guard !consumed else { return }
                switch decision {
                case .tap: onTap()
                case .hold: onHold()
                case .cancel: break
                }
            })
        .onDisappear(perform: reset)
        .onChange(of: touchActive) { _, active in if !active { reset() } }
        .onChange(of: scenePhase) { _, value in if value != .active { reset() } }
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Вложения")
        .accessibilityValue(fraction.map { "Контекст: \(Int((min(1, max(0, $0)) * 100).rounded()))%" } ?? "Нет замера контекста")
        .accessibilityHint("Удерживайте, чтобы открыть контекст")
        .accessibilityIdentifier("chat.attachments")
        .accessibilityAction { onTap() }
        .accessibilityAction(named: "Контекст") { onHold() }
    }
    private func startPress() {
        pressedAt = Date(); firedHold = false
        holdTimer?.cancel()
        holdTimer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(ChatComposerPressGesture.holdThreshold))
            guard !Task.isCancelled, pressedAt != nil, movement <= 12, !firedHold else { return }
            firedHold = true; onHold()
        }
    }
    private func reset() {
        holdTimer?.cancel(); holdTimer = nil; pressedAt = nil; firedHold = false; movement = 0
    }
}

/// The hit regions and highlighted rows use the same geometry as release().
struct ChatComposerMicKnob: View {
    var size: CGFloat = 50
    var flat = false
    let callAvailable: Bool
    let keyboardVisible: Bool
    let onDictation: () -> Void
    let onCall: (() -> Void)?
    @GestureState private var touchActive = false
    @State private var pressedAt: Date?
    @State private var showsChoice = false
    @State private var location: CGPoint = .zero
    @State private var choiceWasEnabled = false
    @State private var cancelledUntilRelease = false
    @State private var choiceTimer: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    private var callEnabled: Bool { callAvailable && !keyboardVisible && onCall != nil }

    var body: some View {
        TFActionIcon(name: "mic", size: flat ? 20 : 19)
            .frame(width: size, height: size)
            .background { if !flat { Color.clear.voiceCircleSurface() } }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touchActive) { _, active, _ in active = true }
                .onChanged { value in
                    guard !cancelledUntilRelease else { return }
                    location = value.location
                    if pressedAt == nil { startPress() }
                }
                .onEnded { value in
                    guard !cancelledUntilRelease, let started = pressedAt else { cancelledUntilRelease = false; reset(); return }
                    let decision = ChatComposerGesture.release(held: Date().timeIntervalSince(started),
                        location: value.location, choiceWasEnabled: choiceWasEnabled,
                        choiceIsEnabled: callEnabled, buttonSize: size, leading: flat)
                    reset()
                    switch decision {
                    case .tap, .holdDictation: onDictation()
                    case .call: onCall?()
                    case .cancel: break
                    }
                })
            .overlay(alignment: flat ? .bottomLeading : .bottomTrailing) {
                if showsChoice && callEnabled {
                    choiceColumn.offset(y: -(size + ChatComposerGesture.choiceGap))
                }
            }
            .onChange(of: touchActive) { _, active in
                if !active { reset(); cancelledUntilRelease = false }
            }
            .onChange(of: callEnabled) { _, _ in
                if pressedAt != nil { cancelledUntilRelease = true }
                reset()
            }
            .onChange(of: scenePhase) { _, value in if value != .active { reset() } }
            .onDisappear(perform: reset)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Диктовка")
            .accessibilityIdentifier("chat.voice")
            .accessibilityAction { onDictation() }
            .accessibilityActions {
                if callEnabled { Button("Живой звонок") { onCall?() } }
            }
    }
    private var choiceColumn: some View {
        VStack(spacing: 0) {
            choiceRow("Живой звонок", icon: "phone", isCall: true)
            choiceRow("Диктовка", icon: "mic", isCall: false)
        }
        .padding(4)
        .frame(width: ChatComposerGesture.choiceWidth, height: ChatComposerGesture.choiceHeight)
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 16))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    private func choiceRow(_ title: String, icon: String, isCall: Bool) -> some View {
        let active = ChatComposerGesture.choiceRect(call: isCall, buttonSize: size, leading: flat).contains(location)
        return HStack(spacing: 8) {
            TFActionIcon(name: icon, size: 18)
            Text(title).tfText(.action)
            Spacer(minLength: 0)
        }
        .foregroundStyle(active ? Color.primary : Color.tfSub)
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(active ? Color.primary.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
    }
    private func startPress() {
        pressedAt = Date(); choiceWasEnabled = callEnabled
        choiceTimer?.cancel()
        guard callEnabled else { return }
        choiceTimer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(ChatComposerGesture.holdThreshold))
            guard !Task.isCancelled, pressedAt != nil, callEnabled else { return }
            showsChoice = true
        }
    }
    private func reset() {
        choiceTimer?.cancel(); choiceTimer = nil; pressedAt = nil; showsChoice = false; location = .zero
    }
}
