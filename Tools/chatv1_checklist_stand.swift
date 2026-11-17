import Foundation
import NewChatCore
import XCTest

// Стенд: типы, которые лежат вне проверяемого файла, но нужны его сигнатурам.
// Это не копия логики — только форма: `ChecklistItemState` приложения
// (`Sources/Core/Models/RoleChat.swift:341`) и `ChecklistSyncContext` виджета
// (`Sources/Chat/Output/ChatChecklistSync.swift`). Совпадение с настоящими
// типами проверяет сборка приложения, а не стенд.

struct ChecklistItemState: Equatable, Hashable {
    let widgetKey: String
    let itemKey: String
    let done: Bool

    init(widgetKey: String, itemKey: String, done: Bool) {
        self.widgetKey = widgetKey
        self.itemKey = itemKey
        self.done = done
    }
}

struct ChecklistSyncContext {
    let chatID: String
    let messageID: String
    let seed: [ChecklistItemState]
    let send: @Sendable (ChecklistItemState) async throws -> [ChecklistItemState]
}

// MARK: - Швы стенда

/// Ошибка «сервер ответил 404» — в приложении это `APIError.notFound`.
struct StandNotFound: Error {}

/// Однократное открытие «сети»: тест держит запрос в пути, пока не отпустит.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false
    private var isEntered = false

    var entered: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isEntered
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            isEntered = true
            if isOpen {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    func open() {
        lock.lock()
        isOpen = true
        let pending = waiters
        waiters = []
        lock.unlock()
        for continuation in pending { continuation.resume() }
    }
}

/// Счётчик запросов «на сервер».
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func bump() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

private func block(_ id: String, text: String) -> MessageBlockV1 {
    MessageBlockV1(blockID: id, revision: 1, status: .complete, text: text)
}

private func widget(_ id: String, component: String = "checklist") -> MessageBlockV1 {
    let props = (try? JSONValue.parse("{\"type\":\"\(component)\"}")) ?? .null
    return MessageBlockV1(
        blockID: id,
        type: "widget",
        revision: 1,
        status: .complete,
        kind: .widget(MessageWidgetV1(component: component, props: props))
    )
}

private func state(_ widgetKey: String, _ itemKey: String, _ done: Bool) -> ChecklistItemState {
    ChecklistItemState(widgetKey: widgetKey, itemKey: itemKey, done: done)
}

/// Ждём входа запроса в шов, но не бесконечно: без ограничения испорченный
/// код вешал бы стенд вместо падения.
@MainActor
private func waitUntilEntered(_ gate: Gate, file: StaticString = #filePath, line: UInt = #line) async {
    for _ in 0..<10_000 {
        if gate.entered { return }
        await Task.yield()
    }
    XCTFail("запрос не дошёл до шва", file: file, line: line)
}

// MARK: - Тесты

@MainActor
final class ChatV1ChecklistStandTests: XCTestCase {
    /// Ключ виджета — номер блока-забора ```widget, а не номер нарисованной
    /// строки: виджет вне белого списка строки не даёт, но номер у сервера
    /// занимает. Сверено с `server/src/lib/chatChecklist.ts:69-94` (счётчик
    /// растёт на каждой ограде).
    func testWidgetKeyCountsWidgetBlocksInMessage() {
        let blocks = [
            block("b1", text: "до"),
            widget("b2", component: "chart"),
            block("b3", text: "между"),
            widget("b4"),
        ]
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: blocks, at: 1), "0")
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: blocks, at: 3), "1")
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: blocks, blockID: "b4"), "1")
        XCTAssertNil(ChatV1ChecklistKey.widgetKey(in: blocks, at: 2), "текстовый блок ключа не имеет")
        XCTAssertNil(ChatV1ChecklistKey.widgetKey(in: blocks, at: 9), "за границей блоков ключа нет")
        XCTAssertNil(ChatV1ChecklistKey.widgetKey(in: blocks, blockID: "нет такого"))
    }

    /// История — источник семени; отметок, которых в истории нет, тоже.
    func testSeedIsHistoryUntilSomethingIsMarked() {
        let store = ChatV1ChecklistStore()
        XCTAssertEqual(store.seed(for: "m1"), [])
        store.applyHistory(messageID: "m1", states: [state("0", "a", false)])
        XCTAssertEqual(store.seed(for: "m1"), [state("0", "a", false)])
        XCTAssertEqual(store.seed(for: "m2"), [], "состояние одного сообщения не течёт в другое")
    }

    /// Двойное нажатие по одному пункту не уходит на сервер вторым запросом.
    func testSecondTapWhileInFlightSendsNothing() async throws {
        let store = ChatV1ChecklistStore()
        store.applyHistory(messageID: "m1", states: [state("0", "a", false)])
        let gate = Gate()
        let counter = Counter()
        let item = state("0", "a", true)

        let first = Task { @MainActor in
            try await store.mark(messageID: "m1", item: item) { item in
                _ = counter.bump()
                await gate.wait()
                return [item]
            }
        }
        await waitUntilEntered(gate)

        let second = try await store.mark(messageID: "m1", item: item) { item in
            _ = counter.bump()
            return [item]
        }
        XCTAssertEqual(counter.calls, 1, "второй запрос по тому же пункту не отправляется")
        XCTAssertEqual(second, [item], "второе нажатие получает уже известное состояние")

        gate.open()
        let states = try await first.value
        XCTAssertEqual(states, [item])
        XCTAssertEqual(counter.calls, 1)
    }

    /// Пока сервер не подтвердил — показываем нажатое, и перечитывание
    /// истории (со старым состоянием) его не откатывает.
    func testHistoryRereadDoesNotRevertOptimisticMark() async throws {
        let store = ChatV1ChecklistStore()
        store.applyHistory(messageID: "m1", states: [state("0", "a", false)])
        let gate = Gate()
        let item = state("0", "a", true)

        let inFlight = Task { @MainActor in
            try await store.mark(messageID: "m1", item: item) { item in
                await gate.wait()
                return [item]
            }
        }
        await waitUntilEntered(gate)
        XCTAssertEqual(store.seed(for: "m1"), [item], "нажатие видно сразу")

        // Перечитывание истории принесло прежнее состояние: отметка остаётся.
        store.applyHistory(messageID: "m1", states: [state("0", "a", false)])
        XCTAssertEqual(store.seed(for: "m1"), [item], "история не откатывает отметку в пути")

        gate.open()
        _ = try await inFlight.value
        // Сервер подтвердил — и подтверждение остаётся при следующем чтении.
        store.applyHistory(messageID: "m1", states: [state("0", "a", false)])
        XCTAssertEqual(store.seed(for: "m1"), [item], "подтверждение сервера важнее старой истории")
        // И совпавшая история снимает наложение: поведение не меняется.
        store.applyHistory(messageID: "m1", states: [item])
        XCTAssertEqual(store.seed(for: "m1"), [item])
    }

    /// Неудача возвращает пункт в состояние истории и приходит как есть:
    /// 404 (строки ещё нет на сервере) не подменяется на «нет связи».
    func testFailureRestoresSeedAndKeepsError() async {
        let store = ChatV1ChecklistStore()
        store.applyHistory(messageID: "m1", states: [state("0", "a", false)])
        do {
            _ = try await store.mark(messageID: "m1", item: state("0", "a", true)) { _ in
                throw StandNotFound()
            }
            XCTFail("ошибка сервера должна дойти до виджета")
        } catch {
            XCTAssertTrue(error is StandNotFound, "ошибка пробрасывается без подмены")
        }
        XCTAssertEqual(store.seed(for: "m1"), [state("0", "a", false)], "пункт вернулся в состояние истории")
        // После неудачи повтор разрешён: пункт больше не «в пути».
        let counter = Counter()
        let states = try? await store.mark(messageID: "m1", item: state("0", "a", true)) { item in
            _ = counter.bump()
            return [item]
        }
        XCTAssertEqual(counter.calls, 1, "после отказа повторная отметка уходит на сервер")
        XCTAssertEqual(states, [state("0", "a", true)])
    }

    /// Ответ сервера — состояние всего сообщения, а не только нажатого пункта.
    func testServerStateReplacesWholeMessage() async {
        let store = ChatV1ChecklistStore()
        store.applyHistory(messageID: "m1", states: [state("0", "a", false), state("0", "b", false)])
        _ = try? await store.mark(messageID: "m1", item: state("0", "a", true)) { _ in
            [state("0", "a", true), state("0", "b", true)]
        }
        XCTAssertEqual(
            Set(store.seed(for: "m1")),
            Set([state("0", "a", true), state("0", "b", true)]),
            "состояние пришло от сервера целиком"
        )
    }

    /// Отметка пункта виджета, которого в истории ещё нет (живой ответ):
    /// пункт появляется в семени, а не теряется.
    func testMarkForItemUnknownToHistoryIsVisible() async throws {
        let store = ChatV1ChecklistStore()
        let item = state("0", "новый", true)
        _ = try await store.mark(messageID: "live", item: item) { _ in [item] }
        XCTAssertEqual(store.seed(for: "live"), [item])
    }

    /// Контекст строки собирается из семени и отправки: чат и сообщение те же,
    /// отправка идёт через набор (значит, защита от двойного нажатия работает
    /// и у виджета).
    func testContextCarriesSeedAndSendsThroughStore() async throws {
        let store = ChatV1ChecklistStore()
        store.applyHistory(messageID: "m1", states: [state("0", "a", false)])
        let counter = Counter()
        let context = store.context(chatID: "c1", messageID: "m1") { item in
            _ = counter.bump()
            return [item]
        }
        XCTAssertEqual(context.chatID, "c1")
        XCTAssertEqual(context.messageID, "m1")
        XCTAssertEqual(context.seed, [state("0", "a", false)])
        let states = try await context.send(state("0", "a", true))
        XCTAssertEqual(states, [state("0", "a", true)])
        XCTAssertEqual(counter.calls, 1)
        XCTAssertEqual(store.seed(for: "m1"), [state("0", "a", true)])
    }
}
