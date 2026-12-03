import AVFoundation
import SwiftUI

/// «Озвучка ответов» внутри экрана «Голос Помощника владельца»: один экран на
/// голос звонка и голос чтения (владелец 03.12.2026: «ты че это отдельно»).
///
/// Каталог провайдеров приходит с сервера (`GET /api/speech/providers`), клиент
/// его не хардкодит. Локальный провайдер читает системным синтезом на
/// устройстве, облачный — через `POST /api/speech/tts` (ключи живут на 110).
struct SpeechVoiceSection: View {
    @AppStorage(ChatMessageSpeaker.providerStorageKey) private var providerID = "system"
    @AppStorage(ChatMessageSpeaker.voiceStorageKey) private var systemVoiceID = ""
    @AppStorage(ChatMessageSpeaker.cloudVoiceKey) private var cloudVoiceID = ""
    @AppStorage(ChatMessageSpeaker.rateStorageKey) private var rate = Double(AVSpeechUtteranceDefaultSpeechRate)

    private let api = APIClient()
    @ObservedObject private var speaker = ChatMessageSpeaker.shared
    @State private var providers: [SpeechProvider] = []
    @State private var systemVoices: [AVSpeechSynthesisVoice] = []
    @State private var busy = false
    @State private var errorText: String?

    private var provider: SpeechProvider? {
        providers.first { $0.id == providerID } ?? providers.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Text("Озвучка ответов")
                .tfText(.title)
                .padding(.horizontal, TFSpacing.lg)
                .padding(.top, TFSpacing.md)

            if let provider {
                Picker("Провайдер", selection: $providerID) {
                    ForEach(providers) { item in
                        Text(item.available ? item.title : "\\(item.title) — недоступен")
                            .tag(item.id)
                    }
                }
                .pickerStyle(.menu)
                .padding(.horizontal, TFSpacing.lg)
                .accessibilityIdentifier("settings.speech-provider")

                Text(provider.detail)
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.lg)

                if provider.isLocal {
                    localVoices
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        Text("Скорость чтения")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                        Slider(value: $rate, in: 0.35...0.7)
                            .accessibilityIdentifier("settings.speech-rate")
                    }
                    .padding(.horizontal, TFSpacing.lg)
                } else {
                    cloudVoices(provider)
                }
            } else if errorText == nil {
                Text("Каталог озвучки не загружен")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.lg)
            }

            if let errorText {
                Text(errorText)
                    .tfText(.action)
                    .foregroundStyle(Color.tfRed)
                    .padding(.horizontal, TFSpacing.lg)
            }
        }
        .task { await load() }
    }

    private var localVoices: some View {
        TFCard(padding: 0, bordered: true) {
            VStack(spacing: 0) {
                ForEach(Array(systemVoices.enumerated()), id: \.element.identifier) { index, voice in
                    if index > 0 { TFDivider(inset: 16) }
                    Button {
                        systemVoiceID = voice.identifier
                        speaker.speak(id: "preview", text: "Так звучит выбранный голос.")
                    } label: {
                        HStack(spacing: TFSpacing.md) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(voice.name).tfText(.body).foregroundStyle(Color.tfText)
                                Text(voice.language).tfText(.caption).foregroundStyle(Color.tfSub)
                            }
                            Spacer()
                            if systemVoiceID == voice.identifier {
                                Image(systemName: "checkmark").foregroundStyle(Color.tfRed)
                            }
                        }
                        .padding(.horizontal, TFSpacing.lg)
                        .padding(.vertical, TFSpacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.speech-voice.\\(voice.identifier)")
                }
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private func cloudVoices(_ provider: SpeechProvider) -> some View {
        TFCard(padding: 0, bordered: true) {
            VStack(spacing: 0) {
                ForEach(Array(provider.voices.enumerated()), id: \.element) { index, voice in
                    if index > 0 { TFDivider(inset: 16) }
                    Button {
                        cloudVoiceID = voice
                        preview(provider: provider, voice: voice)
                    } label: {
                        HStack(spacing: TFSpacing.md) {
                            Text(voice).tfText(.body).foregroundStyle(Color.tfText)
                            Spacer()
                            if busy {
                                TFLoading(.inline)
                            } else if (cloudVoiceID.isEmpty ? provider.defaultVoice : cloudVoiceID) == voice {
                                Image(systemName: "checkmark").foregroundStyle(Color.tfRed)
                            }
                        }
                        .padding(.horizontal, TFSpacing.lg)
                        .padding(.vertical, TFSpacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!provider.available || busy)
                    .accessibilityIdentifier("settings.speech-cloud.\\(voice)")
                }
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private func load() async {
        systemVoices = ChatMessageSpeaker.selectableVoices()
        do {
            providers = try await api.speechProviders()
            if providers.first(where: { $0.id == providerID }) == nil, let first = providers.first {
                providerID = first.id
            }
        } catch {
            errorText = "Каталог озвучки: \\(error.localizedDescription)"
        }
    }

    private func preview(provider: SpeechProvider, voice: String) {
        busy = true
        errorText = nil
        Task {
            defer { Task { @MainActor in busy = false } }
            do {
                let data = try await api.speechAudio(
                    text: "Так звучит голос \\(voice). Ответы ролей будут читаться так.",
                    provider: provider.id,
                    voice: voice
                )
                await MainActor.run { speaker.play(data: data, id: "preview-\\(voice)") }
            } catch {
                await MainActor.run { errorText = "Озвучка: \\(error.localizedDescription)" }
            }
        }
    }
}
