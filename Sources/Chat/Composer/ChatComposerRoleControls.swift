import SwiftUI

/// Данные и действия нового композера Chat V1
/// (`docs/superpowers/plans/2026-12-03-chatv1-composer-menu.md`, Task 3).
///
/// Экран передаёт только серверный замер и свои действия; сам композер один
/// на все чаты, а новый вид включается этим явным параметром (граница плана:
/// «общий `ChatVoiceComposer` подключает новый вид явным параметром»).
struct ChatComposerV1Controls {
    /// Доля занятого окна из серверного замера; nil — замера нет, и тогда
    /// кольцо нейтральное, без выдуманного нуля.
    let fraction: Double?
    /// Удержание «+»: открыть шторку с занятым окном и границами сжатия.
    let onOpenContext: () -> Void
    /// Живой звонок. Есть только там, где он был: личный чат Помощника.
    var onCall: (() -> Void)? = nil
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

/// «+» с кольцом замера: тап — фото, файл и камера, удержание — шторка
/// контекста.
///
/// Жест свой, а не `Menu`: у меню нет удержания, а обычный `Button` сработал
/// бы и после удержания — план требует, чтобы удержание не запускало тап.
struct ChatComposerPlusKnob: View {
    let fraction: Double?
    var size: CGFloat = 50
    let onTap: () -> Void
    let onHold: () -> Void

    @State private var pressedAt: Date?
    @State private var firedHold = false
    @State private var holdTimer: Task<Void, Never>?

    var body: some View {
        ZStack {
            ChatComposerContextRing(fraction: fraction)
            TFActionIcon(name: "plus", size: 19)
                .foregroundStyle(Color.white)
        }
        .frame(width: size, height: size)
        .voiceCircleSurface()
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in startPressIfNeeded() }
                .onEnded { _ in finishPress() }
        )
        .onDisappear { holdTimer?.cancel() }
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Вложения. Удержание — контекст")
        .accessibilityIdentifier("chat.attachments")
        .accessibilityAction { onTap() }
        .accessibilityAction(named: "Контекст") { onHold() }
    }

    private func startPressIfNeeded() {
        guard pressedAt == nil else { return }
        pressedAt = Date()
        firedHold = false
        holdTimer?.cancel()
        holdTimer = Task { @MainActor in
            let threshold = ChatComposerPressGesture.holdThreshold
            try? await Task.sleep(nanoseconds: UInt64(threshold * 1_000_000_000))
            guard !Task.isCancelled, pressedAt != nil, !firedHold else { return }
            firedHold = true
            onHold()
        }
    }

    private func finishPress() {
        holdTimer?.cancel()
        let held = pressedAt.map { Date().timeIntervalSince($0) } ?? 0
        let alreadyFired = firedHold
        pressedAt = nil
        firedHold = false
        guard !alreadyFired else { return }
        if ChatComposerPressGesture.decide(held: held) == .hold {
            onHold()
        } else {
            onTap()
        }
    }
}

/// Микрофон Chat V1: тап — прежняя диктовка, удержание в личном чате
/// Помощника — выбор «диктовка / живой звонок» с протяжкой вверх.
///
/// Запись не стартует до выбора: решение целиком в `ChatComposerGesture`,
/// вид только рисует выбор и передаёт точки пальца.
struct ChatComposerMicKnob: View {
    var size: CGFloat = 50
    let callAvailable: Bool
    let keyboardVisible: Bool
    let onDictation: () -> Void
    let onCall: (() -> Void)?

    @State private var pressedAt: Date?
    @State private var showsChoice = false
    @State private var dragOffset: CGFloat = 0
    @State private var choiceTimer: Task<Void, Never>?

    private var callEnabled: Bool { callAvailable && !keyboardVisible && onCall != nil }
    private var callHighlighted: Bool { showsChoice && -dragOffset >= ChatComposerGesture.callDragDistance }

    var body: some View {
        Image(systemName: "mic")
            .tfTypeFont(size: 19, weight: .regular)
            .frame(width: size, height: size)
            .voiceCircleSurface()
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if pressedAt == nil {
                            pressedAt = Date()
                            dragOffset = value.translation.height
                            startChoiceTimer()
                        } else {
                            dragOffset = value.translation.height
                        }
                    }
                    .onEnded { value in
                        guard let started = pressedAt else { return }
                        let held = Date().timeIntervalSince(started)
                        pressedAt = nil
                        choiceTimer?.cancel()
                        showsChoice = false
                        dragOffset = 0
                        let decision = ChatComposerGesture.decide(
                            held: held,
                            startY: value.startLocation.y,
                            endY: value.location.y,
                            keyboardVisible: keyboardVisible,
                            callAvailable: callEnabled
                        )
                        switch decision {
                        case .tap, .holdDictation: onDictation()
                        case .call: onCall?()
                        case .cancel: break
                        }
                    }
            )
            .overlay(alignment: .top) {
                if showsChoice { choiceColumn.offset(y: -104) }
            }
            .onDisappear { choiceTimer?.cancel() }
            .accessibilityLabel("Диктовка")
            .accessibilityIdentifier("chat.voice")
    }

    /// Выбор появляется только после удержания и только над микрофоном:
    /// при поднятой клавиатуре или без звонка его нет вовсе.
    private var choiceColumn: some View {
        VStack(alignment: .trailing, spacing: 4) {
            choiceRow("Живой звонок", icon: "phone", active: callHighlighted)
            choiceRow("Диктовка", icon: "mic", active: !callHighlighted)
        }
        .padding(4)
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
        .fixedSize()
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(callHighlighted ? "Отпустить: живой звонок" : "Отпустить: диктовка")
    }

    private func choiceRow(_ title: String, icon: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .tfText(.action)
                .foregroundStyle(active ? Color.primary : Color.tfSub)
            Image(systemName: icon)
                .tfTypeFont(size: 15, weight: .regular)
                .foregroundStyle(active ? Color.primary : Color.tfSub)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(active ? Color.white.opacity(0.12) : Color.clear, in: Capsule())
    }

    private func startChoiceTimer() {
        choiceTimer?.cancel()
        guard callEnabled else { return }
        choiceTimer = Task { @MainActor in
            let threshold = ChatComposerGesture.holdThreshold
            try? await Task.sleep(nanoseconds: UInt64(threshold * 1_000_000_000))
            guard !Task.isCancelled, pressedAt != nil else { return }
            showsChoice = true
        }
    }
}
