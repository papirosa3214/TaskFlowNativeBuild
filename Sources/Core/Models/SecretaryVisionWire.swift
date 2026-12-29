import Foundation

/// Separate media credentials. Never reuse the Gemini voice room or endpoint.
public struct SecretaryVisionToken: Decodable, Sendable {
    public let url: String
    public let room: String
    public let cameraToken: String

    var isPrivateVisionEndpoint: Bool {
        guard let components = URLComponents(string: url),
              components.scheme == "wss", let host = components.host,
              host.hasSuffix(".ts.net"), components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/" else { return false }
        return room.hasPrefix("taskflow-vision-") && !cameraToken.isEmpty
    }
}

struct SecretaryVisionDetection: Decodable, Sendable {
    let label: String
    let confidence: Double
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    var valid: Bool {
        !label.isEmpty && label.count <= 80 && [confidence, x, y, w, h].allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 }
            && w > 0 && h > 0 && x + w <= 1.00001 && y + h <= 1.00001
    }
}

struct SecretaryVisionFrame: Decodable, Sendable {
    let sequence: Int
    let width: Int
    let height: Int
    let objects: [SecretaryVisionDetection]
    var valid: Bool {
        sequence >= 0 && (1...4096).contains(width) && (1...4096).contains(height)
            && objects.count <= 32 && objects.allSatisfy(\.valid)
    }
}

struct SecretaryVisionFrameState {
    private(set) var latest: SecretaryVisionFrame?
    mutating func accept(_ data: Data) -> Bool {
        guard data.count <= 16_384, let frame = try? JSONDecoder().decode(SecretaryVisionFrame.self, from: data),
              frame.valid, latest.map({ frame.sequence > $0.sequence }) ?? true else { return false }
        latest = frame
        return true
    }
}
