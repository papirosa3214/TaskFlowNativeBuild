import Charts
import SwiftUI

struct OpenUIChartView: View {
    let node: OpenUINode
    @State private var selected: String?
    @State private var angle: Double?
    private var kind: String { node.text("type", fallback: "line") }
    private var horizontalLayout: Bool { node.text("orientation") == "horizontal" }
    /** Подписи осей и легенда (владелец 11.12.2026): без них график немой.
     *  Берём xLabel/yLabel узла, иначе осмысленный запасной текст по имени
     *  компонента; единица измерения — из `unit`, иначе из подписи оси. */
    private var xLabel: String {
        let own = node.text("xLabel")
        if !own.isEmpty { return own }
        return horizontalLayout ? valueAxis : categoryAxis
    }
    private var yLabel: String {
        let own = node.text("yLabel")
        if !own.isEmpty { return own }
        return horizontalLayout ? categoryAxis : valueAxis
    }
    private var categoryAxis: String {
        switch node.name {
        case "RankedBars", "StintBar": return "Гонщик"
        case "ChampionshipProgress": return "Этап"
        case "Sparkline": return "Этап"
        default: return "Круг"
        }
    }
    private var valueAxis: String {
        switch node.name {
        case "GapChart": return "Отставание, с"
        case "LapTimes": return "Время круга, с"
        case "RaceTrace": return "Разница с темпом, с"
        case "HeadToHeadBars": return "Значение"
        case "RankedBars": return node.text("unit", fallback: "Значение")
        case "ChampionshipProgress", "Sparkline": return "Очки"
        case "StintBar": return "Круг"
        default: return node.text("unit", fallback: "Значение")
        }
    }
    /** Сколько разных рядов — от этого зависит, нужна ли легенда. */
    private var seriesNames: [String] {
        var seen: [String] = []
        for point in points where !point.series.isEmpty && !seen.contains(point.series) { seen.append(point.series) }
        return seen
    }
    private var showsLegend: Bool { seriesNames.count > 1 && kind != "pie" && kind != "donut" && kind != "scatter" }
    private struct Point: Identifiable {
        let id: String; let x: String; let y: Double; let series: String
        let numericX: Double; let low: Double?; let high: Double?; let display: String
        let start: Double; let end: Double; let mark: String; let segment: String; let q1: Double?; let q3: Double?
    }
    private var points: [Point] {
        node.array("chart_points").enumerated().compactMap { index, value in
            let p = value.openUIObject
            guard let y = p["y"]?.openUINumber else { return nil }
            return Point(id: p["id"]?.stringValue ?? "\(node.id)/\(index)", x: p["x"]?.openUIText ?? "", y: y, series: p["series"]?.openUIText ?? "", numericX: p["numeric_x"]?.openUINumber ?? Double(index), low: p["low"]?.openUINumber, high: p["high"]?.openUINumber, display: p["display"]?.openUIText ?? y.formatted(), start: p["angle_start"]?.openUINumber ?? 0, end: p["angle_end"]?.openUINumber ?? 0, mark: p["mark"]?.openUIText ?? kind, segment: p["segment"]?.openUIText ?? "", q1: p["q1"]?.openUINumber, q3: p["q3"]?.openUINumber)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if points.isEmpty { Text("Нет данных для графика").tfText(.caption).foregroundStyle(Color.tfSub) }
            else {
                chart
                    .frame(height: CGFloat(min(max(node.number("height", fallback: 240), 120), 600)))
                    .accessibilityLabel(node.text("title", fallback: "График"))
                if let point = selection {
                    Text(point.series.isEmpty ? "\(point.x): \(point.display)" : "\(point.x) · \(point.series): \(point.display)")
                        .tfText(.caption).monospacedDigit()
                } else if !segmentsInLegend.isEmpty {
                    // Подписи к цветным отрезкам, у которых нет своего ряда: без них
                    // полосы стратегии и кольца не отличить друг от друга.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: TFSpacing.sm) {
                            ForEach(segmentsInLegend, id: \.self) { label in
                                Text(label).tfText(.caption).foregroundStyle(Color.tfSub)
                            }
                        }
                    }
                }
            }
        }
    }
    private var segmentsInLegend: [String] {
        guard kind == "pie" || kind == "donut" else { return [] }
        var seen: [String] = []
        for point in points where !point.x.isEmpty && !seen.contains(point.x) { seen.append(point.x) }
        return Array(seen.prefix(8))
    }
    @ViewBuilder private var chart: some View {
        if kind == "pie" || kind == "donut" {
            Chart(points) { point in
                SectorMark(angle: .value("Значение", max(point.y, 0)), innerRadius: .ratio(kind == "donut" ? 0.6 : 0))
                    .foregroundStyle(by: .value("Категория", point.x))
                    .accessibilityLabel(point.x)
                    .accessibilityValue(point.display)
            }
            .chartLegend(position: .bottom, alignment: .leading, spacing: 6)
            .chartAngleSelection(value: $angle)
        } else if kind == "scatter" {
            Chart(points) { point in
                PointMark(x: .value(xLabel, point.numericX), y: .value(yLabel, point.y))
                    .foregroundStyle(by: .value("Ряд", point.series))
                    .accessibilityLabel(point.x).accessibilityValue(point.display)
            }
            .chartXAxisLabel(xLabel)
            .chartYAxisLabel(yLabel)
            .chartLegend(position: .bottom, alignment: .leading, spacing: 6)
            .chartLegend(showsLegend ? .visible : .hidden)
        } else if horizontalLayout {
            horizontal
        } else {
            Chart(points) { point in
                switch point.mark {
                case "bar":
                    BarMark(x: .value(xLabel, point.x), y: .value(yLabel, point.y), stacking: node.flag("stacked") ? .standard : .unstacked)
                        .foregroundStyle(by: .value("Ряд", point.series))
                        .position(by: .value("Ряд", node.flag("stacked") ? "" : point.series))
                case "area":
                    AreaMark(x: .value(xLabel, point.x), y: .value(yLabel, point.y), stacking: node.flag("stacked") ? .standard : .unstacked)
                        .foregroundStyle(by: .value("Ряд", point.series))
                case "interval", "distribution":
                    RuleMark(x: .value(xLabel, point.x), yStart: .value("Низ", point.low ?? point.y), yEnd: .value("Верх", point.high ?? point.y))
                        .foregroundStyle(by: .value("Ряд", point.series))
                    PointMark(x: .value(xLabel, point.x), y: .value("Оценка", point.y))
                case "waterfall":
                    BarMark(x: .value(xLabel, point.x), yStart: .value("Начало", point.low ?? 0), yEnd: .value("Конец", point.high ?? point.y))
                        .foregroundStyle(by: .value("Ряд", point.series))
                default:
                    LineMark(x: .value(xLabel, point.x), y: .value(yLabel, point.y), series: .value("Участок", point.segment))
                        .foregroundStyle(by: .value("Ряд", point.series))
                        .interpolationMethod(node.text("curve") == "step" ? .stepEnd : node.text("curve") == "smooth" ? .catmullRom : .linear)
                }
            }
            .chartXAxisLabel(xLabel)
            .chartYAxisLabel(yLabel)
            .chartLegend(position: .bottom, alignment: .leading, spacing: 6)
            .chartLegend(showsLegend ? .visible : .hidden)
            .chartXSelection(value: $selected)
        }
    }
    private var horizontal: some View {
        Chart {
            ForEach(points) { point in
                if kind == "bar" {
                    BarMark(x: .value(xLabel, point.y), y: .value(yLabel, point.x), stacking: node.flag("stacked") ? .standard : .unstacked)
                        .foregroundStyle(by: .value("Ряд", point.series))
                        .position(by: .value("Ряд", node.flag("stacked") ? "" : point.series))
                } else {
                    RuleMark(xStart: .value("Низ", point.low ?? point.y), xEnd: .value("Верх", point.high ?? point.y), y: .value(yLabel, point.x))
                    if let q1 = point.q1, let q3 = point.q3 {
                        BarMark(xStart: .value("Q1", q1), xEnd: .value("Q3", q3), y: .value(yLabel, point.x), height: .fixed(14))
                            .foregroundStyle(.blue.opacity(0.35))
                    }
                    PointMark(x: .value(xLabel, point.y), y: .value(yLabel, point.x))
                        .foregroundStyle(.blue)
                    if node.name == "Dumbbell", let before = point.low {
                        PointMark(x: .value("До", before), y: .value(yLabel, point.x))
                            .foregroundStyle(Color.tfSub)
                    }
                }
            }
            if let baseline = node.props["baseline"]?.openUINumber { RuleMark(x: .value("Ориентир", baseline)).lineStyle(StrokeStyle(dash: [4, 3])) }
        }
        .chartXAxisLabel(xLabel)
        .chartYAxisLabel(yLabel)
        .chartLegend(position: .bottom, alignment: .leading, spacing: 6)
        .chartLegend(showsLegend ? .visible : .hidden)
        .chartYSelection(value: $selected)
    }
    private var selection: Point? {
        if kind == "pie" || kind == "donut", let angle { return points.first { angle >= $0.start && angle < $0.end } }
        return points.first { $0.x == selected }
    }
}
