# Таблица в чате: наш вид вместо серой сетки (19.11.2026)

Основание — поручение владельца 19.11.2026: «таблица в чате остаётся
Markdown-таблицей, виджетом её не делать, но вид должен быть нашим — как у
виджет-таблицы и соседних виджетов чата, а не серая стандартная сетка».

## Что было

- Блок `table` конверта (`ChatV1TableBlockView`) и таблица виджета
  (`WidgetTable` → `ChatTableView`) уже рисовались нашим видом: `ChatTableView`
  в `Sources/Chat/Output/RoleReplyMarkdown.swift:445` — `TFCard(surface: .dark)`,
  линии `tfFieldBorder`, шапка колонок с собственной подложкой, скругление,
  шрифты чата.
- А таблица **в тексте ответа** (pipe-таблица Markdown → `NoteBlock.table`)
  шла другим путём: `RoleReplyMarkdown.blockView` →
  `StructuredDocumentBlocksView(blocks: [.table(rows)], chatGroup:)` →
  `DocumentTableView` в `Sources/Features/Markdown/MarkdownDocumentRenderer.swift:189`
  — светлые поверхности `tfCard`/`tfCard2`, линии `tfStroke`, цвет `tfText`.
  Отсюда и «серая стандартная сетка» в чате.

## Что сделано

`Sources/Features/Markdown/MarkdownDocumentRenderer.swift`:

- В `StructuredDocumentBlockView` ветка `.table` при непустом `chatGroup`
  (это признак чата: заметки идут без него) рисует новую приватную
  `ChatMarkdownTableView`, которая переводит `[NoteTableRow]` в `ChatTable`
  (шапка — первая строка, разметка ячеек сохранена в `headerRuns`/`rowRuns`) и
  отдаёт её в существующий `ChatTableView`.
- Заметки (`MarkdownDocumentRenderer` и путь без `chatGroup`) остаются на
  прежней `DocumentTableView` — их вид не менялся.
- Модель `ChatTable`, разбор Markdown (`MarkdownParser`) и серверная разметка
  не тронуты: телефон только рисует уже размеченные ячейки. Виджетом таблица
  не становится — блок остаётся таблицей текста.

## Проверки

- `python3 Tools/design-system-guard.py --diff HEAD` — «Сторож дизайн-системы: чисто».
- Одна инкрементальная сборка под устройство:
  `xcodebuild -project TaskFlow.xcodeproj -scheme TaskFlow -destination 'generic/platform=iOS' -derivedDataPath build_device -jobs 2 build CODE_SIGNING_ALLOWED=NO`
  — `** BUILD SUCCEEDED **`, 73 с.
- Логика не менялась (только вид и приведение строк), тесты не придумывались.
  Симулятор, UI-тесты и превью не запускались: вид оценивает владелец.

## Ограничения

- Строки Markdown-таблицы, где признак шапки стоит не на первой строке
  (так бывает только в редакторе заметок), в чат не приходят: разбор
  Markdown помечает шапкой именно первую строку.
- Выравнивание колонок `ChatTableView` берёт из `ChatTable.alignments`;
  разбор pipe-таблиц его не сохраняет (как и раньше), поэтому колонки в
  чате выравниваются по левому краю.
