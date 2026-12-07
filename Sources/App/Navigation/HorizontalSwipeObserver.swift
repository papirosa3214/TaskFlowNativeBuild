import SwiftUI
import UIKit

/// Решение о свайпе — чистая функция, чтобы её можно было проверить тестом.
enum HorizontalSwipeDecision {
    /// Порог смещения в точках: короче — это не свайп, а сдвиг пальцем.
    static let minDistance: CGFloat = 70

    /// Горизонталь должна быть заметно сильнее вертикали: иначе это скролл.
    static func isHorizontal(translation: CGSize, velocity: CGPoint) -> Bool {
        let dx = abs(translation.width)
        let dy = abs(translation.height)
        if dy > 0 && dx < dy * 1.5 { return false }
        if dx >= minDistance { return true }
        // Медленный, но явно горизонтальный жест: скорость добирает.
        return abs(velocity.x) > 250 && abs(velocity.x) > abs(velocity.y) * 1.5
    }

    /// Ширина полосы у левого края, где жест — системный возврат назад.
    static let edgeWidth: CGFloat = 24

    /// Стоит ли вообще начинать слежение за этим пальцем. Решается по
    /// скорости в момент, когда палец уже сдвинулся: вертикаль сильнее —
    /// это лента, распознаватель не включается вовсе и прокрутку не трогает.
    ///
    /// Свайп от левого края — системный возврат `NavigationStack` (владелец
    /// 06.12.2026: «стандартный элемент навигации, без диссонанса»). Если
    /// возвращаться есть куда, окно такой жест не перехватывает: иначе наш
    /// свайп гасил касания (`cancelsTouchesInView`) и системный возврат не
    /// срабатывал. Нет чего закрывать (корень стека) — жест остаётся нашим.
    static func shouldTrack(velocity: CGPoint, startX: CGFloat, systemBackAvailable: Bool) -> Bool {
        guard abs(velocity.x) > abs(velocity.y) * 1.2 else { return false }
        if systemBackAvailable, startX <= edgeWidth { return false }
        return true
    }

}

/// Стадия горизонтального жеста для экрана, который ведёт переход за пальцем.
enum HorizontalSwipePhase {
    /// Палец ещё на экране: смещение живое, переход должен следовать за ним.
    case changed
    /// Палец отпущен: пора решить, чем кончился жест.
    case ended
    /// Жест сорван системой (например, звонок) — возвращаемся к прежнему виду.
    case cancelled
}

/// Горизонтальный свайп поверх любого экрана (владелец 05.12.2026).
///
/// SwiftUI-жест `simultaneousGesture(DragGesture)` конкурировал с прокруткой
/// ленты. Здесь распознаватель живёт на окне, трогания продолжают доходить до
/// ленты (`cancelsTouchesInView = false`, одновременное распознавание), а
/// решение «это свайп или скролл» принимается по смещению и скорости в конце.
///
/// 05.12.2026, после первой правки свайп перестал срабатывать: `attach()`
/// вызывался один раз при появлении вью, и если окно ещё не было активным —
/// распознаватель не ставился вовсе и повторной попытки не было. Теперь
/// `attach()` умеет ждать окно и подписан на активацию приложения.
final class HorizontalSwipeObserver: NSObject, UIGestureRecognizerDelegate {
    private weak var window: UIWindow?
    private var recognizer: UIPanGestureRecognizer?
    private var retries = 0
    private var activeObserver: NSObjectProtocol?
    /// Положительное смещение — слева направо; вторая часть — стадия жеста.
    private let onSwipe: (CGFloat, HorizontalSwipePhase) -> Void
    /// Есть ли сейчас куда возвращаться системным свайпом от края: у стека
    /// на экране непустой путь.
    private let systemBackAvailable: () -> Bool
    /// Палец ведёт горизонтальный свайп: список под ним не должен считать
    /// это нажатием строки (владелец 06.12.2026). `true` — слежение началось,
    /// `false` — палец отпущен.
    private let onTracking: (Bool) -> Void

    init(
        onSwipe: @escaping (CGFloat, HorizontalSwipePhase) -> Void,
        onTracking: @escaping (Bool) -> Void = { _ in },
        systemBackAvailable: @escaping () -> Bool = { false }
    ) {
        self.onSwipe = onSwipe
        self.onTracking = onTracking
        self.systemBackAvailable = systemBackAvailable
    }

    func attach() {
        guard recognizer == nil else { return }
        guard let window = Self.frontWindow() else {
            // Окна ещё нет или сцена не активна — попробуем позже, но число
            // попыток ограничено, чтобы не крутить таймер бесконечно.
            retries += 1
            if retries <= 10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    self?.attach()
                }
            }
            observeActivation()
            return
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
        pan.delegate = self
        // Начавшийся горизонтальный свайп гасит касания: иначе палец
        // одновременно открывал строку списка чатов и уводил в «Обзор»
        // (владелец 06.12.2026). Вертикальная прокрутка сюда не доходит —
        // распознаватель на ней не начинается (gestureRecognizerShouldBegin).
        pan.cancelsTouchesInView = true
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        pan.maximumNumberOfTouches = 1
        window.addGestureRecognizer(pan)
        self.window = window
        recognizer = pan
        retries = 0
    }

    private func observeActivation() {
        guard activeObserver == nil else { return }
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.attach()
        }
    }

    private static func frontWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard let scene = active else { return nil }
        return scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first(where: { !$0.isHidden })
    }

    func detach() {
        if let recognizer { window?.removeGestureRecognizer(recognizer) }
        recognizer = nil
        window = nil
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
            self.activeObserver = nil
        }
    }

    @objc private func handle(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            onTracking(true)
        case .failed:
            onTracking(false)
        case .changed:
            // Переход должен идти за пальцем: сообщаем смещение на каждом
            // кадре, а не только в конце жеста (владелец 07.12.2026).
            // Здесь хватает направления: порог `isHorizontal` (70 pt) оставлял
            // бы экран неподвижным, а потом резко прыгал вперёд.
            let live = pan.translation(in: pan.view)
            guard abs(live.x) > abs(live.y) else { return }
            onSwipe(live.x, .changed)
        case .ended, .cancelled:
            // Отпускаем не сразу: касание строки приходит следом за `ended`,
            // и мгновенное снятие флага снова открывало чат.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.onTracking(false)
            }
            let phase: HorizontalSwipePhase = pan.state == .cancelled ? .cancelled : .ended
            // Не горизонтальный жест — смещения нет: экран решает сам, оставить
            // ли прежний вид.
            onSwipe(horizontalMove(pan) ?? 0, phase)
        default:
            break
        }
    }

    /// Горизонтальное смещение в точках или nil, если жест — вертикаль.
    private func horizontalMove(_ pan: UIPanGestureRecognizer) -> CGFloat? {
        let move = pan.translation(in: pan.view)
        let velocity = pan.velocity(in: pan.view)
        guard HorizontalSwipeDecision.isHorizontal(
            translation: CGSize(width: move.x, height: move.y), velocity: velocity
        ) else { return nil }
        return move.x
    }

    /// Начинаем только на горизонтальном движении. Раньше здесь стоял порог
    /// скорости (не давал начаться медленному свайпу), потом — «всегда да»
    /// (распознаватель включался и на вертикальной прокрутке, и лента с
    /// рядами ролей перестала листаться — жалоба владельца 05.12.2026).
    /// Теперь решает только направление: вертикаль сильнее — это лента.
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return false }
        // Начало жеста: текущая точка минус уже пройденный путь — откуда
        // палец пошёл. От этого зависит, чей это жест: системы или наш.
        let startX = pan.location(in: pan.view).x - pan.translation(in: pan.view).x
        return HorizontalSwipeDecision.shouldTrack(
            velocity: pan.velocity(in: pan.view),
            startX: startX,
            systemBackAvailable: systemBackAvailable()
        )
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
