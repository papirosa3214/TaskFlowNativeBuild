# Главный экран — чат, «Обзор» — свайпом (05.12.2026)

Поручение владельца 05.12.2026: нижний таббар убрать; главный экран — чат; «Обзор» открывается свайпом слева направо в любом месте экрана; «Проекты» как раздел убрать (проект — это группировка задач, отдельного раздела не нужно); вместо рутин в «Обзоре» — «Задачи по расписанию»; «Входящие» перенести в «Обзор»; заголовки «Обзор» и «Чат» не писать.

## Что изменено

| Файл | Что |
|---|---|
| `Sources/App/Navigation/RootShellView.swift` | главный экран `.chat`; «Обзор» — второй корень поверх, открывается/закрывается свайпом (`HorizontalSwipeBridge`); нижних панелей (`TFTabBar`, `TFPillTabBar`) больше нет; «Входящие» и «Проекты» убраны из `Tab` |
| `Sources/App/Navigation/HorizontalSwipeObserver.swift`, `HorizontalSwipeBridge.swift` | распознаватель свайпа на окне без конфликта с вертикальной лентой |
| `Sources/App/Navigation/AppRoute.swift` | убраны маршруты `.projects` и `.projectCreate` |
| `Sources/App/Navigation/RouteDestinationView.swift` | убрана отрисовка `ProjectsScreen` |
| `Sources/Features/Projects/ProjectsScreen.swift` | файл удалён (вместе с `xcodegen generate`) |
| `Sources/Features/Projects/ProjectTasksScreen.swift` | в «проект не найден» больше нет ссылки «К списку проектов» |
| `Sources/Features/Overview/OverviewScreen.swift` | заголовок не пишется; сверху строка «Входящие» (из общего стора) и строка «Задачи по расписанию» вместо «Мои рутины» |
| `Sources/Features/Roles/RoleChatsScreen.swift` | на главном экране заголовок «Чат» не пишется, у вложенных экранов остаётся |
| `Sources/Features/Settings/SettingsScreen.swift` | убраны тумблеры «Системный таббар» и «Кнопка создания задачи» |

## Проверки

- `xcodegen generate` после удаления файла и правки маршрутов.
- `xcodebuild -scheme TaskFlow -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build` — **BUILD SUCCEEDED** (Debug, без подписи).
- Точечная `swiftc -parse` по изменённым файлам — без ошибок.
- Сборка на устройство, установка и живые жесты — по отдельному поручению: симулятор и телефон в этом заходе не трогались.

## Ограничения и что осталось

- Свайп — UIKit-распознаватель на окне (`Sources/App/Navigation/HorizontalSwipeObserver.swift`, мост `HorizontalSwipeBridge.swift`). Первый вариант на `simultaneousGesture(DragGesture)` конфликтовал с вертикальной лентой (жалоба владельца 05.12.2026 на iPhone): теперь жест начинается только при горизонтали вдвое сильнее вертикали, `cancelsTouchesInView = false` и одновременное распознавание — лента листается с прежней скоростью.
- Тумблеры таббара убраны из настроек; сами компоненты `TFTabBar`/`TFPillTabBar` остались в `DesignSystem` — их никто не вызывает. Отдельно удалять их из дизайн-системы не стал, чтобы не менять чужой компонент в этой работе.
- «Задачи по расписанию» открывают прежний экран рутин (`RoutinesScreen`): его переезд в карточку задачи сделан на сервере (d62b8f14), полная переделка экрана — следующий шаг.
