import SwiftUI

/// Composition libraries retain their own names and schemas; they share only native primitives.
struct OpenUIDemoView: View {
    let node: OpenUINode
    let library: String
    let state: OpenUIWidgetState
    @State private var selectedTab: String?
    var body: some View {
        switch library {
        case "appless": appless
        case "hntimes": newspaper
        case "f1": racing
        case "trip", "trip-chat": travel
        default: Text("Неизвестная библиотека \(library)").tfText(.caption)
        }
    }
    @ViewBuilder private var appless: some View {
        switch node.name {
        case "Card": stack()
        case "CardHeader":
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text(node.text("subtitle")).tfText(.caption).foregroundStyle(Color.tfSub)
                Text(node.text("title")).tfTypeFont(size: 36, weight: .light).accessibilityAddTraits(.isHeader)
            }
        case "TextContent":
            Text(node.text("text")).tfText(node.text("style").hasPrefix("small") ? .caption : .body)
                .fontWeight(node.text("style").contains("heavy") ? .semibold : .regular)
        case "TextCallout":
            GroupBox {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    Text(node.text("title")).tfText(.body).fontWeight(.semibold)
                    Text(node.text("description")).tfText(.caption)
                }
            }
        case "ListBlock":
            VStack(alignment: .leading, spacing: TFSpacing.sm) { heading(node.text("header")); stack("items") }
        case "ListItem":
            Button { state.press(node) } label: {
                HStack(spacing: TFSpacing.sm) {
                    if let image = node.props["leading"]?.openUIObject["src"]?.openUIText { photo(image, alt: node.text("title")).frame(width: 44, height: 44) }
                    else if !node.text("leading").isEmpty { OpenUIIcon(name: node.text("leading")) }
                    VStack(alignment: .leading) { Text(node.text("title")).tfText(.body); Text(node.text("subtitle")).tfText(.caption).foregroundStyle(Color.tfSub) }
                    Spacer()
                    Text(node.text("trailing")).tfText(.caption)
                }
            }.disabled(!state.interactive || state.busy)
        case "Toggle", "Input", "TextArea", "Select", "Slider", "DatePicker", "Button": OpenUIInputView(node: node, library: library, state: state)
        case "FormControl":
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                heading(node.text("label"))
                stack("input")
                if !node.text("hint").isEmpty {
                    Button { selectedTab = selectedTab == node.id ? nil : node.id } label: { Image(systemName: "questionmark.circle") }
                    if selectedTab == node.id { Text(node.text("hint")).tfText(.caption).foregroundStyle(Color.tfSub) }
                }
            }
        case "Form":
            VStack(alignment: .leading, spacing: TFSpacing.md) { stack("fields"); stack("buttons") }
        case "Buttons":
            if node.text("direction") == "column" { stack("buttons") }
            else { HStack { OpenUIChildren(nodes: node.children("buttons"), library: library, state: state) } }
        case "KVList":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                heading(node.text("header"))
                ForEach(rows("rows")) { row in let p = row.value.openUIObject; LabeledContent(p["label"]?.openUIText ?? "", value: p["value"]?.openUIText ?? "").tfText(.body) }
            }
        case "HeroStat":
            VStack(alignment: .leading) {
                Text(node.text("label")).tfText(.caption).foregroundStyle(Color.tfSub)
                Text(node.text("value")).tfTypeFont(size: 44, weight: .light).monospacedDigit()
                Text(node.text("sublabel")).tfText(.caption).foregroundStyle(Color.tfSub)
            }
        case "StatTiles":
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], alignment: .leading) {
                ForEach(rows("items")) { row in
                    let p = row.value.openUIObject
                    GroupBox {
                        VStack(alignment: .leading, spacing: TFSpacing.sm) {
                            Text(p["label"]?.openUIText ?? "").tfText(.caption)
                            Text(p["value"]?.openUIText ?? "").tfTypeFont(size: 28, weight: .semibold)
                            Text(p["delta"]?.openUIText ?? "").tfText(.caption)
                        }
                    }
                }
            }
        case "ImageBlock":
            VStack { photo(node.text("src"), alt: node.text("caption")); Text(node.text("caption")).tfText(.caption) }
        case "PhotoGrid":
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                ForEach(rows("images")) { row in let p = row.value.openUIObject; photo(p["src"]?.openUIText ?? "", alt: p["alt"]?.openUIText ?? "") }
            }
        case "Chips":
            OpenUIFlowLayout {
                ForEach(rows("labels")) { row in Text(row.value.openUIText ?? "").tfText(.caption).padding(6).background(.quaternary, in: Capsule()) }
            }
        case "Bubbles":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                ForEach(rows("messages")) { row in
                    let p = row.value.openUIObject
                    HStack {
                        if p["me"] == .bool(true) { Spacer(minLength: 40) }
                        VStack(alignment: .leading) { Text(p["text"]?.openUIText ?? "").tfText(.body); Text(p["time"]?.openUIText ?? "").tfText(.caption).foregroundStyle(Color.tfSub) }
                            .padding(TFSpacing.sm).background(.quaternary, in: RoundedRectangle(cornerRadius: TFRadius.lg))
                        if p["me"] != .bool(true) { Spacer(minLength: 40) }
                    }
                }
            }
        case "Tabs":
            let tabs = node.children("items")
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                Picker("Раздел", selection: Binding(get: { selectedTab ?? tabs.first?.id ?? "" }, set: { selectedTab = $0 })) {
                    ForEach(tabs) { tab in Text(tab.text("label")).tag(tab.id) }
                }.pickerStyle(.segmented)
                if let tab = tabs.first(where: { $0.id == selectedTab }) ?? tabs.first { OpenUIChildren(nodes: tab.children(), library: library, state: state) }
            }
        case "TabItem": stack()
        case "MapView":
            if let map = node.children("resolved_map").first { OpenUITextView(node: map, library: "intelligent", state: state) }
            else { OpenUIMediaView(subject: node.text("placeName"), showMap: true) }
        case "BarChart", "HorizontalBarChart", "LineChart", "AreaChart", "PieChart": OpenUIChartView(node: node)
        case "Series": OpenUISparkline(values: node.array("values").compactMap(\.openUINumber))
        case "SelectItem": Text(node.text("label")).tfText(.body)
        default: providerNote("Компонент \(node.name) недоступен")
        }
    }
    @ViewBuilder private var travel: some View {
        switch node.name {
        case "Journal": stack("pages")
        case "Chat": stack("blocks")
        case "Bleed":
            ZStack(alignment: .bottomLeading) {
                travelPhoto()
                Text(node.text("title")).tfTypeFont(size: 32, weight: .semibold).padding(TFSpacing.md)
            }
        case "Split", "Quote":
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top) { travelWords; travelPhoto().frame(width: 160) }
                VStack(alignment: .leading) { travelPhoto(); travelWords }
            }
        case "Trio", "Dishes":
            VStack(alignment: .leading) {
                heading(node.text("title"))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))]) { OpenUIChildren(nodes: node.children("dishes"), library: library, state: state) }
                stack("note")
            }
        case "Mosaic", "Prints":
            VStack(alignment: .leading) { heading(node.text("title")); LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))]) { OpenUIChildren(nodes: node.children(node.name == "Mosaic" ? "tiles" : "prints"), library: library, state: state) } }
        case "Dish", "Tile", "Print", "Pick", "Place":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                travelPhoto()
                if node.events.contains("press") { Button(node.text("name", fallback: node.text("label"))) { state.press(node) }.disabled(!state.interactive || state.busy) }
                else { heading(node.text("name", fallback: node.text("caption"))) }
                Text(node.text("price", fallback: node.text("note", fallback: node.text("about")))).tfText(.caption)
            }
        case "Sentence", "Headline", "Pull":
            VStack(alignment: .leading) { Text(node.text("text")).tfTypeFont(size: node.name == "Headline" ? 36 : 28, weight: .medium); Text(node.text("note")).tfText(.caption).italic(); stack("note") }
        case "Heading": heading(node.text("text"))
        case "Text": Text(node.text("text")).tfText(.body)
        case "Route":
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                heading(node.text("title"))
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: TFSpacing.md) {
                        ForEach(node.children("stops")) { stop in
                            VStack(alignment: .leading) {
                                OpenUIComponentView(node: stop, library: library, state: state).frame(width: 170)
                                if !stop.text("leg").isEmpty { Text("→ " + stop.text("leg")).tfText(.caption) }
                            }
                        }
                    }
                }
            }
        case "Stop": VStack(alignment: .leading) { travelPhoto(); heading(node.text("name")); Text(node.text("leg")).tfText(.caption) }
        case "Versus":
            VStack(alignment: .leading) {
                heading(node.text("title"))
                HStack(alignment: .top) { stack("a"); Text("или").tfText(.caption); stack("b") }
                stack("verdict")
                if !node.text("verdict").isEmpty { Text(node.text("verdict")).tfText(.caption).italic() }
            }
        case "Side": VStack(alignment: .leading) { travelPhoto(); heading(node.text("label")) }
        case "Price":
            HStack(alignment: .top, spacing: TFSpacing.md) {
                travelPhoto()
                VStack(alignment: .leading) { Text(node.text("price")).tfTypeFont(size: 36, weight: .semibold); Text(node.text("item")).tfText(.body); Text(node.text("note")).tfText(.caption).italic() }
            }
        case "Checklist":
            VStack(alignment: .leading, spacing: TFSpacing.md) { heading(node.text("title")); stack("items") }
        case "Item":
            HStack(alignment: .top) {
                Image(systemName: node.flag("done") ? "checkmark.circle.fill" : "circle")
                VStack(alignment: .leading) { Text(node.text("text")).tfText(.body); Text(node.text("aside")).tfText(.caption).italic() }
                if !node.text("subject").isEmpty { travelPhoto().frame(width: 64) }
            }
        case "Pen": Text(node.text("text")).tfText(.caption).italic()
        case "Question", "Choices": VStack(alignment: .leading) { heading(node.text("question")); stack("options") }
        case "Option": Button(node.text("label")) { state.press(node) }.disabled(!state.interactive || state.busy)
        case "Picks": VStack(alignment: .leading) { heading(node.text("title")); stack("picks") }
        case "Dates": VStack(alignment: .leading) { heading(node.text("title")); stack("suggestions") }
        case "When":
            VStack(alignment: .leading) { heading(node.text("label")); Text(node.text("from") + " — " + node.text("to")).tfText(.body); Text(node.text("why")).tfText(.caption) }
        case "Next": VStack(alignment: .leading) { heading(node.text("title")); stack("steps") }
        case "FollowUps": stack("options")
        case "Places": stack("places")
        case "Stays", "Book", "Hotels": VStack(alignment: .leading) { heading(node.text("title")); stack("hotels") }
        case "Hotel":
            if let hotel = node.children("resolved_hotel").first { OpenUIComponentView(node: hotel, library: "intelligent", state: state) }
            else { providerNote("Данные отеля \(node.text("id")) недоступны: провайдер не подключён") }
        case "Map", "Spot":
            if let map = node.children("resolved_map").first { OpenUITextView(node: map, library: "intelligent", state: state) }
            else { OpenUIMediaView(subject: node.text("subject", fallback: node.text("title", fallback: node.text("name"))), showMap: true) }
        case "Itinerary", "Plan", "Replan":
            VStack(alignment: .leading) { heading(node.text("title")); stack("resolved_plan"); if node.children("resolved_plan").isEmpty { providerNote("План ещё не подготовлен сервером") } }
        default: providerNote("Компонент \(node.name) недоступен")
        }
    }
    private var travelWords: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            heading(node.text("title"))
            Text(node.text("text", fallback: node.text("quote"))).tfText(.body)
            stack(node.name == "Quote" ? "reply" : "note")
        }
    }
    private func travelPhoto() -> some View {
        Group {
            if !node.text("resolved_image_url").isEmpty { photo(node.text("resolved_image_url"), alt: node.text("subject")) }
            else { OpenUIMediaView(subject: node.text("subject")) }
        }
    }
    @ViewBuilder private var newspaper: some View {
        switch node.name {
        case "Edition": VStack(alignment: .leading, spacing: TFSpacing.lg) { stack("blocks") }
        case "Headline":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text(node.text("kicker")).tfText(.caption)
                Text(node.text("title")).tfTypeFont(size: 34, weight: .bold, design: .serif).accessibilityAddTraits(.isHeader)
                Text(node.text("dek")).tfTypeFont(size: 20, design: .serif)
                Divider()
            }
        case "Story", "Sidebar": stack("blocks")
        case "Section": VStack(alignment: .leading) { heading(node.text("title")); stack("blocks") }
        case "Lede", "Prose":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text(node.text("resolved_text", fallback: node.text("text"))).tfTypeFont(size: node.name == "Lede" ? 20 : 16, design: .serif)
                stack("cites"); stack("terms")
            }
        case "PullQuote", "Quote":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text(node.text("excerpt", fallback: node.text("resolved_text", fallback: "Текст цитаты недоступен"))).tfTypeFont(size: node.name == "PullQuote" ? 28 : 17, design: .serif).italic()
                citation
            }
        case "ArticleQuote": Text(node.text("text")).tfTypeFont(size: 20, design: .serif).italic()
        case "LeadArt": VStack(alignment: .leading) { photo(node.text("src"), alt: node.text("caption")); Text(node.text("caption") + " · " + node.text("credit")).tfText(.caption) }
        case "ArticleSummary", "KeyPoints":
            VStack(alignment: .leading, spacing: TFSpacing.sm) { heading(node.text("title")); ForEach(rows("items")) { row in Text("• " + (row.value.openUIText ?? "")).tfText(.body) } }
        case "Positions":
            VStack(alignment: .leading) { heading(node.text("question")); stack("sides") }
        case "Side": VStack(alignment: .leading) { heading(node.text("label")); Text(node.text("summary")).tfText(.body); stack("quotes") }
        case "Exchange", "VoxPop": VStack(alignment: .leading) { heading(node.text("question")); stack("quotes") }
        case "FactBox": GroupBox { VStack(alignment: .leading) { heading(node.text("title")); stack("facts") } }
        case "Fact": VStack(alignment: .leading) { Text(node.text("value")).tfTypeFont(size: 28, weight: .bold, design: .serif); Text(node.text("label")).tfText(.caption); citation }
        case "Timeline": VStack(alignment: .leading) { heading(node.text("title")); stack("events") }
        case "Event": HStack(alignment: .top) { Text(node.text("when")).tfText(.caption).fontWeight(.semibold); Text(node.text("what")).tfText(.body) }
        case "Cast": VStack(alignment: .leading) { heading(node.text("title")); stack("people") }
        case "Person": VStack(alignment: .leading) { Text(node.text("about")).tfText(.body); citation }
        case "Correction": VStack(alignment: .leading) { heading("Уточнение"); Text(node.text("claim")).tfText(.body); stack("quote") }
        case "Term": LabeledContent(node.text("term"), value: node.text("definition")).tfText(.caption)
        case "OpenQuestions": stack("items")
        case "Question": VStack(alignment: .leading) { Text(node.text("question")).tfText(.body); citation }
        case "ReadingList": stack("groups")
        case "ResourceGroup": VStack(alignment: .leading) { heading(node.text("title")); stack("items") }
        case "Resource":
            VStack(alignment: .leading) {
                if let url = URL(string: node.text("url")), ["http", "https"].contains(url.scheme ?? "") { Link(node.text("name"), destination: url).tfText(.body) }
                else { Text(node.text("name")).tfText(.body) }
                Text(node.text("note")).tfText(.caption)
            }
        case "ThreadMap": threadMap
        case "Colophon": Divider()
        default: providerNote("Компонент \(node.name) недоступен")
        }
    }
    private var citation: some View {
        VStack(alignment: .leading) {
            if let id = node.props["commentId"]?.openUINumber, id > 0, let url = URL(string: "https://news.ycombinator.com/item?id=\(Int(id))") {
                Link("Комментарий №\(Int(id))", destination: url).tfText(.caption)
                if !node.flag("citation_verified") { Text("Цитата не проверена по источнику").tfText(.caption).foregroundStyle(Color.tfSub) }
            }
        }
    }
    private var threadMap: some View {
        Canvas { context, canvas in
            let nodes = node.array("thread_nodes").map(\.openUIObject)
            for p in nodes {
                let point = CGPoint(x: (p["x"]?.openUINumber ?? 0) * canvas.width, y: (p["y"]?.openUINumber ?? 0) * canvas.height)
                if let parent = nodes.first(where: { $0["id"] == p["parent"] }) {
                    var path = Path(); path.move(to: CGPoint(x: (parent["x"]?.openUINumber ?? 0) * canvas.width, y: (parent["y"]?.openUINumber ?? 0) * canvas.height)); path.addLine(to: point)
                    context.stroke(path, with: .color(.secondary.opacity(0.35)), lineWidth: 1)
                }
                context.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(.orange))
            }
        }.frame(height: 180).accessibilityLabel("Карта ветвей обсуждения")
    }
    @ViewBuilder private var racing: some View {
        switch node.name {
        case "DriverAvatar", "TeamLogo", "TeamChip", "CircuitMap", "CountryFlag", "CarSilhouette", "Car3D", "Helmet", "Mascot": OpenUIF1AssetView(node: node, state: state)
        case "SegmentedControl": OpenUIInputView(node: node, library: library, state: state)
        case "Stack", "Card": stack()
        case "CardHeader": VStack(alignment: .leading) { heading(node.text("title")); Text(node.text("subtitle")).tfText(.caption) }
        case "TextContent": Text(node.text("text")).tfText(.body)
        case "GapChart", "RaceTrace", "LapTimes", "RankedBars", "HeadToHeadBars", "StintBar", "ChampionshipProgress", "Sparkline", "BarChart", "LineChart":
            VStack(alignment: .leading) { heading(node.text("title")); OpenUIChartView(node: node); if !node.text("provider_error").isEmpty { providerNote(node.text("provider_error")) } }
        case "StatCallout":
            VStack(alignment: .leading) { Text(node.text("label")).tfText(.caption); Text(node.text("value") + node.text("unit")).tfTypeFont(size: 36, weight: .bold); Text(node.text("note")).tfText(.caption) }
        case "FollowUpBlock", "Spotlight":
            ScrollView(.horizontal) { HStack { ForEach(node.children("items")) { item in OpenUIComponentView(node: item, library: library, state: state).frame(width: 200) } } }
        case "FollowUpItem", "SpotlightItem": Button(node.text("text")) { state.press(node) }.disabled(!state.interactive || state.busy)
        case "Table":
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: TFSpacing.md) { OpenUIChildren(nodes: node.children("columns"), library: library, state: state) }
            }
        case "Col":
            VStack(alignment: .leading, spacing: TFSpacing.sm) { heading(node.text("label")); ForEach(rows("data")) { row in OpenUIValueView(value: row.value, library: library, state: state) } }
        case "Series": OpenUISparkline(values: node.array("values").compactMap(\.openUINumber))
        default: providerNote("Компонент \(node.name) недоступен")
        }
    }
    private func stack(_ key: String = "children") -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) { OpenUIChildren(nodes: node.children(key), library: library, state: state) }
    }
    @ViewBuilder private func heading(_ text: String) -> some View {
        if !text.isEmpty { Text(text).tfText(.body).fontWeight(.semibold).accessibilityAddTraits(.isHeader) }
    }
    private func photo(_ url: String, alt: String) -> some View {
        OpenUITextView(node: OpenUINode(id: node.id + "/photo", name: "Image", props: ["src": .string(url), "alt": .string(alt), "aspectRatio": 1.4]), library: "intelligent", state: state)
    }
    private func providerNote(_ text: String) -> some View { Text(text).tfText(.caption).foregroundStyle(Color.tfSub) }
    private struct ValueRow: Identifiable { let id: String; let value: JSONValue }
    private func rows(_ key: String) -> [ValueRow] { node.array(key).enumerated().map { ValueRow(id: "\(node.id)/\(key)/\($0.offset)", value: $0.element) } }
}

/// Measures native subviews and wraps them; it does not interpret content.
struct OpenUIFlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { positions(width: proposal.width ?? 320, subviews: subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = positions(width: bounds.width, subviews: subviews)
        for (index, point) in result.points.enumerated() { subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified) }
    }
    private func positions(width: CGFloat, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var points: [CGPoint] = []; var x: CGFloat = 0; var y: CGFloat = 0; var line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; line = max(line, size.height)
        }
        return (CGSize(width: width, height: y + line), points)
    }
}
