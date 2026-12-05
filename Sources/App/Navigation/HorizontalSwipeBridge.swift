import SwiftUI

/// Мост SwiftUI → `HorizontalSwipeObserver`: живой UIKit-распознаватель
/// цепляется к окну, пока вью на экране, и отпускает его при уходе.
struct HorizontalSwipeBridge: UIViewRepresentable {
    let onSwipe: (CGFloat) -> Void

    func makeCoordinator() -> HorizontalSwipeObserver {
        HorizontalSwipeObserver(onSwipe: onSwipe)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async { context.coordinator.attach() }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: HorizontalSwipeObserver) {
        coordinator.detach()
    }
}
