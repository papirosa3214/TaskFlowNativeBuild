import SwiftUI

/// Один фон полотна графа для всех поверхностей: точечная сетка на глубокой
/// подложке, точки едут вместе с графом.
///
/// Сетка рисуется на всю видимую область, а не по размеру содержимого: при
/// `offset`/`scale` точки привязаны к мировым координатам полотна (как узлы),
/// поэтому панорама и зум двигают их, а край вида остаётся без рамки и без
/// «обрезанного прямоугольника» сетки.
/// Радиальный блик сверху — тот же «тёплый акцент», что был у редактора,
/// теперь часть общего фона, а не отдельного второго компонента.
struct WorkflowGridBackground: View {
    /// Логический шаг точек в мировых координатах.
    var step: CGFloat = TFGraph.gridStep
    /// Масштаб полотна: шаг на экране = `step * scale`.
    var scale: CGFloat = 1
    /// Смещение полотна (панорама) на экране.
    var offset: CGSize = .zero
    var showsGlow: Bool = false
    var dotColor: Color = Color.tfSub.opacity(0.34)

    /// Шаг на экране. При сильном уменьшении точки сливались бы в шум,
    /// поэтому шаг удваивается, пока не станет читаемым: сетка остаётся
    /// на мировой решётке, просто прореживается.
    private func screenStep(minimum: CGFloat = 10) -> CGFloat {
        let base = step * max(scale, 0.01)
        guard base > 0 else { return 0 }
        var result = base
        while result < minimum { result *= 2 }
        return result
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.tfCardDeep
                Canvas { context, size in
                    let spacing = screenStep()
                    guard spacing > 0 else { return }
                    // Первая точка слева/сверху от края: остаток панорамы по
                    // шагу, сдвинутый на один шаг, чтобы у края не было пустой полосы.
                    var x = offset.width.truncatingRemainder(dividingBy: spacing)
                    if x > 0 { x -= spacing }
                    while x <= size.width {
                        var y = offset.height.truncatingRemainder(dividingBy: spacing)
                        if y > 0 { y -= spacing }
                        while y <= size.height {
                            let dot = Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                            context.fill(dot, with: .color(dotColor))
                            y += spacing
                        }
                        x += spacing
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
