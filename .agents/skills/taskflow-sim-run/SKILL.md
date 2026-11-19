---
name: taskflow-sim-run
description: ЕДИНСТВЕННЫЙ способ работы с TaskFlow iOS в симуляторе — только официальным путём Apple из Xcode (навык `device-interaction`, инструменты mcp__xcode__DeviceInteraction*), сборка — инкрементальная через Xcode, проверка по дереву элементов, а не по скриншотам. Использовать всегда, когда владелец прямо поручил посмотреть в симуляторе («заряжай симулятор», «проверь в симуляторе», «запусти»). Только iPhone Air на iOS 27.0.
---

# TaskFlow в симуляторе — только официальным путём Apple

Владелец 19.11.2026: «почему не пользуешься навыком официальным от Apple,
который работает с Xcode?», «исправь на этот навык». Поэтому:

- **Единственный путь** — навык Apple `device-interaction`
  (`.agents/skills/device-interaction/SKILL.md`, копия из Xcode 27.2) и
  инструменты Xcode MCP `mcp__xcode__DeviceInteraction*`.
- **XcodeBuildMCP (`build_run_sim`, `snapshot_ui`, `tap`, `launch_app_sim`…),
  `mcp__Claude_Code_iOS_Simulator__control`, `xcrun simctl` для запуска и
  тапов, голый `xcodebuild` под симулятор — НЕ использовать.** Владелец дважды
  прерывал работу из-за них.
- Симулятор трогать только по прямому поручению владельца (AGENTS.md проекта).

## Константы

| Что | Значение |
|---|---|
| Устройство | `iPhone Air (27.0)`, UDID `9FF78D89-EE84-4914-AA56-D0A72D1AF43A` |
| Бандл | `com.maksim.taskflow.native` |
| Workspace | `mcp__xcode__XcodeListWorkspaces` → `TaskFlow.xcodeproj` (идентификатор вида `workspace-…`) |
| Маршрут на экран | `TASKFLOW_DEBUG_ROUTE` (`chat`, `task:<id>`, `settings`… — список в `CLAUDE.md`) |

## Порядок — каждый раз

1. Загрузить навык `device-interaction` (Skill) и прочитать его.
2. Загружен любой симулятор, кроме iPhone Air (обычно iPhone 18 Pro) —
   выключить сразу `xcrun simctl shutdown <UDID>` (владелец 19.11.2026: «да
   убей ты этот 18 Pro») и проверить назначение Xcode:
   `XcodeListRunDestinations` → если не `iPhone Air (27.0)`,
   `XcodeSwitchRunDestination`. После `xcodegen generate` Xcode сбрасывает
   назначение — проверять снова перед сборкой.
3. `mcp__xcode__DeviceInteractionStartWorkspaceSession` —
   `deviceIdentifier` = UDID iPhone Air, `workspaceIdentifier`,
   `sessionIdentifier` по-человечески («Chat Static Avatars»). Открывать
   сразу, в начале работы: сессия готовит устройство в фоне.
4. `mcp__xcode__DeviceInteractionInstallAndRun` — собирает (инкрементально,
   через Xcode), ставит и запускает. Нужный экран — через
   `environmentVariables: {"$(inherited)": "", "TASKFLOW_DEBUG_ROUTE": "chat"}`,
   схему не править. Вызывать после каждой правки кода, один раз.
5. Смотреть и нажимать — **субагент** (Agent, `general-purpose`), которому
   велено первым делом загрузить `device-interaction` и работать только
   `mcp__xcode__DeviceInteractionSynthesize` с ключом сессии. Главный агент
   сам не тапает. В задаче субагенту — ключ сессии, что проверить, какие
   цифры вернуть; запрет закрывать сессию, собирать и менять код.
6. Журнал — `mcp__xcode__GetConsoleOutput` (`pattern`, `oslogSeverity`,
   `tailLimit`); отладчик — `mcp__xcode__InvokeDebuggerCommand` (`v`, `p`).
7. В конце — `mcp__xcode__DeviceInteractionEndSession`. Открытая сессия
   нагружает Xcode.

Проверено 19.11.2026: сессия → `InstallAndRun` с маршрутом `chat` →
«Application installed and running»; `Synthesize` отдаёт дерево экрана с
`identifier`, `label` и `hitPoint` у каждого элемента.

## По дереву, не по скриншотам (владелец 19.11.2026)

Владелец: «не скриншотами всю эту херню мерить».

- Пустая команда `Synthesize` = снять экран: дерево (`hierarchyPath`) +
  скриншот. Читать дерево; нажимать только по `hitPoint`. Координаты со
  скриншота — только если нажатие по `hitPoint` не сработало (так в навыке
  Apple).
- Команды: `t x y`, `d x y`, свайп `t x1 y1 f x2 y2 0.3`, `drag`, `mt`,
  `sender keyboard kbd текст`, `b h`, `orientation …` — полностью в навыке Apple.
- Нужного элемента нет в дереве или он без `identifier` — сказать владельцу и
  предложить `.accessibilityIdentifier` (правка кода — по реестру работ).
- Поведение (жест, отправка, нагрузка) — журнал, LLDB и замер процесса
  (`pgrep -f 'TaskFlow.app/TaskFlow'`, `ps -o %cpu=,rss= -p <PID>`), не серия кадров.
- Скриншот владельцу — один, в конце, для оценки вида.

## Сборка — только инкрементальная (владелец 19.11.2026)

Владелец: «постоянная сборка, не пересборка с нуля всех компонентов».

- Собирает только `DeviceInteractionInstallAndRun` — в DerivedData Xcode,
  пересобирая изменённое. Других путей сборки под симулятор нет: второй
  инструмент = второй кэш = сборка с нуля.
- `clean`, удаление DerivedData, «пересобрать на всякий случай» — никогда.
- `xcodegen generate --use-cache` — только если менялся `project.yml` или
  добавлены/удалены/переименованы файлы; лишняя генерация сбрасывает кэш и
  назначение Xcode.
- Одна сборка за раз: перед ней `pgrep -fl 'xcodebuild|xctest|XCTRunner'`.
- Долгая сборка после мелкой правки — признак сброса кэша: остановиться и
  сказать владельцу.

## Документация Apple (прочитано 19.11.2026)

- «Giving external agents access to Xcode»
  (`/documentation/Xcode/giving-external-agents-access-to-xcode`): подключение
  `claude mcp add --transport stdio xcode -- xcrun mcpbridge`, в Xcode →
  Settings → Intelligence включено «Allow external agents to use Xcode tools»,
  проект открыт в Xcode. Поиск — `mcp__xcode__DocumentationSearch` с
  `frameworks: ["Xcode"]`.
- Навыки агента Xcode выгружаются `xcrun agent skills export --output-dir <папка>`
  (там же `xctrace`, `swiftui-specialist` и др.).

## Установка на iPhone владельца — только скриптом

«Поставь на телефон»: `cd ~/Проекты/TaskFlowNativeBuild && ./install-iphone.sh`.
Не `RunProject`/`InstallAndRun` на устройство «iPhone Air (Максим)» — вторая
сборка рядом с Release скрипта, Мак греется вдвое (владелец 12.11.2026). После
установки вернуть назначение Xcode на `iPhone Air (27.0)`.
