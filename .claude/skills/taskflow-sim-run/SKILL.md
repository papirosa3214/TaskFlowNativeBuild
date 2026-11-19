---
name: taskflow-sim-run
description: ЕДИНСТВЕННЫЙ способ работы с TaskFlow iOS в симуляторе — запуск, навигация, проверка экрана по дереву элементов (XcodeBuildMCP snapshot_ui/wait_for_ui/tap), а не по скриншотам. Использовать всегда, когда владелец прямо поручил посмотреть в симуляторе («заряжай симулятор», «проверь в симуляторе», «запусти»). Только iPhone Air на iOS 27.0 — Xcode сам сбрасывает назначение на iPhone 18 Pro, и проверка молча идёт по старой сборке.
---

# Запуск TaskFlow в симуляторе: только iPhone Air (27.0)

Владелец 12.11.2026: «ты опять запускаешь не тот симулятор». Xcode после
`xcodegen` и иногда сам по себе переключает назначение на iPhone 18 Pro. Тогда
`RunProject` ставит свежую сборку туда, а кадры с iPhone Air показывают старую,
и правка «не появляется».

Симулятор трогать только по прямому поручению владельца (CLAUDE.md проекта).

## Константы

| Что | Значение |
|---|---|
| Назначение в Xcode | `iPhone Air (27.0)` |
| UDID | `9FF78D89-EE84-4914-AA56-D0A72D1AF43A` |
| Бандл | `com.maksim.taskflow.native` |
| Workspace | `XcodeListWorkspaces` → путь `TaskFlow.xcodeproj` |

## Порядок — каждый раз

1. `mcp__XcodeBuildMCP__session_show_defaults` — убедиться, что
   `simulatorId` = UDID iPhone Air выше. Назначение Xcode здесь не участвует:
   XcodeBuildMCP собирает прямо на этот UDID.
2. `mcp__XcodeBuildMCP__build_run_sim` с `extraArgs: ["-jobs","2"]` — ОДИН
   раз: собирает, ставит, запускает и сам пишет журнал приложения (путь в
   ответе). Не собирать «на пробу» (владелец 19.11.2026: «опять как-то не так
   сборки делать»). Перезапуск без сборки — `stop_app_sim` + `launch_app_sim`
   (там же `env` для `TASKFLOW_DEBUG_ROUTE`).
3. `mcp__xcode__RunProject` — не использовать: у Xcode свой кэш сборки, а у
   XcodeBuildMCP свой, и чередование = две полные сборки. Если всё же пришлось
   (владелец попросил через Xcode) — сначала `XcodeListRunDestinations` /
   `XcodeSwitchRunDestination` на `iPhone Air (27.0)` (после `xcodegen`
   Xcode сбрасывает назначение на iPhone 18 Pro — проверить ещё раз перед
   сборкой), а хук `.claude/hooks/check_sim_target.py` сверит, куда легла
   сборка.
4. Смотреть и управлять — **по дереву интерфейса, а не по скриншотам**
   (раздел ниже «Работа с экраном»). Не `xcrun simctl` для тапов, не тап по
   координатам, пересчитанным со скриншота.
5. Загружен iPhone 18 Pro (или любой другой, кроме iPhone Air) — выключить
   сразу: `xcrun simctl shutdown <UDID>` (владелец 19.11.2026: «да убей ты этот
   18 Pro»; его поднимает Xcode, когда назначение сбито). И вернуть назначение
   Xcode на `iPhone Air (27.0)` (`XcodeSwitchRunDestination`). Самим другие
   симуляторы не загружать никогда.

## Сборка — только инкрементальная (владелец 19.11.2026)

Владелец: «постоянная сборка, не пересборка с нуля всех компонентов».

- Собирается только изменённое: один постоянный кэш XcodeBuildMCP
  `~/Library/Developer/XcodeBuildMCP/workspaces/TaskFlowNativeBuild-*/DerivedData`
  (проверено 19.11.2026: это НЕ DerivedData Xcode). Поэтому все сборки — только
  через `build_run_sim`/`build_sim`; не задавать `derivedDataPath`, не
  смешивать с `RunProject` и голым `xcodebuild` — у них свой кэш.
- Замер 19.11.2026: `build_run_sim` после недели чужих коммитов — 80 с;
  повторная `build_sim` без правок — 21,6 с и ноль перекомпилированных файлов
  (в журнале только `SwiftEmitModule`). Предупреждения в ответе — повтор из
  кэша, а не признак пересборки.
- `mcp__XcodeBuildMCP__clean`, `clean build`, удаление DerivedData,
  «пересобрать на всякий случай» — никогда.
- `xcodegen generate` — только если менялся `project.yml` или
  добавлены/удалены/переименованы файлы, и с `--use-cache`: лишняя генерация
  сбрасывает кэш и ведёт к полной пересборке (и сбивает назначение, шаг 1).
- Одна сборка за раз: перед ней `pgrep -fl 'xcodebuild|xctest|XCTRunner'`;
  `RunProject` и `build_run_sim` одновременно не запускать.
- Правка в коде → снова та же команда сборки: пересоберутся только
  затронутые файлы. Пересобралось ли лишнее — `rg -c 'SwiftCompile normal'`
  по `buildLogPath` из ответа. Долгая сборка после мелкой правки (минуты вместо десятков
  секунд) — признак сброса кэша: остановиться и сказать владельцу, а не
  запускать ещё раз.
- После сборки сообщать: команду, время, результат, оставшиеся процессы.

## Источник — официальная документация Apple (прочитано 19.11.2026)

- «Giving external agents access to Xcode» (`/documentation/Xcode/giving-external-agents-access-to-xcode`):
  MCP Xcode подключается `claude mcp add --transport stdio xcode -- xcrun mcpbridge`,
  в Xcode → Settings → Intelligence включено «Allow external agents to use Xcode
  tools», проект открыт в Xcode. Поиск по документации — `mcp__xcode__DocumentationSearch`
  с `frameworks: ["Xcode"]`.
- Как работать с симулятором Apple описывает не в статье, а в своём навыке
  агента **`device-interaction`** — он лежит в проекте:
  `.claude/skills/device-interaction/SKILL.md` (копия Apple, обновлять
  `xcrun agent skills export --output-dir <папка>`). Читать его перед работой.
- Суть по Apple: сессия `DeviceInteractionStartWorkspaceSession`/`StartSession`
  → `DeviceInteractionSynthesize` (пустая команда = снять экран; каждый вызов
  отдаёт дерево с `identifier`, `label` и `hitPoint` у каждого элемента) →
  `DeviceInteractionEndSession`. Нажимать только по `hitPoint` из дерева;
  координаты со скриншота — только если нажатие по `hitPoint` не сработало.
  Команды: `t x y`, `d x y`, свайп `t x1 y1 f x2 y2 0.3`, `drag`, `mt`
  (мультитач), `sender keyboard kbd текст`, `b h`, `orientation …`.
  Взаимодействие Apple велит вести СУБАГЕНТОМ, загрузившим `device-interaction`,
  с ключом сессии; главный агент открывает и закрывает сессию.

### Как это сочетается со сборкой (проверено 19.11.2026)

- Собирать — `build_run_sim` XcodeBuildMCP (`-jobs 2`, свой постоянный кэш,
  см. «Сборка»). `DeviceInteractionInstallAndRun` и `RunProject` собирают через
  Xcode в ДРУГОЙ кэш и без `-jobs` — не использовать без слова владельца.
- После `build_run_sim` — `DeviceInteractionStartSession` (без workspace, UDID
  iPhone Air): приложение уже установлено и запущено. Проверено: дерево экрана
  «Статистика» пришло с `identifier`/`hitPoint`, 97 строк.
- Тот же результат даёт и XcodeBuildMCP (`snapshot_ui`/`tap` по `elementRef`,
  раздел ниже) — им удобно, когда субагент не нужен. Оба канала — по дереву;
  скриншотами не мерить.

## Работа с экраном — дерево элементов, не скриншоты (владелец 19.11.2026)

Владелец: «не скриншотами всю эту херню мерить». Единственный штатный способ
смотреть и управлять приложением в симуляторе — это. Скриншот — только один,
в конце, для оценки вида владельцем.

Основной канал — MCP **XcodeBuildMCP** (`.xcodebuildmcp/config.yaml`:
workflows `simulator`, `ui-automation`, `debugging`; симулятор по умолчанию —
iPhone Air, UDID выше). Перед первым вызовом — `session_show_defaults`.

| Задача | Инструмент |
|---|---|
| Сразу нужный экран | запуск с `TASKFLOW_DEBUG_ROUTE` (`task:<id>`, `chat`, `settings`… — список в `CLAUDE.md`) |
| Дождаться экрана | `wait_for_ui` — `predicate: settled` / `exists` по `identifier`/`label`/`role`, `textContains`, `gone` |
| Что на экране | `snapshot_ui` — дерево: роль, подпись, `identifier`, значение, `elementRef`. Повторно — с `sinceScreenHash` (не изменился → короткий ответ) |
| Нажать | `tap(elementRef)`; несколько на одном экране — `batch` (до 100 шагов) |
| Ввод / жесты | `type_text`, `swipe`, `gesture`, `long_press`, `key_press`, `button` |
| Состояние в коде | `debug_attach_sim(bundleId)` → `debug_variables`, `debug_stack`, `debug_lldb_command` (`v`, `p`, не `po`); в конце `debug_detach` |
| Видео анимации/жеста | `record_sim_video` |

Порядок: маршрут → `wait_for_ui settled` (уже возвращает дерево — отдельный
`snapshot_ui` после него не нужен) → проверка по тексту,
значению и наличию элементов → `tap`/`batch` по `elementRef` → после каждого
перехода/прокрутки/листа снова `wait_for_ui` (он и даёт свежее дерево).
`elementRef` после навигации устаревают — не переиспользовать.
`tap` тоже сам возвращает дерево нового экрана; `screenHash` не изменился —
нажатие ничего не открыло.
Список `targets` в ответе обрезан (~64 элемента): нужный элемент искать
`wait_for_ui` с `identifier`/`label`, а не листать дерево.

Запасной канал — Xcode MCP: `DeviceInteractionStartWorkspaceSession` →
`DeviceInteractionInstallAndRun` → `DeviceInteractionSynthesize` (каждое
действие возвращает скриншот И дерево; координаты брать только из дерева),
журнал — `GetConsoleOutput` (`pattern`, `oslogSeverity`), отладчик —
`InvokeDebuggerCommand`. Сессию ОБЯЗАТЕЛЬНО закрыть
`DeviceInteractionEndSession`.

Правила:
- Нужного элемента нет в дереве или он без `identifier` — сказать владельцу и
  предложить `.accessibilityIdentifier` (правка кода — по реестру работ), а не
  мерить пиксели.
- Поведение (жест, отправка, состояние) — журнал и LLDB, не серия кадров.
- `mcp__Claude_Code_iOS_Simulator__control` (tap по координатам) и
  device-инструменты T3 со скриншотами — только чтобы показать владельцу
  панель, не для проверки.
- Не отвечает `snapshot_ui` — проверить `enabledWorkflows` в
  `.xcodebuildmcp/config.yaml` и сказать владельцу; не переходить молча на
  скриншоты.

## Установка на iPhone владельца — только скриптом

Когда владелец просит «поставь на телефон»: `cd ~/Проекты/TaskFlowNativeBuild && ./install-iphone.sh`.
Не запускать `mcp__xcode__RunProject` на устройство «iPhone Air (Максим)» — это
вторая, Debug-сборка рядом с Release скрипта, Мак греется вдвое (владелец
12.11.2026: «с нуля очень сильно грузятся, Мак кипяток»). Скрипт собирает в
постоянную `build_device` и перегенерирует проект только при изменении
`project.yml` (`xcodegen --use-cache`). После установки вернуть назначение
Xcode на `iPhone Air (27.0)`.

## Прокрутка

`swipe` XcodeBuildMCP — медленно (длительность ≥ 0,5 с), затем `wait_for_ui
settled`. Быстрый жест иногда не доходит до приложения (12.11.2026: смещение
не менялось). Не уверен, что жест дошёл, — `NSLog` в обработчик и `log show` по процессу
`TaskFlow`, а не третья попытка на глаз.
