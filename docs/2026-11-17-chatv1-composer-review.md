# Композер чата v1: гонки вложений (ревью `da2685a1`)

Строка реестра: `LOCK-CHATV1-COMPOSER-REVIEW-20261117`.
Основание: ревью коммита `da2685a1` («настоящий композер на новом экране чата»),
два замечания по вложениям; порядок работы — `AGENT-CYCLE.md` §1.4/§5,
устройство — `ARCHITECTURE-v1.md` §4.2.

Задача была узкой: только гонки вложений композера. Голос, режим работы,
отправка, лента, чек-листы и остальной хэндоф не тронуты.

## Что было не так

1. **Отправка стирала вложения, догруженные во время запроса.** `send()`
   запоминал `attachmentIDs`, уходил в `api.sendRoleChatMessage`, а после
   успеха делал `pendingAttachments = []` — вместе с отправленными исчезали
   файлы, выбранные, пока запрос был в пути.
2. **Общий флаг загрузки отпускал отправку раньше времени.** `uploadPickedPhoto`,
   `uploadCameraPhoto` и `handleFileImport` писали один `Bool
   isUploadingAttachment`. Галерея, «Файлы» и камера могут догружаться
   одновременно; первая закончившаяся загрузка ставила `false`, и `canSend`
   разрешал отправку, хотя второй файл ещё не догрузился.

## Что изменено

- **`Sources/Features/ChatV1/ChatV1Attachments.swift` (новый).** Состояние
  вложений и сама загрузка вынесены из экрана (§1.4 — файл на функцию,
  §4.2). Класс `ChatV1Attachments` (`@MainActor @Observable`) держит:
  - `pending` — догруженное и ещё не отправленное;
  - **счётчик** `uploadsInFlight` вместо флага: `beginUpload()`/`endUpload()`
    вокруг каждой загрузки, `isUploading` истинно, пока не закончилась
    последняя. Лишний `endUpload()` счётчик не уводит в минус;
  - `idsForSend()` — снимок `id` на момент нажатия, `removeSent(_:)` —
    снимает ровно отправленный список, поэтому догруженное за время запроса
    остаётся в ожидании;
  - `error`/`fail(_:)`/`clearError()` — прежняя своя беда вложения, отдельно
    от «сообщение не ушло».

  Загрузка (`uploadFile(at:api:)`, `uploadPhoto(_:api:)`,
  `uploadCameraImage(_:api:)`) — те же три пути и те же параметры, что у
  прежнего экрана (файл — своим типом, фото и камера — JPEG 0.9, прежний
  `api.uploadRoleChatAttachment`). Сеть и правила сервера не менялись; часть с
  `UIKit`/`PhotosUI` под `#if canImport(UIKit)`, поэтому состояние
  проверяется на хосте без SwiftUI.

- **`Sources/Features/ChatV1/ChatV1ChatScreen.swift`.** Четыре `@State`
  (`pendingAttachments`, `isUploadingAttachment`, `attachmentError`) заменены
  одним `attachments = ChatV1Attachments()`. Экран только читает состояние
  (`attachments.pending`, `attachments.error`, `attachments.isUploading`,
  `attachments.count`) и передаёт выбранный файл/фото/снимок своему слою;
  `send()` берёт `idsForSend()` до `await` и снимает `removeSent(attachmentIDs)`
  после успеха. Функции загрузки из экрана удалены.

- **`ARCHITECTURE-v1.md` §4.2.** Дописан абзац «Вложения — своё состояние, а
  не экран»: где живёт состояние, почему счёт, а не флаг, и почему отправка
  снимает список, а не весь `pending`. Правка документа сделана до кода.

## Проверки

Поведенческие, без Xcode-сборки, симулятора, UI-тестов и установки.

**RED — старое поведение** (стенд на временной копии дерева, где в
`ChatV1Attachments.swift` буквально прежняя логика экрана: `beginUpload`
ставит 1, `endUpload` ставит 0, `removeSent` чистит весь `pending`):

```bash
python3 Tools/test_chatv1_attachments.py --root /tmp/red-root
```

9 тестов, **3 падения** — все поведенческие, компиляция чистая:

- `testSendStaysClosedUntilEveryUploadFinishes` —
  «конец первой из двух загрузок открыл отправку: сообщение уйдёт без второго файла»;
- `testThreeUploadsCountedIndividually` — три загрузки, после двух концов
  отправка уже открыта;
- `testAttachmentAddedWhileSendingSurvivesSuccessfulSend` —
  `("[]") is not equal to ("["b"]")`: догруженное во время запроса стёрто.

**GREEN — новый файл:**

```bash
python3 Tools/test_chatv1_attachments.py
```

`Executed 9 tests, with 0 failures`, код выхода 0.

**Статические проверки:**

```bash
xcrun swiftc -parse Sources/Features/ChatV1/ChatV1Attachments.swift \
  Sources/Features/ChatV1/ChatV1ChatScreen.swift Tests/ChatV1AttachmentsTests.swift   # rc=0
python3 Tools/design-system-guard.py --diff HEAD                                      # «Сторож дизайн-системы: чисто.»
xcodegen generate    # добавлен файл в Sources/ — проект пересобран, сборка не запускалась
```

## Ограничения

- Сборка проекта (`xcodebuild`), симулятор, UI-тесты и установка на iPhone не
  запускались — по правилам владельца (25.10.2026, 12.11.2026) и по условию
  этой задачи. Компиляция SwiftUI-части экрана проверена только `-parse`;
  поведение проверено на хосте по слою состояния.
- `Tests/ChatV1AttachmentsTests.swift` написан, но тестовый бандл `TaskFlowTests`
  на этом дереве не собирается целиком (долг `LOCK-TESTS-MISSING-MODULE-IMPORT-20261117`);
  те же тесты исполняются стендом `Tools/test_chatv1_attachments.py`.
- Внешний вид плашек вложений владелец не оценивал; визуальная приёмка — за ним.
- Публикация (push в main) не выполнялась: по поручению её делает родитель после
  чтения диффа.
