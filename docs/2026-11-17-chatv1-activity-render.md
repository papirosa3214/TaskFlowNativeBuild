# Чат v1: отрисовка блоков step и thinking (17.11.2026)

Строка реестра: `LOCK-CHATV1-ACTIVITY-RENDER-20261117`.

## Задача

Новый рендерер v1 не показывал типизированные блоки `step` и `thinking`:
`ChatMessageV1RenderBridge.payload(for:)` возвращал `nil`, строка ленты их
не рисовала. Владелец требовал вернуть чтение файлов, команды и размышления
прежним видом, не переделывая композер. Эта работа — только отображение
уже полученных типизированных блоков; серверная публикация — отдельный шаг.

## Документ

`ARCHITECTURE-v1.md` §3: ячейки `step`/`thinking` указывают прежние виды
через `ChatV1ActivityBlockView`; новый абзац «Шаг и размышление на телефоне»;
§3.2 — две строки «рисуется на v1, если блок пришёл». Сначала документ,
потом код.

## Что изменено

| Файл | Что |
| --- | --- |
| `ChatMessageV1RenderBridge.swift` | `Payload.step(title:state:detail:)` и `Payload.thinking(content:collapsed:)`; `payload(for:)` отдаёт нагрузку и сохраняет `block_id`/порядок/статус; `text`/`widget`/`html` не менялись |
| `ChatV1ActivityBlockView.swift` | композиция прежних `RoleLiveStepRow`, `RoleThinkingLiveRow`, `RoleThinkingDoneRow`, `RoleThinkingWindow`; предметные модели собираются на границе отрисовки, в ядро не переносились |
| `ChatV1MessageRow.swift` | случаи `.step`/`.thinking` рисуют композицию; второго рендерера нет |
| `ChatMessageV1RenderBridgeTests.swift` | один новый тест `[step, thinking, text]` — первые два не теряются, порядок сохраняется |

Старую ленту, буферы хода и разбор оград не копировали. `RoleChatRoomScreen`,
композер и сервер не трогались.

## RED → GREEN

| Проверка | RED | GREEN |
| --- | --- | --- |
| `python3 Tools/test_chat_message_v1_render_bridge.py` | 1 падение: `["b-text"]` вместо `["b-step", "b-think", "b-text"]` | 17/17, 0 падений |
| `xcrun swiftc -parse` четырёх Swift-файлов | — | чисто |
| `python3 Tools/design-system-guard.py --paths` двух видов | — | чисто |
| `git diff --check` | — | чисто |
| `xcodegen generate` (новый файл) | — | Created project |

Xcode-сборка, симулятор, UI-тесты и установка не запускались.

## Ограничения

- UI показывает `step`/`thinking` только если типизированный блок уже пришёл.
- Серверная публикация этих блоков и устройство не проверялись; end-to-end
  не заявляется.
- Шторка подробностей шага (`args`/`output`) не подключалась: у блока v1
  этих полей нет, в строке виден `detail`.

## Исправления независимого ревью

Незнакомое состояние закрытого step больше не даёт running: маленькое правило
ChatV1StepPresentation берёт завершение из block.status, сохраняя error.
Правило извлечено с прежней семантикой, новый testClosedStepNeverFallsBackToRunning
дал RED: 5 падений (running вместо done); после исправления тот же стенд GREEN
18/18. Команда `python3 Tools/test_chat_message_v1_render_bridge.py`, логи
родителя `/tmp/chatv1-step-red.log`, `/tmp/chatv1-step-green.log`.
Пустое живое размышление без внешнего hasText guard передаётся прежнему
RoleThinkingLiveRow, который показывает «Думает…». Шаг маппится в старый enum
исчерпывающим switch, без force unwrap.
Стенд раньше печатал GREEN до исполнения тестов (exit code был верный);
теперь надпись зависит от результата. Новая функция включена в реальный
host-стенд. Xcode и устройство для этой правки не запускались.
