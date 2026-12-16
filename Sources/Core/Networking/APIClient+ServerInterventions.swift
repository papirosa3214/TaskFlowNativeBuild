import Foundation

struct ServerInterventionsSnapshot: Decodable, Sendable {
    struct Mechanism: Decodable, Identifiable, Sendable {
        let id: String
        let title: String
        let condition: String
        let scope: String
        let effect: String
        let category: String?
        let settingKey: String?
        let toggleable: Bool?
        let enabled: Bool?
    }
    struct Limit: Decodable, Identifiable, Sendable {
        struct Related: Decodable, Identifiable, Sendable {
            let id: String
            let title: String
        }
        let id: String
        let title: String
        let scope: String
        let description: String
        let settingKeys: [String]?
        let group: String?
        let current: String
        let relatedMechanisms: [Related]?
    }
    struct Event: Decodable, Identifiable, Sendable {
        let id: String
        let title: String
        let role: String
        let scope: String
        let target: String
        let createdAt: String
        let status: String
        let trigger: String
        let text: String
    }
    let mechanisms: [Mechanism]
    let limits: [Limit]?
    let events: [Event]
    let coverage: String
}

extension APIClient {
    func serverInterventions(scope: String) async throws -> ServerInterventionsSnapshot {
        try await request(.get, "/admin/server-settings/interventions",
            query: scope == "all" ? [] : [URLQueryItem(name: "scope", value: scope)])
    }
}
