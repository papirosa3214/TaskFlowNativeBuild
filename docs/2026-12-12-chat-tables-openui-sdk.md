# Таблицы чата v1 — на SDK OpenUI

Дата: 2026-12-12. Замок: `LOCK-CHAT-TABLE-SDK-20261212`.

## Что сделано

- `Sources/Features/ChatV1/ChatV1TableProgram.swift` — новый построитель программы OpenUI Lang: `root = Table([заголовки],[строки])`. Ячейки кодируются как JSON-строки (кавычки, переводы строк и юникод не ломают программу — спека `spec/language.md`, раздел 1.3).
- `Sources/Features/ChatV1/ChatV1TableBlockView.swift` — блок `table` сообщения v1 рисует `OpenUIView(...).openUILibrary(IntelligentUI.library)` вместо `ChatTableView`. Пакета нет в сборке — честная подпись, а не пустое место.
- Серверный `align` в программу не передаётся: SDK сам выравнивает числовые колонки вправо (`Media/Table/TableData.swift`, `alignment(of:)`).

## Как теперь выглядит таблица

По исходникам SDK (`packages/libraries/intelligent-ui-swift/.../Media/Table.swift`):

- ширина колонки — `max(равная доля, ширина самого длинного текста + 2×inset)` (`TableTracks`, inset 12 / compact, 16);
- ячейка — одна строка (`TableRowView.swift`, `.lineLimit(1).fixedSize()`);
- шире экрана — горизонтальный скролл.

Это и было требованием владельца: колонка не расширяется искусственно и по краям ячеек нет лишних отступов.

## Проверка (логическая, без симулятора)

- `python3 Tools/test_chatv1_table_program.py` — 3 host-теста зелёные: форма программы, JSON-экранирование (кавычки, `\n`), пустая таблица.
- `swiftc -parse` на `ChatV1TableProgram.swift` и `ChatV1TableBlockView.swift` — 0 ошибок.
- `Tools/design-system-guard.py` — чисто.

Не выполнено (по регламенту — только по отдельному поручению): сборка приложения, симулятор, установка на iPhone, визуальная приёмка.

## Хвосты

`ChatTableView` остаётся для заметок и старого пути ленты; в чате v1 таблиц он больше не рисует.
