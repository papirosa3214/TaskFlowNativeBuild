# 21.11.2026 — команды HTML-панелей в чате v1

## Что сломалось

В active chat `ChatV1ChatScreen` кнопки HTML-панели роли (`TaskFlow.runCommand`)
отвечали «Действия доступны только владельцу в ответе роли». Сервер при этом
видел телефон как `u1` (`role = owner`) и отвечал `200` на
`/api/owner/runtime-status` — дело было не в правах учётки.

Причина: `PanelCommandBridge.receive()` (`Sources/Chat/Output/PanelCommandBridge.swift`)
отклоняет команду до запроса на сервер, если в `ChatHTMLView` не передан флаг
`allowsCommands`. Старый экран передавал `role == .owner && !isSelecting`,
а строка активного чата рисовала `ChatHTMLView(html: html)` — флаг по умолчанию
`false`.

## Что исправлено

- В `UserRole` добавлен метод `allowsPanelCommands(isReadOnlyRoom:)`: владелец
  и не чат только для чтения — то же правило, что у прежнего экрана.
- `ChatV1ChatScreen` передаёт результат в `ChatV1ProjectedMessageRow`.
- `ChatV1MessageRow` передаёт флаг в `ChatHTMLView(allowsCommands:)`; флаг
  вошёл в `Equatable` строки, чтобы смена прав перерисовывала артефакт.
- Правило зафиксировано в `ARCHITECTURE-v1.md` §HTML.

Сервер, схема команды и подтверждение владельца не менялись.

## Проверки

- Host RED → GREEN: `Tools/test_panel_command_permission.swift`, компиляция
  вместе с `Sources/Core/Models/User.swift`; до правки — отсутствие метода,
  после — `PASS panel command permission`.
- `Tools/design-system-guard.py --diff HEAD` — «чисто»;
  `Tools/chat-thin-client-guard.py` — «разбора Markdown на живом пути нет»;
  Swift parse затронутых файлов — без диагностики.
- При установке на iPhone сборка нашла две ошибки в этой правке: лишний `?`
  после `session.currentUser?.role` и порядок аргументов в memberwise-инициаторе
  `ChatV1MessageRow`. Исправлено точечно, Swift parse и хост-тест проходят.
- Кнопку на телефоне оценивает владелец; симулятор и UI-тесты не запускались.
