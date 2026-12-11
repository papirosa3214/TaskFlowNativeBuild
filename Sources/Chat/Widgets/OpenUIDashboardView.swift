import SwiftUI
import MapKit

struct OpenUIDashboardView: View {
    let node: OpenUINode
    let library: String
    let state: OpenUIWidgetState
    @State private var selectedCell: String?
    var body: some View {
        content.accessibilityElement(children: .contain)
    }
    @ViewBuilder private var content: some View {
        switch node.name {
        case "Dashboard": children()
        case "Section":
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                Text(node.text("title")).tfText(.title).accessibilityAddTraits(.isHeader)
                if !node.text("description").isEmpty { Text(node.text("description")).tfText(.caption).foregroundStyle(Color.tfSub) }
                children("rows")
            }
        case "Row":
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: TFSpacing.md) { OpenUIChildren(nodes: node.children("items"), library: library, state: state) }
                children("items")
            }
        case "Card":
            GroupBox {
                VStack(alignment: .leading, spacing: TFSpacing.md) {
                    Text(node.text("title")).tfText(.body).fontWeight(.semibold)
                    if !node.text("subtitle").isEmpty { Text(node.text("subtitle")).tfText(.caption).foregroundStyle(Color.tfSub) }
                    children("controls")
                    children("content")
                }
            }
        case "Kpis":
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: TFSpacing.md) {
                OpenUIChildren(nodes: node.children("items"), library: library, state: state)
            }
        case "Kpi", "Stat", "KeyValue", "Goal": metric
        case "KeyValues": children("rows")
        case "Progress":
            ProgressView(value: min(max(node.number("ratio"), 0), 1))
                .accessibilityLabel("До цели \(node.text("target"))")
        case "Trend", "TimeSeries", "Bars", "Donut", "Waterfall", "Dumbbell", "Distribution", "Intervals", "Scatter", "Leaderboard":
            OpenUIChartView(node: node)
        case "SmallMultiples":
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180))], alignment: .leading) {
                ForEach(node.children("series")) { series in
                    VStack(alignment: .leading) {
                        Text(series.text("name")).tfText(.caption)
                        OpenUIChartView(node: series)
                    }
                }
            }
        case "SegmentedBar", "Split": segmentedBar
        case "States": states
        case "Table": table
        case "Column":
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text(node.text("label")).tfText(.caption).fontWeight(.semibold)
                ForEach(valueRows(node.array("values"), key: "values")) { row in OpenUIValueView(value: row.value, library: library, state: state) }
            }
        case "FilterBar":
            ScrollView(.horizontal) {
                HStack(spacing: TFSpacing.md) { OpenUIChildren(nodes: node.children("filters"), library: library, state: state) }
            }
        case "PeriodPicker", "ChipFilter", "SelectFilter", "DateRangeFilter", "CompareToggle": filter
        case "MultiSelectFilter": multiSelect
        case "Heatmap", "Cohorts", "StatusTimeline": heatmap
        case "Treemap": treemap
        case "Funnel": funnel
        case "Flow": flow
        case "PointMap": pointMap
        case "GeoMap": OpenUIGeoMapView(node: node)
        case "Series": OpenUIChartView(node: node)
        case "Reference", "Marker":
            LabeledContent(node.text("label"), value: node.text(node.name == "Marker" ? "at" : "value")).tfText(.caption)
        default: Text("Компонент \(node.name) недоступен").tfText(.caption)
        }
    }
    private func children(_ key: String = "children") -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) { OpenUIChildren(nodes: node.children(key), library: library, state: state) }
    }
    private var metric: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if !node.text("label").isEmpty { Text(node.text("label")).tfText(.caption).foregroundStyle(Color.tfSub) }
            Text(node.text("display_value", fallback: node.text("value", fallback: "—")))
                .tfTypeFont(size: node.name == "KeyValue" ? 17 : 32, weight: .semibold).monospacedDigit()
            if !node.text("delta_text").isEmpty {
                Text(node.text("delta_text")).tfText(.caption)
                    .foregroundStyle(OpenUIStyle.color(node.text("delta_tone"), fallback: .secondary))
            }
            if !node.text("hint").isEmpty { Text(node.text("hint")).tfText(.caption).foregroundStyle(Color.tfSub) }
            children("chart")
            if node.name == "Goal" {
                ProgressView(value: min(max(node.number("ratio"), 0), 1))
                Text("Цель: \(node.text("display_target"))").tfText(.caption).foregroundStyle(Color.tfSub)
            }
        }
    }
    private var filter: some View {
        Picker(node.text("label"), selection: Binding(get: { state.value(node).openUIText ?? "" }, set: { state.change(node, value: .string($0)) })) {
            ForEach(valueRows(node.array("options"), key: "option")) { row in
                let o = row.value.openUIObject
                Text(o["label"]?.openUIText ?? row.value.openUIText ?? "").tag(o["value"]?.openUIText ?? row.value.openUIText ?? "")
            }
        }
        .disabled(!state.interactive)
    }
    private var multiSelect: some View {
        Menu(node.text("label", fallback: "Фильтр")) {
            ForEach(valueRows(node.array("options"), key: "option")) { row in
                let o = row.value.openUIObject
                let value = o["value"]?.openUIText ?? row.value.openUIText ?? ""
                Toggle(o["label"]?.openUIText ?? value, isOn: Binding(get: { state.value(node).openUIArray.contains(.string(value)) }, set: { on in // design-system-guard: ignore — чистый системный Toggle по правилу владельца «нативный»
                    var selected = state.value(node).openUIArray
                    selected.removeAll { $0 == .string(value) }
                    if on { selected.append(.string(value)) }
                    state.change(node, value: .array(selected))
                }))
            }
        }
        .disabled(!state.interactive)
    }
    private var segmentedBar: some View {
        VStack(alignment: .leading) {
            GeometryReader { geometry in
                HStack(spacing: 1) {
                    ForEach(valueRows(node.array("segments"), key: "segment")) { row in
                        let p = row.value.openUIObject
                        OpenUIStyle.color(p["color"]?.openUIText ?? "blue")
                            .frame(width: geometry.size.width * CGFloat(p["ratio"]?.openUINumber ?? 0))
                            .accessibilityLabel(p["label"]?.openUIText ?? "")
                            .accessibilityValue(p["display"]?.openUIText ?? "")
                    }
                }
            }.frame(height: 18)
            ForEach(valueRows(node.array("segments"), key: "legend")) { row in
                let p = row.value.openUIObject
                LabeledContent(p["label"]?.openUIText ?? "", value: p["display"]?.openUIText ?? "").tfText(.caption)
            }
        }
    }
    private var states: some View {
        HStack(spacing: 2) {
            ForEach(valueRows(node.array("states"), key: "state")) { row in
                Rectangle().fill(OpenUIStyle.color(row.value.openUIText ?? "", fallback: .gray.opacity(0.2)))
                    .frame(height: 18).accessibilityLabel(row.value.openUIText ?? "Нет данных")
            }
        }
    }
    private var table: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            TextField("Поиск в таблице", text: Binding(get: { state.value(node, field: "search").openUIText ?? "" }, set: { state.change(node, field: "search", value: .string($0)) }))
                .textFieldStyle(.roundedBorder).disabled(!state.interactive)
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    HStack { ForEach(node.children("columns")) { col in Text(col.text("label")).tfText(.caption).fontWeight(.semibold).frame(width: 150, alignment: .leading) } }
                    Divider()
                    ForEach(valueRows(node.array("table_rows"), key: "row")) { row in
                        HStack(alignment: .top) {
                            ForEach(valueRows(row.value.openUIObject["cells"]?.openUIArray ?? [], key: row.id)) { cell in
                                OpenUIDashboardCell(value: cell.value).frame(width: 150, alignment: .leading)
                            }
                        }
                    }
                    if node.flag("totals") {
                        Divider()
                        HStack { ForEach(valueRows(node.array("table_totals"), key: "total")) { row in Text(row.value.openUIText ?? "—").tfText(.caption).fontWeight(.semibold).frame(width: 150, alignment: .trailing) } }
                    }
                }
            }
            HStack {
                Button("Назад") { state.change(node, field: "page", value: .number(node.number("table_page") - 1)) }.disabled(node.number("table_page") <= 0 || !state.interactive)
                Text("\(Int(node.number("table_page")) + 1) / \(Int(node.number("table_pages", fallback: 1)))").tfText(.caption)
                Button("Далее") { state.change(node, field: "page", value: .number(node.number("table_page") + 1)) }.disabled(node.number("table_page") + 1 >= node.number("table_pages", fallback: 1) || !state.interactive)
            }
        }
    }
    private var heatmap: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                if node.name != "StatusTimeline" {
                    Picker("Представление", selection: Binding(get: { state.value(node, field: "view").openUIText ?? node.text("view", fallback: node.name == "Cohorts" ? "percent" : "count") }, set: { state.change(node, field: "view", value: .string($0)) })) {
                        if node.name == "Cohorts" { Text("Проценты").tag("percent"); Text("Люди").tag("people") }
                        else { Text("Значения").tag("count"); Text("Доли строки").tag("row"); Text("Итоги").tag("total") }
                    }.disabled(!state.interactive)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(70)), count: max(node.array("grid_columns").count, 1)), spacing: 4) {
                    ForEach(valueRows(node.array("grid_columns"), key: "column")) { row in Text(row.value.openUIText ?? "").tfText(.caption) }
                    ForEach(valueRows(node.array("grid_cells"), key: "cell")) { row in
                        let p = row.value.openUIObject
                        Button { selectedCell = "\(p["row"]?.openUIText ?? "") · \(p["column"]?.openUIText ?? ""): \(p["display"]?.openUIText ?? "—")" } label: {
                            Text(p["display"]?.openUIText ?? "—").tfText(.caption)
                                .frame(width: 70, height: 40)
                                .background(OpenUIStyle.color(p["tone"]?.openUIText ?? "info").opacity(p["intensity"]?.openUINumber ?? 0.15))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(p["row"]?.openUIText ?? "") · \(p["column"]?.openUIText ?? "")")
                    }
                }
                if let selectedCell { Text(selectedCell).tfText(.caption) }
            }
        }
    }
    private var treemap: some View {
        VStack(alignment: .leading) {
            Canvas { context, size in
                for row in node.array("treemap_rects") {
                    let p = row.openUIObject
                    let rect = CGRect(x: (p["x"]?.openUINumber ?? 0) * size.width, y: (p["y"]?.openUINumber ?? 0) * size.height, width: (p["width"]?.openUINumber ?? 0) * size.width, height: (p["height"]?.openUINumber ?? 0) * size.height).insetBy(dx: 1, dy: 1)
                    context.fill(Path(rect), with: .color(OpenUIStyle.color(p["color"]?.openUIText ?? "blue").opacity(0.75)))
                    if rect.width > 40, rect.height > 25 {
                        context.draw(Text(p["label"]?.openUIText ?? "").font(TFFont.caption), at: CGPoint(x: rect.midX, y: rect.midY))
                    }
                }
            }.frame(height: 260)
            ForEach(valueRows(node.array("chart_points"), key: "treemap-label")) { row in
                let p = row.value.openUIObject
                LabeledContent(p["x"]?.openUIText ?? "", value: p["display"]?.openUIText ?? "—").tfText(.caption)
            }
        }
    }
    private var funnel: some View {
        VStack(spacing: 2) {
            ForEach(valueRows(node.array("chart_points"), key: "stage")) { row in
                let p = row.value.openUIObject
                GeometryReader { geometry in
                    let top = CGFloat(p["ratio"]?.openUINumber ?? 0) * geometry.size.width
                    let bottom = CGFloat(p["next_ratio"]?.openUINumber ?? 0) * geometry.size.width
                    ZStack {
                        Path { path in
                            path.move(to: CGPoint(x: (geometry.size.width - top) / 2, y: 0)); path.addLine(to: CGPoint(x: (geometry.size.width + top) / 2, y: 0))
                            path.addLine(to: CGPoint(x: (geometry.size.width + bottom) / 2, y: geometry.size.height)); path.addLine(to: CGPoint(x: (geometry.size.width - bottom) / 2, y: geometry.size.height)); path.closeSubpath()
                        }.fill(Color.blue.opacity(0.6))
                        Text("\(p["x"]?.openUIText ?? "") · \(p["display"]?.openUIText ?? "")").tfText(.caption)
                    }
                }.frame(height: 48)
            }
        }
    }
    private var flow: some View {
        Canvas { context, size in
            let nodes = node.array("flow_nodes").map(\.openUIObject)
            for edge in node.array("flow_edges").map(\.openUIObject) {
                guard let a = nodes.first(where: { $0["id"] == edge["source"] }), let b = nodes.first(where: { $0["id"] == edge["target"] }) else { continue }
                let from = CGPoint(x: ((a["x"]?.openUINumber ?? 0) + 0.03) * size.width, y: ((a["y"]?.openUINumber ?? 0) + (a["height"]?.openUINumber ?? 0) / 2) * size.height)
                let to = CGPoint(x: (b["x"]?.openUINumber ?? 0) * size.width, y: ((b["y"]?.openUINumber ?? 0) + (b["height"]?.openUINumber ?? 0) / 2) * size.height)
                var path = Path(); path.move(to: from); path.addCurve(to: to, control1: CGPoint(x: (from.x + to.x) / 2, y: from.y), control2: CGPoint(x: (from.x + to.x) / 2, y: to.y))
                context.stroke(path, with: .color(.blue.opacity(0.25)), style: StrokeStyle(lineWidth: 12))
            }
            for p in nodes {
                let rect = CGRect(x: (p["x"]?.openUINumber ?? 0) * size.width, y: (p["y"]?.openUINumber ?? 0) * size.height, width: size.width * 0.03, height: max((p["height"]?.openUINumber ?? 0) * size.height, 2))
                context.fill(Path(rect), with: .color(.blue))
                context.draw(Text(p["label"]?.openUIText ?? "").font(TFFont.caption), at: CGPoint(x: rect.midX, y: rect.maxY + 10))
            }
        }.frame(height: 280).accessibilityLabel("Потоки значений")
    }
    private var pointMap: some View {
        Map {
            ForEach(valueRows(node.array("map_points"), key: "point")) { row in
                let p = row.value.openUIObject
                Annotation(p["label"]?.openUIText ?? "", coordinate: CLLocationCoordinate2D(latitude: p["lat"]?.openUINumber ?? 0, longitude: p["lng"]?.openUINumber ?? 0)) {
                    Text(p["display"]?.openUIText ?? "").tfText(.caption)
                }
            }
        }.frame(height: 280)
    }
    private struct ValueRow: Identifiable { let id: String; let value: JSONValue }
    private func valueRows(_ values: [JSONValue], key: String) -> [ValueRow] { values.enumerated().map { ValueRow(id: "\(node.id)/\(key)/\($0.offset)", value: $0.element) } }
}

private struct OpenUIDashboardCell: View {
    let value: JSONValue
    var body: some View {
        let p = value.openUIObject
        let raw = p["value"] ?? .null
        switch p["kind"]?.openUIText {
        case "bar", "progress":
            VStack(alignment: .leading) {
                Text(p["display"]?.openUIText ?? "—").tfText(.caption)
                ProgressView(value: min(max(p["ratio"]?.openUINumber ?? 0, 0), 1))
            }
        case "badge", "chip":
            Text(p["display"]?.openUIText ?? "—").tfText(.caption).padding(4).background(.quaternary, in: Capsule())
        case "link":
            if let text = raw.openUIText, let url = URL(string: text), ["https", "http"].contains(url.scheme ?? "") { Link(p["display"]?.openUIText ?? text, destination: url).tfText(.body) }
            else { Text(p["display"]?.openUIText ?? "—").tfText(.body) }
        case "sparkline":
            OpenUISparkline(values: raw.openUIArray.compactMap(\.openUINumber))
        default: Text(p["display"]?.openUIText ?? "—").tfText(.body).monospacedDigit()
        }
    }
}

struct OpenUISparkline: View {
    let values: [Double]
    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            var path = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: Double(index) / Double(values.count - 1) * size.width, y: (1 - (value - low) / max(high - low, 0.0001)) * size.height)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(.blue), lineWidth: 1.5)
        }.frame(height: 32).accessibilityLabel("Мини-график")
    }
}

private struct OpenUIGeoMapView: View {
    let node: OpenUINode
    @State private var selected: String?
    private struct Region: Identifiable {
        let id: String; let label: String; let display: String; let intensity: Double
    }
    private var regions: [Region] {
        node.array("map_regions").compactMap { value in
            let p = value.openUIObject
            guard let name = p["name"]?.openUIText else { return nil }
            return Region(id: name, label: p["label"]?.openUIText ?? name, display: p["display"]?.openUIText ?? "—", intensity: p["intensity"]?.openUINumber ?? 0)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Map(selection: $selected) {
                ForEach(regions) { region in
                    ForEach(OpenUIAtlas.polygons(region: node.text("region"), name: region.id)) { item in
                        MapPolygon(item.polygon)
                            .foregroundStyle(Color.blue.opacity(0.15 + region.intensity * 0.75))
                            .stroke(.white.opacity(0.5), lineWidth: 0.5)
                            .tag(region.id)
                    }
                }
            }.frame(height: 300)
            if let region = regions.first(where: { $0.id == selected }) { Text("\(region.label): \(region.display)").tfText(.body) }
            ForEach(regions) { region in
                Button { selected = region.id } label: { LabeledContent(region.label, value: region.display).tfText(.caption) }
            }
            if !node.array("unmatched_labels").isEmpty {
                Text("Не найдены на карте: " + node.array("unmatched_labels").compactMap(\.openUIText).joined(separator: ", ")).tfText(.caption).foregroundStyle(Color.tfSub)
            }
        }
    }
}

@MainActor private enum OpenUIAtlas {
    struct Polygon: Identifiable { let id: String; let polygon: MKPolygon }
    private struct Shape: Decodable { let name: String; let polygons: [[[[Double]]]] }
    private static let data: [String: [Shape]] = {
        guard let url = Bundle.main.url(forResource: "atlas", withExtension: "json", subdirectory: "OpenUI"), let bytes = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [Shape]].self, from: bytes)) ?? [:]
    }()
    private static var cache: [String: [Polygon]] = [:]
    static func polygons(region: String, name: String) -> [Polygon] {
        let key = region + ":" + name
        if let polygons = cache[key] { return polygons }
        guard let shape = data[region]?.first(where: { $0.name == name }) else { return [] }
        let polygons = shape.polygons.enumerated().compactMap { index, rings -> Polygon? in
            guard let exterior = rings.first, !exterior.isEmpty else { return nil }
            func make(_ ring: [[Double]]) -> MKPolygon {
                var coordinates = ring.compactMap { p -> CLLocationCoordinate2D? in
                    guard p.count == 2 else { return nil }
                    return CLLocationCoordinate2D(latitude: p[1], longitude: p[0])
                }
                return MKPolygon(coordinates: &coordinates, count: coordinates.count)
            }
            var coordinates = exterior.compactMap { p -> CLLocationCoordinate2D? in
                guard p.count == 2 else { return nil }
                return CLLocationCoordinate2D(latitude: p[1], longitude: p[0])
            }
            let polygon = MKPolygon(coordinates: &coordinates, count: coordinates.count, interiorPolygons: rings.dropFirst().map(make))
            return Polygon(id: key + "/\(index)", polygon: polygon)
        }
        cache[key] = polygons
        return polygons
    }
}
