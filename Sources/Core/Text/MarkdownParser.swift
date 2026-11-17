import Foundation

// ═══════════ Markdown → [NoteBlock] ═══════════
//
// Сфокусированный парсер для TaskFlow: тот же `NoteBlock`/`RichRun` AST,
// что и в `NoteDocument.swift` (заметки), чтобы рендер из `MarkdownText`
// работал без изменений. Поддерживает ровно то, что обещает тулбар
// карточки задачи и редактора заметки — никаких Obsidian-расширений.
//
// Блочные элементы (распознаются построчно, `#` `##` `###` `-`/`*`/`+`
// `1.` `-[ ]`/`-[x]` `>` `---` ``` ``` ```):
//   • heading 1‑3 (# …, ## …, ### …)
//   • paragraph (любая не-специальная строка)
//   • bulletItem / orderedItem / taskItem (вложенность — отступ 2 пробела)
//   • blockquote (один `>` на строку; соседние `>` сливаются)
//   • horizontalRule (`---` / `***` / `___`)
//   • codeBlock (``` ... ```; язык из строки открытия)
//
// Инлайн (внутри paragraph / heading / listItem / blockquote):
//   • **bold**, *italic*, ~~strike~~, `code`, [txt](url)
//   • экранирование символов разметки обратным слэшем (\* \_ \[ …)
//
// Что НЕ поддерживается (осознанно, чтобы не раздувать):
//   • __underline__ / ==highlight== — не стандарт маркдауна, в существующих
//     TipTap-заметках они есть; конвертер TipTap→markdown снимает эти марки
//     (см. TipTapToMarkdown.swift, потери отмечены в карточке LOCK-142).
//   • [[wikilinks]], > [!callout], --- frontmatter ---, HTML-вставки,
//     ссылки-ссылки `[txt][ref]`, жёсткий перевод строки в параграфе (двойной
//     пробел + `\n`).
//   • Списки с `start=N` — кодируются всегда с 1.

enum MarkdownParser {

    /// Корневой вход: строка → список блоков. Пустая/пробельная строка
    /// возвращает один пустой параграф — то же поведение, что у
    /// `NoteDocument.empty`, чтобы UI не различал «редактор открыт, ничего
    /// не напечатано» от «сохранено как пустой документ».
    ///
    /// Разбор кэшируется (`MarkdownParseCache`): один и тот же текст приходит
    /// снова и снова — из `Binding`-геттеров карточки задачи и при каждой
    /// перерисовке сообщения чата.
    static func parse(_ source: String, cached: Bool = true, streaming: Bool = false) -> [NoteBlock] {
        // Растущий текст идущего ответа кэшировать нельзя: он меняется на
        // каждом кадре проявления, и десятки новых префиксов в секунду
        // вытесняли из кэша разборы истории чата (лимит 128 записей).
        // Готовый текст кэшируется как раньше. Живой ход кэш не использует.
        if streaming { return parseUncached(source, streaming: true) }
        guard cached else { return parseUncached(source) }
        return MarkdownParseCache.shared.blocks(for: source) { parseUncached(source) }
    }

    /// Кэш последнего разбора живого ответа и его устойчивой части.
    ///
    /// Один слот на каждый: растущий текст приходит кадрами подряд, и нужен
    /// только последний разбор — предыдущие версии уже не придут. Сравнение
    /// строк дешевле хеширования (замер 24.10.2026: хеш 1.8 КБ — 8.2 мкс,
    /// сравнение того же экземпляра — 0 мкс).
    private static let liveBlocks = LastValueCache<[NoteBlock]>()
    private static let liveStableBlocks = LastValueCache<[NoteBlock]>()

    /// Разбор с переиспользованием устойчивой части.
    ///
    /// Во время проявления ответа текст растёт на каждом кадре, и каждый кадр
    /// раньше разбирал его целиком: замер 24.10.2026 — 110 мкс на ответ в 388
    /// символов, то есть 6.6 мс в секунду только на разбор, и тем больше на
    /// длинном ответе.
    ///
    /// Здесь разбирается только последний блок, а всё, что до него, берётся
    /// из кэша: устойчивая часть не меняется от кадра к кадру, поэтому разбор
    /// её — попадание в кэш (3.7 мкс). Результат совпадает с полным разбором
    /// (см. `MarkdownParseIncrementalTests`).
    ///
    /// Сам растущий текст тоже кэшируется: состояние проявления публикуется
    /// каждые 16 мс (60 Гц), поэтому один и тот же текст приходит десятками
    /// кадров подряд, и без кэша он разбирался бы заново 60 раз в секунду.
    /// Общий кэш (`MarkdownParseCache.shared`) растущий текст не трогает: его
    /// версии вытесняли бы разборы истории чата.
    static func parseIncremental(_ source: String) -> [NoteBlock] {
        if let cached = liveBlocks.value(for: source) { return cached }
        let blocks = parseIncrementalUncached(source)
        liveBlocks.set(blocks, for: source)
        return blocks
    }

    /// Разбор без обращения к кэшу живого текста — точка сверки для теста.
    static func parseIncrementalUncached(_ source: String) -> [NoteBlock] {
        guard let tailRange = lastTailRange(source) else {
            // Пустой строки нет — весь текст и есть последний блок.
            return parseUncached(source)
        }
        let stable = String(source[..<tailRange.lowerBound])
        let tail = String(source[tailRange])
        // Код-блок может пережить пустую строку внутри себя: тогда ограждение
        // осталось открытым и делить текст нельзя — разбираем целиком.
        guard !hasOpenFence(stable) else { return parseUncached(source) }

        var blocks: [NoteBlock] = []
        if !stable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let cached = liveStableBlocks.value(for: stable) {
                blocks.append(contentsOf: cached)
            } else {
                let parsed = parseUncached(stable)
                liveStableBlocks.set(parsed, for: stable)
                blocks.append(contentsOf: parsed)
            }
        }
        if !tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blocks.append(contentsOf: parseUncached(tail))
        }
        return blocks.isEmpty ? [NoteBlock(kind: .paragraph)] : blocks
    }

    /// Хвост после последней пустой строки: пустая строка отделяет блоки, и
    /// всё, что после неё, — последний (растущий) блок.
    private static func lastTailRange(_ source: String) -> Range<String.Index>? {
        var tailStart: String.Index?
        var lineStart = source.startIndex
        while lineStart < source.endIndex {
            let newline = source[lineStart...].firstIndex(of: "\n")
            let lineEnd = newline ?? source.endIndex
            let line = source[lineStart..<lineEnd]
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                tailStart = newline.map { source.index(after: $0) } ?? source.endIndex
            }
            guard let newline else { break }
            lineStart = source.index(after: newline)
        }
        guard let tailStart else { return nil }
        return tailStart..<source.endIndex
    }

    /// Открытое ограждение в тексте: строка открытия без парной строки
    /// закрытия. Символ и длина ряда учитываются общим хелпером.
    private static func hasOpenFence(_ text: String) -> Bool {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return MarkdownCodeSyntax.openFence(in: lines) != nil
    }

    /// Разбор без кэша — точка сверки для теста: результат кэша обязан
    /// совпадать с результатом свежего разбора.
    static func parseUncached(_ source: String, streaming: Bool = false) -> [NoteBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        var blocks: [NoteBlock] = []
        var i = 0
        while i < lines.count {
            // Пропускаем пустые строки между блоками (они разделяют абзацы,
            // но не появляются в AST — как в TipTap).
            if lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                i += 1
                continue
            }

            // Code block — захватывает подряд идущие строки до закрытия.
            if let (block, next) = parseCodeBlock(lines, at: i, streaming: streaming) {
                blocks.append(block); i = next; continue
            }

            if let (block, next) = parseTable(lines, at: i, streaming: streaming) {
                blocks.append(block); i = next; continue
            }

            // Horizontal rule.
            if let (block, next) = parseHorizontalRule(lines, at: i) {
                blocks.append(block); i = next; continue
            }

            // Heading.
            if let (block, next) = parseHeading(lines, at: i, streaming: streaming) {
                blocks.append(block); i = next; continue
            }

            // Blockquote — собираем подряд идущие строки, начинающиеся с `>`.
            if let (block, next) = parseBlockquote(lines, at: i, streaming: streaming) {
                blocks.append(block); i = next; continue
            }

            // List item (bullet / ordered / task). Подряд идущие пункты одного
            // типа и уровня — отдельные блоки (как у `NoteBlock`).
            if let (block, next) = parseListItem(lines, at: i, streaming: streaming) {
                blocks.append(block); i = next; continue
            }

            // Paragraph — все остальные непустые строки до пустой.
            if let (block, next) = parseParagraph(lines, at: i, streaming: streaming) {
                blocks.append(block); i = next; continue
            }

            // Теоретически сюда не попадаем — `parseParagraph` принимает
            // любую непустую строку. На случай регрессии — пропустим строку.
            i += 1
        }
        return blocks.isEmpty ? [NoteBlock(kind: .paragraph)] : blocks
    }

    // MARK: - Блочные элементы

    private static func parseCodeBlock(_ lines: [String], at i: Int, streaming: Bool = false) -> (NoteBlock, Int)? {
        guard let fence = MarkdownCodeSyntax.openingFence(lines[i]) else { return nil }
        var collected: [String] = []
        var j = i + 1
        while j < lines.count {
            if MarkdownCodeSyntax.closesFence(lines[j], fence: fence) { break }
            collected.append(lines[j])
            j += 1
        }
        let language = fence.language
        guard j < lines.count else {
            // Готовый текст без закрытия остаётся абзацем: так маркер не
            // проглатывает чужое. Живой ход рисует уже открытый блок кода.
            guard streaming else { return nil }
            let openText = collected.joined(separator: "\n")
            let openBlock = NoteBlock(kind: .codeBlock(language: language),
                                      runs: [RichRun(text: openText)])
            return (openBlock, lines.count)
        }
        let text = collected.joined(separator: "\n")
        let block = NoteBlock(kind: .codeBlock(language: language),
                              runs: [RichRun(text: text)])
        return (block, j + 1)
    }

    private static func parseHorizontalRule(_ lines: [String], at i: Int) -> (NoteBlock, Int)? {
        let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 3 else { return nil }
        let chars = Set(trimmed)
        guard chars == Set(["-"]) || chars == Set(["*"]) || chars == Set(["_"]) else { return nil }
        return (NoteBlock(kind: .horizontalRule), i + 1)
    }

    private static func parseHeading(_ lines: [String], at i: Int, streaming: Bool = false) -> (NoteBlock, Int)? {
        let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
        var level = 0
        var rest = trimmed
        while rest.hasPrefix("#") { level += 1; rest = String(rest.dropFirst()) }
        guard level >= 1, rest.first == " " else { return nil }
        // H4–H6 не отбрасываем — тулбар даёт только H1–H3, но если в документ
        // попало что-то глубже (например, вставка через агента), клампим до H3,
        // чтобы текст остался заголовком, а не упал в обычный параграф.
        let clamped = min(max(level, 1), 3)
        let text = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
        let runs = parseInline(text, streaming: streaming)
        return (NoteBlock(kind: .heading(level: clamped), runs: runs), i + 1)
    }

    private static func parseBlockquote(_ lines: [String], at i: Int, streaming: Bool = false) -> (NoteBlock, Int)? {
        guard lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") else { return nil }
        var collected: [String] = []
        var j = i
        while j < lines.count {
            let t = lines[j].trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix(">") else { break }
            let body = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
            collected.append(body)
            j += 1
        }
        // Сливаем содержимое в один параграф-внутри-цитаты (TipTap так же:
        // несколько `> абзац` подряд склеиваются в один `blockquote`).
        let text = collected.joined(separator: "\n")
        return (NoteBlock(kind: .blockquote, runs: parseInline(text, streaming: streaming)), j)
    }

    private static func parseListItem(_ lines: [String], at i: Int, streaming: Bool = false) -> (NoteBlock, Int)? {
        let raw = lines[i]
        let indent = leadingSpaces(raw)
        guard indent % 2 == 0 else { return nil }
        let level = indent / 2
        let body = String(raw.dropFirst(indent))
        let (kind, rest) = listPrefix(body)
        guard let kind else { return nil }
        let runs = parseInline(rest.trimmingCharacters(in: .whitespaces), streaming: streaming)
        return (NoteBlock(kind: kind, level: level, runs: runs), i + 1)
    }

    /// GFM tables use the existing native table block, including inline marks.
    private static func tableCells(_ line: String) -> [String] {
        let chars = Array(line.trimmingCharacters(in: .whitespaces))
        var cells: [String] = [], cell = "", fence = 0, i = 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count {
                cell.append(chars[i]); cell.append(chars[i + 1]); i += 2; continue
            }
            if chars[i] == "`" {
                var end = i
                while end < chars.count, chars[end] == "`" { end += 1 }
                let count = end - i
                if fence == 0 { fence = count } else if fence == count { fence = 0 }
                cell += String(repeating: "`", count: count); i = end; continue
            }
            if chars[i] == "|", fence == 0 {
                cells.append(cell); cell = ""
            } else { cell.append(chars[i]) }
            i += 1
        }
        cells.append(cell)
        if chars.first == "|", cells.first == "" { cells.removeFirst() }
        if chars.last == "|", cells.last == "", !cells.isEmpty { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func tableHeader(_ lines: [String], at i: Int) -> [String]? {
        guard i + 1 < lines.count, lines[i].contains("|") else { return nil }
        let header = tableCells(lines[i]), separators = tableCells(lines[i + 1])
        guard !header.isEmpty, header.count == separators.count,
              separators.allSatisfy({ $0.range(of: "^:?-{3,}:?$", options: .regularExpression) != nil }) else { return nil }
        return header
    }

    private static func parseTable(_ lines: [String], at i: Int, streaming: Bool = false) -> (NoteBlock, Int)? {
        guard let header = tableHeader(lines, at: i) else { return nil }
        func row(_ cells: [String], header: Bool) -> NoteTableRow {
            NoteTableRow(cells: cells.map { NoteTableCell(runs: parseInline($0, streaming: streaming), isHeader: header) })
        }
        var rows = [row(header, header: true)], j = i + 2
        while j < lines.count, !lines[j].trimmingCharacters(in: .whitespaces).isEmpty,
              lines[j].contains("|"), !isBlockStart(lines[j]) {
            var cells = Array(tableCells(lines[j]).prefix(header.count))
            while cells.count < header.count { cells.append("") }
            rows.append(row(cells, header: false)); j += 1
        }
        return (NoteBlock(kind: .table(rows: rows)), j)
    }

    private static func parseParagraph(_ lines: [String], at i: Int, streaming: Bool = false) -> (NoteBlock, Int)? {
        var collected: [String] = []
        var j = i
        while j < lines.count {
            let raw = lines[j]
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { break }
            // Если строка — это «следующий» блочный элемент, отдаём его тому,
            // кто его разбирает; сами собираем только текст до первого блочного.
            if j > i, isBlockStart(lines[j]) || tableHeader(lines, at: j) != nil { break }
            collected.append(raw)
            j += 1
        }
        guard !collected.isEmpty else { return nil }
        let text = collected.joined(separator: "\n")
        return (NoteBlock(kind: .paragraph, runs: parseInline(text, streaming: streaming)), j)
    }

    private static func isBlockStart(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") || trimmed.hasPrefix(">") || MarkdownCodeSyntax.openingFence(trimmed) != nil {
            return true
        }
        if trimmed == "---" || trimmed == "***" || trimmed == "___" { return true }
        let indent = leadingSpaces(line)
        if indent % 2 == 0 {
            let body = String(line.dropFirst(indent))
            if listPrefix(body).kind != nil { return true }
        }
        return false
    }

    // MARK: - Списки

    private static func listPrefix(_ body: String) -> (kind: BlockKind?, rest: String) {
        // `- [ ] ` / `- [x] ` / `- [X] ` — task.
        if body.hasPrefix("- [ ] ") || body.hasPrefix("- [x] ") || body.hasPrefix("- [X] ") {
            let checked = body.hasPrefix("- [x] ") || body.hasPrefix("- [X] ")
            return (.taskItem(checked: checked), String(body.dropFirst(5)).trimmingCharacters(in: .whitespaces))
        }
        // `- ` / `* ` / `+ ` — bullet.
        if body.hasPrefix("- ") || body.hasPrefix("* ") || body.hasPrefix("+ ") {
            return (.bulletItem, String(body.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        // `1. ` / `1) ` — ordered.
        if let dot = body.firstIndex(of: "."), body[body.startIndex..<dot].allSatisfy(\.isNumber) {
            let after = body.index(after: dot)
            if after < body.endIndex, body[after] == " " {
                return (.orderedItem, String(body[body.index(after: after)...]).trimmingCharacters(in: .whitespaces))
            }
        }
        if let paren = body.firstIndex(of: ")"), body[body.startIndex..<paren].allSatisfy(\.isNumber) {
            return (.orderedItem, String(body[body.index(after: paren)...]).trimmingCharacters(in: .whitespaces))
        }
        return (nil, body)
    }

    private static func leadingSpaces(_ s: String) -> Int {
        var n = 0
        for ch in s {
            if ch == " " { n += 1 } else { break }
        }
        return n
    }

    // MARK: - Инлайн

    /// Параграф/заголовок/пункт → массив `RichRun`. Распознаёт **bold**,
    /// *italic*, ~~strike~~, `code`, [txt](url). Экранирование — обратный
    /// слэш перед символом разметки; внутри `code` и url экранирование
    /// игнорируется. Соседние text-ноды с одним и тем же набором марок
    /// склеиваются — не плодим runs.
    static func parseInline(_ source: String, streaming: Bool = false) -> [RichRun] {
        var runs: [RichRun] = []
        var text = ""
        let marks = MarkSet()

        func flush() {
            if text.isEmpty { return }
            runs.append(RichRun(
                text: text,
                bold: marks.bold,
                italic: marks.italic,
                strike: marks.strike,
                code: marks.code,
                linkHref: marks.link
            ))
            text = ""
        }

        func appendStyled(_ inner: String, streaming: Bool, _ mark: (inout RichRun) -> Void) {
            guard !inner.isEmpty else { return }
            runs.append(contentsOf: parseInline(inner, streaming: streaming).map { var run = $0; mark(&run); return run })
        }

        var i = source.startIndex
        while i < source.endIndex {
            let ch = source[i]
            // Экранированный символ — пропускаем слэш, кладём сам символ.
            if ch == "\\", let next = source.index(i, offsetBy: 1, limitedBy: source.endIndex), next < source.endIndex {
                let escaped = source[next]
                if isPunctuation(escaped) {
                    text.append(escaped)
                    i = source.index(after: next)
                    continue
                }
            }
            // `code` — ряд обратных кавычек и закрывающий ряд той же длины.
            // Внутри — сырой текст без дальнейшей разметки (CommonMark).
            // Незакрытый готовый текст остаётся буквальным целиком.
            if ch == "`" {
                let runLength = MarkdownCodeSyntax.runLength(source, at: i, marker: "`")
                let contentStart = source.index(i, offsetBy: runLength)
                if let close = MarkdownCodeSyntax.closingBacktickRun(source, from: contentStart, length: runLength) {
                    flush()
                    let inner = String(source[contentStart..<close.lowerBound])
                    runs.append(RichRun(text: inner, code: true))
                    i = close.upperBound
                    continue
                }
                if streaming {
                    flush()
                    let inner = String(source[contentStart...])
                    if !inner.isEmpty { runs.append(RichRun(text: inner, code: true)) }
                    break
                }
                text.append(contentsOf: source[i..<contentStart])
                i = contentStart
                continue
            }
            // ***[bold+italic]*** — полный ряд из трёх *; обрабатывается до
            // пары `**`, иначе закрывающая тройка распадалась на bold и `*`.
            if ch == "*" {
                let runLength = MarkdownCodeSyntax.runLength(source, at: i, marker: "*")
                if runLength == 3,
                   let close = matchDelimited(source, at: i, delim: "*", length: 3, allowItalicInside: false) {
                    flush()
                    let contentStart = source.index(close.lowerBound, offsetBy: 3, limitedBy: source.endIndex) ?? close.upperBound
                    let contentEnd = source.index(close.upperBound, offsetBy: -3, limitedBy: close.lowerBound) ?? close.upperBound
                    let inner = String(source[contentStart..<contentEnd])
                    runs.append(contentsOf: parseInline(inner, streaming: streaming)
                        .map { var r = $0; r.bold = true; r.italic = true; return r })
                    i = close.upperBound
                    continue
                }
                if streaming, runLength == 3,
                   let contentStart = streamingOpen(source, at: i, delim: "*", length: 3) {
                    flush()
                    appendStyled(String(source[contentStart...]), streaming: true) { $0.bold = true; $0.italic = true }
                    break
                }
            }
            // **[bold]** — ровно два * по краям, без третьего подряд.
            if ch == "*", let close = matchDelimited(source, at: i, delim: "*", length: 2, allowItalicInside: true) {
                flush()
                let contentStart = source.index(close.lowerBound, offsetBy: 2, limitedBy: source.endIndex) ?? close.upperBound
                // close.upperBound указывает на позицию ПОСЛЕ закрывающего
                // разделителя — отступаем назад на длину, чтобы исключить
                // сам разделитель из inner (раньше он туда попадал).
                let contentEnd = source.index(close.upperBound, offsetBy: -2, limitedBy: close.lowerBound) ?? close.upperBound
                let inner = String(source[contentStart..<contentEnd])
                runs.append(contentsOf: parseInline(inner, streaming: streaming)
                    .map { var r = $0; r.bold = true; return r })
                i = close.upperBound
                continue
            }
            if streaming, ch == "*", let contentStart = streamingOpen(source, at: i, delim: "*", length: 2) {
                flush()
                appendStyled(String(source[contentStart...]), streaming: true) { $0.bold = true }
                break
            }
            // *[italic]* — одиночные *.
            if ch == "*", let close = matchDelimited(source, at: i, delim: "*", length: 1, allowItalicInside: false) {
                flush()
                let contentStart = source.index(after: close.lowerBound)
                let contentEnd = source.index(close.upperBound, offsetBy: -1, limitedBy: close.lowerBound) ?? close.upperBound
                let inner = String(source[contentStart..<contentEnd])
                runs.append(contentsOf: parseInline(inner, streaming: streaming)
                    .map { var r = $0; r.italic = true; return r })
                i = close.upperBound
                continue
            }
            if streaming, ch == "*", let contentStart = streamingOpen(source, at: i, delim: "*", length: 1) {
                flush()
                appendStyled(String(source[contentStart...]), streaming: true) { $0.italic = true }
                break
            }
            // ~~[strike]~~
            if ch == "~", let close = matchDelimited(source, at: i, delim: "~", length: 2, allowItalicInside: false) {
                flush()
                let contentStart = source.index(close.lowerBound, offsetBy: 2, limitedBy: source.endIndex) ?? close.upperBound
                let contentEnd = source.index(close.upperBound, offsetBy: -2, limitedBy: close.lowerBound) ?? close.upperBound
                let inner = String(source[contentStart..<contentEnd])
                runs.append(contentsOf: parseInline(inner, streaming: streaming)
                    .map { var r = $0; r.strike = true; return r })
                i = close.upperBound
                continue
            }
            if streaming, ch == "~", let contentStart = streamingOpen(source, at: i, delim: "~", length: 2) {
                flush()
                appendStyled(String(source[contentStart...]), streaming: true) { $0.strike = true }
                break
            }
            // [txt](url) — ссылка. Текст внутри `[]` парсится как инлайн (без
            // рекурсии ссылок), URL — буквально между `(` и `)`, без самих скобок.
            if ch == "[", let mid = source[i...].firstIndex(of: "]"),
               let paren = source[source.index(after: mid)..<source.endIndex].firstIndex(of: ")"),
               source[source.index(after: mid)..<paren].hasPrefix("(") {
                flush()
                let labelStart = source.index(after: i)
                let labelEnd = mid
                let urlStart = source.index(after: source.index(after: mid)) // пропускаем "("
                let label = String(source[labelStart..<labelEnd])
                let url = String(source[urlStart..<paren])
                runs.append(contentsOf: parseInline(label, streaming: streaming)
                    .map { var r = $0; r.linkHref = url; return r })
                i = source.index(after: paren)
                continue
            }
            if streaming, ch == "[", let link = streamingLink(source, at: i) {
                flush()
                if !link.label.isEmpty {
                    runs.append(contentsOf: parseInline(link.label, streaming: true)
                        .map { var r = $0; r.linkHref = link.href; return r })
                }
                i = link.next
                continue
            }
            text.append(ch)
            i = source.index(after: i)
        }
        flush()
        return runs
    }

    /// Живой ход: открывающая пара без второй. Возвращает начало текста после
    /// маркера. Пробел после маркера и более длинный ряд — не открытие.
    private static func streamingOpen(_ source: String, at start: String.Index, delim: Character, length: Int) -> String.Index? {
        guard let after = source.index(start, offsetBy: length, limitedBy: source.endIndex) else { return nil }
        guard source[start..<after].allSatisfy({ $0 == delim }) else { return nil }
        if after < source.endIndex, source[after] == delim { return nil }
        let leftOK = isBoundary(source, before: start)
            || (source[start] == delim && !isAlphanumeric(source, before: start))
        guard leftOK else { return nil }
        if after < source.endIndex, source[after].isWhitespace || source[after].isNewline { return nil }
        return after
    }

    /// Живой ход: `[` без готовой пары. Скобки и недописанный адрес в текст не попадают.
    private static func streamingLink(_ source: String, at i: String.Index) -> (label: String, href: String, next: String.Index)? {
        guard isBoundary(source, before: i) else { return nil }
        let labelStart = source.index(after: i)
        guard let mid = source[labelStart...].firstIndex(of: "]") else {
            return (String(source[labelStart...]), "tf-stream:", source.endIndex)
        }
        let label = String(source[labelStart..<mid])
        let afterBracket = source.index(after: mid)
        guard afterBracket < source.endIndex, source[afterBracket] == "(" else {
            // Закрытая скобка без адреса — буквальный текст, а не ссылка.
            // Живое оформление остаётся только у открытого хвоста без `]`.
            return nil
        }
        let urlStart = source.index(after: afterBracket)
        let paren = source[urlStart...].firstIndex(of: ")") ?? source.endIndex
        let href = String(source[urlStart..<paren])
        let next = paren < source.endIndex ? source.index(after: paren) : source.endIndex
        return (label, href.isEmpty ? "tf-stream:" : href, next)
    }

    /// Ищет закрывающий разделитель (run из `length` одинаковых символов)
    /// с теми же правилами, что в CommonMark: открывающий и закрывающий
    /// разделители окружены пробелами/punctuation или границами строки.
    /// `allowItalicInside=true` — для `**` (внутри может быть `*italic*`).
    private static func matchDelimited(_ source: String, at start: String.Index, delim: Character, length: Int, allowItalicInside: Bool) -> Range<String.Index>? {
        let end = source.endIndex
        // Сначала проверяем само открытие: `*b` не является парой `**`.
        // Пустая пара тоже не несёт содержимого и не должна съедать текст
        // при рекурсивном разборе незавершённого живого выделения.
        guard let openingEnd = source.index(start, offsetBy: length, limitedBy: end),
              source[start..<openingEnd].allSatisfy({ $0 == delim }) else { return nil }
        var j = openingEnd
        while j < end {
            // Закрытие — `length` одинаковых символов подряд.
            var k = j
            var count = 0
            while k < end, source[k] == delim, count < length {
                k = source.index(after: k); count += 1
            }
            guard count == length else {
                // Не хватило — двигаем j на одну позицию и пробуем снова.
                j = source.index(after: j); continue
            }
            guard j > openingEnd else { j = k; continue }
            // Границы (CommonMark): слева и справа от разделителей не должно
            // быть «обычных» символов — иначе это просто символы в слове.
            let leftOK = isBoundary(source, before: start)
                || source[start] == delim && !isAlphanumeric(source, before: start)
            let rightOK = isBoundary(source, at: k)
                || (source.index(k, offsetBy: -1, limitedBy: start).map { source[$0] == delim } ?? false)
            if !(leftOK && rightOK) {
                j = source.index(after: j); continue
            }
            _ = allowItalicInside
            return start..<k
        }
        return nil
    }

    private static func isBoundary(_ s: String, before i: String.Index) -> Bool {
        guard let prev = s.index(i, offsetBy: -1, limitedBy: s.startIndex), prev >= s.startIndex else { return true }
        let ch = s[prev]
        return ch.isWhitespace || ch.isNewline || isPunctuation(ch)
    }

    private static func isBoundary(_ s: String, at i: String.Index) -> Bool {
        guard i < s.endIndex else { return true }
        let ch = s[i]
        return ch.isWhitespace || ch.isNewline || isPunctuation(ch)
    }

    private static func isAlphanumeric(_ s: String, before i: String.Index) -> Bool {
        guard let prev = s.index(i, offsetBy: -1, limitedBy: s.startIndex), prev >= s.startIndex else { return false }
        return s[prev].isLetter || s[prev].isNumber
    }

    private static func isPunctuation(_ ch: Character) -> Bool {
        // CommonMark punctuation: набор ASCII-символов, которые могут
        // экранироваться. Сюда же добавим скобки/звёздочки — без этого
        // экранирование не работало бы.
        switch ch {
        case "!", "\"", "#", "$", "%", "&", "'", "(", ")", "*", "+", ",", "-", ".", "/",
             ":", ";", "<", "=", ">", "?", "@", "[", "\\", "]", "^", "_", "`", "{", "|",
             "}", "~":
            return true
        default:
            return false
        }
    }

    /// Внутренний снимок набора активных марок при проходе по инлайну.
    private struct MarkSet {
        var bold = false
        var italic = false
        var strike = false
        var code = false
        var link: String? = nil
    }
}

// ═══════════ [NoteBlock] → Markdown ═══════════
//
// Зеркало парсера: тот же набор блоков и марок, обратное направление.
// Используется и при сохранении документа, и при миграции TipTap-JSON
// (TipTapToMarkdown переводит AST в markdown, а не сохраняет напрямую —
// чтобы можно было положиться на единый кодер для всего).
//
// Чего осознанно НЕ делает:
//   • underline / highlight → НЕ кодируются (Obsidian-специфика, см.
//     комментарий у `MarkdownParser.parse`). Если в AST они остались после
//     миграции старых TipTap-заметок, текст просто выйдет без марки — потери
//     отмечены в карточке LOCK-142.
//   • tables → кодируются как обычный текст по ячейкам (TipTapToMarkdown
//     сам решает, как именно раскладывать; см. там).
//   • nested blockquote не поддерживается — TipTap у нас их не создаёт.

enum MarkdownEncoder {

    static func encode(_ blocks: [NoteBlock]) -> String {
        var out: [String] = []
        for block in blocks {
            switch block.kind {
            case .paragraph:
                out.append(encodeInline(block.runs))

            case .heading(let level):
                let hashes = String(repeating: "#", count: max(1, min(level, 3)))
                out.append("\(hashes) \(encodeInline(block.runs))")

            case .bulletItem:
                let indent = String(repeating: "  ", count: block.level)
                out.append("\(indent)- \(encodeInline(block.runs))")

            case .orderedItem:
                let indent = String(repeating: "  ", count: block.level)
                out.append("\(indent)1. \(encodeInline(block.runs))")

            case .taskItem(let checked):
                let indent = String(repeating: "  ", count: block.level)
                let mark = checked ? "[x]" : "[ ]"
                out.append("\(indent)- \(mark) \(encodeInline(block.runs))")

            case .blockquote:
                // Каждая строка текста получает свой `>` — чтобы переносы внутри
                // цитаты не терялись при повторном парсинге.
                let body = encodeInline(block.runs)
                let quoted = body.split(separator: "\n", omittingEmptySubsequences: false)
                    .map { "> \($0)" }
                    .joined(separator: "\n")
                out.append(quoted)

            case .horizontalRule:
                out.append("---")

            case .codeBlock(let language):
                let lang = language ?? ""
                let body = block.runs.first?.text ?? ""
                out.append("```\(lang)\n\(body)\n```")

            case .table:
                // Таблица сериализуется плоско: каждая ячейка = параграф
                // с пометкой (TipTapToMarkdown делает свой формат, тут мы
                // оставляем заглушку чтобы не потерять текст совсем).
                for row in tableRows(block) {
                    for cell in row.cells {
                        out.append(encodeInline(cell.runs))
                    }
                }
            }
        }
        // Блоки разделяются пустой строкой — CommonMark.
        return out.joined(separator: "\n\n")
    }

    /// Прогон → строка с экранированием спецсимволов маркдауна в обычном
    /// тексте (но НЕ внутри `code`/url — там содержимое литерально).
    static func encodeInline(_ runs: [RichRun]) -> String {
        var out = ""
        for run in runs {
            if run.code {
                out.append("`\(run.text)`")
                continue
            }
            if let href = run.linkHref, !href.isEmpty {
                let label = applyMarks(run, escaping: true)
                out.append("[\(label)](\(href))")
                continue
            }
            out.append(applyMarks(run, escaping: true))
        }
        return out
    }

    private static func applyMarks(_ run: RichRun, escaping: Bool) -> String {
        let raw = escaping ? escape(run.text) : run.text
        var s = raw
        if run.italic { s = "*\(s)*" }
        if run.bold { s = "**\(s)**" }
        if run.strike { s = "~~\(s)~~" }
        return s
    }

    /// Экранируем символы, которые в «обычном» инлайне могут начать разметку.
    /// Делается ДО applyMarks — чтобы `*` внутри `**bold**` не экранировался
    /// (это уже разделитель). Внутри `code` и url экранирование не идёт
    /// (см. encodeInline).
    private static func escape(_ s: String) -> String {
        var out = ""
        for ch in s {
            switch ch {
            case "\\", "`", "*", "_", "{", "}", "[", "]", "(", ")",
                 "#", "+", "-", ".", "!", "|", "<", ">", "~":
                out.append("\\")
                out.append(ch)
            default:
                out.append(ch)
            }
        }
        return out
    }

    private static func tableRows(_ block: NoteBlock) -> [NoteTableRow] {
        if case .table(let rows) = block.kind { return rows }
        return []
    }
}
