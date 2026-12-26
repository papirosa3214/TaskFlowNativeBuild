import SwiftUI

/// Данные и действия нового композера Chat V1
/// (`docs/superpowers/plans/2026-12-03-chatv1-composer-menu.md`, Task 3).
///
/// Экран передаёт серверный замер и кнопки контекста и звонка.
struct ChatComposerV1Controls {
    /// Доля занятого окна из серверного замера; nil — замера нет, и тогда
    /// индикатор показывает отсутствие замера, без выдуманного нуля.
    let fraction: Double?
    var context: ChatContextSnapshot? = nil
    /// Открыть шторку с занятым окном и границами сжатия.
    let onOpenContext: (() -> Void)?
    /// Живой звонок. Есть только там, где он был: личный чат Помощника.
    var onCall: (() -> Void)? = nil
    var keyboardVisible = false
}

/// Одно окно лимита подписки для шторки контекста.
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

/// Только проекция готового серверного замера в геометрию UI.
enum ChatContextGaugeGeometry {
    enum Zone: Equatable { case green, yellow, high, red }
    struct Band {
        let zone: Zone
        let start: Double
        let end: Double
    }

    static func needleAngle(fraction: Double?) -> Double? {
        guard let fraction, fraction.isFinite else { return nil }
        return 135 + 270 * min(1, max(0, fraction))
    }

    /// Цветом выделяется только занятая часть шкалы, не весь сектор сразу.
    static func bands(fraction: Double?) -> [Band] {
        guard let angle = needleAngle(fraction: fraction) else { return [] }
        let zones: [(Zone, Double, Double)] = [
            (.green, 135, 225), (.yellow, 225, 270),
            (.high, 270, 315), (.red, 315, 405)
        ]
        return zones.compactMap { zone, start, end in
            guard angle > start else { return nil }
            return Band(zone: zone, start: start, end: min(angle, end))
        }
    }
}

/// Контекст: шкала со стрелкой; неизвестное значение — прочерк без стрелки.
/// Нажатие по-прежнему открывает полный состав контекста.
struct ChatComposerContextDisc: View {
    let fraction: Double?

    var body: some View {
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let stroke = StrokeStyle(lineWidth: 1.8, lineCap: .round)
            let radius = max(0, min(size.width, size.height) / 2 - stroke.lineWidth / 2 - 0.6)
            // Свободная часть нейтральная. Занятая дуга накапливается цветными
            // отрезками, сохраняя белую стрелку и размер соседних иконок.
            var scale = Path()
            scale.addArc(center: centre, radius: radius, startAngle: .degrees(135),
                         endAngle: .degrees(405), clockwise: false)
            context.stroke(scale, with: .color(Color.tfText.opacity(0.82)), style: stroke)
            for degree in [135.0, 202.5, 270, 337.5, 405] {
                var tick = Path()
                tick.move(to: point(centre, radius: radius * 0.78, degrees: degree))
                tick.addLine(to: point(centre, radius: radius, degrees: degree))
                context.stroke(tick, with: .color(Color.tfText.opacity(0.9)), style: stroke)
            }
            if let angle = ChatContextGaugeGeometry.needleAngle(fraction: fraction) {
                let bands = ChatContextGaugeGeometry.bands(fraction: fraction)
                for band in bands {
                    var used = Path()
                    used.addArc(center: centre, radius: radius, startAngle: .degrees(band.start),
                                endAngle: .degrees(band.end), clockwise: false)
                    context.stroke(used, with: .color(color(for: band.zone)),
                                   style: StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .butt))
                }
                // Круглые края только всей заполненной дуги: внутренние границы
                // не перекрашивают соседние цветовые зоны на маленькой иконке.
                if let first = bands.first, let last = bands.last {
                    for (degree, zone) in [(first.start, first.zone), (last.end, last.zone)] {
                        let cap = point(centre, radius: radius, degrees: degree)
                        let width = stroke.lineWidth
                        context.fill(Path(ellipseIn: CGRect(x: cap.x - width / 2, y: cap.y - width / 2,
                                                           width: width, height: width)), with: .color(color(for: zone)))
                    }
                }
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
                context.stroke(unknown, with: .color(Color.tfText), style: stroke)
            }
        }
        .accessibilityHidden(true)
    }

    private func color(for zone: ChatContextGaugeGeometry.Zone) -> Color {
        switch zone {
        case .green: .tfGreen
        case .yellow: .tfYellow
        case .high: .tfMachineHighLoad
        case .red: .tfRed
        }
    }

    private func point(_ centre: CGPoint, radius: CGFloat, degrees: Double) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: centre.x + radius * CGFloat(cos(angle)),
                       y: centre.y + radius * CGFloat(sin(angle)))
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
