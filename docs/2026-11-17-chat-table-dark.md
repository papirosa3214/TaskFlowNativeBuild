# Таблица блока `table` — тёмная, как в тексте ответа (17.11.2026)

## Что было

В приложении две разные отрисовки таблицы:

| Где | Компонент | Как выглядит |
| --- | --- | --- |
| Таблица внутри текста ответа | `ChatTableView` (`Sources/Chat/Output/RoleReplyMarkdown.swift:432`) | тёмная подложка, красные линии `tfFieldBorder` |
| Отдельный блок `{"type":"table"}` | `StructuredDocumentBlocksView` + `NoteTableRow/NoteTableCell` (`Sources/Chat/Output/ChatStructuredOutputView.swift:213`) | светлая серая сетка как в заметках |

Из-за этого одна и та же таблица выглядела по-разному в зависимости от формы ответа: маркдаун-таблица (сервер превращает её в блок виджета) — тёмная, а таблица отдельным блоком JSON — серая. Владелец 17.11.2026: «почему ты не используешь тёмный фон и красные линии, а делаешь таблицы светло-серыми».

## Что сделано

`tableBlock` рисует `ChatTableView` с той же моделью `ChatTable`: колонки — шапка, строки приводятся к числу колонок. Приоритет серверной HTML-разметки (`prefersServerHtml`) и подпись «У таблицы должны быть колонки и строки» сохранены.

Изменён один файл: `Sources/Chat/Output/ChatStructuredOutputView.swift`. `NoteTableRow`/`NoteTableCell` остаются в проекте — они используются в заметках (`Sources/Features/Knowledge/NoteEditorScreen.swift`, `Sources/Features/Markdown/MarkdownDocumentRenderer.swift` и др.).

## Проверки

- `python3 Tools/design-system-guard.py --diff HEAD` — чисто, EXIT=0.
- `xcrun -sdk iphoneos swiftc -parse` по изменённому файлу — без ошибок.
- Сборка, симулятор, UI-тесты не запускались: по циклу клиента это отдельное поручение владельца.
- Внешний вид оценивает владелец. Установка на iPhone не выполнялась.

## Ограничение

Блоки `table` с очень большим числом строк теперь листаются в своём окошке (высота до 360 pt), как таблица в тексте — это следует из общего `ChatTableView`.
