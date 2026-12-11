import MapKit
import SwiftUI

struct OpenUIMediaView: View {
    let subject: String
    var showMap = false
    @State private var media: OpenUIMedia?
    @State private var failure: String?
    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if let media {
                if showMap, let latitude = media.latitude, let longitude = media.longitude {
                    Map(initialPosition: .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)))) {
                        Marker(media.title, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
                    }.frame(height: 240)
                } else if !showMap, let raw = media.image_url, let url = URL(string: raw) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case let .success(image): image.resizable().scaledToFit()
                        case .empty: TFLoading(.inline)
                        default: Text("Изображение не загрузилось").tfText(.caption)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: 320).accessibilityLabel(media.title)
                } else { Text(showMap ? "У источника нет координат для «\(subject)»" : "У источника нет изображения для «\(subject)»").tfText(.caption) }
                if let url = URL(string: media.source_url) { Link(media.title + " · Wikipedia", destination: url).tfText(.caption) }
                if !showMap { Text(media.attribution).tfText(.micro).foregroundStyle(Color.tfSub) }
            } else if let failure {
                Text(failure).tfText(.caption).foregroundStyle(Color.tfSub)
                Button("Повторить поиск") { Task { await load() } }
            } else { TFLoading(.inline) }
        }
        .task(id: subject) { await load() }
    }
    private func load() async {
        failure = nil
        guard !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { failure = "Не указано название места"; return }
        do { let result = try await APIClient().openUIMedia(subject: subject); try Task.checkCancellation(); media = result }
        catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
}
