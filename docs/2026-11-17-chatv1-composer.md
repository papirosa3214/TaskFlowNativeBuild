# Новый чат v1: настоящий композер вместо голого поля (17.11.2026)

Маршрут комнаты роли уже переключён на `ChatV1ChatScreen`, но нижняя обвязка
ввода осталась заглушкой: `TFTextField` + `TFIconButton`. Владелец требует
перенести обвязку со старого экрана. Это первый кусок — сам композер.

## Что сделано

- `Sources/Features/ChatV1/ChatV1ChatScreen.swift`: вместо голого поля
  подключён `ChatVoiceComposer` как есть (`Sources/Chat/Composer/ChatVoiceComposer.swift`).
  Своего поля, своей кнопки отправки и второго меню вложений у v1 нет.
- `Sources/Features/ChatV1/ChatV1ComposerPolicy.swift` (новый): правила, которые
  экран решает сам — ключ режима работы `roleChat.mode.<createdBy>.<chatID>`,
  восстановление режима из `UserDefaults` (`RoleChatWorkMode` + окно сессии),
  годен ли ввод к отправке, когда личная переписка ролей только на чтение.
  Ключ и правила взяты у прежнего экрана (`RoleChatRoomScreen.swift:257-258`,
  `:400-402`, `:2959`).
- `ARCHITECTURE-v1.md` §4.2: что именно переехало и что осталось следующим шагам.

## Что переехало и чем

| Кусок | Как |
| --- | --- |
| Текст | тот же `ChatVoiceComposer`: рост поля, Enter/стрелка, плейсхолдер, фокус (`@FocusState composerFocused`) |
| Голос | `RoleChatVoiceController` — запись, волна, «Остановить», превью, расшифровка, «Удалить»; расшифровка кладётся в черновик (`ChatDictationDraft.appending`), отдельным сообщением голос не уходит |
| Вложения | меню Фото/Файл/Камера → `ChatAttachmentSource`; загрузка прежним `api.uploadRoleChatAttachment` (файл — своим типом, фото и камера — JPEG 0.9), плашки ожидающих с «Убрать вложение», отправка `attachmentIDs:` |
| Режим работы | `workMode` + `RoleChatWorkMode.available(in:)`, сохранение в тот же ключ `UserDefaults`, пересчёт при смене состава чата |
| «@» | `mentionCandidates: chat.mentionMembers(excluding: session.currentUser?.id)` |
| Только чтение | `isReadOnlyDirectRoom` для чужой лички — текст «Личная переписка ролей — только чтение» |
| Отправка | `api.sendRoleChatMessage(chatID:text:attachmentIDs:mode:executionMode:)` — тот же вызов, что у прежнего экрана |

## Что осознанно не перенесено (следующие куски)

Пилюля хода и остановка ответа (`isResponding`/`onStop`), отложенные сообщения,
ответ на сообщение, быстрые ответы и слэш-команды, окно сессии с моделью и
папкой (`onOpenSession`, `modelChoice`, `workspaceChoice`), оптимистичная вставка
своей строки (`PendingOutgoing`). Пока их нет, левая кнопка панели открывает
меню вложений (а не окно сессии), отправка идёт без `model`, а лента
перечитывается после отправки, как раньше.

## Проверки

- `python3 Tools/test_chatv1_composer.py` — новый стенд: 17 тестов, RED (файла
  правила нет → стенд не собрался), GREEN 17/17.
- `python3 Tools/test_chat_composer_controls.py` — 9/9; `python3 Tools/test_chat_composer_style.py` — 6/6.
- `python3 Tools/design-system-guard.py --diff HEAD` — чисто.
- Инкрементальная сборка `build_check` без `clean`, `-jobs 2`:
  `~/bin/xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES -derivedDataPath build_check -jobs 2 CODE_SIGNING_ALLOWED=NO build`
  → **BUILD SUCCEEDED**.
- `python3 Tools/test_chat_composer_layout.py` — **падает и на `HEAD`** (проверка
  ищет в панели строки `if canSendText || isResponding {`, а их в
  `ChatVoiceComposer.swift` уже нет: отправка живёт внутри `if compact {`).
  К этой работе отношения не имеет, панель не трогалась; самой правки в чужом
  файле не делал — это отдельная запись.

## Что не тронуто

`Sources/Chat/Composer/ChatVoiceComposer.swift`, `Sources/Features/Roles/RoleChatRoomScreen.swift`
и прежний маршрут, сервер, второй путь отправки. Симулятор, UI-тесты и
установка не запускались.

## Известные ограничения

- Полная сборка под симулятор с двумя архитектурами (`x86_64` + `arm64`)
  падает на линковке третьесторонней `FluidAudio` (`_nemo_tn_fst`,
  `_nemo_free_string` для `x86_64`) — не связано с этой правкой, поэтому сборка
  проверялась под `arm64`.
- `Tests/ChatV1ComposerPolicyTests.swift` написан как настоящий unit-тест, но
  прогоняется стендом на хосте: таргет `TaskFlowTests` на этом дереве не
  собирается (`LOCK-TESTS-MISSING-MODULE-IMPORT-20261117`), симулятор запрещён.
