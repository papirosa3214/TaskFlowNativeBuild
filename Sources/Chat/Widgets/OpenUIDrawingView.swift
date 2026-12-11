import SwiftUI

/// Renders geometry using CoreGraphics; no HTML, script or OpenUI language interpreter.
struct OpenUIDrawingView: View {
    let node: OpenUINode
    var ink: Color = .primary
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let box = viewBox
        Canvas { context, size in
            let scale = min(size.width / box.width, size.height / box.height)
            context.translateBy(x: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            if node.name == "Svg" { for item in node.children() { draw(item, in: context) } }
            else { draw(node, in: context) }
        }
        .aspectRatio(box.width / box.height, contentMode: .fit)
        .frame(maxWidth: node.props["width"]?.openUINumber.map { CGFloat($0) })
        .accessibilityLabel(node.text("label", fallback: "Схема"))
        .accessibilityAddTraits(.isImage)
    }
    private var viewBox: CGRect {
        let values = node.text("viewBox", fallback: "0 0 100 100").split { $0 == " " || $0 == "," }.compactMap { Double($0) }
        guard values.count == 4, values.allSatisfy(\.isFinite), values[2] > 0, values[3] > 0 else { return CGRect(x: 0, y: 0, width: 100, height: 100) }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }
    private func draw(_ item: OpenUINode, in original: GraphicsContext) {
        var context = original
        context.opacity *= min(max(item.number("opacity", fallback: 1), 0), 1)
        context.concatenate(transform(item.text("transform")))
        if item.name == "G" {
            for child in item.children() { draw(child, in: context) }
            return
        }
        if item.name == "SvgText" {
            let text = Text(item.text("text"))
                .font(.tfChat(.body, weight: item.text("weight") == "semibold" ? .semibold : .regular, scale: CGFloat(max(item.number("size", fallback: 14), 1)) / 15))
                .foregroundColor(OpenUIStyle.color(item.text("fill")))
            let anchor: UnitPoint = item.text("anchor") == "middle" ? .bottom : item.text("anchor") == "end" ? .bottomTrailing : .bottomLeading
            context.draw(text, at: CGPoint(x: item.number("x"), y: item.number("y")), anchor: anchor)
            return
        }
        guard let path = path(item) else { return }
        let line = item.name == "Line" || item.name == "Polyline"
        let explicitFill = item.props["fill"] != nil
        let explicitStroke = item.props["stroke"] != nil
        if explicitFill || (!line && !explicitStroke) {
            let fill = item.text("fill") == "currentColor" ? ink : OpenUIStyle.color(item.text("fill"), fallback: ink)
            context.fill(path, with: .color(fill))
        }
        if explicitStroke || (line && !explicitFill) {
            context.stroke(path, with: .color(OpenUIStyle.color(item.text("stroke"))), style: StrokeStyle(lineWidth: CGFloat(min(max(item.number("strokeWidth", fallback: 1), 0), 1000)), lineCap: .round, lineJoin: .round))
        }
    }
    private func path(_ n: OpenUINode) -> Path? {
        func rect(_ x: String, _ y: String, _ w: String, _ h: String) -> CGRect { CGRect(x: n.number(x), y: n.number(y), width: max(n.number(w), 0), height: max(n.number(h), 0)) }
        switch n.name {
        case "Circle":
            let r = max(n.number("r"), 0)
            return Path(ellipseIn: CGRect(x: n.number("cx") - r, y: n.number("cy") - r, width: r * 2, height: r * 2))
        case "Ellipse":
            let rx = max(n.number("rx"), 0), ry = max(n.number("ry"), 0)
            return Path(ellipseIn: CGRect(x: n.number("cx") - rx, y: n.number("cy") - ry, width: rx * 2, height: ry * 2))
        case "Rect": return Path(roundedRect: rect("x", "y", "width", "height"), cornerRadius: CGFloat(max(n.number("rx"), 0)))
        case "Line":
            var p = Path(); p.move(to: CGPoint(x: n.number("x1"), y: n.number("y1"))); p.addLine(to: CGPoint(x: n.number("x2"), y: n.number("y2"))); return p
        case "Path": return Path(OpenUIVectorPath.readUpToError(n.text("d")))
        case "Polygon", "Polyline":
            var input = OpenUINumberInput(n.text("points"))
            var p = Path(); guard let first = input.point() else { return nil }; p.move(to: first)
            while let point = input.point() { p.addLine(to: point) }
            if n.name == "Polygon" { p.closeSubpath() }
            return p
        default: return nil
        }
    }
    private func transform(_ source: String) -> CGAffineTransform {
        var input = OpenUINumberInput(source)
        var result = CGAffineTransform.identity
        while let command = input.name(), let a = input.parenthesisedNumbers() {
            switch command {
            case "translate" where a.count == 1 || a.count == 2: result = result.translatedBy(x: a[0], y: a.count > 1 ? a[1] : 0)
            case "scale" where a.count == 1 || a.count == 2: result = result.scaledBy(x: a[0], y: a.count > 1 ? a[1] : a[0])
            case "rotate" where a.count == 1: result = result.rotated(by: a[0] * .pi / 180)
            case "rotate" where a.count == 3: result = result.translatedBy(x: a[1], y: a[2]).rotated(by: a[0] * .pi / 180).translatedBy(x: -a[1], y: -a[2])
            case "matrix" where a.count == 6: result = result.concatenating(CGAffineTransform(a: a[0], b: a[1], c: a[2], d: a[3], tx: a[4], ty: a[5]))
            case "skewX" where a.count == 1: result = result.concatenating(CGAffineTransform(a: 1, b: 0, c: tan(a[0] * .pi / 180), d: 1, tx: 0, ty: 0))
            case "skewY" where a.count == 1: result = result.concatenating(CGAffineTransform(a: 1, b: tan(a[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0))
            default: return result
            }
        }
        return result
    }
}

struct OpenUIIcon: View {
    let name: String
    var size: CGFloat = 20
    var body: some View {
        if let shapes = OpenUIIconCatalog.shapes(name) {
            Canvas { context, canvas in
                context.scaleBy(x: canvas.width / 24, y: canvas.height / 24)
                for shape in shapes {
                    if shape.filled { context.fill(shape.path, with: .foreground) }
                    else { context.stroke(shape.path, with: .foreground, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)) }
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        } else { Text(name).tfText(.caption) }
    }
}

@MainActor private enum OpenUIIconCatalog {
    private struct Catalog: Decodable { let artwork: [String: String]; let names: [String: String]; let permutations: [String: String] }
    private static let catalog: Catalog? = {
        guard let url = Bundle.main.url(forResource: "lucide", withExtension: "json", subdirectory: "OpenUI"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Catalog.self, from: data)
    }()
    private static var cache: [String: [OpenUIVectorShape]] = [:]
    static func shapes(_ name: String) -> [OpenUIVectorShape]? {
        if let value = cache[name] { return value }
        guard let catalog, let key = catalog.names[name] ?? catalog.permutations[name] ?? (catalog.artwork[name] == nil ? nil : name), let markup = catalog.artwork[key], let shapes = OpenUIVectorShape.read(markup) else { return nil }
        if cache.count >= 128 { cache.removeAll(keepingCapacity: true) }
        cache[name] = shapes
        return shapes
    }
}
