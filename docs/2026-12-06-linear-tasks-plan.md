# Линей-план: TaskFlow Native — редактор кода (iOS-клиент + сервер)

## Проект
- Название: TaskFlow Native — кодовая база: оздоровление, модульность, защита
- Состав: iOS-клиент (Mac, Sources/) + сервер (.110)
- repos: TaskFlowNativeBuild (Mac), серверный репозиторий (.110)

## Цель
Осмотреть кодовую базу на мёртвый код, дубли, отключённое и неактуальное; обеспечить модульность v1 чата без лишних зависимостей от старого чата; добавить линтеры (SwiftLint + SwiftFormat) для предотвращения нового мусора.

## Контекст
- По `AGENTS.md` (§ «Сессии и роли — раздельные потоки»): iOS (Мак) и сервер (`.110`) — разные транспорты, состояние и хранение. Осматриваются отдельно.
- По §5.1 «Контур закрыт»: серверный трекер Linear не трогается автоматически; карточки заводить только по прямому слову владельца. Данный план — источник для ручного переноса в Linear.

## Статус на 06.12.2026

### Выполнено (закоммичено в main)

| # | Задача | Метка | Статус | Коммит | Что сделано |
|---|--------|-------|--------|--------|-------------|
| 1 | Установить Graf (Gortex) для индексации кода | iOS | DONE | — | Graf v0.64.12 установлен, проиндексирован iOS-репозиторий: 3422 файла, 37 326 узлов, 148 867 рёбер. Граф держится свежим по fsnotify. |
| 2 | Установить SwiftLint + SwiftFormat для iOS | iOS | DONE | `21d95a75` | SwiftLint 0.65.1, SwiftFormat 0.64.7. Конфиги `.swiftlint.yml`, `.swiftformat` в корне репо. Прогон на `Sources/DesignSystem` — чисто. |
| 3 | Удалить мёртвый код `_enabled()` | iOS | DONE | `d594b62c` | Удалён неиспользуемый `_enabled()` в `Tools/design-system-guard.py` (0 вызовов, 0 тестов). 48 тестов guard PASS. |
| 4 | Унифицировать дубль `daysFromCivil` | iOS | DONE | `3de53ed4` | Удалён приватный дубль в `DateFormats.swift`, вызов → `CalendarDateMath.daysFromCivil`. Тест `testDaysFromCivilСовпадаетСКалендарём` добавлен. `swiftc -parse` чисто. |
| 5 | Унифицировать дубль `daysInMonth` | iOS | DONE | `a58723d1` | Удалён приватный дубль в `DateFormats.swift`, вызов → `CalendarDateMath.daysInMonth`. Тест `testDaysInMonthСовпадаетСКалендарём` добавлен. `swiftc -parse` чисто. |
| 6 | Унифицировать дубли `digit/twoDigits/fourDigits/isLeapYear` | iOS | DONE | `c30ba693` | Удалены 4 приватных дубля из `DateFormats.swift`, вызовы → `CalendarDateMath.*`. Тесты `testIsLeapYearСовпадаетСКалендарём` и `testDigitTwoDigitsFourDigitsСовпадаютСКалендарём` добавлены. `swiftc -parse` чисто. |
| 7 | Перенести `RoleChatAvatar` + `SelectableMessageText` в DesignSystem | iOS | DONE | `7f559114` | Вынесены из `Sources/Features/Roles/RoleChatAvatar.swift` в `Sources/DesignSystem/Components/RoleChatAvatar.swift`. Зависимость только от DesignSystem + Core/Models. |
| 8 | Перенести `ChatSectionState` в Sources/Core | iOS | DONE | `7f559114` | Вынесен из `Sources/Features/Roles/ChatSectionState.swift` в `Sources/Core/ChatSectionState.swift`. Зависимость только от Foundation + Observation. |
| 9 | Заменить `RoleChatRoomLoader` на `ChatV1RoomLoader` | iOS | DONE | `73863983` | В `RouteDestinationView` маршрут `.roleChat` теперь ведёт на `ChatV1RoomLoader` (v1), а не на старый `RoleChatRoomLoader`. |
| 10 | Удалить неиспользуемые файлы старого чата | iOS | DONE | `802d5ccd` | Удалены 13 файлов: `RoleChatListRow`, `RoleChatLiveStore`, `RoleChatFeedWindow`, `RoleChatCreateScreen`, `RoleChatDetailsSheet`, `RoleChatStartView`, `RoleChatQuickActionEditor`, `RoleChatStepLine`, `RoleChatVoiceBubble`, `RoleChatContentsSheet`, `ChatSearchModels`, `ChatStoriesScrollPolicy`, `ChatStoriesHeader`. |
| 11 | Удалить комментарии со ссылками на удалённые файлы из v1 | iOS | DONE | `9e626f1` | Удалены комментарии, ссылающиеся на `RoleChatRoomScreen.swift:…` и другие удалённые файлы, из файлов ChatV1. |

### В работе

| # | Задача | Метка | Статус | Что осталось |
|---|--------|-------|--------|--------------|
| 12 | Остальные клоны (clones) | iOS | IN_PROGRESS | 88 кластеров / 344 пары всего, унифицировано 5. Остальные — в `Tools/` с критическим blast-радиусом (11 тестовых файлов) или похожие методы с разной логикой. Требуют отдельного решения. |
| 13 | Непокрытое тестами (untested) | iOS | IN_PROGRESS | 4213 кандидатов, 3263 uncovered (покрытие ~22.5%). Проверен только топ-4 по fan_in — 3 уже тестируются, 1 приватный, 1 сетевой. Остальные требуют целевого анализа. |
| 14 | Сервер на `.110` — инспекция кодовой базы | сервер | NOT_STARTED | Делегирование агента на `.110` через `delegate_task` с `target.environmentId`. Не клонировать на Мак, не читать по SSH. Анализ: dead_code, clones, untested, sast — по той же схеме, что и iOS. |

### Не начато (бэклог)

| # | Задача | Метка | Примечание |
|---|--------|-------|------------|
| 15 | Перенести `RoleChatsScreen` и `ChatArchiveScreen` в v1 | iOS | Заблокировано хуком `pinned-behavior.txt` (строка `Task.datched` в `RoleChatsScreen`). Нельзя удалить старые файлы без прямого слова владельца на изменение `.githooks/pinned-behavior.txt`. Скопированы в `Sources/Features/ChatV1/`, но оригиналы пока остаются. |
| 16 | Массовый реформат SwiftFormat | iOS | NOT_STARTED | Не делать массово без прямого слова. Только точечно по зонам. |
| 17 | SAST-защита сервера | сервер | NOT_STARTED | После инспекции сервера на `.110`. |

## Метки (для Linear)
- `iOS` — клиентская часть (Mac, Sources/, Tests/, Tools/)
- `сервер` — серверная часть (.110)
- `мёртвый-код` — удаление неиспользуемого
- `дубли` — унификация клонов
- `линтеры` — SwiftLint / SwiftFormat
- `модульность-v1` — изоляция v1 чата от старого

## Ссылки на выполнено
- План осмотра: `docs/2026-12-06-codebase-inspection-plan.md`
- Реестр работ: `AGENT-WORK-SCOPES/2026-12.md` (строки LOCK-CODEBASE-INSPECT-20261206, LOCK-DEADCODE-1-20261206, LOCK-CLONE-1/2/3-20261206, LOCK-UNTESTED-CHECK-20261206, LOCK-SAST-CHECK-20261206, LOCK-LINT-SETUP-20261206, LOCK-CHATV1-MODULARITY-20261206)
- Все коммиты: `21d95a75`, `d594b62c`, `3de53ed4`, `a58723d1`, `c30ba693`, `7f559114`, `802d5ccd`, `9e626f1`, `73863983`

## Ограничения
- XCTest на Маке не прогонялись — Xcode блокируется provisioning профилями на macOS билде. Проверка только `swiftc -parse`.
- Сервер на `.110` не троган — по правилу связанной машины agents must not read via SSH; delegate via `delegate_task`.
- Linear API — не доступен из этой сессии. Файл предназначен для ручного переноса задач в Linear.
