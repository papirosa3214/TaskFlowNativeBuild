import SwiftUI

/// Один хром масштаба на все поверхности: минус · процент · плюс ·
/// «по размеру» (и необязательная пауза движения в редакторе).
/// Кнопки 44×44, панель на `tfSheetBackground` с обводкой `tfDim` 28%:
/// без `.ultraThinMaterial`, который на разных фонах выглядит по-разному.
struct WorkflowZoomChrome: View {
    let zoom: CGFloat
    let onZoomOut: () -> Void
    let onZoomIn: () -> Void
    let onFit: () -> Void
    var onToggleMotion: (() -> Void)? = nil
    var motionPaused: Bool = false

    private var percentText: String {
        "\(Int((zoom * 100).rounded()))%"
    }

    var body: some View {
        HStack(spacing: 0) {
            button(symbol: "minus", label: "Уменьшить", identifier: "canvas.zoomOut", action: onZoomOut)
            Text(percentText)
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
                .monospacedDigit()
                .lineLimit(1)
                .frame(minWidth: TFGraph.hitTarget)
            button(symbol: "plus", label: "Увеличить", identifier: "canvas.zoomIn", action: onZoomIn)
            Rectangle()
                .fill(Color.tfDim.opacity(0.3))
                .frame(width: 1, height: 18)
            button(symbol: "viewfinder", label: "По размеру", identifier: "canvas.fit", action: onFit)
            if let onToggleMotion {
                button(symbol: motionPaused ? "play.fill" : "pause.fill",
                       label: motionPaused ? "Продолжить движение" : "Пауза движения",
                       identifier: "canvas.motion", action: onToggleMotion)
            }
        }
        .padding(.horizontal, 2)
        .background(Color.tfSheetBackground,
                    in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                .strokeBorder(Color.tfDim.opacity(0.28), lineWidth: 1)
        }
    }

    private func button(symbol: String, label: String, identifier: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .tfTypeFont(size: 15, weight: .medium)
                .foregroundStyle(Color.tfText)
                .frame(width: TFGraph.hitTarget, height: TFGraph.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
