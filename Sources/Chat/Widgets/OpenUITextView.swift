import SwiftUI
import MapKit

struct OpenUITextView: View {
    let node: OpenUINode
    let library: String
    let state: OpenUIWidgetState
    var body: some View {
        content
            .frame(maxWidth: node.name == "Icon" ? nil : .infinity, alignment: .leading)
    }
    @ViewBuilder private var content: some View {
        switch node.name {
        case "Title":
            Text(node.text("text"))
                .tfText(node.text("size") == "sm" || node.text("size") == "md" ? .body : .title)
                .fontWeight(.semibold)
                .foregroundStyle(OpenUIStyle.color(node.text("color")))
                .accessibilityAddTraits(.isHeader)
        case "Caption", "Label":
            Text(node.text("text")).tfText(.caption).foregroundStyle(Color.tfSub)
        case "Text":
            if !node.children("text").isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 2) { OpenUIChildren(nodes: node.children("text"), library: library, state: state) }
            } else {
                // A plain Text node is already evaluated. Avoid a second asynchronous
                // rich-text state that can keep a previous value on screen.
                plainText
            }
        case "Markdown":
            OpenUIMarkdownText(node: node)
                .foregroundStyle(OpenUIStyle.color(node.text("color")))
                .italic(node.flag("italic"))
                .strikethrough(node.flag("lineThrough"))
                .lineLimit(node.number("maxLines") > 0 ? Int(node.number("maxLines")) : nil)
        case "Badge":
            Text(node.text("text")).tfText(.caption)
                .padding(.horizontal, TFSpacing.sm).padding(.vertical, TFSpacing.xs)
                .foregroundStyle(OpenUIStyle.color(node.text("color"), fallback: .secondary))
                .background(.quaternary, in: Capsule())
        case "Link":
            if let url = safeURL(node.text("url")) { Link(node.text("text"), destination: url).tfText(.body) }
            else { Text(node.text("text")).tfText(.body) }
        case "Quote":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text(node.text("text")).tfText(.body).italic()
                if !node.text("cite").isEmpty { Text(node.text("cite")).tfText(.caption).foregroundStyle(Color.tfSub) }
            }
        case "Code", "Math":
            ScrollView(.horizontal) {
                Text(node.text(node.name == "Math" ? "tex" : "code"))
                    .tfText(.body).monospaced().textSelection(.enabled)
            }
        case "List":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                if !node.children("items").isEmpty { OpenUIChildren(nodes: node.children("items"), library: library, state: state) }
                else {
                    ForEach(listRows) { row in
                        HStack(alignment: .top, spacing: TFSpacing.sm) {
                            if node.text("marker") != "none" { Text(node.text("marker") == "number" ? "\(row.index + 1)." : "•").tfText(.body) }
                            OpenUIValueView(value: row.value, library: library, state: state)
                        }
                    }
                }
            }
        case "ListItem":
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text(node.text("title")).tfText(.body).fontWeight(.medium)
                if !node.text("description").isEmpty { Text(node.text("description")).tfText(.caption).foregroundStyle(Color.tfSub) }
                OpenUIChildren(nodes: node.children(), library: library, state: state)
            }
        case "Image": photo(node.text("src"))
        case "SearchImage":
            if !node.text("src").isEmpty { photo(node.text("src")) }
            else { OpenUIMediaView(subject: node.text("query")) }
        case "Icon":
            OpenUIIcon(name: node.text("name"), size: iconSize)
                .foregroundStyle(OpenUIStyle.color(node.text("color")))
                .accessibilityLabel(node.text("name"))
        case "Table": table
        case "Map": map
        case "MapMarker": Text(node.text("label")).tfText(.caption)
        default: unavailable("Компонент \(node.name) недоступен")
        }
    }
    @ViewBuilder private func photo(_ raw: String) -> some View {
        if let url = safeURL(raw) {
            AsyncImage(url: url) { phase in
                switch phase {
                case let .success(image):
                    image.resizable().aspectRatio(contentMode: node.text("fit") == "contain" ? .fit : .fill)
                case .empty: TFLoading(.inline)
                default: Text("Изображение не загрузилось").tfText(.caption)
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(CGFloat(max(node.number("aspectRatio", fallback: 1.6), 0.1)), contentMode: .fit)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: OpenUIStyle.radius(node.text("radius"))))
            .accessibilityLabel(node.text("alt", fallback: "Изображение"))
        } else { unavailable("Нет допустимой ссылки на изображение") }
    }
    private var table: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: TFSpacing.sm) {
                HStack(alignment: .top, spacing: TFSpacing.md) {
                    ForEach(columnRows) { cell in Text(cell.value.openUIText ?? "").tfText(.caption).fontWeight(.semibold).frame(width: 150, alignment: .leading) }
                }
                Divider()
                ForEach(tableRows) { row in
                    HStack(alignment: .top, spacing: TFSpacing.md) {
                        ForEach(row.cells) { cell in
                            OpenUIValueView(value: cell.value, library: library, state: state)
                                .frame(width: 150, alignment: cell.value.openUINumber == nil ? .leading : .trailing)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 420)
        .accessibilityLabel("Таблица")
    }
    private struct Cell: Identifiable { let id: String; let index: Int; let value: JSONValue }
    private struct Row: Identifiable { let id: String; let cells: [Cell] }
    private var listRows: [Cell] { cells(node.array("items"), key: "items") }
    private var columnRows: [Cell] { cells(node.array("columns"), key: "columns") }
    private var tableRows: [Row] { node.array("rows").enumerated().map { index, value in Row(id: "\(node.id)/row/\(index)", cells: cells(value.openUIArray, key: "row/\(index)")) } }
    private func cells(_ values: [JSONValue], key: String) -> [Cell] { values.enumerated().map { Cell(id: "\(node.id)/\(key)/\($0.offset)", index: $0.offset, value: $0.element) } }
    @ViewBuilder private var plainText: some View {
        let text = Text(verbatim: node.text("text"))
            .tfText(plainTextStyle)
            .fontWeight(plainTextWeight)
            .foregroundStyle(OpenUIStyle.color(node.text("color")))
            .italic(node.flag("italic"))
            .strikethrough(node.flag("lineThrough"))
            .lineLimit(node.number("maxLines") > 0 ? Int(node.number("maxLines")) : nil)
        if node.flag("tabularNums") { text.monospacedDigit() }
        else { text }
    }

    private var plainTextStyle: TFTextStyle {
        switch node.text("size") {
        case "xs": .micro
        case "sm": .caption
        case "lg": .title
        default: .body
        }
    }
    private var plainTextWeight: Font.Weight {
        switch node.text("weight") {
        case "medium": .medium
        case "semibold": .semibold
        default: .regular
        }
    }
    private var iconSize: CGFloat { switch node.text("size") { case "sm": 16; case "lg": 28; case "xl": 36; default: 20 } }
    private var map: some View {
        let markers = node.children("markers")
        return Map {
            ForEach(markers) { marker in
                Annotation(marker.text("label"), coordinate: CLLocationCoordinate2D(latitude: marker.number("lat"), longitude: marker.number("lng"))) {
                    Button(marker.text("icon", fallback: marker.text("label"))) { state.change(node, field: "selected", value: .string(marker.text("label"))) }
                }
            }
        }
        .frame(height: CGFloat(min(max(node.number("height", fallback: 280), 160), 700)))
        .accessibilityLabel("Карта мест")
    }
    private func safeURL(_ raw: String) -> URL? { guard let url = URL(string: raw), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return nil }; return url }
    private func unavailable(_ text: String) -> some View { Text(text).tfText(.caption).foregroundStyle(Color.tfSub) }
}

private struct OpenUIMarkdownText: View {
    let node: OpenUINode
    @State private var blocks: [ChatServerBlock]?
    var body: some View {
        RoleReplyMarkdown(text: node.text("text"), serverBlocks: blocks)
            .task(id: node.props["text_blocks"]) {
                guard let value = node.props["text_blocks"], let data = try? JSONEncoder().encode(value) else { blocks = nil; return }
                blocks = try? JSONDecoder().decode([ChatServerBlock].self, from: data)
            }
    }
}

struct OpenUIValueView: View {
    let value: JSONValue
    let library: String
    let state: OpenUIWidgetState
    var body: some View {
        if let object = value.openUIObject["node"], let data = try? JSONEncoder().encode(object), let node = try? JSONDecoder().decode(OpenUINode.self, from: data) {
            OpenUIComponentView(node: node, library: library, state: state)
        } else { Text(value.openUIText ?? "—").tfText(.body).textSelection(.enabled) }
    }
}
