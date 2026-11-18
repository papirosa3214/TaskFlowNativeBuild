import XCTest

/// Страница истории и курсор `before:` — то, что проверяется через сетевой
/// шов и запись в базу.
///
/// Почему эти тесты живут в стенде, а не в `Tests/`. Таргет `TaskFlowTests`
/// забирает каталог `Tests` целиком (`project.yml:379-383`), и тесты страницы
/// требуют подмены сетевого клиента и записи в базу (`APIClient.standPage`,
/// `LocalStore()` — конструктор закрыт, `store.writes`). В приложении таких
/// символов нет и быть не должно: их объявляет стенд
/// (`Tools/test_chat_v1_history_loading.py`, заглушки `APIClient` и
/// `LocalStore`). Файл в `Tests/`, ссылающийся на них, ломал сборку тестового
/// бандла всем — прецедент того же класса: `Tests/ServiceTicketPresentationTests.swift:198`.
///
/// Проверяется настоящий `ChatV1HistoryLoading` и настоящий
/// `ChatV1OlderPage.save`; сеть и база — шов стенда. Разбор сохранённой строки
/// без сети и базы остался в `Tests/ChatV1HistoryLoadingTests.swift`.
final class ChatV1HistoryPageStandTests: XCTestCase {
    private let chatID = "chat-1"

    private func data(_ rows: String) -> Data {
        Data("{\"messages\":[\(rows)]}".utf8)
    }

    private func row(
        id: String = "msg-1",
        text: String = "\"Ответ\"",
        kind: String? = "assistant",
        extra: String = ""
    ) -> String {
        var fields: [String] = [
            "\"id\":\"\(id)\"",
            "\"chat_id\":\"\(chatID)\"",
            "\"text\":\(text)",
            "\"kind\":\(kind.map { "\"\($0)\"" } ?? "null")"
        ]
        if !extra.isEmpty { fields.append(extra) }
        return "{\(fields.joined(separator: ","))}"
    }

    override func setUp() {
        super.setUp()
        APIClient.resetStand()
    }

    override func tearDown() {
        APIClient.resetStand()
        super.tearDown()
    }

    /// Первая страница отдаёт признак сервера «старше окна ещё есть»: именно
    /// с него начинается догрузка вверх, а не с пустой базы.
    func testFirstPageReturnsServerHasMore() async throws {
        let store = LocalStore()
        let api = APIClient()
        APIClient.standPage = APIClient.Page(
            data: data(row(id: "msg-201", text: "\"Ответ\"")),
            hasMore: true
        )

        let hasMore = try await ChatV1HistoryLoading.loadAndSave(
            chatID: chatID,
            api: api,
            store: store
        )

        XCTAssertEqual(hasMore, true)
        XCTAssertEqual(store.writes.count, 1, "страница пишется в базу один раз")
        XCTAssertEqual(store.writes.first?.chatID, chatID)
        XCTAssertEqual(APIClient.standCalls.count, 1)
        XCTAssertNil(APIClient.standCalls.first?.before, "первая страница — без курсора")
        XCTAssertEqual(APIClient.standCalls.first?.limit, ChatV1HistoryLoading.pageSize)
    }

    /// Страница старше курсора забирается `before:` и пишется в базу тем же
    /// путём; курсор следующей страницы — самая старая `sequence` ответа.
    func testOlderPageIsRequestedWithCursorAndSaved() async throws {
        let store = LocalStore()
        let api = APIClient()
        let body = data(
            row(id: "msg-51", text: "\"Пятьдесят один\"", extra: "\"sequence\":51")
                + ","
                + row(id: "msg-52", text: "\"Пятьдесят два\"", extra: "\"sequence\":52")
        )
        APIClient.standPage = APIClient.Page(data: body, hasMore: true)

        let facts = try await ChatV1HistoryLoading.loadOlderAndSave(
            chatID: chatID,
            before: 53,
            api: api,
            store: store
        )

        XCTAssertEqual(APIClient.standCalls.first?.before, 53, "курсор уходит на сервер")
        XCTAssertEqual(APIClient.standCalls.first?.limit, ChatV1HistoryLoading.pageSize)
        XCTAssertEqual(facts.rows, 2)
        XCTAssertEqual(facts.oldestSequence, 51)
        XCTAssertEqual(facts.hasMore, true)
        XCTAssertTrue(facts.advanced(before: 53))
        XCTAssertEqual(store.writes.count, 1)
        XCTAssertEqual(store.writes.first?.payload, body, "в базу летит тело сервера как есть")
    }

    /// «Старше нет» от сервера доходит до экрана: конец истории — ответ
    /// сервера, а не пустая локальная страница.
    func testOlderPageKeepsServerNoMore() async throws {
        let store = LocalStore()
        let api = APIClient()
        APIClient.standPage = APIClient.Page(
            data: data(row(id: "msg-1", text: "\"Первый\"", extra: "\"sequence\":1")),
            hasMore: false
        )

        let facts = try await ChatV1HistoryLoading.loadOlderAndSave(
            chatID: chatID,
            before: 2,
            api: api,
            store: store
        )

        XCTAssertEqual(facts.hasMore, false)
        XCTAssertEqual(facts.oldestSequence, 1)
    }

    /// Упавшая сеть — ошибка, а не «страница пустая»: экран не объявляет
    /// конец истории из-за таймаута.
    func testNetworkFailureIsAnError() async throws {
        let store = LocalStore()
        let api = APIClient()
        APIClient.standError = URLError(.notConnectedToInternet)

        do {
            _ = try await ChatV1HistoryLoading.loadOlderAndSave(
                chatID: chatID,
                before: 53,
                api: api,
                store: store
            )
            XCTFail("ошибка сети должна дойти до экрана")
        } catch {
            XCTAssertTrue(store.writes.isEmpty)
        }
    }

    /// Страница истории включает догон: сервер умеет отдавать сообщения после
    /// курсора (`has_more` есть в ответе), а `SyncEngine` без отметки
    /// `chats.paging` молча выбрасывает `chat:new` и новые строки не доезжают
    /// до базы (баг владельца 19.11.2026: ответ роли оставался черновиком в
    /// хвосте ленты). Старая комната ставила отметку сама
    /// (`RoleChatRoomScreen.swift:2830`) — теперь это делает общая загрузка.
    func testPageWithHasMoreTurnsOnSyncCatchUp() async throws {
        let store = LocalStore()
        let api = APIClient()

        for hasMore in [true, false] {
            store.reset()
            APIClient.resetStand()
            APIClient.standPage = APIClient.Page(
                data: data(row(id: "msg-1", text: "\"Первый\"", extra: "\"sequence\":1")),
                hasMore: hasMore
            )

            _ = try await ChatV1HistoryLoading.loadAndSave(chatID: chatID, api: api, store: store)

            XCTAssertEqual(
                store.syncState(SyncStateKeys.chatsPaging), "1",
                "has_more=\(hasMore): страница истории не включила догон"
            )
        }
    }

    /// Старый сервер отвечает без `has_more` — отмечать догон нечем: он бы
    /// дёргал догон, которого сервер не умеет.
    func testPageWithoutHasMoreLeavesSyncCatchUpOff() async throws {
        let store = LocalStore()
        let api = APIClient()
        APIClient.standPage = APIClient.Page(
            data: data(row(id: "msg-1", text: "\"Первый\"", extra: "\"sequence\":1")),
            hasMore: nil
        )

        _ = try await ChatV1HistoryLoading.loadAndSave(chatID: chatID, api: api, store: store)

        XCTAssertNil(store.syncState(SyncStateKeys.chatsPaging))
    }
}
