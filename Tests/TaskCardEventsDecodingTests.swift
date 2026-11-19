import XCTest
@testable import TaskFlow

/// Карточка из «Состояния системы» открывалась с пустыми названием и описанием
/// (владелец 19.11.2026). Причина — не серверный текст карточки, а журнал
/// `task_events`: сервер пишет служебные записи `chat_session_bump` и
/// `status_changed` с `"id": null`, а строгий `id: String` ронял декодирование
/// ВСЕГО ответа `GET /api/tasks/:id` — карточка оставалась без названия,
/// описания и шагов, на экране жили только те секции, что приезжают другими
/// запросами (план и подзадачи).
///
/// Фикстура — настоящий ответ сервера по карточке
/// `2d86599a-093e-4068-aa04-773b41bfdc82` (incident_key `worktree-merge`),
/// урезанный по объёму, но не по форме: те же поля, те же значения названия,
/// описания, документов и журнала, включая три записи без `id`.
final class TaskCardEventsDecodingTests: XCTestCase {
    private func fixtureData() throws -> Data {
        let path = ProcessInfo.processInfo.environment["TASK_CARD_FIXTURE"]
            ?? "Tools/fixtures/task-card-2d86599a.json"
        return try Data(contentsOf: URL(fileURLWithPath: path))
    }

    private func decodeCard() throws -> ApiTask {
        try JSONDecoder().decode(ApiTask.self, from: fixtureData())
    }

    func testFixtureKeepsEventsWithoutIdentifier() throws {
        let json = try JSONSerialization.jsonObject(with: fixtureData()) as? [String: Any]
        let events = json?["events"] as? [[String: Any]] ?? []
        let broken = events.filter { $0["id"] is NSNull }
        XCTAssertEqual(broken.count, 3, "Форма ответа сервера: служебные записи журнала приходят без id")
    }

    func testCardDecodesWithTitleAndDescription() throws {
        let task = try decodeCard()
        XCTAssertEqual(
            task.title,
            "Автослияние стоит: конфликт или красные тесты дольше 72 ч, автор не разобрал: kb-triag"
        )
        let description = try XCTUnwrap(task.description)
        XCTAssertFalse(description.isEmpty, "Описание карточки не должно теряться")
        XCTAssertTrue(description.contains("## Что случилось"))
    }

    func testTitleAndDescriptionBlocksReachTheCard() throws {
        let task = try decodeCard()
        let title = try NoteDocument.fromServer(task.titleDocument)
        XCTAssertEqual(title.blocks.map(\.plainText).joined(), task.title)
        let description = try NoteDocument.fromServer(task.descriptionDocument)
        let text = description.blocks.map(\.plainText).joined(separator: "\n")
        XCTAssertTrue(text.contains("Что случилось"), "Описание рисуется из блоков документа: \(text.prefix(120))")
        XCTAssertGreaterThan(text.count, 200)
    }

    func testServiceEventsGetStableRowIdentifiers() throws {
        let task = try decodeCard()
        let events = task.events ?? []
        XCTAssertEqual(events.count, 6)
        let ids = events.map(\.id)
        XCTAssertFalse(ids.contains(where: { $0.isEmpty }))
        XCTAssertEqual(Set(ids).count, ids.count, "Ключи строк журнала должны быть различимы")
        let bump = events.first { $0.kind == "chat_session_bump" }
        XCTAssertTrue(bump?.id.hasPrefix("event:") == true)
        XCTAssertEqual(bump?.taskId, task.id)
    }
}
