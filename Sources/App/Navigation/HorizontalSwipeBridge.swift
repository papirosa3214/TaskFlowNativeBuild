import SwiftUI

/// Мост SwiftUI → `HorizontalSwipeObserver`: живой UIKit-распознаватель
/// цепляется к окну, пока вью на экране, и отпускает его при уходе.
struct HorizontalSwipeBridge: UIViewRepresentable {
    let onSwipe: (CGFloat, HorizontalSwipePhase) -> Void
    var onTracking: (Bool) -> Void = { _ in }
    /// Есть ли экран, который закроет системный свайп от левого края.
    var systemBackAvailable: () -> Bool = { false }

    func makeCoordinator() -> HorizontalSwipeObserver {
        HorizontalSwipeObserver(onSwipe: onSwipe, onTracking: onTracking,
                                 systemBackAvailable: systemBackAvailable)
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
