# Кеш разметки сервера в ленте ChatV1 — 08.12.2026

## Что было

Лента v1 строит строки из `ChatMessageV1RenderBridge.rows(for:)`
(`Sources/Core/Models/ChatMessageV1RenderBridge.swift:80-97`). На каждый блок
вызывалось:

```swift
ChatV1ServerMarkup.blocks(
    block.textBlocks?.encoded(),
    key: "\(message.conversationID)|\(message.messageID)|\(block.blockID)|\(block.revision)"
)
```

Аргументы в Swift вычисляются до входа в функцию, поэтому `encoded()`
(`Packages/NewChatCore/Sources/NewChatCore/MessageV1JSONValue.swift:126-147` —
рекурсивный обход дерева с сортировкой ключей и экранированием) выполнялся
**до** проверки кеша: полная пересборка JSON блока на каждую строку ленты при
каждой перерисовке, даже когда разметка уже лежала в кеше.

Второе: `ChatV1ServerMarkup.blocks` при переполнении делал
`cache.removeAll(keepingCapacity: true)` (`Sources/Core/Models/ChatServerBlock.swift`,
бывшая строка 229). Ключ включает ревизию блока, поэтому на живом ходе записей
много, и каждые 96 ревизий весь кеш сбрасывался — все видимые блоки
разбирались заново.

## Что сделано

`Sources/Core/Models/ChatServerBlock.swift`:

- параметр стал `_ data: @autoclosure () -> Data?` — данные материализуются
  только после промаха по кешу;
- добавлен `insertionOrder` и `store(_:forKey:)`: при переполнении вытесняется
  самая старая запись, остальные остаются;
- порядок проверки сохранён: сначала кеш, потом пустые данные, потом разбор.

Вид интерфейса не менялся: это чистая работа с кешем в звене, которое строится
на каждый тик.

## Проверка

`Tools/test_chatv1_server_markup.py` (swiftc, без симулятора) — новый RED:

- «попадание в кеш не пересобирает JSON блока» — до правки 2 материализации
  вместо 1;
- «свежая запись переживает переполнение кеша» и «переполнение не сбрасывает
  весь кеш» — до правки данные запрашивались даже при попадании.

До правки: 3 проверки не прошло. После: все проверки пройдены.

Рядом: `Tools/test_chat_message_v1_render_bridge.py` — GREEN,
`Tools/test_chatv1_blocks_tail.py` — GREEN, `Tools/chat-thin-client-guard.py` —
чисто.

Сборка, симулятор, UI-тесты и установка на телефон не запускались: правка не
меняет ни вида, ни сетевого контракта.

`Tools/test_server_only_render.py` падает на чистом дереве (`ValueError:
substring not found`, строка 10: ищет в `RoleReplyMarkdown.swift` фрагмент
`if segments.`, которого там больше нет) — к этой правке отношения не имеет.
