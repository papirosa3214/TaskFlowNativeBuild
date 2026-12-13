import CryptoKit
import Foundation
import MapKit
import NewChatCore
import OpenUI
import OpenUIIntelligentUI
import OSLog
import SwiftUI

// The official parser/renderer still owns the entire program. This is a
// registered native component, not a second output format.
private let taskFlowOpenUILibrary: OpenUILibrary = {
    do {
        return try IntelligentUI.library.validatedExtend(components: [TFOpenUIMap.self])
    } catch {
        Logger(subsystem: "com.maksim.taskflow.native", category: "OpenUI")
            .error("Map extension registration failed: \(error.localizedDescription, privacy: .public)")
        return IntelligentUI.library
    }
}()

@OpenUIModel(.inline)
@OpenUIName("MapMarker")
struct TFOpenUIMapMarker {
    var latitude: Double
    var longitude: Double
    var label: String
}

@OpenUIModel(.inline)
@OpenUIName("MapPoint")
struct TFOpenUIMapPoint {
    var latitude: Double
    var longitude: Double
}

@OpenUIComponent
@OpenUIName("Map")
struct TFOpenUIMap: View {
    var markers: [TFOpenUIMapMarker]
    var route: [TFOpenUIMapPoint]?

    var body: some View {
        TFOpenUIMapContent(markers: markers, route: route ?? [])
    }
}

private struct TFOpenUIMapContent: View {
    private struct Pin: Identifiable {
        let id: Int
        let coordinate: CLLocationCoordinate2D
        let label: String
    }

    private let pins: [Pin]
    private let line: [CLLocationCoordinate2D]

    init(markers: [TFOpenUIMapMarker], route: [TFOpenUIMapPoint]) {
        pins = markers.prefix(24).enumerated().compactMap { index, marker in
            guard let coordinate = Self.coordinate(marker.latitude, marker.longitude) else { return nil }
            return Pin(id: index, coordinate: coordinate, label: String(marker.label.prefix(120)))
        }
        let bounded = route.prefix(512)
        let coordinates = bounded.compactMap { Self.coordinate($0.latitude, $0.longitude) }
        line = coordinates.count == bounded.count ? coordinates : []
    }

    private static func coordinate(_ latitude: Double, _ longitude: Double) -> CLLocationCoordinate2D? {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        if pins.isEmpty {
            Text("Нет координат для карты").tfText(.caption).foregroundStyle(Color.tfSub)
        } else {
            MapKit.Map(initialPosition: .automatic, interactionModes: [.zoom]) {
                ForEach(pins) { pin in
                    Marker(pin.label, coordinate: pin.coordinate)
                }
                if line.count >= 2 {
                    MapPolyline(coordinates: line).stroke(.blue, lineWidth: 4)
                }
            }
            .frame(height: 252)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel("Карта маршрута")
        }
    }
}

// Strip only the transport fence. The SDK owns the entire language.
struct PhoneProgram {
    let source: String
    let streaming: Bool

    init?(_ text: String, streaming: Bool) {
        guard let newline = text.firstIndex(of: "\n"),
              text[..<newline].trimmingCharacters(in: .whitespaces).lowercased() == "```openui-swift"
        else { return nil }
        var body = text[text.index(after: newline)...]
        let tail = body.lastIndex(of: "\n").map { body.index(after: $0) } ?? body.startIndex
        let end = body[tail...].trimmingCharacters(in: .whitespaces)
        let closed = end == "```"
        if closed || (streaming && (end == "`" || end == "``")) {
            body = body[..<tail]
        }
        source = String(body)
        self.streaming = streaming && !closed
    }
}

struct PhoneOpenUIBlock: View {
    let program: PhoneProgram
    let message: ChatMessageV1
    let blockID: String

    var body: some View {
        // Live and historical block IDs differ. Count only preceding SDK blocks.
        let prior = message.blocks.prefix { $0.blockID != blockID }.filter { block in
            guard case let .text(_, text) = block.kind else { return false }
            return PhoneProgram(text, streaming: false) != nil
        }.count
        let parts = [message.conversationID, message.messageID, String(prior),
                     program.streaming ? "" : program.source]
        let digest = SHA256.hash(data: Data(parts.map { "\($0.utf8.count):\($0)" }.joined().utf8))
        let key = digest.map { String(format: "%02x", $0) }.joined()
        PhoneOpenUISession(program: program, key: key).id(key)
    }
}

private struct PhoneOpenUISession: View {
    let program: PhoneProgram
    let key: String
    @Environment(\.tfFormEndpoint) private var endpoint
    @Environment(\.openURL) private var openURL
    @State private var state: OpenUIState?
    @State private var failure: String?
    @State private var sending = false

    private var file: URL {
        URL.applicationSupportDirectory.appending(path: "OpenUI/\(key).json")
    }

    var body: some View {
        VStack(alignment: .leading) {
            if state != nil {
                OpenUIView(program.source, isStreaming: program.streaming, state: Binding(
                    get: { state ?? OpenUIState([:]) },
                    set: { value in
                        state = value
                        guard !program.streaming else { return }
                        do {
                            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                                    withIntermediateDirectories: true)
                            try Data(value.json.utf8).write(to: file, options: [.atomic, .completeFileProtection])
                        } catch { failure = "Не удалось сохранить состояние формы" }
                    }
                ))
                .openUILibrary(taskFlowOpenUILibrary)
                .onOpenUIAction { handle($0) }
                .disabled(sending)
            }
            if let failure { Text(failure).tfText(.caption).foregroundStyle(Color.tfRed) }
        }
        .onAppear {
            guard state == nil else { return }
            if !program.streaming, FileManager.default.fileExists(atPath: file.path) {
                do { state = try OpenUIState(json: String(contentsOf: file, encoding: .utf8)) }
                catch { failure = "Не удалось открыть сохранённую форму" }
            } else { state = OpenUIState([:]) }
        }
    }

    private func handle(_ event: OpenUIActionEvent) {
        guard !program.streaming, !sending else { return }
        if case let .openURL(url, _) = event {
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "https" || scheme == "http" { openURL(url) }
            return
        }
        guard case let .continueConversation(text, context, _) = event else {
            failure = "Действие не поддерживается"
            return
        }
        guard let endpoint else { failure = "Отправка в чат недоступна"; return }
        let reply = [text, context?.jsonString, event.formState?.json]
            .compactMap { $0 }.joined(separator: "\n")
        sending = true
        failure = nil
        Task {
            defer { sending = false }
            do { try await endpoint.send(reply) }
            catch { failure = error.localizedDescription }
        }
    }
}
