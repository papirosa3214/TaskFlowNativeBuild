import Foundation

/// Готовые блоки сервера, адаптированные для нативного отображения.
enum ChatRichSegment: Equatable {
    /// Текст, уже разобранный сервером в блоки; `chars` — его длина для проявления.
    case document([NoteBlock], chars: Int)
    case table(ChatTable)
    case widget(String)
    case structuredJSON(String)
    case structuredJSONStreaming(String)
    case html(String)
    case pending(ChatPendingKind)
}

enum ChatPendingKind: Equatable {
    case widget
    case structuredJSON
    case html
}

struct ChatTable: Equatable {
    enum Alignment: Equatable, Hashable { case leading, center, trailing }
    var header: [String]
    var alignments: [Alignment]
    var rows: [[String]]
    /// Ячейки, уже размеченные сервером; клиент разметку не вычисляет.
    var headerRuns: [[RichRun]]? = nil
    var rowRuns: [[[RichRun]]]? = nil

    var columnCount: Int { header.count }
}

extension ChatTable {
    /// Отпечаток содержимого таблицы: текст, выравнивания и серверная разметка.
    /// Сравнивать `ChatTable` целиком на каждом проходе `body` слишком дорого, а
    /// отпечаток считается один раз и переиспользуется в кэшах (аудит 19.11.2026).
    var contentFingerprint: Int {
        var hasher = Hasher()
        hasher.combine(header)
        hasher.combine(alignments)
        hasher.combine(rows)
        if let headerRuns { hasher.combine(headerRuns) }
        if let rowRuns { hasher.combine(rowRuns) }
        return hasher.finalize()
    }
}

enum ChatRichContent {
    /// Языки блоков кода, которые рисуются артефактом, а не кодом.
    static let htmlLanguages: Set<String> = ["html", "artifact"]
    static let widgetLanguages: Set<String> = ["widget", "tf-widget"]
    static let structuredJSONLanguages: Set<String> = ["tf-json"]

    /// Сколько символов текста в куске — для проявления хвоста идущего ответа.
    static func characterCount(_ segment: ChatRichSegment) -> Int {
        switch segment {
        case .document(_, let chars): return chars
        case .table(let table): return (table.header + table.rows.flatMap { $0 }).reduce(0) { $0 + $1.count }
        case .widget, .structuredJSON, .structuredJSONStreaming, .html, .pending: return 0
        }
    }
}

// MARK: - Блоки сервера → куски ответа

extension ChatRichContent {
    /// Готовые блоки сервера (`ChatServerBlock`) → куски для отрисовки. Текст
    /// не раскладывается: документ и ячейки приходят уже разобранными.
    static func segments(fromServer blocks: [ChatServerBlock], key: String) -> [ChatRichSegment] {
        if let cached = serverSegments.value(for: key) { return cached }
        let segments = segmentsUncached(fromServer: blocks)
        serverSegments.set(segments, for: key)
        return segments
    }

    /// Готовые сообщения не меняются: перевод блоков в куски — один раз на текст.
    private static let serverSegments = ParsedValueCache<[ChatRichSegment]>(limit: 64)

    static func segmentsUncached(fromServer blocks: [ChatServerBlock]) -> [ChatRichSegment] {
        blocks.compactMap { block in
            switch block {
            case .doc(let doc, let chars):
                guard let blocks = documentBlocks(doc) else { return nil }
                return .document(blocks, chars: chars)
            case .table(let header, let align, let rows, _):
                return .table(table(header: header, align: align, rows: rows))
            case .widget(let json): return .widget(json)
            case .structuredJSON(let json): return .structuredJSON(json)
            case .structuredJSONStreaming(let json): return .structuredJSONStreaming(json)
            case .html(let html): return .html(html)
            case .pending(let kind):
                switch kind {
                case "widget": return .pending(.widget)
                case "structured_json": return .pending(.structuredJSON)
                case "html": return .pending(.html)
                default: return nil
                }
            case .unknown: return nil
            }
        }
    }

    // MARK: Инкрементальный разбор

    /// Узел документа TipTap → блоки. Ключ — сам узел (`JSONValue`
    /// хешируется по содержимому): на каждой дельте живого хода меняется
    /// только хвост, и готовые абзацы берутся отсюда, перепарсивается лишь
    /// последний недописанный.
    private static let nodeBlocks = LRUCache<JSONValue, [NoteBlock]>(limit: 512)
    /// Таблица по её содержимому — ячейки не размечаются заново на каждой дельте.
    private static let tableCache = LRUCache<JSONValue, ChatTable>(limit: 64)

    /// Блоки документа, собранные по узлам верхнего уровня. `id` блока
    /// детерминирован: от содержимого узла, его места в документе и номера
    /// блока внутри узла. Неизменённый абзац получает тот же `id`, поэтому
    /// кэш готовых кусков `RoleReplyMarkdown.pieces(for:)` попадает, а
    /// SwiftUI не пересоздаёт его строку.
    static func documentBlocks(_ doc: JSONValue) -> [NoteBlock]? {
        guard case .object(let object) = doc, case .array(let nodes)? = object["content"] else {
            guard let object = doc.foundationValue as? [String: Any] else { return nil }
            return NoteDocument.decode(fromObject: object).blocks
        }
        let emptyID = NoteDocument.empty.blocks.first?.id
        var result: [NoteBlock] = []
        for (position, node) in nodes.enumerated() {
            let decoded: [NoteBlock]
            if let cached = nodeBlocks.value(for: node) {
                decoded = cached
            } else {
                let blocks = NoteDocument.decode(fromObject: ["content": [node.foundationValue]]).blocks
                // Узел без блоков декодер отдаёт пустым документом — это не абзац.
                decoded = blocks.count == 1 && blocks[0].id == emptyID ? [] : blocks
                nodeBlocks.set(decoded, for: node)
            }
            let nodeHash = node.hashValue
            for (index, block) in decoded.enumerated() {
                result.append(NoteBlock(id: stableID(nodeHash, position, index),
                                        kind: block.kind, level: block.level, runs: block.runs))
            }
        }
        return result.isEmpty ? NoteDocument.empty.blocks : result
    }

    /// Детерминированный UUID из хеша узла и позиции: два независимых хеша
    /// дают 128 бит. Сид `Hasher` постоянен в пределах запуска — для кэша в
    /// памяти этого достаточно.
    static func stableID(_ nodeHash: Int, _ position: Int, _ index: Int) -> UUID {
        func half(_ salt: UInt8) -> UInt64 {
            var hasher = Hasher()
            hasher.combine(salt)
            hasher.combine(nodeHash)
            hasher.combine(position)
            hasher.combine(index)
            return UInt64(bitPattern: Int64(hasher.finalize()))
        }
        let a = half(1), b = half(2)
        func byte(_ v: UInt64, _ i: Int) -> UInt8 { UInt8(truncatingIfNeeded: v >> (8 * i)) }
        return UUID(uuid: (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6), byte(a, 7),
                           byte(b, 0), byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7)))
    }

    private static func table(header: [JSONValue], align: [String], rows: [[JSONValue]]) -> ChatTable {
        let key = JSONValue.array([.array(header), .array(align.map(JSONValue.string)), .array(rows.map(JSONValue.array))])
        if let cached = tableCache.value(for: key) { return cached }
        let headerRuns = header.map(runs)
        let rowRuns = rows.map { $0.map(runs) }
        let table = ChatTable(
            header: headerRuns.map(plain),
            alignments: align.map { $0 == "center" ? .center : $0 == "trailing" ? .trailing : .leading },
            rows: rowRuns.map { $0.map(plain) },
            headerRuns: headerRuns,
            rowRuns: rowRuns)
        tableCache.set(table, for: key)
        return table
    }

    /// Живой ход: показанное начало реплики → блок сервера, обрезанный по
    /// открытой доле исходного текста. nil — блоков нет (старый сервер).
    /// `scope` — идентичность хода: чужой блок с таким же текстом не берётся.
    static func liveSegments(shown: String, scope: String? = nil, registry: ChatLiveBlockRegistry = .shared) -> [ChatRichSegment]? {
        guard let live = registry.block(startingWith: shown, scope: scope) else { return nil }
        let full = segments(fromServer: [live.block], key: liveCacheKey(live))
        guard live.isProse, case .document(let blocks, _)? = full.first else { return full }
        let fraction = live.source.isEmpty ? 1 : Double(shown.count) / Double(live.source.count)
        return [.document(truncated(blocks, fraction: fraction), chars: shown.count + 1)]
    }

    /// Разметка реплики сессии — одна и та же в живом ходе и в истории.
    /// Сначала ищем целую запись по тексту (тогда показываем ВСЕ блоки ответа),
    /// иначе — один блок по началу текста: это хвост, который ещй пишется.
    static func replySegments(shown: String, scope: String? = nil, registry: ChatLiveBlockRegistry = .shared) -> [ChatRichSegment]? {
        if let live = registry.blocks(for: shown, scope: scope), !live.isEmpty {
            let blocks = live.map(\.block)
            // Ключ кэша — содержимое блоков, а не текст: у двух ходов с
            // одинаковым текстом разметка разная, и общий ключ отдавал одному
            // ходу блоки другого (тест `ChatLiveBlockScopeTests`).
            return segments(fromServer: blocks, key: replyCacheKey(blocks))
        }
        return liveSegments(shown: shown, scope: scope, registry: registry)?.map { segment in
            guard case .document(let blocks, let chars) = segment else { return segment }
            // Частичный абзац не должен занимать кэш полного под тем же id.
            let visible = blocks.map { block in
                var hasher = Hasher()
                hasher.combine(block.id)
                for run in block.runs { hasher.combine(run.text) }
                return NoteBlock(id: stableID(hasher.finalize(), 0, 0),
                                 kind: block.kind, level: block.level, runs: block.runs)
            }
            return .document(visible, chars: chars)
        }
    }

    /// Ключ кэша готовой реплики — по содержимому блоков.
    static func replyCacheKey(_ blocks: [ChatServerBlock]) -> String {
        "reply:" + blocks.map(\.cacheKey).joined(separator: "\u{1}")
    }

    /// Ключ кэша живого куска: тип блока входит в ключ. По одному тексту два
    /// хода с одинаковым текстом, но разной разметкой (документ и виджет)
    /// делили одну запись кэша — и один ответ рисовался блоками другого
    /// (владелец 14.11.2026, вместе с областью реестра).
    ///
    /// Уточнение 14.11.2026 по ревью: тип и размеров мало — двумя ответами с
    /// тем же видимым текстом и тем же числом символов оказывались документ с
    /// метками и без, таблицы одинаковых размеров с разными ячейками. Поэтому
    /// ключ — полное содержимое блока (`ChatServerBlock.cacheKey`).
    static func liveCacheKey(_ live: ChatLiveBlock) -> String {
        "live:" + live.block.cacheKey
    }

    /// Начало документа длиной в долю `fraction` его видимого текста: целые
    /// блоки, затем последний — обрезанный по кускам текста.
    static func truncated(_ blocks: [NoteBlock], fraction: Double) -> [NoteBlock] {
        guard fraction < 1 else { return blocks }
        let total = blocks.reduce(0) { $0 + $1.plainText.count }
        var budget = Int((Double(total) * max(0, fraction)).rounded())
        var result: [NoteBlock] = []
        for block in blocks {
            guard budget > 0 else { break }
            let length = block.plainText.count
            if length <= budget || block.runs.isEmpty {
                result.append(block)
                budget -= length
                continue
            }
            var cut = block
            var runs: [RichRun] = []
            for run in block.runs {
                guard budget > 0 else { break }
                var piece = run
                if run.text.count > budget { piece.text = String(run.text.prefix(budget)) }
                budget -= piece.text.count
                runs.append(piece)
            }
            cut.runs = runs
            result.append(cut)
            break
        }
        return result
    }

    private static func runs(_ cell: JSONValue) -> [RichRun] {
        NoteDocument.decodeInline(cell.foundationValue as? [Any])
    }

    private static func plain(_ runs: [RichRun]) -> String {
        runs.map(\.text).joined()
    }
}
