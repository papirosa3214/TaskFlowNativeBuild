import SwiftUI

/// Настройки → ИИ → «Голос Помощника владельца»: список голосов Gemini Live, у каждого
/// ▶ — прослушать образец из бандла, тап по строке — выбрать. Выбор уходит
/// в следующий голосовой разговор (`SecretaryVoiceViewModel.start`).
struct SecretaryVoicePickerScreen: View {
    @AppStorage(SecretaryVoice.storageKey) private var selected = SecretaryVoice.default.rawValue
    @AppStorage(SecretaryVoiceMode.storageKey) private var selectedMode = SecretaryVoiceMode.standard.rawValue
    @State private var player = VoicePlayer()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Picker("Режим следующего звонка", selection: $selectedMode) {
                    ForEach(SecretaryVoiceMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .hintAnchor(HintAnchorID.voiceModes)
                Text(SecretaryVoiceMode.fromStoredValue(selectedMode).explanation)
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.lg)
                TFCard(padding: 0, bordered: true) {
                    VStack(spacing: 0) {
                        ForEach(SecretaryVoice.allCases) { voice in
                            if voice != SecretaryVoice.allCases.first {
                                TFDivider(inset: 56)
                            }
                            row(voice)
                        }
                    }
                }
                Text("Помощник владельца говорит этим голосом в живом разговоре. Новый голос — со следующего звонка.")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.lg)
                TFDivider()
                    .padding(.vertical, TFSpacing.xs)
                SpeechVoiceSection()
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.sm)
            .padding(.bottom, TFSpacing.xl * 2)
        }
        .tfNativeHeader("Голос Помощника владельца", displayMode: .inline)
        .tfScreenBackground()
        .onDisappear { player.stop() }
    }

    private func row(_ voice: SecretaryVoice) -> some View {
        let isPlaying = voice.sampleURL != nil && player.playingURL == voice.sampleURL
        return HStack(spacing: TFSpacing.md) {
            Button {
                if let url = voice.sampleURL { try? player.toggle(url: url) }
            } label: {
                Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                    .tfTypeFont(size: TFIconSize.sm)
                    .foregroundStyle(isPlaying ? Color.tfRed : Color.tfDim)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Остановить образец \(voice.rawValue)" : "Прослушать \(voice.rawValue)")

            Button {
                selected = voice.rawValue
            } label: {
                HStack {
                    Text(voice.title).tfText(.body).foregroundStyle(Color.tfText)
                    Spacer()
                    if selected == voice.rawValue {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Color.tfRed)
                    }
                }
                .frame(minHeight: TFHitTarget.min)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected == voice.rawValue ? .isSelected : [])
        }
        .padding(.leading, TFSpacing.sm)
        .padding(.trailing, TFSpacing.lg)
        .padding(.vertical, TFSpacing.xs)
    }
}
