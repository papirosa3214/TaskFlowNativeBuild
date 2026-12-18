# Единый API чата `/api/threads` — iOS (18.12.2026)

Решение владельца 18.12.2026: на сервере остаётся один обычный чат и один
контракт API — `/api/threads`; прототип «чистых тредов» и Buzz отменены,
единственный UI чата — ChatV1.

## Что изменено

- `Sources/Core/Networking/APIClient+RoleChats.swift` (50 путей),
  `APIClient+ChatThreadResources.swift`, `APIClient+ComposerStatus.swift`,
  `APIClient+MemoryBanks.swift`, `APIClient+LocalSync.swift`,
  `Sources/Core/ChatLiveActivityService.swift`,
  `Sources/Chat/Composer/ChatWorkspaceChoice.swift`,
  `Sources/Chat/Composer/ChatModelChoice.swift`,
  `Sources/Chat/Panels/ChatChildAssignments.swift`,
  `Sources/Chat/Output/ChatWorkPlanStrip.swift`,
  `Sources/Features/ChatV1/ChatV1ChatScreen.swift`:
  строки `"/chats` заменены на `"/threads`. Тем самым ChatV1 (композер,
  вложения, секреты, вопросы, контекст, цели и планы, live-activity,
  память, рабочая папка, дочерние сессии, форки, сжатие) ходит на
  `/api/threads/...`. Оставшийся `/chats/attachments` — в мёртвом
  `APIClient+PureThreads.swift` (прототип).
- `Sources/Features/ChatV1/RoleChatsScreen.swift`: восстановлена версия до
  переключения на прототип (`8b889949f~1`). Убраны `pureThreads`,
  `showsPureThreads`, `pureThreadRows`, `loadPureThreads`, `startPureThread`;
  «Новый чат», «+» у Помощника и «Новая сессия» снова открывают штатный
  ChatV1.
- `Sources/Features/Roles/RoleCoordinationCard.swift`: откат `a3a1240cd`,
  «Открыть сессию» снова `openRoute?(.roleChat(id: child))`.
- `ARCHITECTURE-v1.md`: раздел «Единый API чата — `/api/threads` (18.12.2026)».
- `AGENT-WORK-SCOPES/2026-12.md`: строка
  `LOCK-UNIFIED-THREADS-IOS-20261218`; строка
  `LOCK-MAK420-CHATV1-PARITY-20261218` переведена в REVIEW с пометкой
  «ОТМЕНЕНО владельцем 18.12.2026».

## Проверки (без сборки, без симулятора)

- `xcrun swiftc -parse` по 13 изменённым swift-файлам — все 13 чисто.
- `python3 Tools/design-system-guard.py --diff HEAD` — «Сторож дизайн-системы: чисто».
- `git diff --check` по своим файлам — чисто.
- Полная сборка, симулятор, UI-тесты и установка на iPhone не запускались
  (нужно отдельное прямое поручение владельца).

## Осталось

- Удалить мёртвый прототип чистых тредов (`PureThreadScreen.swift`,
  `PureThreadsScreen.swift`, `APIClient+PureThreads.swift`, `PureThread.swift`,
  `AppRoute.pureThread`/RouteDestinationView case, pureThread-параметры
  `ChatV1ContextPanel`, `ChatV1ThreadResourcesSheet`, `ChatFileScreen`).
- Удалить Buzz-пилот (`BuzzPrivateChatClient`, «Закрытый чат», buzz-таблицы).
- Сервер: перевести внутренние вызовы ролей и 70 тестов на `/api/threads`,
  снять псевдоним `/api/chats`, свести виды чатов к одному.
- Проверка на iPhone — только по отдельному прямому поручению владельца.
