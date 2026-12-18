# Уборка отменённого прототипа чистых тредов — iOS (19.12.2026)

После перевода ChatV1 на единый `/api/threads` и снятия входа в прототип
чистых тредов удалён мёртвый код прототипа.

## Что изменено

- Удалены файлы: `Sources/Features/ChatV1/PureThreadScreen.swift`,
  `Sources/Features/ChatV1/PureThreadsScreen.swift`,
  `Sources/Core/Models/PureThread.swift`,
  `Sources/Core/Networking/APIClient+PureThreads.swift`.
- `Sources/App/Navigation/AppRoute.swift`: убран `case pureThread`, из
  `belongsToChatRoot` — `.pureThread`.
- `Sources/App/Navigation/RouteDestinationView.swift`: убран case `.pureThread`.
- `Sources/Features/Roles/AgentProfileScreen.swift`: «Открыть чат Гермеса»
  снова открывает штатную комнату (`personalRoom` → `.roleChat`), без
  `createPureThread` и `.pureThread`.
- `Sources/Features/ChatV1/ChatV1ContextPanel.swift`: убраны pure-ветки
  (`threadID`, `threadRoleName`, `onThreadSnapshot`, `PureThreadResources`,
  `threadRateWindows`, `showsThreadFiles`, второй init, `threadMaterials`).
  `ChatV1ContextSheet` работает только по `RoleChat` и `ChatComposerControlStore`.
- `Sources/Features/ChatV1/ChatV1ThreadResourcesSheet.swift` и
  `Sources/Features/Projects/ChatFileScreen.swift`: убраны `pureThreadRoleID` и
  pure-ветки файлов.
- `ARCHITECTURE-v1.md`: отмечено удаление файлов прототипа.
- Поиск по `Sources` и `Tests` не находит `PureThread` / `pureThread`.

## Проверки (без сборки и симулятора)

- `xcrun swiftc -parse` по 6 изменённым swift-файлам — все чисто.
- `python3 Tools/design-system-guard.py --diff HEAD` — чисто.
- `git diff --check` — чисто.
- Полная сборка, симулятор, UI-тесты и установка на iPhone не запускались.

## Осталось

- Удалить Buzz-пилот («Закрытый чат», buzz-таблицы на сервере).
- Сервер: перевести внутренние вызовы ролей и тесты на `/api/threads`,
  снять псевдоним `/api/chats`, свести виды чатов к одному.
- Проверка на iPhone — только по отдельному прямому поручению владельца.
