import Foundation
import Observation
import AVFoundation
import LiveKit

/// Explicit, independent local vision session. No microphone, screen capture, recording, or cloud voice track.
@MainActor @Observable
final class SecretaryVisionSession {
    private(set) var track: LocalVideoTrack?
    private(set) var isStarting = false
    private(set) var error: String?
    private(set) var frames = SecretaryVisionFrameState()
    private(set) var pose: SecretaryPoseSample?
    @ObservationIgnored private var poseRenderer: SecretaryPoseRenderer?
    @ObservationIgnored private var poseUpload: Task<Void, Never>?
    var isActive: Bool { generation != nil }
    @ObservationIgnored private var room: Room?
    private var generation: UUID?
    @ObservationIgnored private var binding: (chat: String, token: SecretaryVisionToken)?
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    private let api = APIClient()

    func start(chatID: String) async {
        guard generation == nil, !BroadcastManager.shared.isBroadcasting else { return }
        let attempt = UUID(); generation = attempt; isStarting = true; error = nil
        frames = SecretaryVisionFrameState()
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
        guard generation == attempt else { return }
        guard allowed, !BroadcastManager.shared.isBroadcasting else { generation = nil; isStarting = false; error = "Нет доступа к камере"; return }
        do {
            let token = try await api.startSecretaryVision(chatID: chatID)
            guard generation == attempt, token.isPrivateVisionEndpoint else {
                try? await api.stopSecretaryVision(chatID: chatID, room: token.room)
                guard generation == attempt else { return }
                generation = nil; isStarting = false; error = "Локальный видеоканал недоступен"; return
            }
            binding = (chatID, token)
            let privateRoom = Room(); room = privateRoom; privateRoom.add(delegate: self)
            try await privateRoom.connect(url: token.url, token: token.cameraToken)
            guard generation == attempt else { await privateRoom.disconnect(); return }
            guard !BroadcastManager.shared.isBroadcasting else { throw VisionFailure.noCamera }
            let publication = try await privateRoom.localParticipant.setCamera(enabled: true,
                captureOptions: CameraCaptureOptions(position: .back, dimensions: .h720_169, fps: 15),
                publishOptions: VideoPublishOptions(simulcast: false, preferredCodec: .vp8))
            guard generation == attempt else {
                _ = try? await privateRoom.localParticipant.setCamera(enabled: false)
                await privateRoom.disconnect(); return
            }
            guard let video = publication?.track as? LocalVideoTrack else { throw VisionFailure.noCamera }
            let renderer = SecretaryPoseRenderer { [weak self] frame in
                Task { @MainActor in self?.acceptPose(frame, attempt: attempt) }
            }
            poseRenderer = renderer
            video.add(videoRenderer: renderer)
            track = video; isStarting = false
            heartbeat = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(10))
                        guard let self, self.generation == attempt else { return }
                        try await self.api.heartbeatSecretaryVision(chatID: chatID, room: token.room)
                    } catch {
                        guard !Task.isCancelled, let self, self.generation == attempt else { return }
                        await self.stop(); if self.generation == nil { self.error = "Связь с локальным анализатором потеряна" }; return
                    }
                }
            }
        } catch {
            guard generation == attempt else { return }
            await stop(); if generation == nil { self.error = "Не удалось подключить локальное машинное зрение" }
        }
    }

    private func acceptPose(_ sample: SecretaryPoseSample, attempt: UUID) {
        guard generation == attempt, let binding else { return }
        pose = sample
        guard let frame = sample.frame else { return }
        // The metadata path is bounded independently of capture and inference.
        guard poseUpload == nil else { return }
        poseUpload = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == attempt { self.poseUpload = nil } }
            try? await self.api.putSecretaryPose(chatID: binding.chat, room: binding.token.room, pose: frame)
        }
    }

    /// Clear visible state synchronously before network cleanup; reconnect never restarts capture.
    func stop() async {
        generation = nil; isStarting = false; frames = SecretaryVisionFrameState(); pose = nil
        if let renderer = poseRenderer { renderer.stop(); track?.remove(videoRenderer: renderer) }
        poseRenderer = nil; track = nil
        poseUpload?.cancel(); poseUpload = nil
        heartbeat?.cancel(); heartbeat = nil
        let previous = room; room = nil
        let ended = binding; binding = nil
        previous?.remove(delegate: self)
        if let previous {
            _ = try? await previous.localParticipant.setCamera(enabled: false)
            await previous.disconnect()
        }
        if let ended { try? await api.stopSecretaryVision(chatID: ended.chat, room: ended.token.room) }
    }
    private enum VisionFailure: Error { case noCamera }
}

extension SecretaryVisionSession: RoomDelegate {
    nonisolated func room(_ room: Room, didUpdateConnectionState connectionState: ConnectionState, from oldConnectionState: ConnectionState) {
        guard connectionState == .reconnecting || connectionState == .disconnected else { return }
        Task { @MainActor in
            guard self.room === room, self.isActive else { return }
            await self.stop(); if self.generation == nil { self.error = "Видеоканал отключён" }
        }
    }
    nonisolated func room(_ room: Room, participant: RemoteParticipant?, didReceiveData data: Data, forTopic topic: String, encryptionType: EncryptionType) {
        guard topic == "taskflow.vision.objects", participant?.identity?.stringValue.hasPrefix("analyzer-") == true,
              data.count <= 16_384 else { return }
        Task { @MainActor in
            guard self.room === room, self.isActive else { return }
            _ = self.frames.accept(data)
        }
    }
}
