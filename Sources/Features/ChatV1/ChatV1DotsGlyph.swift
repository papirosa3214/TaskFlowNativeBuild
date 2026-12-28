import SwiftUI
import simd

// Индикатор работы роли у полосы «Действия · N шагов» (владелец 07.12.2026:
// «замени вот эти три точки, которые у меня там сейчас дёргаются, на вот этот
// элемент» — вариант F из макета morph.html).
//
// Что происходит: каркасные фигуры сменяют друг друга не слайдом, а пером.
// Такт: связи старой фигуры стираются → точки неспешно перелетают на места
// новой (по дуге, с разлётом) → перо прочерчивает связи новой фигуры по
// очереди → фигура живёт, точки в ней тихо гуляют, и только потом начинается
// следующий такт. Плоские фигуры тоже вращаются: наклонены к зрителю и
// крутятся в своей плоскости.
//
// Цепочка: кольцо → куб → треугольник с ядром → шестигранник → звезда →
// ромб (октаэдр) → двойная галочка → икосаэдр.
//
// Рамки (references/chat-work-indicator.md): кадры считает Canvas внутри
// TimelineView, новых покадровых механизмов не заводим; при «Уменьшить
// движение» — статичный кадр, а не медленное движение; высота строки от глифа
// не зависит; цвет — токен `tfRed`, не сырой красный; смысл несёт подпись
// «Действия», поэтому глиф скрыт от VoiceOver.
struct ChatV1DotsGlyph: View {
    var isAnimating = true
    var size: CGFloat = 18

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ChatV1ActionIndicatorStyle.storageKey) private var style = ChatV1ActionIndicatorStyle.defaultStyle

    var body: some View {
        let still = reduceMotion || !isAnimating
        Group {
            switch style {
            case .geometry:
                TimelineView(.animation(paused: still)) { context in
                    let t = still ? Glyph3D.stillTime : context.date.timeIntervalSinceReferenceDate
                    Canvas { canvas, area in
                        Self.draw(canvas, area, t)
                    }
                }
            case .terminal:
                ChatV1TerminalGlyph(isAnimating: !still)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static let accent = Color.tfRed

    private static func draw(_ canvas: GraphicsContext, _ area: CGSize, _ time: Double) {
        let slot = Glyph3D.slot(at: time)
        var context = canvas
        paint(&context, area, slot: slot.index, local: slot.local)
    }

    /// Один такт: стирание → перелёт → сборка → жизнь.
    private static func paint(_ context: inout GraphicsContext, _ area: CGSize,
                              slot index: Int, local u: Double) {
        let timing = Glyph3D.slots[index]
        let prevIndex = (index - 1 + Glyph3D.count) % Glyph3D.count
        let t = timing.start + u

        if u < timing.erase {
            paintFigure(&context, area, index: prevIndex, t: t, phase: .erase, p: u / timing.erase)
        } else if u < timing.erase + timing.drift {
            paintDrift(&context, area, from: prevIndex, to: index, t: t,
                       p: (u - timing.erase) / timing.drift)
        } else {
            let p = min(1, max(0, (u - timing.erase - timing.drift) / timing.build))
            paintFigure(&context, area, index: index, t: t, phase: .build, p: p)
        }
    }

    private enum Phase { case erase, build }

    private static func paintFigure(_ context: inout GraphicsContext, _ area: CGSize,
                                    index: Int, t: Double, phase: Phase, p: Double) {
        let fig = Glyph3D.chain[index]
        let world = Glyph3D.worldVerts(index, t)
        guard !world.isEmpty else { return }
        let points = world.map { Glyph3D.project($0, area) }

        let path = Glyph3D.penPath(index)
        let coverage = Glyph3D.coverage(path, p, reverse: phase == .erase)
        var coverageByEdge = [Double](repeating: 0, count: fig.edges.count)
        for (i, segment) in path.enumerated() { coverageByEdge[segment.edge] = coverage[i] }

        var vertexCoverage = [Double](repeating: 0, count: world.count)
        for (i, segment) in path.enumerated() {
            vertexCoverage[segment.a] = max(vertexCoverage[segment.a], coverage[i])
            vertexCoverage[segment.b] = max(vertexCoverage[segment.b], coverage[i])
        }

        let lineWidth = max(0.55, Double(area.width) * 0.017)
        var items: [Item] = []

        if let faces = fig.faces {
            let faceEdges = Glyph3D.faceEdges(index)
            for (fi, face) in faces.enumerated() where fi < faceEdges.count {
                let c = Double(faceEdges[fi].map { coverageByEdge[$0] }.min() ?? 0)
                guard c > 0.01 else { continue }
                let z = face.reduce(0.0) { $0 + world[$1].z } / Double(face.count)
                items.append(Item(kind: .face(face), coverage: c, depth: z,
                                  facing: Glyph3D.facing(face, world)))
            }
        }
        for (i, segment) in path.enumerated() where coverage[i] > 0.005 {
            let z = (world[segment.a].z + world[segment.b].z) / 2
            items.append(Item(kind: .edge(segment.a, segment.b), coverage: coverage[i], depth: z,
                              facing: 0))
        }
        items.sort { $0.depth < $1.depth }

        for item in items {
            switch item.kind {
            case let .face(face):
                var shape = Path()
                for (k, vi) in face.enumerated() {
                    let point = points[vi]
                    if k == 0 { shape.move(to: point) } else { shape.addLine(to: point) }
                }
                shape.closeSubpath()
                // светотень: грань тем ярче, чем больше смотрит на зрителя и чем ближе
                let depth = (item.depth + 1) / 2
                let light = (0.03 + 0.32 * item.facing) * (0.55 + 0.45 * depth)
                context.fill(shape, with: .color(accent.opacity(light * item.coverage)))

            case let .edge(a, b):
                let pa = points[a], pb = points[b]
                var line = Path()
                line.move(to: pa)
                line.addLine(to: CGPoint(x: pa.x + (pb.x - pa.x) * item.coverage,
                                         y: pa.y + (pb.y - pa.y) * item.coverage))
                let depth = (item.depth + 1) / 2                       // 0 дальше … 1 ближе
                let active = item.coverage > 0 && item.coverage < 1
                let alpha = (0.10 + 0.90 * pow(depth, 1.25)) * (0.38 + 0.62 * min(1, item.coverage * 3))
                context.stroke(line,
                               with: .color(accent.opacity(min(1, active ? alpha * 1.2 : alpha))),
                               lineWidth: lineWidth * (0.52 + 0.88 * depth) * (active ? 1.25 : 1))
            }
        }

        let radius = max(0.85, Double(area.width) * 0.031)
        for (i, point) in points.enumerated() {
            let depth = (world[i].z + 1) / 2
            let c = vertexCoverage[i]
            let alpha: Double
            let r: Double
            // Точки стоят на местах с самого начала такта и не гаснут, пока перо
            // тянет к ним связи: сначала расстановка вершин, потом соединение.
            if phase == .erase {
                alpha = (0.80 + 0.20 * c) * (0.40 + 0.60 * depth)
                r = radius * (0.58 + 0.68 * depth) * (0.94 + 0.06 * c)
            } else {
                alpha = (0.88 + 0.12 * c) * (0.30 + 0.70 * depth)
                r = radius * (0.58 + 0.68 * depth) * (0.94 + 0.06 * c)
            }
            context.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r,
                                                width: r * 2, height: r * 2)),
                         with: .color(accent.opacity(alpha)))
        }

        // Голова пера: точка на конце прочерчиваемой связи.
        if p > 0.001, p < 0.999 {
            for (i, segment) in path.enumerated() where coverage[i] > 0 && coverage[i] < 1 {
                let pa = points[segment.a], pb = points[segment.b]
                let tip = CGPoint(x: pa.x + (pb.x - pa.x) * coverage[i],
                                  y: pa.y + (pb.y - pa.y) * coverage[i])
                let r = lineWidth * 1.5
                context.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r,
                                                    width: r * 2, height: r * 2)),
                             with: .color(accent.opacity(0.9)))
                break
            }
        }
    }

    /// Точки перелетают от старой фигуры к новой: по дуге, врозь.
    private static func paintDrift(_ context: inout GraphicsContext, _ area: CGSize,
                                   from prevIndex: Int, to index: Int, t: Double, p: Double) {
        let from = Glyph3D.worldVerts(prevIndex, t)
        let to = Glyph3D.worldVerts(index, t)
        guard !from.isEmpty, !to.isEmpty else { return }

        let radius = max(0.85, Double(area.width) * 0.031)
        let count = to.count

        for i in 0..<count {
            let seed = from[i % from.count]
            let spread = i >= from.count ? 1.0 : 0.0
            let angle = (Double(i) / Double(count)) * 2 * .pi
            let origin = SIMD3(seed.x + cos(angle) * 0.13 * spread,
                               seed.y + sin(angle) * 0.13 * spread,
                               seed.z)

            let local = Glyph3D.smooth((p - 0.10 * (Double(i) / Double(count))) / 0.90)
            let pa = Glyph3D.project(origin, area)
            let pb = Glyph3D.project(to[i], area)

            let dx = pb.x - pa.x, dy = pb.y - pa.y
            let length = max(0.001, (dx * dx + dy * dy).squareRoot())
            let bow = sin(.pi * local) * Double(area.width) * 0.055 * (i % 2 == 0 ? -1 : 1)
            let x = pa.x + (pb.x - pa.x) * local + (-dy / length) * bow
            let y = pa.y + (pb.y - pa.y) * local + (dx / length) * bow

            let depth = (to[i].z + 1) / 2
            let alpha = (0.35 + 0.65 * Glyph3D.smooth(local * 1.6)) * (0.35 + 0.65 * depth)
            let r = radius * (0.62 + 0.55 * depth)

            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .color(accent.opacity(alpha)))
        }
    }

    private struct Item {
        enum Kind {
            case face([Int])
            case edge(Int, Int)
        }
        let kind: Kind
        let coverage: Double
        let depth: Double
        /// Насколько грань развёрнута к зрителю: 0 — в профиль, 1 — в лоб.
        let facing: Double
    }
}

/// Второй внешний вид того же индикатора. Периодическое обновление Canvas
/// ровно раз в 300 мс: без смещения, морфинга, fade и отдельного таймера.
private struct ChatV1TerminalGlyph: View {
    let isAnimating: Bool
    @State private var startedAt = Date()

    var body: some View {
        if isAnimating {
            TimelineView(.periodic(from: startedAt, by: ChatV1TerminalFrame.interval)) { context in
                glyph(ChatV1TerminalFrame.at(elapsed: context.date.timeIntervalSince(startedAt)))
            }
        } else {
            // При Reduce Motion и в статичном образце не запускаем TimelineView.
            glyph(.prompt)
        }
    }

    private func glyph(_ frame: ChatV1TerminalFrame) -> some View {
        Canvas { canvas, area in
            let scale = min(area.width, area.height) / 48
            let origin = CGPoint(x: (area.width - 48 * scale) / 2, y: (area.height - 48 * scale) / 2)
            func point(_ p: CGPoint) -> CGPoint {
                CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale)
            }

            let style = StrokeStyle(lineWidth: 2.8 * scale, lineCap: .round, lineJoin: .round)
            let border = Path(
                roundedRect: CGRect(origin: point(CGPoint(x: 4, y: 4)),
                                    size: CGSize(width: 40 * scale, height: 40 * scale)),
                cornerRadius: 7 * scale
            )
            canvas.stroke(border, with: .color(.tfSub), style: style)

            var content = Path()
            for stroke in frame.strokes {
                guard let first = stroke.first else { continue }
                content.move(to: point(first))
                for p in stroke.dropFirst() {
                    content.addLine(to: point(p))
                }
            }
            canvas.stroke(content, with: .color(.tfSub), style: style)
        }
    }
}

// MARK: - Геометрия и такт

/// Чистая математика индикатора: каркасы фигур, вращение, проекция, порядок
/// прочерчивания, тайминг. Про SwiftUI не знает — проверяется числами.
enum Glyph3D {
    struct Figure {
        let verts: [SIMD3<Double>]
        let edges: [(Int, Int)]
        let faces: [[Int]]?
        let flat: Bool
    }

    struct Segment {
        let a: Int
        let b: Int
        let edge: Int
    }

    struct Slot {
        let start: Double
        let erase: Double
        let drift: Double
        let build: Double
        let hold: Double
        var duration: Double { erase + drift + build + hold }
    }

    // Ритм такта: стёрли → точки перелетели → перо собрало → фигура живёт.
    static let drift: Double = 0.85
    static let hold: Double = 1.50
    static let eraseBase: Double = 0.52
    static let erasePer: Double = 0.013
    static let buildBase: Double = 0.80
    static let buildPer: Double = 0.016

    static let focus: Double = 3.2
    static let radiusFactor: Double = 0.395

    static let count = chain.count

    static let chain: [Figure] = [
        tetrahedron,                   // 1. тетраэдр
        prism(4, 0.55, 0.78),          // 2. куб
        octahedron,                    // 3. октаэдр (ромб)
        prism(5, 0.55, 0.82),          // 4. пятигранная призма
        icosahedron,                   // 5. икосаэдр
        prism(3, 0.62, 0.88),          // 6. треугольная призма
        pyramid(4, 0.88, 1.30),        // 7. четырёхгранная пирамида
        prism(6, 0.50, 0.80),          // 8. шестигранная призма
        pyramid(6, 0.85, 1.20),        // 9. шестигранная пирамида
        dodecahedron                   // 10. шар из пятиугольников
    ]

    static let slots: [Slot] = {
        var result: [Slot] = []
        var acc = 0.0
        for i in 0..<count {
            let prev = chain[(i - 1 + count) % count]
            let cur = chain[i]
            let erase = eraseBase + erasePer * Double(prev.edges.count)
            let build = buildBase + buildPer * Double(cur.edges.count)
            result.append(Slot(start: acc, erase: erase, drift: drift, build: build, hold: hold))
            acc += erase + drift + build + hold
        }
        return result
    }()

    static let cycle: Double = slots.reduce(0) { $0 + $1.duration }

    /// Кадр для «Уменьшить движение»: фигура уже собрана и живёт.
    static let stillTime: Double =
        slots[0].start + slots[0].erase + slots[0].drift + slots[0].build + slots[0].hold * 0.5

    static func slot(at time: Double) -> (index: Int, local: Double) {
        let wrapped = time.truncatingRemainder(dividingBy: cycle)
        let t = wrapped < 0 ? wrapped + cycle : wrapped
        for i in stride(from: count - 1, through: 0, by: -1) where t >= slots[i].start {
            return (i, t - slots[i].start)
        }
        return (0, 0)
    }

    // MARK: Фигуры

    /// Правильный тетраэдр: четыре вершины куба через одну.
    private static let tetrahedron: Figure = {
        let s = 1 / 3.0.squareRoot()
        let verts = [SIMD3(1.0, 1.0, 1.0), SIMD3(1.0, -1.0, -1.0),
                     SIMD3(-1.0, 1.0, -1.0), SIMD3(-1.0, -1.0, 1.0)].map { $0 * s }
        return Figure(verts: verts,
                      edges: [(0, 1), (0, 2), (0, 3), (1, 2), (1, 3), (2, 3)],
                      faces: [[0, 1, 2], [0, 1, 3], [0, 2, 3], [1, 2, 3]],
                      flat: false)
    }()

    /// Пирамида: n вершин в основании и одна сверху.
    private static func pyramid(_ n: Int, _ r: Double, _ height: Double) -> Figure {
        var verts: [SIMD3<Double>] = []
        for i in 0..<n {
            let a = Double(i) * 2 * .pi / Double(n)
            verts.append(SIMD3(cos(a) * r, sin(a) * r, height / 2))
        }
        let apex = n
        verts.append(SIMD3(0, 0, -height / 2))

        var edges: [(Int, Int)] = []
        var faces: [[Int]] = []
        for i in 0..<n {
            let j = (i + 1) % n
            edges.append((i, j))
            edges.append((i, apex))
            faces.append([i, j, apex])
        }
        faces.append(Array((0..<n).reversed()))
        return Figure(verts: verts, edges: edges, faces: faces, flat: false)
    }

    private static func prism(_ n: Int, _ h: Double, _ r: Double) -> Figure {
        var verts: [SIMD3<Double>] = []
        for z in [-h, h] {
            for i in 0..<n {
                let a = Double(i) * 2 * .pi / Double(n)
                verts.append(SIMD3(cos(a) * r, sin(a) * r, z))
            }
        }
        var edges: [(Int, Int)] = []
        var faces: [[Int]] = []
        for i in 0..<n {
            let j = (i + 1) % n
            edges.append((i, j))
            edges.append((n + i, n + j))
            edges.append((i, n + i))
            faces.append([i, j, n + j, n + i])
        }
        faces.append((0..<n).map { n + $0 })
        faces.append(Array((0..<n).reversed()))
        return Figure(verts: verts, edges: edges, faces: faces, flat: false)
    }

    private static let octahedron = Figure(
        verts: [SIMD3(1.0, 0, 0), SIMD3(-1.0, 0, 0), SIMD3(0.0, 1, 0),
                SIMD3(0.0, -1, 0), SIMD3(0.0, 0, 1), SIMD3(0.0, 0, -1)],
        edges: [(0, 2), (0, 3), (1, 2), (1, 3), (0, 4), (0, 5),
                (1, 4), (1, 5), (2, 4), (2, 5), (3, 4), (3, 5)],
        faces: [[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4],
                [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5]],
        flat: false
    )

    /// Додекаэдр — «шар из пятиугольников»: 20 вершин, 30 рёбер, 12 пятигранных
    /// граней. Строим как двойственный икосаэдру: вершины — центры его граней,
    /// рёбра — общие рёбра граней, каждая грань — пять граней вокруг вершины.
    private static let dodecahedron: Figure = {
        let ico = icosahedron
        let icoFaces = ico.faces ?? []

        var verts: [SIMD3<Double>] = []
        for face in icoFaces {
            let centre = face.reduce(SIMD3<Double>(0, 0, 0)) { $0 + ico.verts[$1] } / Double(face.count)
            verts.append(simd_normalize(centre))
        }

        var edgeFaces: [String: [Int]] = [:]
        for (fi, face) in icoFaces.enumerated() {
            for k in 0..<face.count {
                let a = face[k], b = face[(k + 1) % face.count]
                edgeFaces["\(min(a, b))-\(max(a, b))", default: []].append(fi)
            }
        }
        var edges: [(Int, Int)] = []
        var seenEdges = Set<String>()
        for faces in edgeFaces.values where faces.count == 2 {
            let a = min(faces[0], faces[1]), b = max(faces[0], faces[1])
            if seenEdges.insert("\(a)-\(b)").inserted { edges.append((a, b)) }
        }
        edges.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }

        var faces: [[Int]] = []
        for v in ico.verts.indices {
            let around = icoFaces.indices.filter { icoFaces[$0].contains(v) }
            guard around.count >= 3 else { continue }
            let n = simd_normalize(ico.verts[v])
            let helper: SIMD3<Double> = abs(n.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
            let u = simd_normalize(simd_cross(helper, n))
            let w = simd_cross(n, u)
            func flat(_ index: Int) -> SIMD3<Double> {
                let point = verts[index]
                return point - n * simd_dot(point, n)
            }
            faces.append(around.sorted { lhs, rhs in
                let a = flat(lhs), b = flat(rhs)
                return atan2(simd_dot(a, w), simd_dot(a, u)) < atan2(simd_dot(b, w), simd_dot(b, u))
            })
        }

        return Figure(verts: verts, edges: edges, faces: faces, flat: false)
    }()

    private static let icosahedron: Figure = {
        let p = (1 + 5.0.squareRoot()) / 2
        let s = 1 / (1 + p * p).squareRoot()
        let raw: [SIMD3<Double>] = [
            SIMD3(-1.0, p, 0), SIMD3(1.0, p, 0), SIMD3(-1.0, -p, 0), SIMD3(1.0, -p, 0),
            SIMD3(0.0, -1, p), SIMD3(0.0, 1, p), SIMD3(0.0, -1, -p), SIMD3(0.0, 1, -p),
            SIMD3(p, 0.0, -1), SIMD3(p, 0.0, 1), SIMD3(-p, 0.0, -1), SIMD3(-p, 0.0, 1)
        ]
        let verts = raw.map { $0 * s }
        var edges: [(Int, Int)] = []
        for i in verts.indices {
            for j in (i + 1)..<verts.count where simd_length(verts[i] - verts[j]) < 1.15 {
                edges.append((i, j))
            }
        }
        var adjacency = Array(repeating: Set<Int>(), count: verts.count)
        for (i, j) in edges {
            adjacency[i].insert(j)
            adjacency[j].insert(i)
        }
        var seen = Set<String>()
        var faces: [[Int]] = []
        for v in verts.indices {
            let neighbours = Array(adjacency[v])
            for i in neighbours.indices {
                for j in (i + 1)..<neighbours.count {
                    let a = neighbours[i], b = neighbours[j]
                    guard adjacency[a].contains(b) else { continue }
                    let key = [v, a, b].sorted().map(String.init).joined(separator: "-")
                    guard seen.insert(key).inserted else { continue }
                    faces.append([v, a, b])
                }
            }
        }
        return Figure(verts: verts, edges: edges, faces: faces, flat: false)
    }()

    // MARK: Движение

    static func rotate(_ v: SIMD3<Double>, ax: Double, ay: Double, az: Double) -> SIMD3<Double> {
        var (x, y, z) = (v.x, v.y, v.z)
        (y, z) = (y * cos(ax) - z * sin(ax), y * sin(ax) + z * cos(ax))
        (x, z) = (x * cos(ay) + z * sin(ay), -x * sin(ay) + z * cos(ay))
        (x, y) = (x * cos(az) - y * sin(az), x * sin(az) + y * cos(az))
        return SIMD3(x, y, z)
    }

    /// Положение вершин фигуры в 3D в момент t: вращение + тихое «гуляние» точек.
    static func worldVerts(_ index: Int, _ t: Double) -> [SIMD3<Double>] {
        let fig = chain[index]
        let amplitude = fig.flat ? 0.055 : 0.035
        let phase = Double(index)

        func wave(_ v: SIMD3<Double>, _ k: Int) -> SIMD3<Double> {
            SIMD3(v.x + amplitude * sin(t * 0.90 + Double(k) * 1.7 + phase),
                  v.y + amplitude * cos(t * 1.10 + Double(k) * 2.3 + phase),
                  v.z + amplitude * sin(t * 0.70 + Double(k) * 1.1 + phase * 0.7))
        }

        if fig.flat {
            let ax = 0.58 + 0.10 * sin(t * 0.50 + phase)
            let az = t * 0.62 + phase * 0.8
            return fig.verts.enumerated().map { rotate(wave($0.element, $0.offset), ax: ax, ay: 0, az: az) }
        }
        let ax = 0.44 + 0.12 * sin(t * 0.5 + phase)
        let ay = t * 0.9 + phase * 0.85
        let az = 0.08 * sin(t * 0.4 + phase * 1.3)
        return fig.verts.enumerated().map { rotate(wave($0.element, $0.offset), ax: ax, ay: ay, az: az) }
    }

    /// Насколько грань смотрит на зрителя: |cos| между нормалью и осью Z.
    static func facing(_ face: [Int], _ world: [SIMD3<Double>]) -> Double {
        guard face.count >= 3 else { return 0 }
        let a = world[face[0]], b = world[face[1]], c = world[face[2]]
        let cross = simd_cross(b - a, c - a)
        let length = simd_length(cross)
        guard length > 1e-9 else { return 0 }
        return min(1, abs(cross.z / length))
    }

    static func project(_ v: SIMD3<Double>, _ area: CGSize) -> CGPoint {
        let side = Double(min(area.width, area.height))
        let centre = side / 2
        let k = focus / (focus - v.z)
        let r = side * radiusFactor
        return CGPoint(x: centre + v.x * k * r, y: centre + v.y * k * r)
    }

    // MARK: Перо

    /// Порядок прочерчивания: идём по связям, переходя от узла к узлу; когда
    /// путь обрывается — прыгаем к ближайшей незатронутой связи.
    static func penPath(_ index: Int) -> [Segment] {
        paths[index]
    }

    static func faceEdges(_ index: Int) -> [[Int]] {
        faceEdgeIndex[index]
    }

    private static let paths: [[Segment]] = (0..<count).map { computePenPath($0) }
    private static let faceEdgeIndex: [[[Int]]] = (0..<count).map { computeFaceEdges($0) }

    private static func computePenPath(_ index: Int) -> [Segment] {
        let fig = chain[index]
        let edges = fig.edges
        guard let firstEdge = edges.first else { return [] }

        var used = [Bool](repeating: false, count: edges.count)
        var degree = [Int](repeating: 0, count: fig.verts.count)
        for (a, b) in edges { degree[a] += 1; degree[b] += 1 }

        var current = degree.firstIndex { $0 % 2 == 1 } ?? firstEdge.0
        var result: [Segment] = []

        for _ in edges.indices {
            var best = -1
            var reversed = false
            for i in edges.indices where !used[i] {
                if edges[i].0 == current { best = i; reversed = false; break }
                if edges[i].1 == current { best = i; reversed = true; break }
            }
            if best < 0 {
                var nearest = Double.infinity
                for i in edges.indices where !used[i] {
                    let (a, b) = edges[i]
                    let da = simd_length(fig.verts[a] - fig.verts[current])
                    let db = simd_length(fig.verts[b] - fig.verts[current])
                    if da < nearest { nearest = da; best = i; reversed = false }
                    if db < nearest { nearest = db; best = i; reversed = true }
                }
            }
            guard best >= 0 else { break }
            used[best] = true
            let (a, b) = edges[best]
            result.append(Segment(a: reversed ? b : a, b: reversed ? a : b, edge: best))
            current = reversed ? a : b
        }
        return result
    }

    /// Грань → её рёбра (заливка появляется вместе с последним ребром грани).
    private static func computeFaceEdges(_ index: Int) -> [[Int]] {
        let fig = chain[index]
        guard let faces = fig.faces else { return [] }
        var lookup: [String: Int] = [:]
        for (i, edge) in fig.edges.enumerated() {
            lookup["\(edge.0)-\(edge.1)"] = i
            lookup["\(edge.1)-\(edge.0)"] = i
        }
        return faces.map { face in
            (0..<face.count).compactMap { k in
                lookup["\(face[k])-\(face[(k + 1) % face.count])"]
            }
        }
    }

    /// Сколько каждой связи уже прочерчено: 0 — нет, 1 — целиком.
    static func coverage(_ path: [Segment], _ p: Double, reverse: Bool) -> [Double] {
        let n = path.count
        guard n > 0 else { return [] }
        return (0..<n).map { idx in
            if reverse {
                let j = Double(n - 1 - idx)
                return clamp01(1 - (p * Double(n) - j))
            }
            return clamp01(p * Double(n) - Double(idx))
        }
    }

    static func smooth(_ x: Double) -> Double {
        let v = clamp01(x)
        return v * v * (3 - 2 * v)
    }

    private static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
}
