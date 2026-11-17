# Вложения сохранённой строки чата v1 — фото и файлы

18.11.2026, `LOCK-CHATV1-SAVED-ATTACHMENTS-20261118`.

## Зачем

На v1 в сохранённых строках не показывались вложения: сервер уже отдаёт их
полем сообщения `attachments: [{id, file_name, mime, size}]`, а `blocks_v1`
собирается только из текста. Данные целиком лежат в `payload` строки базы,
поэтому отдельный запрос и второй источник не нужны.

## Решение

- Вложения — **метаданные вида**, а не контракт сообщения. Поле в
  `NewChatCore.ChatMessageV1` не добавлялось; wire-контракт,
  `ChatV1HistoryLoading` и сервер не менялись.
- `ChatV1MessageAttachmentMetadata` (Foundation-only) читает существующее
  поле `attachments` в существующую модель `ApiChatAttachment`
  (`Sources/Core/Models/Attachment.swift`, `file_name` уже там). Порядок
  массива и поля сохраняются как есть. Отсутствие ключа, `null` и `[]` —
  пустой список; ошибка поля строку не отбрасывает.
- Метаданные живут на устойчивом объекте строки `ChatV1FeedRowState` рядом с
  `author` и `composerMessage`, от того же `snapshot.payload`. Дельта обновляет
  только свою строку: массив строк, объекты и соседи не трогаются. У черновика
  до подтверждения вложений нет.
- `ChatV1MessageRow` получает массив и учитывает его в `Equatable`; вложения
  рисуются внутри своего пузыря новым небольшим
  `ChatV1MessageAttachmentsView` — существующими `ChatAttachmentImage`
  (фото + подпись имени) и `ChatFileChip` (файлы). Нового рендерера и
  `AsyncImage` на auth-URL нет.
- `ChatV1AttachmentPreview` — тап-открытие одного вложения: загрузка только по
  нажатию через существующий `APIClient.downloadAttachment(id:)`, защита от
  повторного тапа, последний компонент имени (`lastPathComponent`), временный файл и
  системный QuickLook, понятная ошибка с «Повторить». Состояние локально, новых
  функций в 931-строчном `ChatV1ChatScreen` нет.
- Голос обычным файлом пока не становится: отбор по существующему
  `ApiChatAttachment.isVoiceRecording` (`audio/*` или `.m4a`), голосовой пузырь —
  следующий шаг. Загрузка, модель/режим и композер не менялись.

## Файлы

| Файл | Что |
| --- | --- |
| `Sources/Features/ChatV1/ChatV1MessageAttachmentMetadata.swift` | чтение `attachments` из payload |
| `Sources/Features/ChatV1/ChatV1MessageAttachmentsView.swift` | композиция фото/файлы, отбор голоса |
| `Sources/Features/ChatV1/ChatV1AttachmentPreview.swift` | тап, загрузка, ошибка/retry, QuickLook |
| `Sources/Features/ChatV1/ChatV1FeedProjection.swift` | `attachments` на объекте строки и дельта |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift` | передача массива, `Equatable`, место в пузыре |
| `Tests/ChatV1FeedProjectionTests.swift` | 4 новых теста вложений |
| `Tools/test_chatv1_feed_projection.py` | зависимости на `Attachment.swift` и метаданные, `--filter` |
| `ARCHITECTURE-v1.md` | §4.6 и строка статуса |

## Проверка

- **RED (поведенческий, не ошибка сборки):** проба на Reflection до правки —
  `Tools/test_chatv1_feed_projection.py` дал 2 падения из 6: «nil is not equal
  to Optional(["a-1"])» и «…["a-2"]», остальные 4 теста прошли.
- **GREEN:** 8 тестов, 0 падений; статика (существующие модели, нет своего
  JSON-парсера, вложения в `Equatable`, `isVoiceRecording`, `downloadAttachment`,
  `lastPathComponent`) — чисто. `--filter` проверен: 1 тест.
- `swiftc -parse` по пяти изменённым/новым файлам — без ошибок.
- `design-system-guard.py --diff HEAD` — чисто; `git diff --check` — чисто;
  `xcodegen generate` — проект пересобран (новые файлы).
- Xcode-сборка, симулятор, UI-тесты, устройство, SSH и сервисы не запускались.

## Риски и что осталось

- Вид вложений и предпросмотр в живом приложении не смотрелись: нужна
  визуальная приёмка владельца (по правилам проекта симулятор без поручения не
  запускается).
- Голосовые вложения в этом шаге не рисуются вообще — голосовой пузырь
  отдельной работой. Аудио, пришедшее без `audio/*` и без `.m4a`, останется
  обычным файлом, как и в прежнем пути.
- Дизайн-решение по размеру/раскладке миниатюр взято у прежнего экрана роли;
  своих размеров не вводилось.

## Независимое ревью и приёмка кода

Ревью диффа `e931598d..0bc591b8` одобрило код: единственный источник —
payload строки базы; обновляется тот же объект, соседние строки не будятся;
UI использует прежние компоненты и авторизованный `downloadAttachment(id:)`.
Типы UI по-прежнему не проверены сборкой приложения; поиск строк в исходнике
не доказывает ни успешное скачивание, ни работу QuickLook.

Прежний запуск исполнителя затронул и четыре старых теста этого файла,
что вышло за порученный точечный объём. Его не повторяли. Короткий фильтр
`testAttachment` выбирал лишь два новых метода; родитель выполнил один
окончательный прогон по точным четырём именам:

```sh
python3 Tools/test_chatv1_feed_projection.py --filter testSavedAttachmentsOnlyRowShowsOrderAndFields,testAttachmentMetadataAbsentNullAndEmptyAreEmpty,testAttachmentsOnlyChangeUpdatesSameRowWithoutMembershipOrNeighbors,testVoiceAttachmentIsPreservedAsVoiceMetadata
```

Результат: `Executed 4 tests, with 0 failures`, код 0. RED из раздела выше
относится к предварительной Reflection-пробе до появления поля; текущие
тесты уже проверяют типизированное свойство напрямую.

Уточнён комментарий о временном имени: `lastPathComponent` не отменяет
непригодное имя `..`; ошибка записи обрабатывается, гарантия успешного
открытия такого имени не заявляется. Сводка реестра не перегенерировалась:
локальные журналы неполны и генератор удаляет чужую опубликованную историю.

Фото и обычные файлы публикуются в main; аудио и остальные действия комнаты
идут отдельными участками. Установка на iPhone не выполнялась.
