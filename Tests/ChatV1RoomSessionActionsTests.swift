import XCTest

/// Целевой тест действий сессии комнаты v1 (`ChatV1RoomSessionActions`).
///
/// Проверяется поведение, а не текст исходника: какая роль уходит в запрос,
/// что при висящем `await` второй запрос не отправляется, что перечитывание
/// идёт только после успеха и что ошибка не выдаётся за успех и разрешает
/// повтор. Сеть, сервер и SwiftUI здесь не участвуют: запросы и перечитывание
/// подставляются замыканиями, как их подключает экран.
///
/// Файл собирается и на хосте (`Tools/test_chatv1_room_session_actions.py`,
/// без Xcode и симулятора), и в тестовом таргете приложения.
final class ChatV1RoomSessionActionsTests: XCTestCase {
    @MainActor
    func testNewSessionUsesChosenRoleAndRefreshesAfterSuccess() async {
        var newSessionRoles: [String] = []
        var compactRoles: [String] = []
        var newSessionRefreshes = 0
        var compactRefreshes = 0
        let actions = ChatV1RoomSessionActions(
            newSession: { roleID in newSessionRoles.append(roleID) },
            compact: { roleID in compactRoles.append(roleID) },
            refreshAfterNewSession: { newSessionRefreshes += 1 },
            refreshAfterCompact: { compactRefreshes += 1 }
        )

        let succeeded = await actions.run(.newSession(roleID: "role_b", roleName: "Роль Б"))

        XCTAssertTrue(succeeded)
        XCTAssertEqual(newSessionRoles, ["role_b"], "запрос ушёл не по выбранной роли")
        XCTAssertEqual(compactRoles, [], "чужая операция не должна вызываться")
        XCTAssertEqual(newSessionRefreshes, 1, "сырая история не перечитана")
        XCTAssertEqual(compactRefreshes, 0, "перечитывание другой операции не нужно")
        XCTAssertNil(actions.errorText)
        XCTAssertEqual(actions.successText, "Новая сессия «Роль Б» начата.")
        XCTAssertFalse(actions.isRunning)
    }

    @MainActor
    func testCompactUsesChosenRoleAndOnlyComposerRefresh() async {
        var newSessionRoles: [String] = []
        var compactRoles: [String] = []
        var newSessionRefreshes = 0
        var compactRefreshes = 0
        let actions = ChatV1RoomSessionActions(
            newSession: { roleID in newSessionRoles.append(roleID) },
            compact: { roleID in compactRoles.append(roleID) },
            refreshAfterNewSession: { newSessionRefreshes += 1 },
            refreshAfterCompact: { compactRefreshes += 1 }
        )

        let succeeded = await actions.run(.compact(roleID: "u-secretary", roleName: "Секретарь"))

        XCTAssertTrue(succeeded)
        XCTAssertEqual(compactRoles, ["u-secretary"])
        XCTAssertEqual(newSessionRoles, [], "новая сессия не должна вызываться")
        XCTAssertEqual(compactRefreshes, 1, "окно сессии не перечитано")
        XCTAssertEqual(newSessionRefreshes, 0, "лента при сжатии не перечитывается")
        XCTAssertNil(actions.errorText)
        XCTAssertEqual(actions.successText, "Сессия «Секретарь» сжата.")
        XCTAssertFalse(actions.isRunning)
    }

    /// Висящий `await` первого запроса: второй вызов не отправляет ни запрос,
    /// ни перечитывание — повторное нажатие не шлёт второй запрос.
    @MainActor
    func testSecondRequestWhileSuspendedIsNotSent() async {
        let gate = SuspendedRequest()
        var newSessionRefreshes = 0
        var compactRefreshes = 0
        let actions = ChatV1RoomSessionActions(
            newSession: { roleID in try await gate.run(roleID) },
            compact: { roleID in try await gate.run(roleID) },
            refreshAfterNewSession: { newSessionRefreshes += 1 },
            refreshAfterCompact: { compactRefreshes += 1 }
        )
        let started = expectation(description: "запрос в пути")
        gate.onStart = { started.fulfill() }

        let first = Task { @MainActor in
            await actions.run(.newSession(roleID: "role_a", roleName: "Роль А"))
        }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(actions.isRunning, "занятость не видна меню")

        let second = await actions.run(.compact(roleID: "role_a", roleName: "Роль А"))
        XCTAssertFalse(second, "второй запрос не должен отправляться")
        XCTAssertEqual(gate.roles, ["role_a"], "на висящем await ушёл второй запрос")
        XCTAssertEqual(newSessionRefreshes, 0, "перечитывание до успеха не нужно")
        XCTAssertEqual(compactRefreshes, 0, "перечитывание второй операции не нужно")

        gate.release()
        let firstSucceeded = await first.value
        XCTAssertTrue(firstSucceeded)
        XCTAssertEqual(newSessionRefreshes, 1)
        XCTAssertEqual(compactRefreshes, 0)
        XCTAssertFalse(actions.isRunning)
    }

    /// Ошибка не показывает успех, перечитывания нет, повтор разрешён.
    @MainActor
    func testFailureKeepsSuccessEmptyAndAllowsRetry() async {
        var shouldFail = true
        var requests: [String] = []
        var refreshes = 0
        let actions = ChatV1RoomSessionActions(
            newSession: { roleID in
                requests.append(roleID)
                if shouldFail { throw StandFailure() }
            },
            compact: { _ in },
            refreshAfterNewSession: { refreshes += 1 }
        )

        let first = await actions.run(.newSession(roleID: "role_a", roleName: "Роль А"))

        XCTAssertFalse(first)
        XCTAssertEqual(actions.errorText, "Сервер недоступен")
        XCTAssertNil(actions.successText, "ошибка не должна выглядеть успехом")
        XCTAssertEqual(refreshes, 0, "при ошибке перечитывания нет")
        XCTAssertFalse(actions.isRunning, "после ошибки занятость снята")

        shouldFail = false
        let retry = await actions.run(.newSession(roleID: "role_a", roleName: "Роль А"))

        XCTAssertTrue(retry, "повтор после ошибки не отправлен")
        XCTAssertNil(actions.errorText)
        XCTAssertEqual(actions.successText, "Новая сессия «Роль А» начата.")
        XCTAssertEqual(refreshes, 1)
        XCTAssertEqual(requests, ["role_a", "role_a"])
    }
}

private struct StandFailure: LocalizedError {
    var errorDescription: String? { "Сервер недоступен" }
}

/// Запрос, который висит до явного `release()`: так проверяется занятость.
///
/// Виснет только первый запрос. Лишний (ошибочный) вызов возвращается сразу и
/// остаётся в `roles`: тест видит, что запрос всё-таки ушёл, и не виснет сам.
@MainActor
private final class SuspendedRequest {
    private(set) var roles: [String] = []
    var onStart: (() -> Void)?
    private var continuation: CheckedContinuation<Void, Error>?
    private var suspendedOnce = false

    func run(_ roleID: String) async throws {
        roles.append(roleID)
        guard !suspendedOnce else { return }
        suspendedOnce = true
        let started = onStart
        onStart = nil
        started?()
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
    }

    func release() {
        let waiting = continuation
        continuation = nil
        waiting?.resume()
    }
}
