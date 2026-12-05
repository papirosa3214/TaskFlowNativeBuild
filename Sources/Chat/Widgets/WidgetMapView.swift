import SwiftUI
import MapKit

// Карта и маршрут в ленте чата (владелец 05.12.2026: «должно отображаться
// в чате», вложение файла не принимается).
//
// Данные приходят теми же блоками, что и остальные виджеты:
//   map   — points[{lat, lon, name?, kind?, distance_m?}], center?, zoom?
//   route — from, to, mode, distance_km?, duration_min?, points[{lat, lon}]
// Источник — инструмент роли Исследователя (scripts/places.py): OSM, OSRM.
// Рисуем родным MapKit, без WebView и без ключей карт: карта интерактивна
// (панорама, зум, тап по точке). Вне сети MapKit покажет сетку — это его
// штатное поведение, текстовый запасной вариант даёт WidgetFallback.

// MARK: - Разбор данных

struct MapPoint: Identifiable {
    let id = UUID()
    let name: String?
    let kind: String?
    let distance: Int?
    let coordinate: CLLocationCoordinate2D

    init?(_ data: WidgetData) {
        guard let lat = data.number("lat"), let lon = data.number("lon"),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        self.coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        self.name = data.string("name")
        self.kind = data.string("kind")
        self.distance = data.number("distance_m").map { Int($0.rounded()) }
    }
}

/// Цвет маркера по виду места: отели — красным, достопримечательности —
/// синим, транспорт — серым, остальное — акцентом.
func mapMarkerColor(for kind: String?) -> Color {
    switch (kind ?? "").lowercased() {
    case "hotel", "hostel", "guest_house", "apartment": return .red
    case "attraction", "museum", "viewpoint", "gallery": return .blue
    case "restaurant", "cafe", "bar", "pub": return .orange
    case "station", "halt": return .gray
    default: return .accentColor
    }
}

// MARK: - Карта с точками

struct MapWidget: View {
    let data: WidgetData

    private var points: [MapPoint] { data.array("points").compactMap(MapPoint.init) }
    private var center: CLLocationCoordinate2D? {
        data.object("center").flatMap(MapPoint.init)?.coordinate
    }

    var body: some View {
        WidgetCard(title: data.string("title")) {
            let all = points
            if all.isEmpty {
                Text("Нет точек для карты").tfText(.body).foregroundStyle(Color.tfDim)
            } else {
                MapView(points: all, route: [], mode: nil,
                        distance: nil, duration: nil, focus: center)
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

// MARK: - Маршрут

struct RouteWidget: View {
    let data: WidgetData

    private var line: [CLLocationCoordinate2D] {
        data.array("points").compactMap(MapPoint.init).map(\.coordinate)
    }

    private var summary: String {
        let parts = [
            data.string("distance_km").map { "\($0) км" },
            data.string("duration_min").map { "\($0) мин" },
        ].compactMap { $0 }
        return parts.joined(separator: " · ")
    }

    private var modeLabel: String {
        switch (data.string("mode") ?? "").lowercased() {
        case "foot", "walking": return "пешком"
        case "bike", "cycling": return "вело"
        case "car", "driving": return "авто"
        default: return data.string("mode") ?? ""
        }
    }

    var body: some View {
        WidgetCard(title: data.string("title") ?? "\(data.string("from") ?? "") → \(data.string("to") ?? "")") {
            if line.count < 2 {
                Text("Маршрут без точек").tfText(.body).foregroundStyle(Color.tfDim)
            } else {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    if !summary.isEmpty || !modeLabel.isEmpty {
                        Text([modeLabel, summary].filter { !$0.isEmpty }.joined(separator: " · "))
                            .tfText(.body)
                            .foregroundStyle(Color.tfChatText)
                    }
                    MapView(points: [], route: line, mode: data.string("mode"),
                            distance: data.string("distance_km"),
                            duration: data.string("duration_min"), focus: line.first)
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }
}

// MARK: - Сам MapKit

private struct MapView: View {
    let points: [MapPoint]
    let route: [CLLocationCoordinate2D]
    let mode: String?
    let distance: String?
    let duration: String?
    let focus: CLLocationCoordinate2D?

    @State private var position: MapCameraPosition = .automatic

    private var allCoordinates: [CLLocationCoordinate2D] {
        route.isEmpty ? points.map(\.coordinate) : route
    }

    /// Прямоугольник и центр считаем сами: `.automatic` на длинной линии
    /// показывает полконтинента, а на одной точке — серую заглушку.
    private var camera: MapCameraPosition {
        let coords = allCoordinates
        guard let first = coords.first else { return position }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                            longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.004, (maxLat - minLat) * 1.6),
                                    longitudeDelta: max(0.004, (maxLon - minLon) * 1.6))
        return .region(MKCoordinateRegion(center: focus ?? center, span: span))
    }

    var body: some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            if route.count >= 2 {
                MapPolyline(coordinates: route)
                    .stroke(Color.green, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            ForEach(points) { point in
                Annotation(point.name ?? "", coordinate: point.coordinate, anchor: .bottom) {
                    VStack(spacing: 2) {
                        Circle()
                            .fill(mapMarkerColor(for: point.kind))
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .frame(width: 14, height: 14)
                        if let name = point.name {
                            Text(name)
                                .tfText(.micro)
                                .foregroundStyle(Color.tfChatText)
                                .padding(.horizontal, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .onAppear { position = camera }
    }
}
