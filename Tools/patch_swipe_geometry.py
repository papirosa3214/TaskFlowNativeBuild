#!/usr/bin/env python3
"""Интерактивная геометрия чат↔Обзор в RootShellView (владелец 06.12.2026).

Чат — главный экран. Свайп влево ведёт чат влево ровно за пальцем, «Обзор»
въезжает справа; при полном открытии слева остаётся полоска чата ≈20%.
Скрипт идемпотентен: второй запуск ничего не меняет.
"""
import os
from pathlib import Path

ROOT = Path(os.environ.get("TF_ROOT", str(Path.home() / "Проекты" / "TaskFlowNativeBuild")))
SRC = ROOT / "Sources/App/Navigation/RootShellView.swift"

MARKER = "private var dragProgress"

NEW_BLOCK = '''    @ViewBuilder
    private var mainTabContent: some View {
        // Геометрия как в ChatGPT/Claude (владелец 06.12.2026): чат — главный
        // экран, «Обзор» лежит справа за краем. Палец тянет влево — чат уезжает
        // влево ровно на столько же, «Обзор» въезжает справа; при полном
        // открытии слева остаётся полоска чата ≈20 % (`overviewStripRatio`).
        GeometryReader { proxy in
            let width = proxy.size.width
            let strip = width * Self.overviewStripRatio
            let travel = max(1, width - strip)
            let progress = dragProgress ?? (isOverviewShown ? 1 : 0)
            ZStack(alignment: .leading) {
                // Чат уезжает влево; при открытом «Обзоре» он не принимает
                // касания: иначе палец, которым свайпаешь обратно, «донажимал»
                // строку чата под слоем (владелец 05.12.2026).
                navigationStack(for: .chat)
                    .frame(width: width, height: proxy.size.height)
                    .offset(x: -progress * travel)
                    .allowsHitTesting(progress == 0)
                // «Обзор» — справа от края, шириной без полоски чата.
                navigationStack(for: .overview)
                    .frame(width: width - strip, height: proxy.size.height)
                    .offset(x: width - progress * travel)
                    .allowsHitTesting(progress > 0.98)
            }
            .frame(width: width, height: proxy.size.height, alignment: .leading)
            .clipped()
            .background(
                HorizontalSwipeBridge(
                    onSwipe: { dx in
                        // Палец ведёт: доля открытия считается от текущего
                        // состояния, а не от нуля.
                        let pan = SwipeNavigation.progress(
                            translation: dx,
                            isOverviewShown: isOverviewShown,
                            width: width,
                            strip: strip
                        )
                        if abs(dx) > 2 { dragProgress = pan }
                    },
                    onSwipeEnd: { dx, vx in
                        // Сначала правило «назад по стеку»: вложенный экран
                        // закрывается жестом без движения корней.
                        switch SwipeNavigation.target(
                            translation: dx,
                            isOverviewShown: isOverviewShown,
                            chatPathIsEmpty: (paths[.chat]?.isEmpty ?? true),
                            overviewPathIsEmpty: (paths[.overview]?.isEmpty ?? true)
                        ) {
                        case .backToChatRoot:
                            dragProgress = nil
                            paths[.chat] = NavigationPath()
                        case .backToOverviewRoot:
                            dragProgress = nil
                            paths[.overview] = NavigationPath()
                        case .showOverview, .hideOverview:
                            let pan = SwipeNavigation.progress(
                                translation: dx,
                                isOverviewShown: isOverviewShown,
                                width: width,
                                strip: strip
                            )
                            let open = SwipeNavigation.settlesOpen(progress: pan, velocityX: vx)
                            dragProgress = nil
                            isOverviewShown = open
                        case .none:
                            dragProgress = nil
                        }
                    }
                )
            )
        }
        .animation(.easeOut(duration: 0.24), value: isOverviewShown)
    }
'''


def main() -> None:
    text = SRC.read_text(encoding="utf-8")
    if MARKER in text:
        print("skip (уже правлен): RootShellView.swift")
        return
    start = text.index("    @ViewBuilder\n    private var mainTabContent: some View {")
    end_marker = "\n    var body: some View {"
    end = text.index(end_marker, start)
    out = text[:start] + NEW_BLOCK + text[end:]
    # Состояние живого жеста рядом с isOverviewShown.
    out = out.replace(
        "    @State private var isOverviewShown = false\n",
        "    @State private var isOverviewShown = false\n"
        "    /// Живая доля свайпа, пока палец на экране: nil — движения нет\n"
        "    /// и геометрия берётся из isOverviewShown (владелец 06.12.2026).\n"
        "    @State private var dragProgress: CGFloat?\n"
        "    /// Сколько экрана остаётся от чата, когда «Обзор» открыт целиком.\n"
        "    private static let overviewStripRatio: CGFloat = 0.2\n",
        1,
    )
    SRC.write_text(out, encoding="utf-8")
    print("записан: RootShellView.swift")


if __name__ == "__main__":
    main()
