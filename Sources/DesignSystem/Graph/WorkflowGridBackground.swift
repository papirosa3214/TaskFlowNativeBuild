import SwiftUI

/// Один фон полотна графа для всех поверхностей: точечная сетка на глубокой
/// подложке, точки едут вместе с графом (рисуются внутри движущегося слоя).
/// Радиальный блик сверху — тот же «тёплый акцент», что был у редактора,
/// теперь часть общего фона, а не отдельного второго компонента.
struct WorkflowGridBackground: View {
    var step: CGFloat = TFGraph.gridStep
    var showsGlow: Bool = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.tfCardDeep
                Canvas { context, size in
                    var x: CGFloat = step / 2
                    while x <= size.width {
                        var y: CGFloat = step / 2
                        while y <= size.height {
                            let dot = Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                            context.fill(dot, with: .color(Color.tfSub.opacity(0.34)))
                            y += step
                        }
                        x += step
                    }
                }
                if showsGlow {
                    RadialGradient(colors: [Color.tfText.opacity(0.04), Color.clear],
                                   center: .top, startRadius: 0,
                                   endRadius: max(1, proxy.size.width * 0.68))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
