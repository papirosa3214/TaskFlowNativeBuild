# События ядра сообщений v1

Контракт следующей части замены, 16.11.2026. Продолжение
[модели сообщения](2026-11-16-message-core-replacement.md).
Существующий WebSocket остаётся транспортом; эти чистые модули пока не
меняют рабочие маршруты или сокеты.

## Конверт

```json
{
  "schema_version": 1,
  "event_id": "persisted-event-id",
  "conversation_id": "conversation-id",
  "message_id": "server-message-id",
  "seq": 2,
  "message_revision": 2,
  "type": "block.start",
  "payload": {
    "block": {"block_id":"message:text:0","type":"text","revision":1,
      "status":"streaming","format":"markdown","content":"","render_blocks":[]}
  }
}
```

Все поля обязательны. IDs — непустые непробельные строки, без нормализации.
`seq` и `message_revision` — JS-safe integer >= 1. Последовательность `seq`
локальна одному сообщению, начинается с 1. `event_id` выдаётся серверным
адаптером и сохраняется при повторной доставке, а не создаётся декодером.
Версия и имя события проверяются строго. Дополнительные поля игнорируются.

## Шесть типов и payload

| type | payload | Дополнительные условия |
| --- | --- | --- |
| `message.start` | `{message: ChatMessageV1}` | status=streaming, seq=1 |
| `block.start` | `{block: MessageBlockV1}` | status блока=streaming |
| `block.delta` | `{block_id, revision, append_text, render_blocks?}` | text-only; revision>=1; append_text строка, пустая допустима |
| `block.complete` | `{block: MessageBlockV1}` | status блока=complete |
| `message.complete` | `{message: ChatMessageV1}` | status=complete |
| `message.error` | `{message: ChatMessageV1, code: string, retryable: boolean}` | status=error или cancelled; code непробельный |

У полного `payload.message` идентификаторы разговора/сообщения совпадают с
конвертом, `revision=message_revision`, `event_seq=seq`. Полный payload
проверяется тем же декодером/валидатором, что снимок истории.

`block.delta.render_blocks`, если есть, — массив серверных JSON-объектов;
null/скаляры/неконечные числа не допускаются. Без этого поля текущая готовая
разметка сохраняется. Никакого локального Markdown-парсера. Частичный JSON
структурированного компонента остаётся на сервере до валидного блока;
клиент получает его атомарно через start/complete, не парсит сетевые обрывки.

## Серверная фабрика

`server/src/lib/chatV1/eventTypes.ts` — только типы конверта/payload.
`server/src/lib/chatV1/makeMessageEvent.ts` — чистая сборка.

`makeMessageEvent({message,event_id,seq,type,block_id?,append_text?,include_render?,error?})`:
`message` — текущий полный канонический снимок, сначала проходит
`validateMessage`; его event_seq должен равняться seq. Блок для block.start/
delta/complete выбирается по `block_id` из этого проверенного снимка.
Дельта допустима только для text-блока streaming, append_text обязателен.
`include_render=true` добавляет текущий render_blocks, иначе поле отсутствует.
В block.delta НЕ попадает полное сообщение или полный content.
Для message.error обязательно error={code,retryable}.
Неверные аргументы → TypeError с именем поля. Никаких собственных seq-счётчиков,
таймеров, UUID, очередей, БД или отправки WS из этой функции.

Проверка одного и того же вызова должна давать одинаковый wire-объект.
Установку seq и хранение event_id выполняет будущий серверный адаптер.

## Swift-декодер

Отдельные файлы в существующем NewChatCore:
`MessageEventV1.swift`, `MessageEventPayloadV1.swift`, `MessageBlockDeltaV1.swift`.
Используются текущие `ChatMessageV1`, `MessageBlockV1`, `JSONValue`,
`MessageV1Validation` и `MessageV1JSONPayload`, без их копий.
Неверный wire возвращает nil; произвольные payload не исполняются.

## Редуктор — следующий отдельный этап

Идентичность состояния — conversation_id + message_id.
Дубликаты не применяются повторно; seq-дыра требует replay от последней
применённой точки, а не продолжения с потерей текста. Буфер хранит максимум
32 отложенных события, окно event_id — максимум 256. Переполнение требует
снимка, не стирая уже показанное содержимое.

Окончательный снимок сообщения авторитетен при сохранении IDs; отмена и ошибка
сохраняют частичный ответ с терминальным статусом. События другого сообщения
или разговора не меняют состояние. Старый message/block revision не откатывает
новое содержимое. Поздние дельты терминального сообщения игнорируются.
Таймеры, сеть, восстановление диска и SwiftUI — обязанности адаптеров,
не чистого редуктора.


## T5 — проверенный Swift-декодер

Реализованы три отдельных файла codec: MessageEventV1, MessageEventPayloadV1,
MessageBlockDeltaV1. Pi RED отсутствующих типов → 17/17 GREEN.
Авторское ревью добавило 10 wire-фикстур, созданных настоящим серверным
makeMessageEvent на 32ba5ff5 (это отдельные примеры декодирования, не единый
проверенный поток редуктора). Все шесть типов, optional render, error/cancel
и неизвестные данные прошли реальный Swift-декодер без изменения payload.

Дополнительный авторский тест выявил отсутствие обещанного соответствия
JSONValueDecodable: generic-декодирование не компилировалось. Соответствие
добавлено, метод init?(json:) уже существовал. Итоговый целевой прогон:
`swift test --package-path Packages/NewChatCore --jobs 2 --filter MessageEventV1DecodingTests`
→ 19/19, 0 ошибок; подготовка macOS package 1,54 с, тесты 0,005 с.
SwiftUI/сокет/история ещё не переключены, визуальная приёмка не заявляется.


## T8/T9 — ограничение очереди и правила допуска

MessageEventBufferV1 хранит максимум 32 удержанных события в словарях,
без массива до номера seq; повтор первого payload не перезаписывает его,
коллизия seq/event_id сообщает conflict, overflow не меняет содержимое.
MessageEventGateV1 — отдельное чистое решение по scope, терминальности,
режиму resync, корректности чисел, окну event_id и порядку seq.
Проверка границ предшествует lastSequence+1, Int.max не переполняется.

Pi: buffer 12/12, gate 17/17 RED → GREEN. Авторское чтение source +
`swift test --package-path Packages/NewChatCore --jobs 2 --filter 'MessageEventBufferV1Tests|MessageEventGateV1Tests'`
→ 29/29 PASS, подготовка package 0,90 с, тесты 0,003 с.
Оба модуля ещё не подключены к сокету или экрану.

## Уточнение привязки ID после SDK-аудита T7

У ролей preallocated plannedReplyId уже един для live и chat_messages.id.
У owner-session публичный message_end вызывается ДО синхронного
SessionManager.appendMessage; в обработчике entry.id ещё отсутствует.
После завершения текущего синхронного участка queueMicrotask позволяет
найти запись по тождеству entry.message === raw.message. Это проверено
по исходнику SDK, не является тестом работающего адаптера.

Для стабильного ID С НАЧАЛА сообщения нужна отдельная сохраняемая связка
раннего canonical message_id и позднего entry.id. Одной микрозадачи на конце
для этого недостаточно. В mapping должны сохраняться также финальные
revision/event_seq и provenance; подмена их единицами при чтении новых
сообщений недопустима. Старые записи без mapping остаются legacy с их
исходным entry.id, без угадывания ID по timestamp/тексту и переписывания истории.
Метаданные — custom entry, а не custom message, чтобы не запускать модель.
