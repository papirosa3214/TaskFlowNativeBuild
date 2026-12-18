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

private func widget(_ id: String, component: String = "checklist", index: Int? = nil) -> MessageBlockV1 {
    let props = (try? JSONValue.parse("{\"type\":\"\(component)\"}")) ?? .null
    return MessageBlockV1(
        blockID: id,
        type: "widget",
        revision: 1,
        status: .complete,
        kind: .widget(MessageWidgetV1(component: component, props: props, widgetIndex: index))
    )
}

private func state(_ widgetKey: String, _ itemKey: String, _ done: Bool) -> ChecklistItemState {
    ChecklistItemState(widgetKey: widgetKey, itemKey: itemKey, done: done)
}

// MARK: - Сырой текст сообщения

/// Ограда виджета как в сообщении сервера.
private func fence(_ json: String) -> String {
    "```widget\n\(json)\n```"
}

/// Чек-лист без ключа в JSON — виджет берёт номер ограды.
private let keylessChecklist = #"{"type":"checklist","items":[{"key":"a","text":"A","done":false}]}"#

/// Сообщение v1 из готовых блоков — тот же вид, что приходит с сервера.
private func message(_ blocks: [MessageBlockV1]) -> ChatMessageV1 {
    ChatMessageV1(
        conversationID: "c1",
        messageID: "m1",
        revision: 1,
        eventSeq: 0,
        role: .assistant,
        status: .complete,
        origin: MessageOriginV1(kind: .assistant, runID: "r1", inputMessageID: nil),
        blocks: blocks
    )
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
    // MARK: - Ключ виджета: серверное правило по сырому тексту
    //
    // Сверено с `server/src/lib/chatChecklist.ts:51-75` (`checklistWidgetsOf`).
    // Номер блока `position` — 0-based и растёт на КАЖДОЙ ограде ```widget
    // текста: битый JSON занимает номер, ограда без `type` занимает номер,
    // композит старого формата занимает столько номеров, сколько у него
    // частей. Блоки ленты — уже проекция этого текста, поэтому ключ считается
    // по тексту, а не по числу блоков.

    /// Одна keyless-чек-листа — номер 0.
    func testKeyOfSingleKeylessChecklistIsZero() {
        XCTAssertEqual(
            ChatV1ChecklistKey.widgetKey(inText: fence(keylessChecklist), widgetOrdinal: 0),
            "0"
        )
    }

    /// Две keyless-чек-листы подряд — номера 0 и 1.
    func testTwoKeylessChecklistsGetZeroAndOne() {
        let text = fence(keylessChecklist) + "\n\n" + fence(keylessChecklist)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 0), "0")
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 1), "1")
        XCTAssertNil(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 2),
                     "виджетов больше нет — ключа нет")
    }

    /// Ограда с битым JSON перед чек-листом занимает номер: ключ — 1, а не 0.
    func testBrokenJsonFenceTakesNumber() {
        let text = fence("{\"type\":\"checklist\",") + "\n\n" + fence(keylessChecklist)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 0), "1")
    }

    /// Ограда без `type` виджетом не стала, но номер заняла: ключ — 1.
    func testFenceWithoutTypeTakesNumber() {
        let text = fence(#"{"items":[{"key":"a","text":"A"}]}"#) + "\n\n"
            + fence(keylessChecklist)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 0), "1")
    }

    /// Композит старого формата разворачивается сервером по частям: две части
    /// занимают номера 0 и 1, следующая чек-листа — 2.
    func testCompositeFenceTakesNumberOfParts() {
        let composite = #"{"metrics":[{"label":"a","value":1}],"checklists":[{"items":[]}]}"#
        let text = fence(composite) + "\n\n" + fence(keylessChecklist)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 0), "2")
    }

    /// Пустой `id` не переходит к `key`: сервер делает `short(id ?? key)`,
    /// то есть берёт `id` и получает пустую строку → номер. Здесь «x» — чужая
    /// галочка, и брать её нельзя.
    func testEmptyIdDoesNotFallBackToKey() {
        let empty = #"{"type":"checklist","id":"","key":"x","items":[]}"#
        XCTAssertEqual(
            ChatV1ChecklistKey.widgetKey(inText: fence(empty), widgetOrdinal: 0),
            "0"
        )
        let text = fence(keylessChecklist) + "\n\n" + fence(empty)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 1), "1",
                       "пустой `id` даёт номер блока, а не ключ соседа")
    }

    /// Длинный ключ режется до 80 символов — как `short(value, 80)` у сервера.
    func testLongKeyIsCutToEighty() {
        let long = String(repeating: "k", count: 120)
        let text = fence("{\"type\":\"checklist\",\"id\":\"\(long)\",\"items\":[]}")
        let key = ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 0)
        XCTAssertEqual(key, String(repeating: "k", count: 80))
        XCTAssertEqual(key?.count, 80)
    }

    /// `id` сильнее номера: чек-лист со `id`, повторяющим чужой номер, берёт
    /// свой `id` — иначе отметка ушла бы чужому пункту в другую сторону.
    func testIdWinsOverNeighbouringNumber() {
        let other = #"{"type":"checklist","id":"0","items":[]}"#
        let text = fence(keylessChecklist) + "\n\n" + fence(other)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 0), "0")
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: text, widgetOrdinal: 1), "0")
    }

    /// Живой ответ растёт с конца, и уже выданный номер от этого не меняется:
    /// ключ считается от начала текста.
    func testKeyDoesNotMoveWhenAnswerGrows() {
        let start = fence(keylessChecklist)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: start, widgetOrdinal: 0), "0")
        let grown = start + "\n\nДописал хвост ответа"
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: grown, widgetOrdinal: 0), "0")
        let withSecond = grown + "\n\n" + fence(keylessChecklist)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(inText: withSecond, widgetOrdinal: 0), "0",
                       "дописанный виджет не сдвигает номер первого")
    }

    /// Ключ строки ленты: текст сообщения собирается из блоков обратно —
    /// текстовые как есть, виджет снова оградой. Битый забор в тексте занимает
    /// номер у сервера, поэтому виджет сообщения получает ключ 1, а не 0.
    func testMessageKeyCountsFencesInRestoredText() {
        let broken = fence("{\"type\":\"checklist\",")
        let blocks = [
            block("b1", text: "до\n\(broken)\nмежду"),
            widget("b2", component: "checklist"),
        ]
        let built = message(blocks)
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: built, blockID: "b2"), "1")
        XCTAssertNil(ChatV1ChecklistKey.widgetKey(in: built, blockID: "b1"),
                     "текстовый блок ключа не имеет")
        XCTAssertNil(ChatV1ChecklistKey.widgetKey(in: built, blockID: "нет такого"))
        let text = ChatV1ChecklistKey.messageText(of: built)
        XCTAssertTrue(text.contains("```widget"), "виджет возвращается в текст оградой")
        XCTAssertTrue(text.contains("до"), "текстовый блок остаётся как есть")
    }

    /// Все виджеты сообщения получают свой номер, даже если соседний виджет
    /// вне белого списка строки не дал: ключ считается по тексту, а не по
    /// нарисованным строкам.
    func testEveryWidgetOfMessageGetsItsOwnNumber() {
        let built = message([
            widget("w1", component: "chart"),
            widget("w2", component: "checklist"),
            widget("w3", component: "checklist"),
        ])
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: built, blockID: "w1"), "0")
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: built, blockID: "w2"), "1")
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: built, blockID: "w3"), "2")
    }

    /// Серверный номер основной: блок с `widget_index` 7 отдаёт «7», хотя
    /// восстановленный текст дал бы 0 (одна ограда от начала). Номер
    /// переживает `jsonData` → `JSONValue.parse` → `ChatMessageV1`. Явный `id`
    /// в `props` сильнее номера, а блок без номера считается как прежде.
    func testStoredWidgetIndexWinsOverRestoredText() throws {
        let numbered = MessageBlockV1(
            blockID: "w7",
            type: "widget",
            revision: 1,
            status: .complete,
            kind: .widget(MessageWidgetV1(
                component: "checklist",
                props: try JSONValue.parse(keylessChecklist),
                widgetIndex: 7
            ))
        )
        let built = message([numbered])
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: built, blockID: "w7"), "7",
                       "номер сервера основной, текст не пересчитывается")

        let stored = try JSONValue.parse(built.jsonData)
        let decoded = try XCTUnwrap(ChatMessageV1(json: stored))
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: decoded, blockID: "w7"), "7",
                       "номер сохраняется и читается ядром")

        let withId = MessageBlockV1(
            blockID: "w7id",
            type: "widget",
            revision: 1,
            status: .complete,
            kind: .widget(MessageWidgetV1(
                component: "checklist",
                props: try JSONValue.parse(#"{"type":"checklist","id":"real","items":[]}"#),
                widgetIndex: 7
            ))
        )
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: message([withId]), blockID: "w7id"), "real",
                       "явный `id` сильнее серверного номера")

        let unnumbered = message([widget("plain")])
        XCTAssertEqual(ChatV1ChecklistKey.widgetKey(in: unnumbered, blockID: "plain"), "0",
                       "без номера — прежний счёт по тексту")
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
