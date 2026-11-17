# Таблица отдельным блоком в чате ролей v1 (18.11.2026)

## Что было не так

`Sources/Core/Models/ChatMessageV1RenderBridge.swift` возвращал `nil` для
`.table`, хотя ядро уже разбирало `MessageTableV1(header:align:rows:)`. В итоге
известный по контракту блок молча пропадал из ленты v1: ни строки, ни
заглушки, ни промежутка. Таблица внутри Markdown при этом рисовалась прежним
путём.

## Что сделано

- В `ChatMessageV1RenderRow.Payload` добавлен случай
  `table(header: [String], align: [String]?, rows: [[String]])`.
- Мост перекладывает поля блока без нормализации ячеек, пересортировки строк и
  склейки с соседним текстом. `nil` в `align` остаётся `nil`.
- В `ChatV1BlockView` добавлена одна ветка `.table`; композиция —
  новый небольшой `Sources/Features/ChatV1/ChatV1TableBlockView.swift`.
- `ChatV1TableBlockView` адаптирует каноническую таблицу к существующей модели
  `ChatTable` и рисует её прежним `ChatTableView`. Своего рендерера, фона,
  рамки и шрифта нет. Выравнивание — по текущей семантике прежнего пути:
  `center` → центр, `trailing` → вправо, всё остальное → влево.
- Неровные и пустые строки не ломают показ: прежний вид уже пропускает ячейки
  за границей шапки и заливает недостающие. Ячейки не добиваются и не
  обрезаются мостом.
- Живой и готовый ход идут тем же мостом; `block_id`, порядок блока,
  `revision` и `status` не меняются.

Не изменялись: `ChatTableView`, цвета/рамки/шрифты, ядро `NewChatCore`,
контракт и сервер, общий Markdown, другие чаты.

## Проверка

Тест `Tests/ChatMessageV1RenderBridgeTests.swift`:

- `testTableBlockBetweenTextsKeepsOrderAndRaggedRows` — таблица между двумя
  текстами: порядок и типы строк, `revision`/`status`, явный `align`,
  неровные строки (`["b"]`, `[""]`) и пустая ячейка; данные доходят без
  изменений, соседний текст не склеивается;
- `testTableWithoutAlignKeepsNilOnLiveBlock` — живой блок без `align`:
  `nil` сохраняется, пустой `rows` таблицу не отменяет, `status`/`revision`
  на месте.

Команды (хост, без Xcode, симулятора и UI-тестов):

```bash
python3 Tools/test_chat_message_v1_render_bridge.py --filter testTable
```

RED до правки моста — поведенческое падение, не ошибка компиляции:
`Executed 2 tests, with 9 failures`; у таблицы между текстами было 2 строки
вместо 3 (`["b-text-1", "b-text-2"]`), у живого блока — 0 строк вместо 1.

GREEN после правки: `Executed 2 tests, with 0 failures`.

`--filter` добавлен в стенд; без флага поведение прежнее — запускаются все
тесты файла.

Статические проверки: `swiftc -parse` по трём изменённым файлам `Sources` —
без диагностики; `python3 -m py_compile` стенда; `design-system-guard.py
--diff HEAD` — чисто; `xcodegen generate` после нового файла.

## Ограничения

- Сборка Xcode, симулятор, UI-тесты и установка на iPhone не запускались.
- Визуальную приёмку таблицы (вид в тёмной теме, горизонтальный скролл)
  делает владелец.
- `ChatTableView` не менялся; поведение для таблиц внутри Markdown прежнее.
