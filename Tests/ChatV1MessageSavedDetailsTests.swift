import Foundation
import XCTest

/// Поля сохранённой строки сверх живого текста: обращение роли к роли, чип
/// памяти, метка сессии, служебный ход, сдача этапа, шаги хода, «в ответ на»
/// и подпись автора.
///
/// Тесты читают ту же строку сервера, что приходит в истории, — без сети, базы
/// и симулятора. Ничего здесь не разбирает разметку: поля берутся готовыми
/// (`coordination`, `memory_update`, `service_turn`, `handoff`, `steps`).
@MainActor
final class ChatV1MessageSavedDetailsTests: XCTestCase {

    private func decode(_ json: String) -> ChatV1MessageSavedDetails? {
        ChatV1MessageSavedDetails.decode(from: Data(json.utf8))
    }

    // MARK: - Выбор вида строки

    func testCoordinationRowIsDrawnAsCard() {
        let details = decode("""
        {"id":"m1","text":"","is_session_marker":false,"created_at":"2026-11-19T03:00:00Z",
         "coordination":{"requester_name":"Разработчик","recipient_name":"Аналитик",
           "question":"Что делаем?","status":"waiting","activity":"Ждёт ответа",
           "created_at":"2026-11-19T03:00:00Z","last_activity_at":"2026-11-19T03:00:00Z",
           "terminal":false}}
        """)
        XCTAssertEqual(details?.kind, .coordination)
        XCTAssertEqual(details?.coordination?.recipientName, "Аналитик")
        XCTAssertEqual(details?.coordination?.terminal, false)
    }

    func testCoordinationWinsOverMemoryChip() {
        // Порядок прежней комнаты: обращение рисуется карточкой, даже если
        // рядом лежит чип памяти.
        let details = decode("""
        {"id":"m1","text":"","is_session_marker":false,
         "memory_update":{"title":"Проект"},
         "coordination":{"requester_name":"Р","recipient_name":"А","question":"?",
           "status":"waiting","activity":"Ждёт","created_at":"c","last_activity_at":"l",
           "terminal":false}}
        """)
        XCTAssertEqual(details?.kind, .coordination)
    }

    func testMemoryUpdateRowIsDrawnAsChip() {
        let details = decode("""
        {"id":"m2","text":"","is_session_marker":false,"memory_update":{"title":"Проект X"}}
        """)
        XCTAssertEqual(details?.kind, .memoryUpdate)
        XCTAssertEqual(details?.memoryUpdate?.chipLabel, "Память обновлена · Проект X")
    }

    func testMemoryUpdateWithoutTitleUsesShortLabel() {
        let details = decode("""
        {"id":"m2","text":"","is_session_marker":false,"memory_update":{}}
        """)
        XCTAssertEqual(details?.memoryUpdate?.chipLabel, "Память обновлена")
    }

    func testSessionMarkerRowIsQuietMarker() {
        let details = decode("""
        {"id":"m3","text":"","is_session_marker":true}
        """)
        XCTAssertEqual(details?.kind, .sessionMarker)
    }

    func testServiceTurnRowIsQuietLine() {
        let details = decode("""
        {"id":"m4","text":"Подъём после подсказки","is_session_marker":false,
         "service_turn":"сторож"}
        """)
        XCTAssertEqual(details?.kind, .serviceTurn)
        XCTAssertEqual(details?.serviceTurn, "сторож")
    }

    func testOrdinaryRowStaysOrdinary() {
        let details = decode("""
        {"id":"m5","text":"Привет","is_session_marker":false,"from_user_name":"Роль"}
        """)
        XCTAssertEqual(details?.kind, .message)
    }

    /// Пустая строка без полей вида: обвязки нет, рисуем как раньше.
    func testRowWithoutViewFieldsIsNotWrapped() {
        XCTAssertNil(decode("""
        {"id":"m6","text":"Привет","is_session_marker":false}
        """))
    }

    /// Разбор не состоялся (чужое тело, мусор) — вид не меняем, лента живёт.
    func testMalformedPayloadIsNil() {
        XCTAssertNil(decode("не json"))
    }

    // MARK: - Поля строки

    func testStepsCarryWorkBarAndUsage() {
        let details = decode("""
        {"id":"m7","text":"Ответ","is_session_marker":false,"from_user_name":"Разработчик",
         "steps":{"duration_ms":74000,"items":[],
           "usage":{"input":1200,"output":300,"cache_read":100,"cache_write":0},
           "resource_usage":{"skills_used":2,"memory_calls":1,"kb_calls":3},
           "code_changes":{"totals":{"files":1,"additions":3,"deletions":1},
             "files":[{"path":"a.swift","status":"modified","additions":3,"deletions":1,
                        "binary":false,"truncated":false,"hunks":[]}]}}}
        """)
        XCTAssertEqual(details?.kind, .message)
        XCTAssertEqual(details?.steps?.durationMs, 74000)
        XCTAssertEqual(details?.steps?.usage?.output, 300)
        XCTAssertEqual(details?.steps?.resourceUsage?.knowledgeCalls, 3)
        XCTAssertNotNil(details?.steps?.codeChanges)
        XCTAssertEqual(details?.row.fromUserName, "Разработчик")
    }

    func testHandoffAndReplyAndAuthor() {
        let details = decode("""
        {"id":"m8","text":"Готово","is_session_marker":false,
         "from_user_name":"Разработчик","from_user_id":"role_dev",
         "reply_to_message_id":"m0","reply_to_sender_name":"Владелец",
         "handoff":{"note_id":"n1","step_title":"Шаг 2","summary":"Сделано"},
         "steps":{"duration_ms":9000,"items":[]}}
        """)
        XCTAssertEqual(details?.handoff?.noteID, "n1")
        XCTAssertEqual(details?.handoff?.stepTitle, "Шаг 2")
        XCTAssertEqual(details?.replyToMessageID, "m0")
        XCTAssertEqual(details?.replyToSenderName, "Владелец")
        XCTAssertEqual(details?.row.fromUserName, "Разработчик")
        XCTAssertEqual(ChatV1MessageSavedDetails.turnDuration(9000), "9 с")
        XCTAssertEqual(ChatV1MessageSavedDetails.turnDuration(74000), "1 мин 14 с")
        XCTAssertEqual(ChatV1MessageSavedDetails.turnDuration(200), "1 с")
    }

    /// Сдача этапа без шагов и без цитаты — всё равно обвязка: карточка сдачи
    /// не должна пропадать у короткого ответа.
    func testHandoffAloneIsEnough() {
        let details = decode("""
        {"id":"m9","text":"Сдал","is_session_marker":false,
         "handoff":{"note_id":"n2","summary":"Готово"}}
        """)
        XCTAssertEqual(details?.handoff?.summary, "Готово")
        XCTAssertNil(details?.handoff?.stepTitle)
        XCTAssertEqual(details?.kind, .message)
    }
}
