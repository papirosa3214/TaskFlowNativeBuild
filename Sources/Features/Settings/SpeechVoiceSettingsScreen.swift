import AVFoundation
import SwiftUI

/// Настройки → «Голос озвучки»: владелец сам выбирает, каким голосом читаются
/// ответы ролей (долгое нажатие на сообщение → «Озвучить»).
///
/// Список — системные голоса iOS (`AVSpeechSynthesisVoice.speechVoices()`),
/// русские первыми; тап по строке выбирает голос и сразу читает образец.
/// Выбор и скорость лежат в `UserDefaults` под ключами `ChatMessageSpeaker`
/// и подхватываются следующим чтением. Новых голосов в бандл не кладём:
/// синтез и установка голосов — системные операции устройства (§4.8.2).
struct SpeechVoiceSettingsScreen: View {
    @AppStorage(ChatMessageSpeaker.voiceStorageKey) private var selectedVoiceID = ""
    @AppStorage(ChatMessageSpeaker.rateStorageKey) private var rate = Double(AVSpeechUtteranceDefaultSpeechRate)
    @ObservedObject private var speaker = ChatMessageSpeaker.shared
    @State private var voices: [AVSpeechSynthesisVoice] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                TFCard(padding: 0, bordered: true) {
                    VStack(spacing: 0) {
                        ForEach(Array(voices.enumerated()), id: \.element.identifier) { index, voice in
                            if index > 0 { TFDivider(inset: 16) }
                            row(voice)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text("Скорость чтения")
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                    Slider(value: $rate, in: 0.35...0.7)
                        .accessibilityIdentifier("settings.speech-rate")
                }
                .padding(.horizontal, TFSpacing.lg)
                Text("Голос читает ответы при долгом нажатии на сообщение → «Озвучить». В списке — голоса, установленные в iOS.")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.lg)
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.sm)
            .padding(.bottom, TFSpacing.xl * 2)
        }
        .tfNativeHeader("Голос озвучки", displayMode: .inline)
        .tfScreenBackground()
        .onAppear { if voices.isEmpty { voices = ChatMessageSpeaker.selectableVoices() } }
    }

    private func row(_ voice: AVSpeechSynthesisVoice) -> some View {
        Button {
            selectedVoiceID = voice.identifier
            speaker.speak(id: "preview", text: "Так звучит выбранный голос. Ответы ролей будут читаться так.")
        } label: {
            HStack(spacing: TFSpacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(voice.name)
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                    Text(voice.language)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                }
                Spacer()
                if selectedVoiceID == voice.identifier {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.tfText)
                }
            }
            .padding(.horizontal, TFSpacing.lg)
            .padding(.vertical, TFSpacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.speech-voice.\(voice.identifier)")
    }
}
