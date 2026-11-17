# Окно сессии на v1: прежний `ChatSessionPanel` у прежнего композера (17.11.2026)

Задача: `LOCK-CHATV1-COMPOSER-SESSION-20261117`. Экран `ChatV1ChatScreen` передавал
`ChatVoiceComposer` минимум аргументов, поэтому личный чат потерял левую круглую
кнопку — окно модели/папки. Здесь оно подключено прежними готовыми видами, без
переписывания и без редизайна компонентов.

## Что подключено

- **`Sources/Features/ChatV1/ChatV1ComposerSession.swift`** — собственное
  краткоживущее состояние окна и его композиция:
  `ChatModelChoice`, `ChatWorkspaceChoice`, `ChatComposerControlStore`,
  открытость окна и отложенное вложение. Предметной логики не добавляет:
  загрузка — те же три вызова, что у прежнего экрана
  (`RoleChatRoomScreen.swift:439-442`); вид — прежний `ChatSessionPanel`.
- **`ChatV1ChatScreen`** передаёт композеру `modelChoice`, `workspaceChoice`,
  `onOpenSession`, `sessionWorkMode`, `sessionAvailableWorkModes`,
  `sessionPopoverPresented`, `sessionPopoverContent`, `onSessionPopoverDismiss`
  (образец — `RoleChatRoomScreen.swift:684-732`).
- **Левая кнопка** открывает окно только у `chat.hasOwnSettings`; в чате задачи
  и в группе она остаётся меню вложений (владелец 05.11.2026).
- **Вложение из окна** открывается после его закрытия: `requestAttachment`
  запоминает выбор и закрывает окно, `sessionPopoverDidDismiss` открывает
  галерею/файлы/камеру — как в образце (`:446-459`).
- **Загрузка выбора — только чтение с сервера**: `.task(id: chat.members.map(\.id))`
  вызывает `composerSession.load(chat:)`; модель и папка пользователя
  программно не меняются.
- **`send()`** передаёт `model: chat.isAssistantOnly ? nil : composerSession.modelChoice.selected`
  (прежний экран `:2987`); у Помощника отправка закрыта, пока
  `modelChoice.isReady == false` и пока `isSaving` (прежнее правило `:690`).
- `ARCHITECTURE-v1.md` §4.2: правило записано до кода — окно сессии это
  композиция готового, отправка с `model:`, «что ещё не переехало» сокращён.

## Ограничения этой работы

- Команды и навыки (`onShowCommands` / `ChatCommandPicker`), пилюля «Стоп»,
  живые действия и собственные сообщения **в этой задаче не делались**.
- `ChatVoiceComposer`, `ChatSessionPanel`, `RoleChatRoomScreen`, `Sessions` —
  только образец, не менялись.
- Новых настроек, профилей, модельных alias не создано.
- `isWorking` окна считается по ленте (`messages` со статусом `streaming`):
  у `ChatV1LiveStore` счётчика ходов нет, своего состояния у окна не заводили.

## Проверки (фактически выполненные)

- `swiftc -parse Sources/Features/ChatV1/ChatV1ComposerSession.swift Sources/Features/ChatV1/ChatV1ChatScreen.swift` — чисто.
- `python3 Tools/design-system-guard.py --paths <два изменённых файла>` — «чисто».
- `git diff --check` — чисто.
- `xcodegen generate` — проект пересобран с новым файлом.
- Xcode-сборка, симулятор, UI-тесты и установка не запускались (запрещены
  задачей). Тесты текста исходника не придумывались: перенос неизменных
  UI-компонентов.

## Что осталось

- Визуальная приёмка окна и левой кнопки — за владельцем; на устройстве не
  проверялось.
- Команды/навыки, «Стоп», живые действия и свои сообщения — отдельные шаги.

## Замечания независимого ревью

Блокеров нет. Родитель восстановил прежнюю проводку: событие сохранённого
сообщения обновляет только controls окна; записью строки по-прежнему занимается
SyncEngine. При неготовой модели send сообщает прежнюю ошибку вместо молчания,
а ошибка загрузки выбора видна над полем даже при отключённой отправке.
Проверки родителя: parse, сторож по ChatV1ChatScreen.swift, diff --check.
Самостоятельные правила requestAttachment/takePendingAttachment/modelIsReadyToSend
поведенческими тестами пока не покрыты; это ограничение ревью сохранено.
