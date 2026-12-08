import Foundation

// Из приложения подставляются только базовый URL и общая функция авторизации.
// Сам ServerPreviewStream и APIEndpoint компилируются без изменений.
enum APIClient {
    static var baseURL: URL { URL(string: ProcessInfo.processInfo.environment["API_BASE"]!)! }

    static func applyIdentity(to request: inout URLRequest) {
        request.setValue("Bearer stand-in", forHTTPHeaderField: "Authorization")
    }
}

@main
struct ServerPreviewEndpointStand {
    static func main() {
        let expected = CommandLine.arguments[1]
        let actual = ServerPreviewStream.endpoint?.absoluteString ?? "nil"
        guard actual == expected else {
            print("Expected \(expected), got \(actual)")
            exit(1)
        }
        print("PASS \(actual)")
    }
}
