import Foundation

// Рутина внешнего агента Hermes на сервере TaskFlow — `/api/hermes/routines`.
// Серверная часть: `server/src/routes/hermesRoutines.ts`.
//
// Рутина Гермеса не карточка задачи: она живёт в его собственном журнале
// (`~/.hermes/cron/jobs.json`) и в базу TaskFlow не копируется. Клиент её
// только рисует — расписание, статусы и ошибки уже готовыми строками.
public struct ApiHermesRoutine: Decodable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let schedule: String
    public let scheduleDisplay: String
    public let timezone: String?
    public let paused: Bool
    public let pausedReason: String?
    public let enabled: Bool
    public let nextRunAt: String?
    public let lastRunAt: String?
    public let lastStatus: String?
    public let lastError: String?
    public let deliver: String?
    public let model: String?
    public let provider: String?
    /// Прямо сейчас идёт прогон — в списке это показывается живой анимацией.
    /// Опционально: старый сервер поля не присылает, и список не должен
    /// разваливаться из-за этого.
    public let running: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, schedule, timezone, paused, enabled, deliver, model, provider, running
        case scheduleDisplay = "schedule_display"
        case pausedReason = "paused_reason"
        case nextRunAt = "next_run_at"
        case lastRunAt = "last_run_at"
        case lastStatus = "last_status"
        case lastError = "last_error"
    }
}

/// Прогон рутины Гермеса из его durable-журнала (`executions.db`).
public struct ApiHermesRoutineRun: Decodable, Identifiable, Hashable {
    /// Идентификатор прогона в журнале Гермеса — hex-строка, не число.
    public let id: String
    public let jobId: String
    public let source: String?
    public let status: String
    public let claimedAt: String?
    public let startedAt: String?
    public let finishedAt: String?
    public let error: String?
    public let scheduledInstant: String?

    enum CodingKeys: String, CodingKey {
        case id, source, status, error
        case jobId = "job_id"
        case claimedAt = "claimed_at"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case scheduledInstant = "scheduled_instant"
    }
}

public struct ApiHermesRoutinesList: Decodable, Hashable {
    /// `false` — у Гермеса нет журнала рутин: секция в списке не показывается.
    public let available: Bool
    public let routines: [ApiHermesRoutine]
}

public struct ApiHermesRoutineRunsList: Decodable, Hashable {
    public let runs: [ApiHermesRoutineRun]
}

public struct ApiHermesRoutineAction: Decodable, Hashable {
    public let ok: Bool
    public let routine: ApiHermesRoutine?
}

/// Рутина целиком с промптом — только для формы правки.
public struct ApiHermesRoutineDetail: Decodable, Hashable {
    public let routine: ApiHermesRoutine
    public let prompt: String
}
