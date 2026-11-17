# Вопрос роли в чате v1 — прежняя карточка и ответ владельца

18.11.2026, `LOCK-CHATV1-QUESTION-CARD-20261118`.

## Зачем

Сервер уже отдаёт вопрос роли полем сохранённой строки
`question: {id, status, questions, answer, created_at}` — тем же `payload`
базы, из которого v1 уже берёт автора и вложения. Клиент v1 это поле
игнорировал: вопрос с вариантами пропадал, оставался только текст.

## Решение

- Вопрос — **метаданные вида**, а не контракт сообщения. Поле в
  `NewChatCore.ChatMessageV1` не добавлялось; wire-контракт,
  `ChatV1HistoryLoading` и сервер не менялись.
- `ChatV1MessageQuestionMetadata` (Foundation-only) читает существующее поле
  `question` в существующую модель `ChatQuestion`
  (`Sources/Core/Models/ChatQuestion.swift`, терпимый `Decodable` уже там).
  Нет ключа, `null`, поле другого типа — вопроса нет; строку это не
  отбрасывает. Пустой `{}` даёт `id ""` и пустой список вопросов: карточка не
  показывается, канонический текст строки остаётся.
- `question` живёт на устойчивом объекте `ChatV1FeedRowState` рядом с
  `attachments`; у черновика его нет. Дельта обновляет только свою строку:
  статус `open → answered` меняет тот же объект, членство и соседи не будятся.
- Карточка — тонкая обёртка `ChatV1QuestionCardView` над прежним
  `RoleQuestionCard` (`nativePresentation: false`); общий компонент не менялся.
  Ответ уходит существующим
  `APIClient.answerChatQuestion(chatID:questionID:answers:note:)`.
  `chatID` — канонический `row.message.conversationID`, без поиска по тексту.
- Ответ сервера **не** реконструируется в строку базы: он транслирует только
  сообщение владельца, а не обновлённую строку вопроса. После успеха экран
  перечитывает сырую историю существующим `reloadHistory`.
- Права: карточка только владельцу (`SessionStore.currentUser?.role == .owner`),
  не в read-only, не у исходящей строки, только у `open`/не `answered` и
  пригодной структуры. У остальных — имеющийся текст.
- Дубль текста: пока карточка показана, `ChatV1MessageRow` скрывает только
  `.text` блоки той же строки (признак `hidesQuestionText` входит в
  `Equatable`). Виджет, таблица, HTML, голос, шаг и меню текста не
  затрагиваются. После ответа карточка исчезает, текст остаётся — как в
  прежней комнате (`RoleChatMessage.showsTextInChat`).
- В экране — только параметры `canAnswerQuestions` и перечитки; новых сетевых
  функций в `ChatV1ChatScreen` нет.

## Файлы

| Файл | Что |
| --- | --- |
| `Sources/Features/ChatV1/ChatV1MessageQuestionMetadata.swift` | чтение `question` из payload, пригодность к карточке |
| `Sources/Features/ChatV1/ChatV1QuestionCardView.swift` | обёртка прежней `RoleQuestionCard` + существующий API + перечитка |
| `Sources/Features/ChatV1/ChatV1FeedProjection.swift` | `question` на объекте строки и дельта |
| `Sources/Features/ChatV1/ChatV1MessageRow.swift` | карточка у владельца, скрытие дубля `.text`, `Equatable` |
| `Sources/Features/ChatV1/ChatV1ChatScreen.swift` | два параметра: владелец и перечитка |
| `Tests/ChatV1FeedProjectionTests.swift` | 4 новых теста вопроса |
| `Tools/test_chatv1_feed_projection.py` | `ChatQuestion.swift` и метаданные в зависимостях |
| `ARCHITECTURE-v1.md` | §4.9 и строка статуса |

## Проверка

- **RED (поведенческий, не ошибка сборки):** `question` объявлен на строке, но
  проекция его ещё не разбирает. `Tools/test_chatv1_feed_projection.py`
  `--filter` по четырём точным именам новых тестов: 4 теста, 22 падения
  (нет id/статуса/вариантов, нет ответа, нет смены статуса).
- **GREEN:** те же 4 теста — 4/0; статика стенда чисто.
- `xcrun swiftc -parse` по пяти изменённым исходникам — чисто;
  `python3 Tools/design-system-guard.py --diff HEAD` — чисто.
- Живых ответов, API, сборки приложения, симулятора, устройства и сети не
  было; все данные — тестфикстуры.

## Ограничения

- Перечитывание нужно после ответа с **другой** поверхности: сервер не
  транслирует обновлённую строку вопроса. Общий паритет вопросных серверных
  событий не чинился и не выдаётся за сделанный.
- Вопросный участок закрыт; остальной паритет (привязка к задаче, «Начать
  заново», экспорт, удаление, ветвление) — handoff, ещё нет.
