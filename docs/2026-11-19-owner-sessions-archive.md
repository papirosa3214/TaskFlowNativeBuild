# Функция «новая сессия» убрана в архив (19.11.2026)

Решение владельца 19.11.2026: «сессию полностью всё в архив». Функция
«новая сессия» (owner sessions) убрана из приложения и с сервера целиком,
вместе со всем, что жило только ради неё, включая папки-проекты чатов.

## Что ушло в архив

iOS → `~/Проекты/Архив/Новая-сессия-2026-11-19/ios/` (те же пути):

- `Sources/Features/Sessions/**` — экран сессии, живой ход, значки, список
  задач сессии, движок (`SessionViewModel`, `SessionAPIClient`,
  `SessionRealtimeClient`, `TaskFlowSessionToken`);
- `Packages/NewChatCore/Sources/NewChatCore/Session*.swift` — `SessionCommands`,
  `SessionEventWindow`, `SessionModels`, `SessionReconnectReplay`,
  `SessionReducer`, `SessionSnapshotGate` и их тесты;
- `Tests/SessionConnectionHistoryTests.swift`, `SessionLiveBlocksRenderTests`,
  `SessionLiveTurnTests`, `SessionTodosTests`, `ChatLiveBlockScopeTests`;
- `Tools/test_session_*.py`, `Tools/test_chat_live_block_scope.py`.

Сервер → на `.110` `/home/maksim/Проекты/Архив/Новая-сессия-2026-11-19/server/`.

## Правки точек входа

- `Sources/Features/Roles/RoleChatsScreen.swift`: снят флаг
  `@AppStorage("chats.ownerSessions")` (`ownerSessionsBeta`) и все его ветки —
  остался режим ролей; «Разделы чата» безусловны при владельце; убраны меню
  «Новые сессии (бета)», папки-проекты (`ChatsFolderBar`), свайп по папкам,
  «Перенести в проект», лист «Добавить сессии», `OwnerSessionRoute`.
- `Sources/Features/Roles/ChatStoriesHeader.swift`: удалены `ChatsFolderBar`,
  `ChatsProjectSessionsSheet`, `FolderDrop`. Полоска разделов чата
  (`ChatSectionsBar`) и её стеклянная линза остались.
- `Sources/App/Navigation/RootShellView.swift`: убран deep link `kind == "session"`
  и `navigationDestination` для `OwnerSessionRoute`; `kind == "room"` остался.
- `Sources/Core/ChatLiveActivityService.swift`: в `Source` остался только
  `.room`, `showSession` удалён.
- `Tools/test_chat_tab_bar.py`, `Tools/design-system-guard.py` — исключения для
  сессий убраны. `.githooks/pinned-behavior.txt` — три закреплённые строки про
  сессии сняты по слову владельца.

## Что осталось намеренно

- `Sources/Core/Session/SessionStore.swift` — авторизация, не сессии владельца.
- `ChatV1RoomSession*`, `ChatSessionPanel/Preferences` — комната роли.
- Экран «Проекты» задач и `ProjectEditForm` — проекты задач, не папки чатов.
- Миграции и таблицы сервера, данные сессий в
  `~/.local/state/taskflow-runs/owner-sessions` и `owner_session_meta` — не
  удалялись.
- Зависимость пакета `NewChatCore` в `project.yml` осталась: в нём живут общие
  модели разметки.

## Как вернуть

1. Скопировать файлы из архива обратно по тем же путям (iOS — из
   `ios/`, сервер — из `server/`).
2. Либо `git revert` коммита этой работы; на iOS искать
   `git log --grep LOCK-REMOVE-OWNER-SESSIONS-20261119`, на сервере — коммит с
   сообщением «Remove owner sessions».
3. Вернуть строки в `.githooks/pinned-behavior.txt` (по слову владельца) и
   исключения в `Tools/test_chat_tab_bar.py`, `Tools/design-system-guard.py`.

Архив лежит вне репозитория, поэтому `git revert` его не касается: файлы надо
вернуть копированием, иначе дерево останется без исходников.
