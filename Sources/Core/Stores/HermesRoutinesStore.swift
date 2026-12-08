import Foundation
import Observation

/// Рутины Гермеса — та же простая стратегия, что у `LabelStore`: правки ждут
/// ответа сервера, без точечной оптимистики. Действие возвращает свежую
/// рутину, поэтому список обновляется ответом, а не повторным запросом.
@MainActor
@Observable
public final class HermesRoutinesStore {
    public private(set) var routines: [ApiHermesRoutine] = []
    /// `false` — Гермес на этом хосте не настроен: секцию не показываем.
    public private(set) var available = false
    public private(set) var isLoading = false
    /// Рутины, по которым сейчас идёт действие — кнопки на них ждут.
    public private(set) var busyIDs: Set<String> = []
    public var errorMessage: String?

    private let apiClient: APIClient

    public init(apiClient: APIClient = APIClient()) {
        self.apiClient = apiClient
    }

    public func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let list = try await apiClient.hermesRoutines()
            available = list.available
            routines = list.routines
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// `pause` / `resume` / `run` — действие владельца. Ошибка остаётся в
    /// `errorMessage` и видна строкой над списком, как у задач.
    public func act(_ action: String, on routine: ApiHermesRoutine) async {
        guard !busyIDs.contains(routine.id) else { return }
        busyIDs.insert(routine.id)
        errorMessage = nil
        defer { busyIDs.remove(routine.id) }
        do {
            _ = try await apiClient.hermesRoutineAction(id: routine.id, action: action)
            await load()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}
