# Дельта типизированного размышления в чате v1 (17.11.2026)

Замок: `LOCK-CHATV1-THINKING-DELTA-20261117`.

## Задача

`MessageReducerV1` в случае `blockDelta` принимал только `.text`, поэтому дельта
типизированного `.thinking` уводила сообщение в восстановление по снимку.
Живое размышление обрывалось на первом же приращении.

## Что сделано

- Wire-правило дельты дописано в `ARCHITECTURE-v1.md` §4 до кода: `block.delta`
  дописывает `append_text` ровно в свою строку по виду блока — у `text` в
  `content` текста, у `thinking` в `content` размышления с сохранённым
  `collapsed`. Схема события не меняется (`block_id`, `revision`,
  `append_text`), типа в дельте нет, поэтому `thinking` не превращается в
  `text`, а содержимое на телефоне не разбирается.
- Новый файл `Packages/NewChatCore/Sources/NewChatCore/MessageBlockAppendingV1.swift`
  — чистая функция `appending(_:to:)`: `text`/`thinking` → новый вид, для
  остальных видов `nil`.
- `MessageReducerV1.swift`: в `blockDelta` вид больше не сужается до `.text`;
  прежний `guard` заменён вызовом `MessageBlockAppendingV1.appending(…)`.
  Проверки `revision`/`status`/`seq`/идемпотентности не менялись, `nil` от
  помощника по-прежнему уводит за снимком.
- Схема `MessageBlockDeltaV1` не менялась.

## Проверка

Новый один тест `MessageReducerV1Tests.testThinkingDeltaAppendsWithoutRecovery`:
`message.start`, `block.start` thinking (пусто, `collapsed: true`), две
`block.delta` подряд → `content` «Сверяю файлы», вид `thinking`, `collapsed`
сохраняется, ревизия растёт, эффектов восстановления нет. Старый текстовый путь
не переписывался.

- RED на прежнем редукторе: 5 падений, первое —
  `("[MessageEffectV1.requestSnapshot]") is not equal to ("[]")`.
- GREEN после правки: 1/1 (`swift test --package-path Packages/NewChatCore
  --jobs 2 --filter MessageReducerV1Tests.testThinkingDeltaAppendsWithoutRecovery`).
- `git diff --check` чисто; сторож дизайн-системы `--diff HEAD` чисто.

Без Xcode, симулятора, UI-тестов, сервера и установки. Другие тесты не гонялись.

## Граница

- Серверный producer приращения размышления ещё предстоит: клиент теперь умеет
  принимать такую дельту, но сервер пока её не отправляет.
- End-to-end в интерфейсе не проверялся.
- Лента и отрисовка не менялись; независимое read-only ревью этих участков —
  отдельно.
