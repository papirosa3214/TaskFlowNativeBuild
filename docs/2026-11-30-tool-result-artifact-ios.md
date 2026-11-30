# Полный вывод инструмента в ленте (MAK-160, iOS)

Дата: 30.11.2026. Ветка: `main`. Замок: `LOCK-TOOL-RESULT-ARTIFACT-20261130`.

## Что было

Сервер ограничивает размер одного результата инструмента. Когда вывод больше
предела, роль получает в контекст сводку, а полный текст сохраняется
артефактом; сводка называет идентификатор (24 hex-символа после слова
«артефакт»). До этой работы владелец в шторке шага видел только сводку — полный
вывод, который раньше был перед глазами, пропадал. Маршрут чтения на сервере
уже был: `GET /api/tool-results/:id?offset=&limit=`, ответ
`{id, tool, operation, chars, offset, text, next_offset}`.

## Что сделано

1. `ARCHITECTURE-v1.md` §4.12 — правило: сводка остаётся в ленте, полный текст
   открывается действием; источник, ограничения, где живёт действие.
2. `Sources/Core/Models/ToolResultArtifact.swift` (новый) — разбор
   идентификатора артефакта из текста шага и склейка кусков
   (`ToolResultArtifactText`: принимается только продолжение — тот же id и
   ожидаемое смещение; смещения только серверные).
3. `Sources/Core/Networking/APIClient+ToolResults.swift` (новый) — кусок вывода
   через существующий `APIClient` (`toolResult(id:offset:limit:)`), второй
   клиент не заводился. Кусок — 20 000 символов при серверном пределе 32 000.
4. `Sources/Core/Networking/APIClient.swift` — у `request` появился
   `caching: Bool = true`; полный вывод запрашивается с `caching: false`,
   потому что в выводе бывают токены, а `ResponseCache` пишет ответы на диск.
   Поведение остальных вызовов не менялось (значение по умолчанию).
5. `Sources/Chat/Output/ToolResultArtifactSheet.swift` (новый) — шторка
   «Полный вывод»: текст куском, счётчик «символы A–B из N», «Показать ещё»
   пока `next_offset != null`, понятная причина вместо кода ответа (`404` /
   `410` → «срок хранения истёк», `403` → «только владельцу»).
6. `Sources/Features/Roles/RoleLiveTurnView.swift` — в шторке шага
   (`RoleLiveDetailSheet`, «Ответ») действие «Полный вывод», видимое только
   если в тексте шага есть идентификатор артефакта. Нет идентификатора — шторка
   шага прежняя, лента не меняется. Через «Действия» сохранённой строки это же
   действие работает и в v1, и в комнате роли.

### Шаг 2: v1-лента (30.11.2026)

Основной чат владельца — v1 (`ChatV1ActivityBlockView`), и там действия не
было: серверный блок шага v1 не нёс ответ инструмента. Сервер исправлен
(`88d5f230`): у завершённого шага появилось поле `output` — первые символы
ответа; у идущего шага поля нет, и так и должно оставаться.

7. `Packages/NewChatCore/Sources/NewChatCore/MessageBlockKindV1.swift` —
   `MessageStepV1.output`, разбор необязательного `output`. Пришедшее не
   строкой считается «вывода нет»: шаг из ленты из-за этого не пропадает.
8. `Sources/Core/Models/ChatMessageV1RenderBridge.swift` — ответ доходит до
   строки v1: `.step(title:state:detail:output:)`.
9. `Sources/Core/Models/ToolResultArtifact.swift` — правило одно:
   `id(output:detail:)` (сначала ответ, затем сводка). Им пользуются и шторка
   комнаты роли, и v1.
10. `Sources/Features/ChatV1/ChatV1ActivityBlockView.swift` — одиночный шаг
    ленты v1: кнопка «Полный вывод» под строкой шага, шторка — тот же
    `ToolResultArtifactSheet`. Идентификатора нет — строка шага прежняя.
11. `Sources/Features/ChatV1/ChatV1ActionsGroupView.swift` — подряд идущие
    шаги ленты v1 открываются плиткой «Действия» и шторкой шага; ответ теперь
    передаётся в `RoleChatLiveStep`, поэтому в этой шторке появляются «Ответ»
    и уже существующая кнопка со своим правилом.

## Проверки

- RED: до появления разбора идентификатора тест не собирается —
  `python3 Tools/test_tool_result_artifact.py --root <копия без модели>`
  → `ОШИБКА: нет файлов для стенда: Sources/Core/Models/ToolResultArtifact.swift`,
  код 2.
- GREEN: `python3 Tools/test_tool_result_artifact.py` → `Executed 11 tests, with
  0 failures` — разбор сводки (в обёртках, в разном регистре), отказ от 23/25
  hex-символов и от текста без ссылки, отсутствие действия для «НЕ сохранён»,
  разбор ответа сервера (`snake_case`, `tool: null`, `next_offset: null`),
  склейка кусков, отказ от повтора и разрыва, границы «символы 1–…».
- Шаг 2: RED — стенд с новыми тестами на прежнем `ToolResultArtifact.swift` не
  собирается (`missing argument for parameter 'in'`); пакетный тест на прежнем
  `MessageBlockKindV1.swift` — `value of type 'MessageStepV1' has no member
  'output'`. GREEN — `Tools/test_tool_result_artifact.py` 15/15 PASS (три
  случая шага: ответ, сводка, ничего), пакетные `MessageBlockV1Tests`
  `testStepCarriesOutputWhenPresent` + `testStepKeepsTitleStateAndDetail`
  PASS, стенд моста `Tools/test_chat_message_v1_render_bridge.py` PASS.
- `python3 Tools/design-system-guard.py --diff HEAD` — чисто,
  `python3 Tools/chat-thin-client-guard.py` — чисто.
- `xcodegen generate` — новые файлы попали в проект (pbxproj в `.gitignore`).
- Сборка схемы `TaskFlow` под симулятор (`xcodebuild build`, инкрементальная,
  `-jobs 2`) — результат в отчёте сессии.

Не запускались: симулятор, установка на iPhone, UI-тесты, полный test suite —
по правилам проекта и по границам поручения.

## Что осталось

- У идущего шага v1 ответа нет по контракту (`output` приходит с закрытием
  блока): во время хода действия «Полный вывод» не будет, оно появляется у
  завершённого шага. Менять это — правка сервера.
- Сборка: первый прогон на `generic/platform=iOS Simulator` упал на линковке
  `libtext_processing_rs.a` (arm64 против x86_64) — к правке отношения не
  имеет; на `iPhone Air` BUILD SUCCEEDED 2 мин 14 с.
- Вид шторки оценивает владелец: проверка логики и сборки приёмкой вида не
  является.
- Пошаговая подсказка (`HintScenarios`) не добавлялась: действие второстепенное,
  появляется только у шага с артефактом и живёт внутри шторки шага, где
  пошаговые подсказки не показываются. Если владелец захочет подсказку на
  шторку — это отдельная правка `Sources/DesignSystem/Hints/HintScenarios.swift`.
