# Chat V1 Composer and Thread Menu Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development or executing-plans, task by task.

**Goal:** Реализовать согласованный композер, контекст, меню и Fork для чатов ролей.
**Architecture:** iOS отображает серверные метрики и ресурсы, существующая БД остаётся единственным источником ленты. Новый вид общего композера включается только из Chat V1. Новые серверные операции читают авторизованный чат и не создают собственную модель контекста.
**Tech Stack:** SwiftUI, Foundation host tests, TypeScript/Vitest, существующий TaskFlow API, векторные ресурсы Lucide.
**Spec:** docs/2026-12-03-chatv1-composer-menu-design.md (согласован с уточнениями).

## Global Constraints

- Без сборки/симулятора/установки по своей инициативе; только явные тестовые файлы, сервер maxWorkers=4.
- Только свои изменения и прямой main по правилам владельца; сохранить чужие изменения. Сервер — изолированный detached worktree, публикация после проверки, штатная автовыкладка.
- Живой звонок только Помощнику; диктовка оставляет текст в черновике; клавиатура исключает выбор звонка.
- Порог компактизации приходит с сервера; отсутствие данных не превращается в 0 или 85%.
- Коллеги — входящие/исходящие инструментальные обращения, не состав участников. Зазор пилюли и ввода минус1pt.

## Review Focus

1. Долгое нажатие не запускает обычный тап или микрофон; отпускание снаружи отменяет выбор.
2. Открытие клавиатуры во время выбора исключает звонок.
3. Новый тред и новая сессия старого треда — разные серверные действия; Fork не наследует будущие сообщения.
4. Файлы и обращения других чатов не раскрываются; путь не выходит за разрешённое рабочее пространство.
5. Контекст не выдаёт старый замер или оценочный состав за точные данные.

### Task 1: Серверные метрики и ресурсы треда

**Files:** server/src/runtime/chatContextUsage.ts, существующие contextBudget/observability helpers (чтение), отдельный модуль routes/chatThreadResources.ts; явные целевые tests.
**Consumes:** авторизованный chat_id, role_id; существующие события межролевого общения, workspace resolver и attachments.
**Produces:** context.compaction с подтверждёнными highTokens/lowTokens/safeInputTokens и status; GET /chats/:id/thread-resources (subagents, colleagues, attachments, artifacts), GET /chats/:id/files?path= (безопасный listing).

- [ ] Написать RED: реальные/неизвестные пороги; cross-chat/owner isolation; коллеги из обращений, не chat_members; файлы traversal и отсутствие workspace.
- [ ] Минимально реализовать контракт, повторно использовать существующие источники; не угадывать пороги.
- [ ] GREEN только явных файлов; diff/review; отдельный коммит, родителю передать SHA и контракты до публикации.

### Task 2: Верхнее меню, ресурсы и Fork

**Files:** новые ChatV1ThreadMenu.swift, ChatV1ThreadResourcesSheet.swift, APIClient+ChatThreadResources.swift, ChatThreadResources.swift, ChatV1ThreadActions.swift; существующие APIClient+RoleChats.swift и ChatV1MessageTextActions.swift, тесты actions/Fork.
**Consumes:** RoleChat, ChatV1ComposerSession, Binding<RoleChatWorkMode>, callbacks refresh/open; Task1 contract; TFActionIcon(name:String).
**Produces:** модификатор верхнего меню и callback Fork от строки, без редактирования ChatV1ChatScreen/ChatV1MessageRow (сборку проводит родитель).

- [ ] RED→GREEN действий с блокировкой повторного запроса и различением new thread/new session/Fork.
- [ ] Меню настроек, pin через прежний chats.pinned, rename/copy/archive, subagents/colleagues/files/materials; настоящие API и переходы без заглушек.
- [ ] Fork через inherited серверный режим; контекстное действие только сохранённой строки.
- [ ] Swift parse, относящиеся host tests, diff и review, без сборки.

### Task 3: Кнопки композера и контекст

**Files:** ChatVoiceComposer.swift (opt-in), новые ChatComposerGesture.swift/ChatComposerRoleControls.swift, ChatV1ContextPanel.swift; ChatV1ChatScreen.swift, ChatV1MessageRow.swift, ChatComposerControls.swift; host gesture tests.

- [ ] RED→GREEN: tap/hold/drag/cancel, keyboard/availability, отсутствие ложных 0% и порогов.
- [ ] Плюс с монохромным кольцом, тап вложений, удержание medium sheet. Контекстная полоса с реальными границами и составом; существующие session actions.
- [ ] Микрофон с выбором вверх, прежняя диктовка; доступные VoiceOver действия; старые сессии без opt-in сохраняются.
- [ ] Подключить Task2 в экран/строку; уменьшить конкретный gap между пилюлей и вводом на1pt.

### Task 4: Иконки и инструкция

**Files:** TFActionIcon.swift, оригинальные Lucide в Resources/Assets.xcassets, лицензия/source manifest, AGENT-CYCLE.md.

- [ ] Забрать оригинальные SVG из официального источника с фиксацией версии; включить как нативные SVG assets (как существующие TabIcon assets); сохранить лицензию. Проверить SVG/asset metadata.
- [ ] Закрепить Lucide как единый источник новых универсальных иконок; системные контролы Apple и брендовые логотипы сохраняют свои источники.

### Task 5: Интеграция и сдача

- [ ] Только целевые тесты, Swift parse/guards и независимое ревью; исправления существенных замечаний RED→GREEN.
- [ ] Обновить архитектуру, подсказки, согласованный проект/отчёт и scope digest. Зафиксировать отсутствие проверки на устройстве.
- [ ] Коммитить только свои файлы; серверный результат слить/опубликовать по правилам main, дождаться штатной доставки/health; iOS push main и зеркало. Без установки.
