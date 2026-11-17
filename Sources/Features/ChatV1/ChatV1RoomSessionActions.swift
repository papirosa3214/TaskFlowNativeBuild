import Foundation
import Observation

/// Действия сессии комнаты v1: «Новая сессия» и «Сжать сессию».
///
/// Здесь только краткоживущее состояние экрана — занятость, ошибка и успех —
/// и правило «один запрос за раз» (`ARCHITECTURE-v1.md` §4.8). Предметной
/// логики нет: серверные операции прежние, тело запроса выбирает владелец
/// нажатием, а что перечитать после успеха, решает вызывающая сторона через
/// замыкания. Поэтому файл не знает ни SwiftUI, ни `RoleChatMessage`, ни
/// `APIClient`: его можно гонять на хосте без Xcode.
enum ChatV1RoomSessionOperation: Equatable, Sendable {
    /// `POST /chats/{id}/new-session` — прежняя операция сброса памяти роли.
    case newSession(roleID: String, roleName: String)
    /// `POST /chats/{id}/compact` — прежняя операция сжатия сессии роли.
    case compact(roleID: String, roleName: String)

    /// Роль, по которой уходит запрос. Выбор сделан владельцем, не «первая».
    var roleID: String {
        switch self {
        case let .newSession(roleID, _), let .compact(roleID, _): roleID
        }
    }

    /// Имя роли для уведомления об успехе.
    var roleName: String {
        switch self {
        case let .newSession(_, roleName), let .compact(_, roleName): roleName
        }
    }

    /// Текст успеха. «Сжать» — дословно прежний, «Новая сессия» — по образцу.
    var successText: String {
        switch self {
        case let .newSession(_, roleName): "Новая сессия «\(roleName)» начата."
        case let .compact(_, roleName): "Сессия «\(roleName)» сжата."
        }
    }
}

/// Состояние запросов сессии одной комнаты.
///
/// Запросы приходят замыканиями из границы интерфейса: контроллер не создаёт
/// сетевой клиент и не решает, что перечитывать. Инварианты, которые он
/// держит (`ARCHITECTURE-v1.md` §4.8):
///
/// - одновременно идёт не больше одного запроса: на висящем `await` второй
///   вызов не отправляется;
/// - перечитывание после успеха — отдельным замыканием на операцию, до
///   объявления успеха; при ошибке перечитывания нет;
/// - ошибка не выдаётся за успех: `successText` остаётся пустым и повтор
///   разрешён (занятость снимается в `defer`).
@MainActor
@Observable
final class ChatV1RoomSessionActions {
    typealias Request = (String) async throws -> Void

    private let newSessionRequest: Request
    private let compactRequest: Request
    private let refreshAfterNewSession: () async -> Void
    private let refreshAfterCompact: () async -> Void

    /// Запрос в пути. Пункты меню на это время недоступны.
    private(set) var isRunning = false
    /// Ошибка последнего запроса. Показывается системным `alert`.
    private(set) var errorText: String?
    /// Успех последнего запроса. Показывается тем же `alert`.
    private(set) var successText: String?

    init(
        newSession: @escaping Request,
        compact: @escaping Request,
        refreshAfterNewSession: @escaping () async -> Void = {},
        refreshAfterCompact: @escaping () async -> Void = {}
    ) {
        self.newSessionRequest = newSession
        self.compactRequest = compact
        self.refreshAfterNewSession = refreshAfterNewSession
        self.refreshAfterCompact = refreshAfterCompact
    }

    /// Выполнить операцию. `false` — запрос не отправлялся: уже идёт другой
    /// (или этот же), повторное нажатие второго запроса не шлёт.
    @discardableResult
    func run(_ operation: ChatV1RoomSessionOperation) async -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        errorText = nil
        successText = nil
        defer { isRunning = false }
        do {
            switch operation {
            case let .newSession(roleID, _):
                // Ответ сервера (`RoleChatMessage`) сюда не идёт: строка базы
                // — только серверный `blocks_v1`, лента читается из базы.
                try await newSessionRequest(roleID)
                await refreshAfterNewSession()
            case let .compact(roleID, _):
                try await compactRequest(roleID)
                await refreshAfterCompact()
            }
            successText = operation.successText
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    /// `alert` закрыт: следующее нажатие показывает своё уведомление.
    func clearNotice() {
        errorText = nil
        successText = nil
    }
}
