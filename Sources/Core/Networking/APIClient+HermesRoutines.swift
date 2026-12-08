import Foundation

// Рутины внешнего агента Hermes — `/api/hermes/routines`.
// Сервер сам читает журнал Гермеса на .110 и дергает его CLI; клиент к
// Гермесу напрямую не ходит и новых адресов не знает.
public extension APIClient {

    /// `GET /hermes/routines` — список рутин Гермеса.
    func hermesRoutines() async throws -> ApiHermesRoutinesList {
        try await request(.get, "/hermes/routines")
    }

    /// `GET /hermes/routines/:id/runs` — история прогонов рутины.
    func hermesRoutineRuns(id: String, limit: Int = 50) async throws -> [ApiHermesRoutineRun] {
        let response: ApiHermesRoutineRunsList = try await request(
            .get,
            "/hermes/routines/\(id)/runs",
            query: [URLQueryItem(name: "limit", value: String(limit))]
        )
        return response.runs
    }

    /// `POST /hermes/routines/:id/pause|resume|run` — действие владельца.
    @discardableResult
    func hermesRoutineAction(id: String, action: String) async throws -> ApiHermesRoutine? {
        let response: ApiHermesRoutineAction = try await request(.post, "/hermes/routines/\(id)/\(action)")
        return response.routine
    }
}
