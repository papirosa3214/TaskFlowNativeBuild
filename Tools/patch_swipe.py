#!/usr/bin/env python3
"""Интерактивный свайп чат↔Обзор: правка четырёх файлов клиента.

Владелец 06.12.2026: свайп влево уводит чат, «Обзор» въезжает справа,
слева остаётся ~20% полоски чата (вариант 2). Скрипт идемпотентен:
если маркер новой версии уже есть — файл не трогается.
"""
import os
from pathlib import Path

ROOT = Path(os.environ.get("TF_ROOT", str(Path.home() / "Проекты" / "TaskFlowNativeBuild")))
N = ROOT / "Sources/App/Navigation"

SWIPE_NAV = '''import Foundation
import CoreGraphics

/// Куда ведёт законченный горизонтальный свайп (владелец 06.12.2026).
///
/// Геометрия — как в ChatGPT/Claude: чат — главный экран, «Обзор» лежит
/// справа за краем и въезжает при свайпе влево; слева остаётся полоска чата
/// шириной `strip` (≈20%). Поэтому знаки такие:
///   • влево (translation < 0) на корне чата — открыть «Обзор»;
///   • вправо (translation > 0) на корне «Обзора» — закрыть его;
///   • внутри стека — сначала возврат в корень (системный свайп остаётся
///     за NavigationStack); вправо внутри чата ничего не делает.
public enum SwipeNavigationTarget: Equatable {
    case backToChatRoot
    case backToOverviewRoot
    case showOverview
    case hideOverview
    case none
}

public enum SwipeNavigation {
    /// Минимальное смещение, которое считается свайпом. Распознаватель уже
    /// отсекает мелкие сдвиги, но правило проверяется и отдельно — на нём
    /// стоял тест, и оно не должно зависеть от настроек жеста.
    public static let minimumTranslation: CGFloat = 40

    /// translation — смещение по X (положительное — слева направо).
    public static func target(
        translation: CGFloat,
        isOverviewShown: Bool,
        chatPathIsEmpty: Bool,
        overviewPathIsEmpty: Bool
    ) -> SwipeNavigationTarget {
        guard abs(translation) >= minimumTranslation else { return .none }
        if translation < 0 {
            if !isOverviewShown {
                return chatPathIsEmpty ? .showOverview : .backToChatRoot
            }
            return .none
        }
        guard translation > 0, isOverviewShown else { return .none }
        // Вложенный экран «Обзора» закрывает сам NavigationStack своим
        // свайпом-назад. Свой переход здесь дал бы двойной шаг (владелец 05.12.2026).
        return overviewPathIsEmpty ? .hideOverview : .none
    }

    /// Доля открытия «Обзора» для живой геометрии: 0 — чат, 1 — «Обзор».
    /// `translation` — смещение пальца по X (влево отрицательное).
    /// При открытом «Обзоре» жест идёт в обратную сторону и считается от 1.
    public static func progress(
        translation: CGFloat,
        isOverviewShown: Bool,
        width: CGFloat,
        strip: CGFloat
    ) -> CGFloat {
        let travel = max(1, width - strip)
        let base: CGFloat = isOverviewShown ? 1 : 0
        // Влево (translation < 0) увеличивает открытие, вправо — уменьшает.
        let reached = base - translation / travel
        return min(1, max(0, reached))
    }

    /// Итог жеста по отпусканию пальца: открыть/закрыть или вернуть назад.
    /// `progress` — доля на момент отпускания, `velocityX` — скорость пальца.
    public static func settlesOpen(progress: CGFloat, velocityX: CGFloat) -> Bool {
        if velocityX < -400 { return true }
        if velocityX > 400 { return false }
        return progress >= 0.5
    }
}
'''

OBSERVER_DECISION = '''enum HorizontalSwipeDecision {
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

    /// Стоит ли вообще начинать слежение за этим пальцем. Решается по
    /// скорости в момент, когда палец уже сдвинулся: вертикаль сильнее —
    /// это лента, распознаватель не включается вовсе и прокрутку не трогает.
    static func shouldTrack(velocity: CGPoint) -> Bool {
        abs(velocity.x) > abs(velocity.y) * 1.2
    }

    /// Куда ведёт жест на экране, где «Обзор» сейчас виден или нет.
    /// С 06.12.2026 чат — главный, «Обзор» справа: влево открывает, вправо
    /// закрывает (раньше было зеркально).
    static func action(translation: CGSize, velocity: CGPoint, overviewShown: Bool) -> SwipeAction? {
        guard isHorizontal(translation: translation, velocity: velocity) else { return nil }
        if translation.width < 0 || velocity.x < 0 {
            return overviewShown ? nil : .showOverview
        }
        if translation.width > 0 || velocity.x > 0 {
            return overviewShown ? .hideOverview : nil
        }
        return nil
    }

    enum SwipeAction { case showOverview, hideOverview }
}
'''

HANDLE = '''    @objc private func handle(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .changed:
            // Живой прогресс: пока палец ведёт, экран двигается за ним —
            // интерактивный свайп, как в ChatGPT (владелец 06.12.2026).
            let move = pan.translation(in: pan.view)
            let velocity = pan.velocity(in: pan.view)
            guard HorizontalSwipeDecision.isHorizontal(
                translation: CGSize(width: move.x, height: move.y), velocity: velocity
            ) else { return }
            onSwipe(move.x)
        case .ended, .cancelled:
            let move = pan.translation(in: pan.view)
            let velocity = pan.velocity(in: pan.view)
            guard HorizontalSwipeDecision.isHorizontal(
                translation: CGSize(width: move.x, height: move.y), velocity: velocity
            ) else {
                onEnd(0, 0)
                return
            }
            onEnd(move.x, velocity.x)
        default:
            break
        }
    }
'''

BRIDGE = '''import SwiftUI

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
'''


def write(rel: str, text: str, marker: str) -> None:
    path = ROOT / rel
    old = path.read_text(encoding="utf-8")
    if marker in old:
        print(f"skip (уже правлен): {rel}")
        return
    path.write_text(text, encoding="utf-8")
    print(f"записан: {rel}")


def replace_block(rel: str, start: str, end: str, new: str, marker: str) -> None:
    path = ROOT / rel
    text = path.read_text(encoding="utf-8")
    if marker in text:
        print(f"skip (уже правлен): {rel}")
        return
    i = text.index(start)
    j = text.index(end, i)
    path.write_text(text[:i] + new + text[j:], encoding="utf-8")
    print(f"заменён блок: {rel}")


def main() -> None:
    write("Sources/App/Navigation/SwipeNavigation.swift", SWIPE_NAV, "settlesOpen")
    replace_block(
        "Sources/App/Navigation/HorizontalSwipeObserver.swift",
        "enum HorizontalSwipeDecision {",
        "/// Горизонтальный свайп поверх любого экрана",
        OBSERVER_DECISION + "\n",
        "translation.width < 0 || velocity.x < 0",
    )
    replace_block(
        "Sources/App/Navigation/HorizontalSwipeObserver.swift",
        "    @objc private func handle(_ pan: UIPanGestureRecognizer) {",
        "    /// Начинаем только на горизонтальном движении.",
        HANDLE + "\n",
        "onEnd(move.x, velocity.x)",
    )
    path = ROOT / "Sources/App/Navigation/HorizontalSwipeObserver.swift"
    text = path.read_text(encoding="utf-8")
    text = text.replace(
        "    private let onSwipe: (CGFloat) -> Void\n\n    init(onSwipe: @escaping (CGFloat) -> Void) {\n        self.onSwipe = onSwipe\n    }",
        "    private let onSwipe: (CGFloat) -> Void\n    private let onEnd: (CGFloat, CGFloat) -> Void\n\n    init(onSwipe: @escaping (CGFloat) -> Void, onEnd: @escaping (CGFloat, CGFloat) -> Void) {\n        self.onSwipe = onSwipe\n        self.onEnd = onEnd\n    }",
    )
    path.write_text(text, encoding="utf-8")
    write("Sources/App/Navigation/HorizontalSwipeBridge.swift", BRIDGE, "onSwipeEnd")


if __name__ == "__main__":
    main()
