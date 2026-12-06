import SwiftUI

/// Мост SwiftUI → `HorizontalSwipeObserver`: живой UIKit-распознаватель
/// цепляется к окну, пока вью на экране, и отпускает его при уходе.
/// С 06.12.2026 отдаёт не «свайп состоялся», а живое смещение и итог жеста:
/// экран едет за пальцем (интерактивный переход).
struct HorizontalSwipeBridge: UIViewRepresentable {
    /// Смещение по X во время жеста (влево отрицательное).
    let onSwipe: (CGFloat) -> Void
    /// Итог: смещение и скорость по X на момент отпускания.
    let onSwipeEnd: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> HorizontalSwipeObserver {
        HorizontalSwipeObserver(onSwipe: onSwipe, onEnd: onSwipeEnd)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        // Ставим распознаватель, как только вью оказалась в окне: при первом
        // рендере окна может ещё не быть, и раньше этот вызов молча терялся.
        DispatchQueue.main.async { context.coordinator.attach() }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: HorizontalSwipeObserver) {
        coordinator.detach()
    }
}
