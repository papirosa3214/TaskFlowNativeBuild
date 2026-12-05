import SwiftUI
import UIKit

/// Горизонтальный свайп поверх любого экрана (владелец 05.12.2026).
///
/// SwiftUI-жест `simultaneousGesture(DragGesture)` конкурировал с прокруткой
/// ленты: вертикальный скролл начинал дёргаться. Здесь распознаватель живёт на
/// окне и включается ТОЛЬКО при явно горизонтальном движении, а трогания
/// продолжают доходить до ленты (`cancelsTouchesInView = false`,
/// `shouldRecognizeSimultaneouslyWith = true`) — конфликта нет.
final class HorizontalSwipeObserver: NSObject, UIGestureRecognizerDelegate {
    private weak var window: UIWindow?
    private var recognizer: UIPanGestureRecognizer?
    /// Положительное смещение — слева направо.
    private let onSwipe: (CGFloat) -> Void

    init(onSwipe: @escaping (CGFloat) -> Void) {
        self.onSwipe = onSwipe
    }

    func attach() {
        guard recognizer == nil,
              let scene = UIApplication.shared.connectedScenes
                  .compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive }),
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first
        else { return }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        pan.maximumNumberOfTouches = 1
        window.addGestureRecognizer(pan)
        self.window = window
        recognizer = pan
    }

    func detach() {
        if let recognizer { window?.removeGestureRecognizer(recognizer) }
        recognizer = nil
        window = nil
    }

    @objc private func handle(_ pan: UIPanGestureRecognizer) {
        guard pan.state == .ended else { return }
        let translation = pan.translation(in: pan.view).x
        guard abs(translation) > 80 else { return }
        onSwipe(translation)
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return false }
        let velocity = pan.velocity(in: pan.view)
        // Горизонталь должна быть вдвое сильнее вертикали — иначе это скролл
        // ленты, а не свайп между экранами.
        return abs(velocity.x) > abs(velocity.y) * 2 && abs(velocity.x) > 120
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
