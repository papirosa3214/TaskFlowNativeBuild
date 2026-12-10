import Foundation
import Observation

@MainActor @Observable
final class RoutinePlanner {
    var occurrences: [RoutineOccurrence] = []
    var error: String?
    private var generation = 0

    func load(from: Date, until: Date, hermesOnly: Bool = false) async {
        generation += 1
        let requestGeneration = generation
        do {
            let formatter = ISO8601DateFormatter()
            struct Response: Decodable { let occurrences: [RoutineOccurrence] }
            let query = [
                URLQueryItem(name: "from", value: formatter.string(from: from)),
                URLQueryItem(name: "until", value: formatter.string(from: until))
            ]
            let rows: [RoutineOccurrence]
            if hermesOnly {
                let response: Response = try await APIClient().request(.get, "/hermes/occurrences", query: query)
                rows = response.occurrences
            } else {
                let response: Response = try await APIClient().request(.get, "/schedules/occurrences", query: query)
                let hermes: Response? = try? await APIClient().request(.get, "/hermes/occurrences", query: query)
                rows = response.occurrences + (hermes?.occurrences ?? [])
            }
            guard requestGeneration == generation else { return }
            occurrences = rows
                .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
            error = nil
        } catch is CancellationError { return }
        catch {
            guard requestGeneration == generation else { return }
            // Do not show the previous month as if this request had succeeded.
            occurrences = []
            self.error = "Расписание автоматизаций не загрузилось: \(error.localizedDescription)"
        }
    }
}
