import SwiftUI

/// Тёмная тема: одна регулировка и три реальные поверхности палитры.
struct CardToneSettingsSection: View {
    @State private var isExpanded = false
    private let preferences = TFCardTonePreferences.shared

    var body: some View {
        VStack(spacing: 0) {
            Button {
                isExpanded.toggle()
            } label: {
                TFListRow(
                    icon: "slider.horizontal.3", iconStyle: .plain, title: "Цвет карточек",
                    trailing: AnyView(
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                    ),
                    titleStyle: .body,
                    verticalPadding: TFSpacing.xs
                )
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Развёрнуто" : "Свёрнуто")
            .accessibilityIdentifier("settings.card-tone")

            if isExpanded {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    preview("Настройки и «Команда»", color: .tfCardDeep)
                    preview("Обычная карточка", color: .tfCard)
                    preview("Вложенная плашка", color: .tfCard2)

                    Slider(
                        value: Binding(
                            get: { Double(preferences.tone.base) },
                            set: { preferences.select(Int($0.rounded())) }
                        ),
                        in: Double(TFCardTone.range.lowerBound) ... Double(TFCardTone.range.upperBound),
                        step: 1
                    )
                    .accessibilityLabel("Яркость карточек")
                    .accessibilityIdentifier("settings.card-tone-slider")

                    HStack {
                        Text("Темнее")
                        Spacer()
                        Text("Светлее")
                    }
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .accessibilityHidden(true)

                    Button("Вернуть исходный цвет") {
                        preferences.select(TFCardTone.standard)
                    }
                    .tfText(.action)
                    .foregroundStyle(preferences.tone.base == TFCardTone.standard ? Color.tfDim : Color.tfText)
                    .frame(minHeight: TFHitTarget.min, alignment: .leading)
                    .buttonStyle(.plain)
                    .disabled(preferences.tone.base == TFCardTone.standard)
                }
                .padding(.horizontal, TFSpacing.lg)
                .padding(.bottom, TFSpacing.md)
            }
        }
    }

    private func preview(_ title: String, color: Color) -> some View {
        Text(title)
            .tfText(.action)
            .foregroundStyle(Color.tfDim)
            .padding(.vertical, TFSpacing.sm)
            .padding(.horizontal, TFSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: TFRadius.md))
            .overlay {
                RoundedRectangle(cornerRadius: TFRadius.md)
                    .strokeBorder(Color.tfStroke, lineWidth: TFBorder.width)
            }
    }
}
