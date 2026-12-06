@AGENTS.md

## Потолок ожидания команды — 3 минуты, стандарт 30 секунд (владелец 30.11.2026)

- Стандартный таймаут любой команды, проверки, запроса — **30 секунд**.
- **Потолок — 3 минуты.** Дольше агент не ждёт ничего.
- Ориентиры: сборка iOS — до 3 минут, сборка и выкладка сервера — до 1 минуты.
- Упёрся в потолок — это **баг**, а не «медленно работает»: останавливать и чинить.
- Таймауты 10–15 минут в командах, скриптах, юнитах и инструкциях запрещены.

## Доставка TaskFlow напрямую в main — решение владельца 05.11.2026

- Pull Request не требуется: не создавать PR и не ждать внешнего ревью. GitHub CI и автослияние остаются отключёнными.
- Штатный путь: актуализировать main → исключительно точечные локальные проверки изменённой логики и файлов → отдельный коммит только своих изменений → прямой push main в GitHub. Коммит прямо в main разрешён. Если работа велась в отдельной ветке/worktree, агент сам локально сливает её в main и пушит main, без PR.
- Публикация и локальное слияние — часть уже порученной работы: владелец не нажимает Merge и не даёт повторное разрешение. Конфликт разрешить с сохранением обеих правок; без force-push и потери чужой работы.
- Только точечные локальные проверки. Полные и глобальные тестовые прогоны, весь test suite, общий регрессионный прогон и тесты несвязанных модулей запрещены. Сервер: явные файлы тестов и --maxWorkers=4. Общий typecheck/сборка не подменяет точечную проверку; штатная сборка сервера при выкладке — отдельный шаг доставки.
- Новая логика — целевой RED → GREEN. Документация и косметика — diff и относящиеся к правке статические проверки, без придуманных тестов. Симулятор, UI-тесты и установка на iPhone — только по отдельному прямому поручению.
- Не коммитить чужие изменения и не использовать git add -A/git commit -a в общем грязном дереве. Основное дерево .110 оставлять на main; изоляция worktree разрешена, но не создаёт обязанности открывать PR.
- Сервер после push: проверить доставку. Перед перезапуском — пустая очередь ролей/чатов и резервная копия БД; затем штатная сборка, health и затронутый API. Push в GitHub ещё не доказывает выкладку.
- Отчёт: SHA опубликованного main, что точечно проверено, что выложено/установлено и что осталось. Удалять только свои уже влитые ветки/worktree. Точечные подсказки при работе/ошибках инструментов сохранять; замена постоянного промпта не является поручением отключать их.

## Список дел — в Obsidian (владелец 19.11.2026)

Владелец: «обсуждаем-обсуждаем, а дела не делаются — ведите список, чтобы было видно, что выполняется, а о чём поговорили и забыли».

- Главная заметка — в хранилище Obsidian **на .110**: `~/Проекты/Хранилище/Список дел/TaskFlow — список дел.md` (корень хранилища, папка «Список дел» — общая для всех проектов) (владелец читает с телефона). С Mac — по ssh `maksim`.
- Статусы: ✅ сделано · 🔄 в работе · ⏳ решено, не начато · 🅿️ отложено владельцем. Каждый пункт — ссылка `[[Дела/…]]` на свою заметку в соседней папке `Дела/`: что хотели, почему, как делать, откуда решение.
- В начале работы — прочитать список. Новое решение владельца → сразу ⏳ с заметкой. Запустил работу → 🔄. Коммит и проверка → ✅ с SHA. Обновлять после каждого шага, не в конце.
- Новую идею владельца сверять с правилом «цель этапа — рабочий минимум» и прямо говорить ему, если она ему противоречит; без его «да» не начинать.

## Тонкий клиент без нагрева — правило владельца 13.11.2026 (не менять)

Владелец: «зафиксируй это чётко в правилах, чтобы никогда в жизни по-другому не стали делать».
Причина: раньше разбор ответов на телефоне сажал батарею и грел телефон.

- **Разметку текста готовит сервер, телефон только рисует.** Таблицы, виджеты, служебный блок ответа
  (JSON v1), строка `БЫСТРО:` → кнопки — всё разбирает сервер. На телефоне свой разбор Markdown/конверта/
  быстрых ответов НЕ писать — ни «временно», ни «как запасной вариант». Касается и чатов ролей, и сессий.
- **Интерактив (```html: HTML/CSS/JS, React через CDN) исполняет телефон** в песочнице `ChatHTMLView`.
- **Живой ход — без лишней работы:** сервер шлёт разметку не на каждый кусок, а по концу абзаца и не чаще
  раза в 300 мс; хвост — в `message_end` (сессии: `server/src/runtime/ownerSessionEvents.ts`). Телефон
  разметку не пересчитывает, а берёт из реестра `ChatLiveBlockRegistry`.
- **Ход печатается один раз:** напечатанный живой ход не подменяется итоговым ответом.
- **В ChatV1 разметка живого хода приходит готовой:** поле `text_blocks` текстового блока v1 (сервер —
  `src/runtime/chatV1Live.ts`, не чаще раза в 300 мс, хвост в `block.complete`) → `ChatMessageV1RenderRow.serverBlocks`
  → `RoleReplyMarkdown(serverBlocks:)`; на телефоне `MarkdownParser` в `Sources/Features/ChatV1/**` запрещён, сторож —
  `python3 Tools/chat-thin-client-guard.py` (он же внутри сторожа дизайн-системы и шага сборки).
- Отменить что-то из этого — только прямым словом владельца и строкой
  `Отмена решения владельца: …` в коммите.

## Потоки чатов: сессии и роли — раздельно (владелец 14.11.2026)

Правило короткое, карта и подробности — в одном месте; здесь только указатель,
второй редакции не заводить.

- Новая сессия (`Sources/Features/Sessions/`) и комната роли
  (`Sources/Features/Roles/`) — разные потоки: разные транспорты, состояние,
  хранение. Решения одной стороны можно брать за образец и копировать, но
  **потоки не объединять** — ни общими рефакторингами, ни переносом состояния,
  ни заменой копии вида на общий компонент — без отдельного решения владельца.
- Карта путей событий, состояния, живого ответа, разметки, остановки,
  восстановления и всех общих компонентов с ценой их правки —
  `ARCHITECTURE.md` §«Потоки чатов: сессии и роли (14.11.2026)». Читать до
  первой правки любой из сторон.
- Разбор ответа остаётся на сервере — раздел выше, не переписывать его здесь.

# Нативный клиент TaskFlow (iOS, SwiftUI)

## Проверки: только логика, симулятор не трогать

> **Работа в симуляторе — только навыком `taskflow-sim-run`** (`.claude/skills/taskflow-sim-run/SKILL.md`, копия для Codex — `.agents/skills/`): официальный путь Apple из Xcode — навык `device-interaction` и инструменты `mcp__xcode__DeviceInteraction*` (сессия → `DeviceInteractionInstallAndRun` → субагент с `DeviceInteractionSynthesize` по `hitPoint` из дерева → `DeviceInteractionEndSession`). XcodeBuildMCP, `simctl`-тапы и скриншоты для проверки не использовать. Сборка — только инкрементальная, без clean. Владелец 19.11.2026. Разрешение на симулятор по-прежнему даёт только прямое поручение.

**Прямое указание Максима от 25.10.2026. Действует для всех агентов и заменяет прежнее требование кадра в симуляторе.**

- Из обязательного цикла исключены сборка под симулятор, его запуск/открытие, установка и запуск приложения в нём, UI-навигация, скриншоты, видео, визуальные проверки и UI-тесты.
- Не трогать симулятор по своей инициативе, включая запуск unit-тестов через iOS Simulator. Общее поручение «сделай», «исправь», «проверь» и требования навыков разрешением не являются. Только отдельное прямое поручение владельца на конкретную проверку позволяет использовать симулятор.
- По умолчанию проверять только логику: целевые unit-тесты без симулятора и подходящие статические проверки. Для исправлений логики сохраняется требование RED → GREEN. Если существующий тест требует симулятор, назвать ограничение; не запускать его автоматически и не считать пройденным.
- Для декоративных правок не придумывать тесты, проверяющие текст исходника. Просмотреть diff; сторож дизайн-системы выполнять при изменении Sources по правилам проекта.
- Прохождение проверки логики или сборки не означает, что интерфейс понравился владельцу. Внешний вид оценивает владелец; без его оценки не заявлять визуальную приёмку.
- Не писать, не менять и не запускать UI-тесты без отдельного явного согласия на конкретный тест. Установка на iPhone — только по отдельному поручению и не разрешает UI-тесты.

## Git — прямой push main (владелец, 05.11.2026)

Полный порядок — AGENT-CYCLE.md. PR и CI не нужны.

- Сервер: актуализировать github/main, коммитить только свои файлы в main (или локально слить свою ветку) и напрямую пушить github main. Основное дерево .110 оставить на main; чужие изменения сохранить.
- iOS: актуализировать origin/main, коммитить только свои файлы в main (или локально слить свою ветку), напрямую пушить origin main и обновить зеркало github main.
- Только точечные локальные проверки. Полные и глобальные тестовые прогоны запрещены. Для документации — diff; не запускать тесты ради изменения текста инструкции.
- Публикация — часть порученной работы, дополнительное разрешение не требуется. В отчёте SHA опубликованного main и фактическая доставка. Точечные подсказки при работе инструментов сохранять.

## Сборка iOS — не перегревать мак (владелец 12.11.2026)

Действует для всех агентов. Владелец: «не убивать мой ноутбук».

1. Не более одной сборки Xcode одновременно.
2. Чистой сборки (`clean build`), удаления DerivedData и принудительной пересборки не бывает никогда (владелец 13.11.2026) — только инкрементальная сборка. Обёртка `~/bin/xcodebuild` отклоняет `clean` без обхода.
3. Один каталог DerivedData на одну конфигурацию (`build_device` — установка на iPhone).
4. Параллелизм компиляции — `-jobs 4` (прямое поручение владельца 03.12.2026 использовать четыре ядра; заменяет прежние два задания).
5. Симулятор, UI-тесты, параллельные тестовые раннеры — только с разрешения.
6. Новую сборку не запускать, пока предыдущая не закончилась.
7. Перед сборкой проверять активные процессы: `pgrep -fl 'xcodebuild|xctest|XCTRunner'`.
8. По умолчанию — только инкрементальная сборка для проверки компиляции.

Тяжелее (симулятор, предпросмотры Xcode, установка на iPhone, полная сборка) — сначала объяснить причину и спросить разрешение. Инструменты Xcode MCP `BuildProject` / `RunProject` / `RenderPreview` не дают задать `-jobs` — без разрешения не использовать.
После сборки сообщать: команду, продолжительность, результат и оставшиеся активные процессы.
`install-iphone.sh` сам отказывается собирать, если уже идёт `xcodebuild` или тесты, и собирает с `-jobs 4`. Обёртка `~/bin/xcodebuild` также ограничивает сборку четырьмя заданиями.

## Тесты сервера на .110 — не класть машину (владелец, 27.10.2026)

Полный `npx vitest run` сервера без ограничения 27.10.2026 занял ~23 ядра из 28 на .110 и оставил живые сервисы и роли без процессора. Поэтому:

- по умолчанию — только целевые файлы тестов, относящиеся к правке;
- Только точечные тесты с явным списком файлов и `--maxWorkers=4`. Полные и глобальные тестовые прогоны запрещены.

Подробно — раздел «Тесты сервера — не класть .110» в `INDEX.md` серверного репозитория.

> **Весь цикл задачи — `AGENT-CYCLE.md`:** где что лежит, как работать с
> мака и с .110 по ssh, сборка, симулятор, проверка, коммит, установка на
> iPhone. Читать до первой правки.

> **Перед первой правкой кода — реестр работ.** Указатель — `AGENT-WORK-SCOPES.md`
> в корне, строки — в активном файле месяца `AGENT-WORK-SCOPES/<месяц>.md`.
> По умолчанию
> весь исходный код заморожен: менять можно только файлы, перечисленные в
> строке со статусом `IN_PROGRESS`. Взялся за работу — заведи строку (что
> чиним, какие файлы разрешены, как проверим), закончил — переведи в `REVIEW`
> и опиши сделанное; всё, что сделано сверх поставленной задачи, назови
> отдельно.
>
> Ссылка появилась здесь 09.09.2026: реестр существовал с самого начала, но
> `CLAUDE.md` о нём молчал, и целая сессия прошла мимо — с правками файлов
> сверх того, о чём просил владелец. То же правило для остальных агентов —
> в `AGENTS.md`. Напоминание при старте сессии кладёт хук
> `.claude/hooks/session_start_notice.sh`.
>
> **И главное правило поверх реестра:** не менять ничего сверх того, о чём
> попросил владелец. Увидел смежную проблему — скажи и дождись ответа, а не
> переделывай молча.

> **Это единственный исходник iOS-клиента.** Каталог на `.110`
> (`~/Проекты/New-Todoist/native`) удалён 08.09.2026 вместе с
> `scripts/sync-build.sh`: тот делал `rsync --delete` с .110 сюда и стирал
> работу, сделанную на маке. Ничего сюда извне не заливать — код переносится
> только через git (remotes: `origin`/`github` — GitHub
> `papirosa3214/TaskFlowNativeBuild`, `gitea` — Gitea `maksim/taskflow-native-ios`).
>
> Запрет держит хук `.claude/hooks/guard-no-remote-sync.sh`: `sync-build`
> и `rsync`/`scp` в этот каталог отклоняются до выполнения.

Сборка (xcodegen генерирует `.xcodeproj` из `project.yml`, он в `.gitignore`):

```bash
cd "$HOME/Проекты/TaskFlowNativeBuild" && xcodegen generate && xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone Air,OS=27.0' -derivedDataPath build_sim build
```
- **Ассеты обязаны быть в `sources` в `project.yml`** — ключа `resources`
  у таргета в xcodegen нет. Каталог, положенный не туда, молча не попадает
  в бандл (так пропадал `Assets.car` и вместе с ним альтернативные значки).
- **Шапки экранов — системные, свои не рисуем.** Модификатор
  `.tfNativeHeader(_:displayMode:)` из
  `Sources/DesignSystem/Components/TFNativeHeader.swift`: внутри только
  `navigationTitle` + `toolbarTitleDisplayMode`. Фон и блюр не задаём —
  на нашем deploymentTarget систему рисует сама (scroll edge effect).
  Мягкий верхний край — `.tfSoftTopScrollEdge()`.
  Самодельные `TFScreenHeader`, `FrostedGlass`, `SettingsHeaderChrome`,
  `DirectoryCompactHeader` заменены и лежат в `archive/design-system-2026-09-11`
  (правка 22.09.2026: до неё здесь был предписан `TFScreenHeader`, удалённый
  ещё 11.09 — по этому указанию сессии искали несуществующий файл).
- **Экран логина в симуляторе — не преграда, токен не нужен.** В домашней сети
  приложение входит само: при старте без токена `SessionStore.bootstrap()`
  зовёт `tryLanLogin()` (`POST /auth/lan`) и кладёт полученный токен в
  Keychain; дальше он там и лежит. Запуск:
  `xcrun simctl launch <udid> com.maksim.taskflow.native`. Пустое значение `TASKFLOW_DEBUG_TOKEN` игнорируется.
  Ключа `TASKFLOW_AGENT_TOKEN` в vault больше НЕТ — снят намеренно (контур
  TaskFlow закрыт): не искать, не выпускать заново, другим токеном не
  подменять. Переменная `TASKFLOW_DEBUG_TOKEN` в коде осталась (блок
  `#if DEBUG`), но пользоваться ею — только если владелец сам дал токен.
  Бандл — `com.maksim.taskflow.native`, не `com.taskflow.native`.
  `TASKFLOW_DEBUG_ROUTE` открывает нужный экран сразу при старте
  (`overview`, `settings`, `notes`, `projects`, `notifications`, `chat`, `today`,
  `upcoming`, `noteeditor:<id>`, `task:<id>`, `expand`, `quickadd`), без написания UI-теста.
  Проверено 07.10.2026: XCUITest на iPhone 17 Pro Simulator без токена, маршрут
  `task:<id>` — карточка открылась с живыми данными, экрана входа не было.
  (До этой правки здесь был рецепт с `vault-get.py --raw TASKFLOW_AGENT_TOKEN`:
  ключа нет, команда возвращала ошибку вместо токена.)
- **Проверки по умолчанию — только логика без симулятора.** Внешний вид принимает владелец; отдельная проверка интерфейса возможна только по его прямому поручению (AGENT-CYCLE.md).
- **Жест/UI-баг не поддаётся со второй попытки на глаз — сразу `NSLog` в
  подозрительное место**, не гонять третью-пятую попытку вслепую по
  скриншотам/синтетическим свайпам. `print()` не долетает ни до `simctl
  launch --stdout`, ни до `log show` — только `NSLog`. Читать так:
  `xcrun simctl spawn <device-udid> log show --last Nm --predicate 'process == "TaskFlow"' --style compact`.
  Пример 07.09.2026: `PlannerHoursView.swift` — драг не давал заблокировать
  скролл; один `NSLog` в `handleUIGestureRecognizerAction` показал, что
  `recognizer.view` у `UIGestureRecognizerRepresentable` — это хостинг-view
  ВСЕГО экрана, а не вьюха карточки, и настоящий `UIScrollView` от SwiftUI
  `ScrollView` — его ПОТОМОК, а не предок, поэтому поиск вверх по
  `.superview` всегда возвращал `nil`. Без лога это гадание заняло бы ещё
  десяток кругов.
- **Только при отдельном прямом поручении использовать симулятор: iPhone Air на iOS 27.0** — как телефон владельца (iPhone
  Air, iOS 27; Xcode видит его подключённым). Он же открыт в панели
  десктопного приложения. Другие симуляторы не загружать и другие модели и
  версии iOS не брать: владелец 07.10.2026 обнаружил три загруженных
  симулятора и проверку на iPhone 17 Pro с iOS 26.5 — «видит прекрасно, какой
  телефон подключён, и симулятор берёт специально не тот». Не загружать и не выключать симуляторы без отдельного поручения.
- **При отдельно порученной проверке и нескольких booted-симуляторах — указывать `device`/UDID явно.**
  `launch` без явного устройства молча берёт первый booted, который может
  быть не тем, за которым наблюдает владелец — путаница «я ничего не менял,
  а фикс не появился» именно отсюда.

## Страж решений владельца (владелец 11.11.2026)

- Хук `.githooks/commit-msg` (подключён в git-настройке путём к хукам) отклоняет коммит, если пропало закреплённое поведение из `.githooks/pinned-behavior.txt` (стекло и затухание чата сверху и снизу, оптимизации ленты) или удалены строки с пометкой «владелец».
- Отменять решение владельца можно только по его прямому слову и со строкой в сообщении коммита: `Отмена решения владельца: <что и с чьих слов>`.
- Обходить хук и менять путь к хукам запрещено; править список закреплённого — только по слову владельца.

<!-- gortex:communities:start -->
## Codebase Overview (generated by Gortex)

- **Languages:** swift (primary), , bash, gitignore, html, image, javascript, json, markdown, mcp_config, py, python, text, toml, yaml
- **Entry points:** `.codex/hooks/guard_no_remote_sync.py`, `Tools/chat-thin-client-guard.py`, `Tools/design-system-guard.py`, `Tools/scopes_digest.py`, `Tools/scopes_split.py`, `Tools/test_chat_message_v1_render_bridge.py`, `Tools/test_chat_tab_bar.py`, `Tools/test_chat_v1_history_loading.py`, `Tools/test_chat_v1_live_store.py`, `Tools/test_chatv1_attachments.py`, `Tools/test_chatv1_blocks_tail.py`, `Tools/test_chatv1_checklist.py`, `Tools/test_chatv1_feed_projection.py`, `Tools/test_chatv1_feed_window.py`, `Tools/test_chatv1_message_author.py`, `Tools/test_chatv1_room_session_actions.py`, `Tools/test_chatv1_saved_details.py`, `Tools/test_horizontal_swipe.py`, `Tools/test_markdown_markup_key.py`, `Tools/test_markdown_streaming.py`, `Tools/test_pairing_link.py`, `Tools/test_swipe_navigation.py`, `Tools/test_table_fingerprint.py`, `Tools/test_tool_result_artifact.py`, `Tools/test_xai_routable.py`
- **Most-referenced symbols:** `TFSpacing` (1467 usages), `Data` (652 usages), `request` (309 usages), `APIClient` (251 usages), `NoteBlock` (215 usages), `HintAnchorID` (215 usages), `JSONValue` (183 usages), `RichRun` (169 usages), `LocalStore` (160 usages), `Section` (151 usages)
- **Graph size:** 37338 nodes, 148867 edges
- **Breakdown:** 27 builtins, 158 constants, 1453 docs, 15492 fields, 3422 files, 332 functions, 2004 images, 595 imports, 7 interfaces, 6283 methods, 26 modules, 219 params, 3 resources, 2 strings, 2386 types, 4929 variables

## MANDATORY: Use Gortex MCP tools instead of Read/Grep/Glob

Gortex is running as an MCP server. You **MUST** prefer graph queries over file reads on every task in this repo — `search_symbols`, `find_usages`, `get_symbol_source`, `get_editing_context`, `smart_context`, `edit_symbol` / `edit_file` / `rename_symbol` / `batch_edit`. Hook posture is configurable; follow every Gortex hook instruction even when `Read` / `Grep` / `Glob` remain callable. The full per-tool catalog loads via `tools/list` — not restated here.

### Calibration: the graph narrows scope, source confirms behavior

The mandate above stands — but graph queries *narrow scope*, they do not *replace reading the implementation*. The graph tells you **where** the logic lives and **what** connects to it; the source tells you **how** it behaves. For the symbol you are about to change or depend on, read its full body with `get_symbol_source` — do not act on a one-line summary alone.

Be especially deliberate with **behavior-critical code** — database migrations, retry / fallback / error-recovery paths, compatibility shims, concurrency-sensitive sections, and the tests that pin them. For these, call `get_symbol_source` and read the real implementation; never pass `compress_bodies:true`, which elides exactly the branches that carry the risk. Reserve compressed bodies and graph summaries for breadth (surveying many symbols); use full source for the few you are about to commit to.

## Required workflow (every task on this repo)

These are not suggestions — run each step at the trigger.

1. Confirm the daemon is up with `index_health` (cheap liveness + scope). Call `graph_stats` only when you actually need node/edge counts or `per_repo` orientation — it returns a large payload and can block during warmup.
2. If `total_nodes` is 0, **call** `index_repository` with `"."` before anything else.
3. In multi-repo mode, **call** `get_active_project` to check scope; use `set_active_project` to switch.
4. Open a non-trivial task with `smart_context` for orientation. For a single known symbol or file, go straight to `search_symbols` / `get_symbol_source` — don't front-load `smart_context` before every read.
5. Before editing a file, **call** `get_editing_context` on it first.
6. Before changing any function signature, **call** `verify_change` to catch broken callers and interface implementors (cross-repo).
7. For any refactor, **call** `get_edit_plan` then `batch_edit` to apply atomically.
8. Verify with the project's real build/test. Reserve `check_guards` for guard-relevant changes and `get_test_targets` to find the tests covering a substantive change — not mechanically after every edit.

<!-- gortex:communities:end -->
