import SwiftUI
import AVFoundation
import LiveKit
import Combine
import ActivityKit
import UIKit

/// Голосовой разговор с Помощником владельца через LiveKit (Задача 5 плана Супер
/// Помощник владельца). Состояния `.speaking`/`.listening` запитаны событиями комнаты
/// через `RoomDelegate` (Задача 6). `.thinking` не используется отдельно —
/// Gemini Live отвечает почти без паузы, различимой паузы «думает» на живой
/// проверке не искали отдельного сигнала под неё (см. журнал плана).
enum SecretaryVoiceState: Equatable {
    case connecting
    case listening
    case thinking
    case speaking
    case failed(String)
}

@MainActor
@Observable
final class SecretaryVoiceViewModel {
    private(set) var presentation = SecretaryVoicePresentation()
    var state: SecretaryVoiceState = .connecting
    /// Громкость 0…1 — владельца (микрофон) и Помощника владельца (его дорожка).
    var micLevel: Double = 0
    var agentLevel: Double = 0

    let vision = SecretaryVisionSession()
    private(set) var isScreenSharing = false
    private(set) var mode: SecretaryVoiceMode = .standard
    var screenShareError: String?
    @ObservationIgnored private var broadcastObserver: AnyCancellable?
    @ObservationIgnored private var voiceActivity: Activity<TaskActivityAttributes>?

    init() {
        BroadcastManager.shared.shouldPublishTrack = false
    }

    /// Shows Apple's consent UI; capture starts only after the owner's system confirmation.
    func requestScreenShare() {
        guard !vision.isActive, mode.supportsScreen, room?.connectionState == .connected else { return }
        if isScreenSharing { BroadcastManager.shared.requestStop() }
        else { BroadcastManager.shared.requestActivation() }
    }

    private func broadcastChanged(_ started: Bool) async {
        // Never mirror a local-camera preview into the cloud voice room.
        if started && vision.isActive { BroadcastManager.shared.requestStop(); return }
        guard let room, room.connectionState == .connected, presentation.isActive else {
            if started { BroadcastManager.shared.requestStop() }
            return
        }
        do {
            let publication = try await room.localParticipant.setScreenShare(enabled: started)
            guard self.room === room else { return }
            isScreenSharing = started && publication != nil
            screenShareError = nil
        } catch {
            isScreenSharing = false
            screenShareError = error.localizedDescription
            BroadcastManager.shared.requestStop()
        }
        await updateVoiceActivity()
    }

    private func updateVoiceActivity() async {
        guard presentation.isActive, connectionID != nil, microphoneReady else { return }
        let state = TaskActivityAttributes.ContentState(
            status: "in_progress",
            statusLabel: isScreenSharing ? "Голос и экран" : "Голосовой разговор",
            currentSubtask: isScreenSharing ? "Экран передаётся в разговор" : "Микрофон включён",
            assigneeName: "Помощник", assigneeInitials: "П",
            taskTitle: "Разговор с Помощником", startedAt: callStartedAt)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(120))
        if let voiceActivity { await voiceActivity.update(content) }
        else if let chatID = presentation.chatID {
            voiceActivity = try? Activity.request(
                attributes: TaskActivityAttributes(taskId: "voice", voiceChatID: chatID),
                content: content, pushType: nil)
        }
    }

    private func endVoiceActivity() async {
        let activity = voiceActivity
        voiceActivity = nil
        await activity?.end(nil, dismissalPolicy: .immediate)
    }

    private var room: Room?
    private var connectionID: UUID?
    private var isEndingConnection = false
    private var microphoneReady = false
    @ObservationIgnored private var audioLifecycleObservers: [AnyCancellable] = []
    @ObservationIgnored private var callRoomID: String?
    private var callStartedAt = Date()
    private let api = APIClient()
    private var agentIdentity: Participant.Identity?
    @ObservationIgnored private lazy var micMeter = AudioLevelMeter { [weak self] in self?.micLevel = $0 }
    @ObservationIgnored private lazy var agentMeter = AudioLevelMeter { [weak self] in self?.agentLevel = $0 }

    func start(chatID: String) async {
        guard !isEndingConnection, presentation.begin(chatID: chatID) else { return }
        mode = .selected
        state = .connecting
        callStartedAt = Date()
        let connectionID = UUID()
        self.connectionID = connectionID
        microphoneReady = false
        let room = Room(roomOptions: RoomOptions(defaultScreenShareCaptureOptions:
            ScreenShareCaptureOptions(fps: 5, appAudio: false, useBroadcastExtension: true)))
        self.room = room
        do {
            let granted = await AVAudioApplication.requestRecordPermission()
            guard self.connectionID == connectionID else { return }
            guard granted else { throw VoiceAudioStartFailure.noMicrophonePermission }
            // Пока пользователь диктует сообщение, не теряем его текст и не
            // отбираем микрофон. Озвучку ответа можно безопасно остановить.
            guard !DictationEngine.shared.hasOngoingCapture else {
                throw VoiceAudioStartFailure.dictationActive
            }
            try SecretaryVoiceAudioLifetime.shared.begin(connectionID, prepare: {
                ChatMessageSpeaker.shared.stop()
            }, acquire: {
                let requirement = try AudioManager.shared.acquireSessionRequirement(.playbackAndRecording)
                return {
                    do { try requirement.release() }
                    catch { ClientLog.shared.add("voice:audio-requirement-release-failed") }
                }
            })
            observeAudioLifecycle(connectionID)
            room.add(delegate: self)
            let token = try await api.secretaryVoiceToken(voice: .current, chatID: chatID, mode: mode)
            guard self.connectionID == connectionID else {
                // Токен уже открыл серверную стенограмму, но владелец успел
                // завершить звонок. Не подключаемся и закрываем именно её.
                try? await api.endSecretaryVoiceCall(roomID: token.room)
                return
            }
            callRoomID = token.room
            try await room.connect(url: token.url, token: token.token)
            guard self.connectionID == connectionID else { await room.disconnect(); return }
            try await room.localParticipant.setMicrophone(enabled: true)
            guard self.connectionID == connectionID else { await room.disconnect(); return }
            if let mic = room.localParticipant.firstAudioPublication?.track as? LocalAudioTrack {
                mic.add(audioRenderer: micMeter)
            }
            microphoneReady = true
            state = .listening
            ClientLog.shared.add("voice:audio-connected")
            broadcastObserver = BroadcastManager.shared.isBroadcastingPublisher
                .dropFirst()
                .sink { [weak self] started in
                    Task { @MainActor [weak self] in await self?.broadcastChanged(started) }
                }
            await updateVoiceActivity()
        } catch {
            guard self.connectionID == connectionID else { return }
            state = .failed(error.localizedDescription)
            await finishConnection(connectionID)
        }
    }

    private enum VoiceAudioStartFailure: LocalizedError {
        case dictationActive, noMicrophonePermission
        var errorDescription: String? {
            switch self {
            case .dictationActive: "Сначала завершите диктовку"
            case .noMicrophonePermission: "Нет доступа к микрофону — разрешите в Настройках iOS"
            }
        }
    }

    /// Диагностика, а не второй менеджер AVAudioSession: LiveKit/WebRTC
    /// самостоятельно обрабатывает прерывания ОС и смену маршрута.
    private func observeAudioLifecycle(_ id: UUID) {
        let center = NotificationCenter.default
        for (name, event) in [(UIApplication.didEnterBackgroundNotification, "background"),
                              (UIApplication.didBecomeActiveNotification, "foreground")] {
            audioLifecycleObservers.append(center.publisher(for: name).sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard self?.connectionID == id else { return }
                    ClientLog.shared.add("voice:app-\(event)")
                }
            })
        }
        audioLifecycleObservers.append(center.publisher(for: AVAudioSession.interruptionNotification).sink { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                guard self?.connectionID == id else { return }
                ClientLog.shared.add("voice:audio-interruption type=\(type) options=\(options)")
            }
        })
        audioLifecycleObservers.append(center.publisher(for: AVAudioSession.routeChangeNotification).sink { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                guard self?.connectionID == id else { return }
                ClientLog.shared.add("voice:audio-route-change reason=\(reason)")
            }
        })
    }

    func minimize() {
        presentation.minimize()
        Task { await vision.stop() }
    }
    func expand() { presentation.expand() }

    func stop() async {
        presentation.end()
        guard let id = connectionID else {
            Task { await vision.stop() }
            return
        }
        await finishConnection(id)
    }

    /// Отбой/сбой освобождают одну комнату и её собственную аудиодирективу.
    /// Новый звонок не стартует до локального отключения старого.
    private func finishConnection(_ id: UUID) async {
        guard connectionID == id else { return }
        // Stop the private camera independently; audio teardown must not wait for HTTP.
        Task { await vision.stop() }
        isEndingConnection = true
        audioLifecycleObservers.removeAll()
        microphoneReady = false
        broadcastObserver = nil
        BroadcastManager.shared.requestStop()
        isScreenSharing = false
        screenShareError = nil
        connectionID = nil
        let previousRoom = room
        let endedCallID = callRoomID
        callRoomID = nil
        room = nil
        agentIdentity = nil
        micLevel = 0
        agentLevel = 0
        previousRoom?.remove(delegate: self)
        await previousRoom?.disconnect()
        SecretaryVoiceAudioLifetime.shared.end(id)
        await endVoiceActivity()
        isEndingConnection = false
        ClientLog.shared.add("voice:audio-ended")
        // Сетевое подтверждение не удерживает микрофон и аудиосессию.
        if let endedCallID {
            do { try await api.endSecretaryVoiceCall(roomID: endedCallID) }
            catch { ClientLog.shared.add("voice:end-notification-failed") }
        }
    }

    /// Тап по кольцу — оборвать ответ Помощника владельца (RPC `interrupt` в воркере).
    func interrupt() {
        guard state == .speaking, let agentIdentity, let room else { return }
        Task { _ = try? await room.localParticipant.performRpc(destinationIdentity: agentIdentity, method: "interrupt", payload: "") }
    }
}

extension SecretaryVoiceViewModel: RoomDelegate {
    nonisolated func room(_ room: Room, didUpdateSpeakingParticipants participants: [Participant]) {
        let agentSpeaking = participants.contains { $0.identity != room.localParticipant.identity }
        Task { @MainActor in
            guard self.room === room, self.microphoneReady, room.connectionState == .connected else { return }
            if case .failed = self.state { return }
            self.state = agentSpeaking ? .speaking : .listening
            await self.updateVoiceActivity()
        }
    }

    nonisolated func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        guard let track = publication.track as? RemoteAudioTrack else { return }
        let identity = participant.identity
        Task { @MainActor in
            guard self.room === room else { return }
            self.agentIdentity = identity
            track.add(audioRenderer: self.agentMeter)
        }
    }

    nonisolated func room(_ room: Room, didStartReconnectWithMode reconnectMode: ReconnectMode) {
        Task { @MainActor in
            guard self.room === room, self.microphoneReady else { return }
            self.state = .connecting
            ClientLog.shared.add("voice:room-reconnecting")
        }
    }

    nonisolated func room(_ room: Room, didCompleteReconnectWithMode reconnectMode: ReconnectMode) {
        Task { @MainActor in
            guard self.room === room, self.microphoneReady else { return }
            self.state = .listening
            ClientLog.shared.add("voice:room-reconnected")
        }
    }

    nonisolated func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        Task { @MainActor in
            guard self.room === room, let id = self.connectionID else { return }
            self.state = .failed(error?.localizedDescription ?? "соединение разорвано")
            await self.finishConnection(id)
        }
    }
}

/// Отдельная граница наблюдения: громкость не инвалидирует корневую навигацию.
struct SecretaryVoiceFloatingControl: View {
    let viewModel: SecretaryVoiceViewModel
    let onOpenChat: () -> Void

    private var status: String {
        switch viewModel.state {
        case .connecting: "Подключение"
        case .listening, .thinking: "Слушает"
        case .speaking: "Говорит"
        case .failed: "Соединение прервано"
        }
    }

    var body: some View {
        SecretaryVoiceMiniPlayer(
            level: viewModel.state == .speaking ? viewModel.agentLevel : viewModel.micLevel,
            status: status,
            isFailed: { if case .failed = viewModel.state { return true }; return false }(),
            onExpand: { viewModel.expand() },
            onOpenChat: onOpenChat,
            onEnd: { Task { await viewModel.stop() } }
        )
    }
}

/// Громкость звукового потока для анимации: RMS и пик буфера в децибелах →
/// тот же масштаб 0…1 и то же сглаживание, что у записи голосовых
/// (`VoiceWaveform`), чтобы полоски везде вели себя одинаково.
final class AudioLevelMeter: NSObject, AudioRenderer, @unchecked Sendable {
    private let onLevel: @MainActor (Double) -> Void
    private var smoothed: Double = 0
    private var lastEmit: CFTimeInterval = 0

    init(onLevel: @escaping @MainActor (Double) -> Void) {
        self.onLevel = onLevel
    }

    func render(pcmBuffer: AVAudioPCMBuffer) {
        let frames = Int(pcmBuffer.frameLength)
        guard frames > 0 else { return }
        var sum: Float = 0, peak: Float = 0
        if let data = pcmBuffer.floatChannelData?[0] {
            for i in 0..<frames { let v = abs(data[i]); sum += v * v; peak = max(peak, v) }
        } else if let data = pcmBuffer.int16ChannelData?[0] {
            for i in 0..<frames { let v = abs(Float(data[i]) / Float(Int16.max)); sum += v * v; peak = max(peak, v) }
        } else { return }
        let rms = sqrt(sum / Float(frames))
        let raw = VoiceWaveform.microphoneLevel(
            averageDecibels: 20 * log10(max(rms, 1e-6)),
            peakDecibels: 20 * log10(max(peak, 1e-6))
        )
        smoothed = VoiceWaveform.smoothedLevel(previous: smoothed, raw: raw)
        let now = CACurrentMediaTime()
        guard now - lastEmit > 0.04 else { return }
        lastEmit = now
        let level = smoothed
        Task { @MainActor in onLevel(level) }
    }
}

/// «Сдвиньте, чтобы завершить»: красный кружок с трубкой тянется вправо,
/// дотянул почти до края — звонок завершён, отпустил раньше — вернулся.
private struct HangUpSlider: View {
    let onHangUp: () -> Void

    @State private var offset: CGFloat = 0
    @State private var isDone = false
    private let knob: CGFloat = 60
    private let inset: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            let maxOffset = max(geo.size.width - knob - inset * 2, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.tfCard)
                Text("Сдвиньте, чтобы завершить")
                    .tfText(.body)
                    .foregroundStyle(Color.tfSub)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knob)
                    .opacity(1 - Double(offset / maxOffset) * 1.5)
                Circle()
                    .fill(Color.tfRedSolid)
                    .frame(width: knob, height: knob)
                    .overlay {
                        Image(systemName: "phone.down.fill")
                            .tfTypeFont(size: TFIconSize.md)
                            .foregroundStyle(Color.tfPaper)
                    }
                    .offset(x: inset + offset)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard !isDone else { return }
                                offset = min(max(value.translation.width, 0), maxOffset)
                            }
                            .onEnded { _ in
                                guard !isDone else { return }
                                if offset > maxOffset * 0.75 {
                                    isDone = true
                                    withAnimation(.spring(duration: 0.2)) { offset = maxOffset }
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    onHangUp()
                                } else {
                                    withAnimation(.spring(duration: 0.3, bounce: 0.3)) { offset = 0 }
                                }
                            }
                    )
            }
        }
        .frame(maxWidth: 320)
        .frame(height: knob + inset * 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Завершить разговор")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onHangUp() }
    }
}

struct SecretaryVoiceScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var viewModel: SecretaryVoiceViewModel
    let onOpenChat: () -> Void

    var body: some View {
        VStack(spacing: viewModel.vision.track == nil ? TFSpacing.xl : TFSpacing.sm) {
            HStack {
                TFIconButton("chevron.down", label: "Свернуть голосовой разговор") { viewModel.minimize() }
                    .accessibilityIdentifier("voice.minimize")
                    .hintAnchor(HintAnchorID.voiceMinimize)
                Spacer()
                Text("Голосовой разговор").tfText(.title)
                Spacer()
                TFIconButton("text.bubble", label: "Открыть переписку") { onOpenChat() }
                    .accessibilityIdentifier("voice.open-chat")
            }
            if viewModel.vision.track != nil {
                SecretaryVisionPreview(session: viewModel.vision)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
                SecretaryMicRing(level: voiceLevel, isFailed: isFailed)
                    .frame(maxWidth: 340)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { viewModel.interrupt() }
                    .accessibilityElement()
                    .accessibilityLabel(accessibilityText)
                    .accessibilityAddTraits(viewModel.state == .speaking ? .isButton : [])
                    .accessibilityHint(viewModel.state == .speaking ? "Перебить Помощника владельца" : "")
            }
            if viewModel.vision.track == nil || isFailed {
                caption.frame(minHeight: 44, alignment: .top)
            }
            if viewModel.vision.isStarting { Text("Подключение камеры…").tfText(.caption) }
            Button(viewModel.vision.isActive ? "Остановить камеру" : "Машинное зрение",
                   systemImage: viewModel.vision.isActive ? "stop.circle" : "camera") {
                Task {
                    if viewModel.vision.isActive { await viewModel.vision.stop() }
                    else if !viewModel.isScreenSharing, !BroadcastManager.shared.isBroadcasting, let chat = viewModel.presentation.chatID { await viewModel.vision.start(chatID: chat) }
                }
            }
            .buttonStyle(.plain).tfText(.action)
            .disabled(!viewModel.vision.isActive && (viewModel.state == .connecting || isFailed || viewModel.isScreenSharing))
            .accessibilityIdentifier("voice.private-vision")
            .layoutPriority(1)
            if let error = viewModel.vision.error { Text(error).tfText(.body).foregroundStyle(Color.tfRed) }
            if viewModel.vision.track == nil {
                Button(viewModel.isScreenSharing ? "Остановить трансляцию экрана" : "Показать экран Помощнику",
                       systemImage: viewModel.isScreenSharing ? "stop.circle" : "rectangle.on.rectangle") {
                    viewModel.requestScreenShare()
                }
                .buttonStyle(.plain)
                .tfText(.action)
                .disabled(viewModel.state == .connecting || isFailed || !viewModel.mode.supportsScreen || viewModel.vision.isActive)
                .hintAnchor(HintAnchorID.voiceScreenShare)
                if viewModel.mode != .standard {
                    Text(viewModel.mode.title).tfText(.action).foregroundStyle(Color.tfSub)
                }
                if let error = viewModel.screenShareError {
                    Text(error).tfText(.body).foregroundStyle(Color.tfRed)
                }
                Spacer()
            }
            // Завершить звонок — свайп внизу, под большим пальцем, а не
            // крестик сверху (владелец 26.09.2026).
            HangUpSlider { Task { await viewModel.stop() } }
                .accessibilityIdentifier("voice.end")
                .layoutPriority(1)
        }
        .padding(viewModel.vision.track == nil ? TFSpacing.xl : TFSpacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.tfBackground.ignoresSafeArea())
        .navigationBarBackButtonHidden()
        .onDisappear { Task { await viewModel.vision.stop() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Task { await viewModel.vision.stop() } }
        }
    }

    private var voiceLevel: Double {
        switch viewModel.state {
        case .speaking: viewModel.agentLevel
        case .listening, .thinking: viewModel.micLevel
        case .connecting, .failed: 0
        }
    }

    private var isFailed: Bool {
        if case .failed = viewModel.state { return true }
        return false
    }

    @ViewBuilder
    private var caption: some View {
        switch viewModel.state {
        case .connecting:
            Text("Подключаюсь…").tfText(.body).foregroundStyle(Color.tfSub)
        case .failed(let message):
            Text("Не получилось: \(message)").tfText(.body).foregroundStyle(Color.tfRed)
                .multilineTextAlignment(.center)
        case .listening, .thinking, .speaking:
            EmptyView()
        }
    }

    private var accessibilityText: String {
        switch viewModel.state {
        case .connecting: "Подключаюсь"
        case .listening, .thinking: "Помощник владельца слушает"
        case .speaking: "Помощник владельца говорит"
        case .failed(let message): "Не получилось: \(message)"
        }
    }
}
