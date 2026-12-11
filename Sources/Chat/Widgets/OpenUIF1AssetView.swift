import SwiftUI

struct OpenUIF1AssetView: View {
    let node: OpenUINode
    let state: OpenUIWidgetState
    private var size: CGFloat { node.text("size") == "s" ? 64 : node.text("size") == "l" ? 240 : 140 }
    var body: some View {
        switch node.name {
        case "Car3D":
            car.frame(width: size, height: size * 1225 / 760).accessibilityLabel("Болид \(node.text("team_name", fallback: node.text("team")))")
        case "CarSilhouette":
            if node.text("view") == "top", let top = OpenUIF1Artwork.data?.topNode {
                OpenUIDrawingView(node: top, ink: OpenUIStyle.color(node.text("team_colour")))
                    .frame(width: size, height: size * 2.3)
            } else { silhouette("carSidePath", viewBox: "0 0 512 512") }
        case "Helmet":
            ZStack {
                silhouette("helmetPath", viewBox: "0 0 512 512")
                silhouette("helmetVisorPath", viewBox: "0 0 512 512", ink: .black)
            }
        case "CircuitMap":
            VStack(alignment: .leading) {
                Canvas { context, canvas in
                    let points = node.array("track_points").map(\.openUIArray)
                    var path = Path()
                    for (index, p) in points.enumerated() {
                        guard p.count == 2, let x = p[0].openUINumber, let y = p[1].openUINumber else { continue }
                        let point = CGPoint(x: x * canvas.width, y: y * canvas.height)
                        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }.frame(width: size, height: size * 0.75)
                Text(node.text("circuit_name", fallback: node.text("circuit"))).tfText(.caption)
            }
        case "DriverAvatar":
            VStack {
                if node.flag("photo"), !node.text("asset_url").isEmpty { image }
                else {
                    Text(node.text("driver_number", fallback: node.text("driver"))).tfTypeFont(size: 28, weight: .bold)
                        .frame(width: size, height: size)
                        .background(OpenUIStyle.color(node.text("team_colour")), in: Circle())
                }
                Text(node.text("driver_acronym", fallback: node.text("driver"))).tfText(.caption).fontWeight(.semibold)
            }
        case "TeamLogo": image
        case "CountryFlag": Text(node.text("country_flag", fallback: node.text("country"))).tfTypeFont(size: size / 2)
        case "TeamChip":
            HStack {
                Rectangle().fill(OpenUIStyle.color(node.text("team_colour"))).frame(width: 5, height: 24)
                Text(node.text("team_name", fallback: node.text("team"))).tfText(.body).fontWeight(.semibold)
            }
        case "Mascot":
            OpenUIDrawingView(node: OpenUIF1Artwork.mascot ?? OpenUINode(id: "empty", name: "Svg", props: ["viewBox": "0 0 100 100"]))
                .frame(width: size, height: size)
                .accessibilityLabel("Талисман F1")
        default: Text(node.name).tfText(.caption)
        }
    }
    private var image: some View {
        OpenUITextView(node: OpenUINode(id: node.id + "/image", name: "Image", props: ["src": .string(node.text("asset_url")), "alt": .string(node.text("driver_name", fallback: node.text("team_name"))), "aspectRatio": 1, "fit": "contain"]), library: "intelligent", state: state)
            .frame(width: size, height: size)
    }
    private func silhouette(_ key: String, viewBox: String, ink: Color? = nil) -> some View {
        let path = OpenUINode(id: node.id + "/path", name: "Path", props: ["d": .string(OpenUIF1Artwork.data?.paths[key] ?? ""), "fill": "currentColor"])
        let root = OpenUINode(id: node.id + "/svg", name: "Svg", props: ["viewBox": .string(viewBox)], slots: ["children": [path]])
        return OpenUIDrawingView(node: root, ink: ink ?? OpenUIStyle.color(node.text("team_colour"))).frame(width: size, height: size)
    }
    private var car: some View {
        Canvas { context, canvas in
            guard let data = OpenUIF1Artwork.data, let palette = data.palettes[node.text("team_name")] else { return }
            context.scaleBy(x: canvas.width / 760, y: canvas.height / 1225)
            for facet in OpenUIF1Artwork.facets {
                guard palette.indices.contains(facet.palette) else { continue }
                let paint = palette[facet.palette].openUIObject
                if let solid = paint["solid"]?.openUIArray, solid.count == 2 {
                    context.fill(facet.path, with: .color(OpenUIStyle.color(solid[0].openUIText ?? "").opacity(solid[1].openUINumber ?? 1)))
                } else if let stops = paint["grad"]?.openUIArray, stops.count == 2, let box = paint["box"]?.openUIArray, box.count == 4 {
                    let a = stops[0].openUIArray, b = stops[1].openUIArray
                    guard a.count == 2, b.count == 2 else { continue }
                    let gradient = Gradient(colors: [OpenUIStyle.color(a[0].openUIText ?? "").opacity(a[1].openUINumber ?? 1), OpenUIStyle.color(b[0].openUIText ?? "").opacity(b[1].openUINumber ?? 1)])
                    context.fill(facet.path, with: .linearGradient(gradient, startPoint: CGPoint(x: box[0].openUINumber ?? 0, y: box[1].openUINumber ?? 0), endPoint: CGPoint(x: box[2].openUINumber ?? 0, y: box[3].openUINumber ?? 0)))
                }
            }
        }
    }
}

@MainActor private enum OpenUIF1Artwork {
    struct DataFile: Decodable { let facets: [[JSONValue]]; let palettes: [String: [JSONValue]]; let paths: [String: String]; let topNode: OpenUINode }
    struct Facet { let palette: Int; let path: Path }
    static let data: DataFile? = {
        guard let url = Bundle.main.url(forResource: "f1-artwork", withExtension: "json", subdirectory: "OpenUI"), let bytes = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DataFile.self, from: bytes)
    }()
    static let facets: [Facet] = data?.facets.compactMap { row in
        guard row.count >= 2, let index = row[0].openUINumber, let path = row[1].openUIText, let geometry = OpenUIVectorPath.read(path) else { return nil }
        return Facet(palette: Int(index), path: Path(geometry))
    } ?? []
    static let mascot: OpenUINode? = {
        guard let url = Bundle.main.url(forResource: "f1-mascot", withExtension: "json", subdirectory: "OpenUI"), let bytes = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(OpenUINode.self, from: bytes)
    }()
}
