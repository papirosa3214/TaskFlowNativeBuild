import SwiftUI

/// Отображает только подготовленные сервером блоки; исходный текст не разбирает.
struct RoleReplyMarkdown: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text == rhs.text && lhs.color == rhs.color && lhs.allowsCommands == rhs.allowsCommands && lhs.fade == rhs.fade && lhs.isStreaming == rhs.isStreaming && lhs.serverBlocks == rhs.serverBlocks && lhs.prepared == rhs.prepared && lhs.usesChatTables == rhs.usesChatTables && lhs.textGroup == rhs.textGroup && lhs.streamReveal == rhs.streamReveal && lhs.streamRevealCharactersAfter == rhs.streamRevealCharactersAfter
    }

    let text: String
    var color: Color = .tfChatText
    var allowsCommands = false
    /// Проявление хвоста у идущего ответа (30.09.2026); nil — готовый текст.
    var fade: RoleTextFade?
    var isStreaming = false
    /// Контекст сообщения для отметок checklist-виджета (карточка 21842242).
    /// nil — ответ не из переписки (карточка задачи, превью): виджет рисуется,
    /// но отметка никуда не уходит. В сравнении (`==`) не участвует: ключи и
    /// отправка привязаны к сообщению, а не к тексту куска.
    var checklist: ChecklistSyncContext? = nil
    /// Ответ, уже разобранный сервером (26.10.2026): есть — рисуем блоки и
    /// текст сам не раскладываем; nil означает отсутствие подготовленных данных.
    var serverBlocks: [ChatServerBlock]? = nil
    /// Куски, уже собранные из блоков сервера (живой ход: блок, обрезанный по
    /// открытой части). Есть — текст не раскладывается.
    var prepared: [ChatRichSegment]? = nil
    /// Таблица блока `table` — та же тёмная `ChatTableView`, что и таблица в тексте
    /// ответа (владелец 17.11.2026: «почему ты не используешь тёмный фон и красные
    /// линии, а делаешь таблицы светло-серыми»).
    var usesChatTables = true
    /// Рассуждения используют собственную группу внутри Markdown, а не внешний font.
    var textGroup: TFChatTypeGroup = .body
    /// Optional display-only timing from Chat V1. Other consumers are unchanged.
    var streamReveal: ChatV1RevealWave? = nil
    var streamRevealCharactersAfter = 0
    /// Жирный читает «Подзаголовок» — без этого счётчика `.equatable()` не
    /// перерисует ответ при смене ступени в настройках.
    @AppStorage(TFTypeScale.revisionKey) private var typeRevision = 0

    var body: some View {
        let _ = typeRevision
        let segments = prepared
            ?? serverBlocks.map { ChatRichContent.segments(fromServer: $0, key: text) }
            ?? []
        if segments.count == 1, case .document(let blocks, _) = segments[0] {
            documentBody(blocks)
        } else if segments.isEmpty {
            if !text.isEmpty {
                fallbackBody
            }
        } else {
            // Таблицы, виджеты и артефакты (владелец 01.10.2026) — своими
            // видами; текст между ними — как раньше. Хвост идущего ответа
            // проявляется по всему тексту, а не у каждого куска отдельно.
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                // Ключ куска — вид и порядковый номер среди своего вида, а не
                // номер в списке: когда посреди ответа встаёт таблица, абзац
                // за ней не пересоздаётся и не мигает (владелец 07.11.2026).
                let keys = Self.segmentKeys(segments)
                let after = streamReveal == nil ? [] : Self.charactersAfterSegments(segments)
                ForEach(Array(zip(keys, segments.indices)), id: \.0) { pair in
                    segmentView(segments[pair.1], fade: Self.tailFade(fade, isLast: pair.1 == segments.count - 1),
                                widgetKey: widgetKey(in: segments, at: pair.1),
                                streamCharactersAfter: streamRevealCharactersAfter + (after.isEmpty ? 0 : after[pair.1]))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Готовое сообщение — одна история на всё (печать сверху вниз).
            .roleReveal(fade?.revealsForward == true ? fade : nil)
        }
    }

    /// Сервер не прислал блоки — это старое сообщение, ответ без структуры
    /// или упавший конверт. Рисуем сам текст его markdown-разметкой, а не
    /// заглушкой: парсер тот же, что у заметок (заголовки, списки, цитаты,
    /// код, инлайн). Виджеты, таблицы данных и кнопки так не появятся — их
    /// готовит сервер, для них нужны блоки.
    ///
    /// Владелец 14.11.2026: «телефон умеет markdown, почему ты его не
    /// используешь» — вот здесь он и используется.
    @ViewBuilder
    private var fallbackBody: some View {
        let blocks = MarkdownParser.parse(text, cached: !isStreaming, streaming: isStreaming)
        if blocks.isEmpty {
            Text("Не удалось получить подготовленное содержимое")
                .foregroundStyle(Color.tfSub)
        } else {
            documentBody(blocks)
        }
    }

    static func charactersAfterSegments(_ segments: [ChatRichSegment]) -> [Int] {
        var result = Array(repeating: 0, count: segments.count)
        var sum = 0
        for index in segments.indices.reversed() {
            result[index] = sum
            sum += ChatRichContent.characterCount(segments[index])
        }
        return result
    }

    /// Номер блока виджета в сообщении — тем же порядком, каким их считает
    /// сервер: счёт идёт по блокам ```widget, а не по кускам ответа. Без
    /// контекста переписки (nil) не нужен.
    private func widgetKey(in segments: [ChatRichSegment], at segmentIndex: Int) -> String? {
        guard checklist != nil else { return nil }
        let widgetBlocks = segments.prefix(segmentIndex).filter {
            if case .widget = $0 { return true } else { return false }
        }
        return String(widgetBlocks.count)
    }

    @ViewBuilder
    private func segmentView(_ segment: ChatRichSegment, fade: RoleTextFade?, widgetKey: String?, streamCharactersAfter: Int) -> some View {
        switch segment {
        case .document(let blocks, _):
            documentBody(blocks, fade: fade, streamCharactersAfter: streamCharactersAfter)
        case .table(let table):
            ChatTableView(table: table, color: color, textGroup: textGroup)
        case .widget(let json):
            ChatWidgetView(json: json, widgetKey: widgetKey, checklist: checklist)
        case .structuredJSON(let json):
            ChatStructuredOutputView(json: json, checklist: checklist, allowsCommands: allowsCommands && fade == nil, usesChatTables: usesChatTables)
        case .structuredJSONStreaming(let json):
            ChatStructuredOutputView(json: json, isStreaming: true, checklist: checklist, usesChatTables: usesChatTables)
        case .html(let html):
            ChatHTMLView(html: html, allowsCommands: allowsCommands && fade == nil)
        case .pending(let kind):
            if kind == .widget {
                // Скелетон, а не «Готовлю виджет…»: визуальный язык §5.2 прямо
                // запрещает спиннер внутри виджета и требует геометрию итогового
                // блока, иначе при появлении данных карточка прыгает.
                WidgetSkeletonCard()
            } else if kind == .structuredJSON {
                WidgetCard(title: "Структурированный ответ") {
                    HStack(spacing: TFSpacing.sm) {
                        ProgressView()
                        Text("Собираю блоки ответа…")
                            .tfText(.body)
                            .foregroundStyle(Color.tfSub)
                    }
                }
            } else {
                TFCard(padding: TFSpacing.md, surface: .dark, radius: TFRadius.xl) {
                    HStack(spacing: TFSpacing.sm) {
                        ProgressView()
                        Text("Собираю интерактив…")
                            .tfText(.body)
                            .foregroundStyle(Color.tfSub)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// Блоки текста — разобранные здесь или пришедшие с сервера готовыми.
    @ViewBuilder
    private func documentBody(_ parsed: [NoteBlock], fade: RoleTextFade?? = .none, streamCharactersAfter: Int? = nil) -> some View {
        let fade: RoleTextFade? = fade ?? self.fade
        let blocks = Self.numbered(parsed)
        let after = streamReveal == nil ? [] : Self.charactersAfter(parsed)
        let tail = streamCharactersAfter ?? streamRevealCharactersAfter
        // Один `roleReveal` на всё дерево: иначе каждый `Text` заводит свою
        // историю и абзацы одной длины проявляются синхронно (владелец
        // 03.11.2026). Общая история слотов печатает сверху вниз.
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            // Индекс, а не id блока: парсер раздаёт новые UUID на каждый
            // разбор, а живой текст разбирается заново каждые 150 мс.
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, item in
                // Идущий ответ: проявляется только последний, растущий блок;
                // все выше уже напечатаны. Одна история на все блоки путала
                // их длины — от заголовков оставались первые буквы
                // (владелец 07.11.2026, скрин «Д / И / Итог»).
                let window = after.isEmpty ? nil : streamReveal?.window(
                    charactersAfter: tail + after[index],
                    visibleLength: item.block.runs.reduce(0) { $0 + $1.text.count })
                blockView(item.block, number: item.number, streamWindow: window)
                    .roleReveal(fade?.revealsForward == false
                                ? Self.tailFade(fade, isLast: index == blocks.count - 1) : nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Готовое сообщение — одна история на всё дерево (печать сверху вниз).
        .roleReveal(fade?.revealsForward == true ? fade : nil)
    }

    /// Сколько символов идёт после каждого блока — хвост проявляется по
    /// всему тексту, а не у каждого абзаца отдельно.
    static func charactersAfter(_ blocks: [NoteBlock]) -> [Int] {
        var result = Array(repeating: 0, count: blocks.count)
        var sum = 0
        for index in blocks.indices.reversed() {
            result[index] = sum
            sum += blocks[index].runs.reduce(0) { $0 + $1.text.count } + 1
        }
        return result
    }

    /// Номер у пунктов нумерованного списка: подряд идущие на одном уровне.
    static func numbered(_ blocks: [NoteBlock]) -> [(block: NoteBlock, number: Int)] {
        var counters: [Int: Int] = [:]
        var result: [(NoteBlock, Int)] = []
        for block in blocks {
            if case .orderedItem = block.kind {
                let next = (counters[block.level] ?? 0) + 1
                counters[block.level] = next
                counters = counters.filter { $0.key <= block.level }
                result.append((block, next))
            } else {
                if !block.kind.isListItem { counters = [:] }
                result.append((block, 0))
            }
        }
        return result
    }

    @ViewBuilder
    private func blockView(_ block: NoteBlock, number: Int, streamWindow: ChatV1RevealWindow?) -> some View {
        switch block.kind {
        case .paragraph:
            inline(block, streamWindow: streamWindow)
        case .heading(let level):
            // Заголовок ответа — группа «Заголовок» шкалы чата; h1 чуть крупнее h2.
            inline(block, liftBold: false,
                   baseFont: .tfChat(.heading, weight: .semibold, scale: level <= 1 ? 1.15 : 1),
                   streamWindow: streamWindow)
                .padding(.top, TFSpacing.xs)
        case .bulletItem:
            listRow(marker: Text("•"), block: block, streamWindow: streamWindow)
        case .orderedItem:
            listRow(marker: Text("\(number)."), block: block, streamWindow: streamWindow)
        case .taskItem(let checked):
            listRow(marker: Text(Image(systemName: checked ? "checkmark.square" : "square")), block: block, streamWindow: streamWindow)
        case .blockquote:
            HStack(alignment: .top, spacing: TFSpacing.sm) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.tfStroke)
                    .frame(width: 3)
                inline(block, streamWindow: streamWindow)
                    .foregroundStyle(Color.tfSub)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .codeBlock(let language):
            if MermaidRenderPolicy.disposition(language: language, source: block.plainText, streaming: isStreaming) != .code {
                MermaidDiagramView(source: block.plainText)
            } else if language?.lowercased() == "plan" {
                ResolutionPlanBlock(plan: block.runs.map(\.text).joined())
            } else if allowsCommands && fade == nil && language?.lowercased() == "bash" {
                BashCommandBlock(command: block.runs.map(\.text).joined())
                    .id(block.runs.map(\.text).joined())
            } else {
            TFCard(padding: 0, surface: .dark, radius: TFRadius.md) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(block.runs.map(\.text).joined())
                        .font(.tfChat(textGroup == .thinking ? .thinking : .mono, design: .monospaced))
                        .foregroundStyle(color)
                        .textSelection(.enabled)
                        .padding(TFSpacing.md)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            }
        case .horizontalRule:
            Divider()
        case .table(let rows):
            StructuredDocumentBlocksView(blocks: [.table(rows)], chatGroup: textGroup == .thinking ? .thinking : nil)
        }
    }

    private func listRow(marker: Text, block: NoteBlock, streamWindow: ChatV1RevealWindow?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
            marker
                .font(.tfChat(textGroup == .thinking ? .thinking : .body))
                .foregroundStyle(Color.tfSub)
                .frame(minWidth: 14, alignment: .trailing)
            inline(block, streamWindow: streamWindow)
        }
        .padding(.leading, CGFloat(block.level) * TFSpacing.lg)
    }

    /// `liftBold` — увеличивать ли жирное на ступень. В обычном тексте да,
    /// в заголовках нет: там жирное и так крупное, и лишний шаг вверх
    /// сбивал бы уровень (владелец 17.10.2026: жирное сливалось с текстом).
    private func inline(_ block: NoteBlock, liftBold: Bool = true, baseFont: Font? = nil, streamWindow: ChatV1RevealWindow? = nil) -> some View {
        SourceInlineText(pieces: Self.pieces(for: block), color: color, liftBold: liftBold, baseFont: baseFont, textGroup: textGroup, loadsSourceIcons: !isStreaming && textGroup != .thinking)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .chatV1Reveal(streamWindow)
    }

    /// Локальное состояние абзаца: догрузка иконки не меняет блоки сообщения,
    /// кэш текста или соседние строки. Во время стрима ничего не запрашиваем.
    private struct SourceInlineText: View {
        let pieces: [RunPiece]
        let color: Color
        let liftBold: Bool
        let baseFont: Font?
        let textGroup: TFChatTypeGroup
        let loadsSourceIcons: Bool
        @State private var icons: [String: UIImage] = [:]

        var body: some View {
            let hosts = loadsSourceIcons ? Array(Set(pieces.compactMap { $0.link?.sourceIconHost })).sorted() : []
            RoleReplyMarkdown.readableText(pieces, color: color, liftBold: liftBold, baseFont: baseFont, textGroup: textGroup, sourceIcons: icons)
                .task(id: hosts) {
                    for host in hosts.prefix(16) {
                        guard !Task.isCancelled else { return }
                        if icons[host] == nil, let icon = await ChatSourceIconCache.shared.icon(for: host), !Task.isCancelled {
                            icons[host] = icon
                        }
                    }
                }
        }
    }

    /// Кегли — из шкалы «Шрифт чата» (владелец 03.11.2026). Цвет у основного
    /// и жирного один; обычный чуть тише на 5%.
    private static func readableText(_ pieces: [RunPiece], color: Color, liftBold: Bool = true, baseFont: Font? = nil, textGroup: TFChatTypeGroup = .body, sourceIcons: [String: UIImage] = [:]) -> Text {
        let baseFont = textGroup == .thinking ? Font.tfChat(.thinking) : baseFont
        return pieces.reduce(Text("")) { result, piece in
            var text = Text(piece.attributed)
                .fontWeight(piece.bold ? .bold : nil)
                .foregroundColor(color)
            if let baseFont {
                text = text.font(piece.code ? baseFont.monospaced() : baseFont)
            } else if piece.code {
                text = text
                    .font(.tfChat(.mono, design: .monospaced))
                    .foregroundColor(color)
            } else if piece.bold, liftBold {
                text = text
                    .font(.tfChat(.emphasis, weight: .bold))
                    .foregroundColor(color)
            } else {
                text = text.font(.tfChat(.body))
                if liftBold {
                    text = text.foregroundColor(color.opacity(0.94))
                }
            }
            if let link = piece.link {
                // Иконка не отрывается от слова: неразрывный пробел (U+00A0)
                // запрещает перенос между ними (владелец 10.11.2026).
                text = Self.iconText(link.icon,
                                     group: Self.pieceLinkGroup(piece, textGroup: textGroup),
                                     color: Self.linkIconColor(link, fallback: color),
                                     sourceImage: link.sourceIconHost.flatMap { sourceIcons[$0] })
                    + Text("\u{00A0}") + text
            }
            return Text("\(result)\(text)")
        }
    }

    /// Иконка ссылки инлайном в абзаце: `Text(Image(...))` — единственный
    /// способ положить картинку внутрь текста в SwiftUI без UIKit-текста.
    /// Кегль иконки — от кегля слова, а не натуральный размер картинки:
    /// 16-пиксельная картинка садилась низом на базовую линию и торчала выше
    /// строчных букв (владелец 10.11.2026: «иконочки чуть выше текста»).
    /// `baselineOffset` опускает её на оптический центр строки.
    /// Значок ссылки — тем же цветом, что её подпись: заметка и TaskFlow
    /// голубые, файл — цветом языка, ссылка в браузер — сиреневая
    /// (владелец 19.11.2026: «ярлычок — в цвет ссылки, везде»).
    static func linkIconColor(_ link: ChatLinkPresentation.Presentation, fallback: Color) -> Color {
        link.tint.map(ChatBadgePalette.color) ?? fallback
    }

    static func iconText(_ icon: ChatLinkPresentation.Icon,
                         group: TFChatTypeGroup = .body,
                         color: Color = .tfText,
                         sourceImage: UIImage? = nil) -> Text {
        // Картинка собирается под кегль слова: высота канвы — как у строки,
        // сама иконка — с заглавную букву, низом ровно на базовой линии.
        // `baselineOffset` больше не нужен: раньше им подгоняли натуральный
        // размер ассета, и иконка то торчала, то проваливалась
        // (владелец 10.11.2026: «сделай, чтобы на одной линии»).
        Text(Image(uiImage: ChatInlineIcon.image(icon, pointSize: group.size,
                                                 color: UIColor(color), sourceImage: sourceImage)))
            .baselineOffset(ChatInlineIcon.layout(pointSize: group.size).baselineOffset)
    }

    /// Группа шкалы, в которой нарисовано слово: у кода — моно, у заголовка —
    /// заголовок, у жирного — жирное, иначе кегль абзаца.
    private static func pieceLinkGroup(_ piece: RunPiece, textGroup: TFChatTypeGroup) -> TFChatTypeGroup {
        if piece.code { return .mono }
        if textGroup == .heading || textGroup == .thinking { return textGroup }
        if piece.bold { return .emphasis }
        return textGroup
    }

    /// Готовый кусок текста: разметка прогона и признаки начертания.
    struct RunPiece {
        let attributed: AttributedString
        let bold: Bool
        let code: Bool
        /// Ссылка: иконка хоста и короткая подпись (владелец 10.11.2026 —
        /// «визуал отображения всяких ссылок»).
        var link: ChatLinkPresentation.Presentation? = nil
    }

    /// Кэш готовых кусков текста по блоку.
    ///
    /// Тело ответа пересобирается на каждом кадре проявления (публикация
    /// состояния — каждые 16 мс, 60 Гц), а сборка `AttributedString` стоит
    /// ~2 мкс на прогон (замер 24.10.2026: 131 мкс на 60 прогонов) — это
    /// самая дорогая часть кадра проявления.
    ///
    /// `id` блока детерминирован от содержимого узла и его места
    /// (`ChatRichContent.documentBlocks`), поэтому неизменённые абзацы на
    /// каждой дельте живого хода занимают те же места; пересобирается только
    /// растущий хвост. Ключ — содержимое прогонов, а не `id` блока: парсер
    /// даёт новый `id` на каждый разбор, и ключ по `id` промахивался всегда
    /// (аудит 19.11.2026).
    private static let runPieces = ParsedValueCache<[RunPiece]>(limit: 64)

    /// Куски текста блока — из кэша, если такой текст уже собирался.
    static func pieces(for block: NoteBlock) -> [RunPiece] {
        let key = block.runs.markupCacheKey
        if let cached = runPieces.value(for: key) { return cached }
        let built = block.runs.map { run in
            RunPiece(attributed: attributed([run]), bold: run.bold, code: run.code,
                     link: ChatLinkPresentation.presentationForRun(text: run.text, href: run.linkHref))
        }
        runPieces.set(built, for: key)
        return built
    }

    /// Прогоны с марками → `AttributedString`: жирный/курсив/код/зачёркнутый
    /// через `inlinePresentationIntent` (его понимает `Text`), ссылка — `link`.
    static func attributed(_ runs: [RichRun], chatGroup: TFChatTypeGroup? = nil) -> AttributedString {
        var result = AttributedString()
        for run in runs {
            // Подпись ссылки — короткая (`owner/repo#12`, `File.swift:23`):
            // длинный адрес посреди ответа читать нельзя, а в T3 Code его и
            // не показывают (владелец 10.11.2026).
            // Путь к файлу, набранный простым текстом или в обратных кавычках,
            // тоже получает иконку языка: роль не обязана делать из него
            // ссылку (владелец 10.11.2026 — роли не пользуются инструкцией).
            let link = ChatLinkPresentation.presentationForRun(text: run.text, href: run.linkHref)
            var piece = AttributedString(link?.label ?? run.text)
            var intent: InlinePresentationIntent = []
            if run.bold { intent.insert(.stronglyEmphasized) }
            if run.italic { intent.insert(.emphasized) }
            if run.code { intent.insert(.code) }
            if run.strike { intent.insert(.strikethrough) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            if let chatGroup {
                let group = TFChatTypeGroup(rawValue: TypographyPreferences.chatRunGroup(
                    base: chatGroup.rawValue, bold: run.bold, code: run.code)) ?? chatGroup
                piece.font = .tfChat(group, weight: run.bold ? .bold : chatGroup == .heading ? .semibold : .regular)
            }
            if run.underline { piece.underlineStyle = .single }
            if run.highlight { piece.backgroundColor = Color.tfYellow.opacity(0.35) }
            if let href = run.linkHref, let url = URL(string: href) { piece.link = url }
            // Подпись файла окрашена цветом языка, как в T3: иконка впереди,
            // имя — своим цветом (владелец 10.11.2026).
            if let tint = link?.tint { piece.foregroundColor = ChatBadgePalette.color(tint) }
            result += piece
        }
        return result
    }
}

extension RoleReplyMarkdown {
    /// Превью из готовых блоков сервера: первый блок текста, не длиннее
    /// `limit` символов. Ответ начинается не с текста — превью пустое. `key` — исходный текст для кэша блоков.
    static func previewSegments(of blocks: [ChatServerBlock], key: String, limit: Int = 220) -> [ChatRichSegment] {
        let segments = ChatRichContent.segments(fromServer: blocks, key: key)
        guard case .document(let document, _)? = segments.first, var first = document.first else { return [] }
        let length = first.plainText.count
        if length > limit, let cut = ChatRichContent.truncated([first], fraction: Double(limit) / Double(length)).first {
            first = cut
            first.runs.append(RichRun(text: "…"))
        }
        return [.document([first], chars: first.plainText.count)]
    }
}

/// Таблица из ответа роли (`| a | b |`): шапка, чередование строк,
/// выравнивание колонок из строки-разделителя, горизонтальная прокрутка для
/// широких таблиц. Ячейки понимают инлайн-разметку (**жирный**, `код`, ссылки).
struct ChatTableView: View {
    @AppStorage(TFTypeScale.revisionKey) private var typeRevision = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let table: ChatTable
    var color: Color = .tfText
    var textGroup: TFChatTypeGroup = .body

    /// Шире — перенос строки внутри ячейки, а не бесконечная колонка.
    private static let maxCellWidth: CGFloat = 220
    /// Ниже — колонка с тикером всё равно читается (как в заметке).
    private static let minCellWidth: CGFloat = 44
    private static let paddingH = TFSpacing.sm
    private static let paddingV = TFSpacing.xs

    /// Высота строки данных: 44 pt — высота кнопки, для таблицы это много
    /// (владелец 11.12.2026 про плотность).
    private static let rowMinHeight: CGFloat = 30
    /// Содержимое одной таблицы, готовое к показу: отпечаток, ширины колонок и
    /// размеченные ячейки. Прежде ключ кэша ячеек склеивался из текста всей
    /// таблицы на каждый проход `body` — на большой таблице это давало сотни
    /// склеек строк за кадр (аудит 19.11.2026).
    private final class PreparedTable {
        struct Grid {
            let header: [AttributedString]
            let rows: [[AttributedString]]
        }

        let table: ChatTable
        let fingerprint: Int
        private var grids: [String: Grid] = [:]

        init(table: ChatTable, fingerprint: Int) {
            self.table = table
            self.fingerprint = fingerprint
        }

        /// Ячейки под настройки вида: ступень шрифта, кегль, группа.
        func grid(for key: String, build: () -> Grid) -> Grid {
            if let grid = grids[key] { return grid }
            let grid = build()
            grids[key] = grid
            return grid
        }
    }

    private struct WidthKey: Hashable {
        let content: Int
        let size: Int
        let face: String
    }

    private static let preparedTables = LRUCache<Int, PreparedTable>(limit: 32)
    /// Естественная высота (вместе с шапкой) помогает при пересоздании строки
    /// ленты. Это подсказка для layout, не размер окна и не предел высоты.
    private static let heightCache = ParsedValueCache<CGFloat>(limit: 128)
    /// Ширины колонок — по содержимому и кеглю, один раз на всю жизнь таблицы.
    /// Измерение текста через NSString.size дорогое, а `LazyVStack` пересоздаёт
    /// вьюху на каждой прокрутке, поэтому кэш общий, а не `@State` (владелец
    /// 08.11.2026: «тонкий клиент, телефон не должен считать на кадр»).
    private static let widthCache = LRUCache<WidthKey, [CGFloat]>(limit: 128)
    /// Кегль ячейки — из той же шкалы, что и `.tfText(.body)` (15, растёт от
    /// «Настройки → Шрифт»). Зашитое 15 разъехалось бы с нарисованным текстом.
    @ScaledMetric(relativeTo: .subheadline) private var bodySize: CGFloat = 15

    /// Готовая таблица на содержимое: отпечаток считается один раз за проход,
    /// сама сборка `ChatTable` и ячеек больше не повторяется.
    private var preparedTable: PreparedTable {
        let fingerprint = Self.fingerprint(table)
        if let cached = Self.preparedTables.value(for: fingerprint), cached.table == table {
            return cached
        }
        let prepared = PreparedTable(table: table, fingerprint: fingerprint)
        Self.preparedTables.set(prepared, for: fingerprint)
        return prepared
    }

    /// Отпечаток содержимого — в модели (`ChatTable.contentFingerprint`).
    static func fingerprint(_ table: ChatTable) -> Int { table.contentFingerprint }

    /// Ширины колонок для этой таблицы: из кэша или один раз мерятся здесь.
    /// Кегль входит в ключ — при смене «Настройки → Шрифт» таблица меряется заново.
    private func widths(_ prepared: PreparedTable) -> [CGFloat] {
        // Ключ — тем же шрифтом, каким ячейка рисуется: гарнитура и кегли
        // чата (владелец 13.11.2026: последняя буква уезжала на новую строку).
        let face = TFTypeFace.saved(for: .chat, group: TFChatTypeGroup.body.rawValue)
        let key = WidthKey(
            content: prepared.fingerprint,
            size: Int((TFChatTypeGroup.body.size * 10 + TFChatTypeGroup.heading.size).rounded()),
            face: face.rawValue
        )
        if let cached = Self.widthCache.value(for: key) { return cached }
        let measured = measuredWidths(prepared.table)
        Self.widthCache.set(measured, for: key)
        return measured
    }

    /// Шрифт чата для замера — та же гарнитура и кегль, что у нарисованного текста.
    static func chatUIFont(_ group: TFChatTypeGroup, bold: Bool) -> UIFont {
        let face = TFTypeFace.saved(for: .chat, group: group.rawValue)
        if let names = face.names, let custom = UIFont(name: bold ? names.bold : names.regular, size: group.size) {
            return custom
        }
        return UIFont.systemFont(ofSize: group.size, weight: bold ? .semibold : .regular)
    }

    private func measuredWidths(_ table: ChatTable) -> [CGFloat] {
        // Мерить тем же шрифтом, каким ячейка рисуется (`.tfText(.body)` в чате
        // = шрифт чата группы body, шапка — heading полужирным). Раньше мерили
        // системным 15 pt, а рисовали шрифтом чата — колонка выходила на долю
        // буквы уже, и последняя буква уезжала на новую строку (13.11.2026).
        let font = Self.chatUIFont(.body, bold: false)
        let headerFont = Self.chatUIFont(.heading, bold: true)
        return table.header.indices.map { column in
            var widest: CGFloat = 0
            let cells = ([table.header] + table.rows).compactMap { row in
                row.indices.contains(column) ? row[column] : nil
            }
            for (index, text) in cells.enumerated() {
                let useFont = index == 0 ? headerFont : font
                let measured = text
                    .components(separatedBy: "\n")
                    .reduce(CGFloat.zero) { max($0, ($1 as NSString).size(withAttributes: [.font: useFont]).width) }
                widest = max(widest, ceil(measured))
            }
            // +4: запас на трекинг и округление — чтобы буква не уезжала.
            return min(max(Self.minCellWidth, widest + Self.paddingH * 2 + 4), Self.maxCellWidth)
        }
    }

    // Окошко (владелец 14.10.2026): корпоративная тёмная подложка и рамка, как
    // у виджетов.
    // Шапка и строки сдвигаются по горизонтали вместе. По вертикали таблица
    // занимает естественную высоту и листается только вместе с лентой:
    // отдельный ScrollView перехватывал свайп пользователя и отскакивал на краю.
    var body: some View {
        let _ = typeRevision
        // Всё, что считается по содержимому, считается один раз за проход:
        // ширины, отпечаток, размеченные ячейки.
        let prepared = preparedTable
        // Ширины берутся один раз за проход и раздаются всем строкам: считать
        // их внутри каждой ячейки — это повторный проход по всей таблице.
        let widths = widths(prepared)
        let cellGroup: TFChatTypeGroup = textGroup == .thinking ? .thinking : .body
        let gridKey = "\(typeRevision)\u{1F}\(Int(bodySize.rounded()))\u{1F}\(cellGroup.rawValue)"
        let heightKey = "\(prepared.fingerprint)|\(gridKey)|\(dynamicTypeSize)|"
            + widths.map { String(Double($0)) }.joined(separator: ",")
        let cachedHeight = Self.heightCache.value(for: heightKey)
        let grid = prepared.grid(for: gridKey) {
            Self.buildGrid(table, chatGroup: cellGroup)
        }
        return TFCard(padding: 0, surface: .dark, radius: TFRadius.lg) {
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    headerRow(widths, grid: grid)
                    ForEach(Array(grid.rows.enumerated()), id: \.offset) { rowIndex, _ in
                        bodyRow(rowIndex: rowIndex, isLast: rowIndex == grid.rows.count - 1, widths: widths, grid: grid)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if height > 0 { Self.heightCache.set(height, for: heightKey) }
                }
                // Сетка как в заметке (владелец 08.11.2026: «таблица плавающая,
                // нет вертикальных линий»): вертикали и контур рисуются поверх
                // всей таблицы, чтобы линия была ровной на любой высоте строк.
                .overlay(alignment: .topLeading) { columnDividers(widths) }
                .overlay {
                    RoundedRectangle(cornerRadius: TFRadius.sm)
                        .strokeBorder(Color.tfStroke, lineWidth: TFBorder.width)
                }
                .clipShape(RoundedRectangle(cornerRadius: TFRadius.sm))
            }
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal])
            .frame(idealHeight: cachedHeight)
        }
    }

    private func headerRow(_ widths: [CGFloat], grid: PreparedTable.Grid) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(grid.header.enumerated()), id: \.offset) { column, title in
                cell(title, isHeader: true, column: column, width: widths[column])
            }
        }
        .frame(minHeight: TFHitTarget.min, alignment: .top)
        // Шапка видна как шапка (владелец 08.11.2026: «тёмное, в наших цветах»):
        // тёмно-красная подложка-оттенок того же tfFieldBorder, а не серый.
        .background(Color.tfTile) // design-system-guard: ignore — плоская подложка шапки, TFCard неприменим
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.tfStroke).frame(height: TFBorder.width)
        }
    }

    private func bodyRow(rowIndex: Int, isLast: Bool, widths: [CGFloat], grid: PreparedTable.Grid) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(grid.rows[rowIndex].enumerated()), id: \.offset) { column, value in
                if column < widths.count {
                    cell(value, column: column, width: widths[column])
                }
            }
        }
        .frame(minHeight: Self.rowMinHeight, alignment: .top)
        // У последней строки своей нижней линии нет (владелец 08.11.2026):
        // контур таблицы и так замыкает её снизу, а своя линия читалась как
        // пустая строка с ячейками.
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle().fill(Color.tfStroke).frame(height: TFBorder.width)
            }
        }
    }

    /// Вертикальные разделители между колонками. Ширины те же, что у ячеек,
    /// поэтому линии совпадают с границами столбцов на любой высоте строк.
    private func columnDividers(_ widths: [CGFloat]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(widths.enumerated()), id: \.offset) { index, width in
                Color.clear
                    .frame(width: width)
                    .overlay(alignment: .trailing) {
                        if index < widths.count - 1 {
                            Rectangle().fill(Color.tfStroke).frame(width: TFBorder.width)
                        }
                    }
            }
        }
        .allowsHitTesting(false)
    }

    /// Размеченные ячейки всей таблицы: разбор прогонов идёт один раз на
    /// настройки вида, а не на каждый проход `body`.
    private static func buildGrid(_ table: ChatTable, chatGroup: TFChatTypeGroup) -> PreparedTable.Grid {
        let header = table.header.indices.map { column -> AttributedString in
            let runs = table.headerRuns.flatMap { $0.indices.contains(column) ? $0[column] : nil }
                ?? [RichRun(text: table.header[column])]
            return RoleReplyMarkdown.attributed(runs, chatGroup: chatGroup)
        }
        let rows = table.rows.indices.map { row in
            table.rows[row].indices.map { column -> AttributedString in
                let runs = table.rowRuns.flatMap { allRows in
                    allRows.indices.contains(row) && allRows[row].indices.contains(column) ? allRows[row][column] : nil
                } ?? [RichRun(text: table.rows[row][column])]
                return RoleReplyMarkdown.attributed(runs, chatGroup: chatGroup)
            }
        }
        return PreparedTable.Grid(header: header, rows: rows)
    }

    private func cell(_ attributed: AttributedString, isHeader: Bool = false, column: Int, width: CGFloat) -> some View {
        let alignment = column < table.alignments.count ? table.alignments[column] : .leading
        let content = Text(attributed)
            .foregroundStyle(color)
            .multilineTextAlignment(alignment == .trailing ? .trailing : alignment == .center ? .center : .leading)
        return Group {
            if isHeader {
                content.tfChatText(.heading, weight: .semibold)
            } else {
                content.tfText(.body)
            }
        }
        .frame(width: max(1, width - Self.paddingH * 2), alignment: alignment == .trailing ? .trailing : alignment == .center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Self.paddingH)
        .padding(.vertical, Self.paddingV)
        .frame(width: width, alignment: alignment == .trailing ? .trailing : alignment == .center ? .center : .leading)
        .frame(minHeight: TFHitTarget.min, alignment: .topLeading)
    }


}

extension RoleReplyMarkdown {
    /// Устойчивые ключи кусков: «text-N» для текста, «block-N» для остального
    /// (недописанный блок и он же готовый — один ключ).
    static func segmentKeys(_ segments: [ChatRichSegment]) -> [String] {
        var text = 0, block = 0
        return segments.map { segment in
            switch segment {
            case .document:
                defer { text += 1 }
                return "text-\(text)"
            default:
                defer { block += 1 }
                return "block-\(block)"
            }
        }
    }
}

extension RoleReplyMarkdown {
    /// Хвост идущего ответа — только у последнего куска; у остальных та же
    /// модификация, но без анимации (вью не пересоздаётся, текст виден весь).
    static func tailFade(_ fade: RoleTextFade?, isLast: Bool) -> RoleTextFade? {
        guard var fade, !fade.revealsForward else { return fade }
        if !isLast { fade.isAnimating = false }
        return fade
    }
}

