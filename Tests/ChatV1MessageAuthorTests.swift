import Foundation
import XCTest

/// Автор сохранённой строки — метаданные вида ленты v1, а не сообщение.
///
/// Проверяется поведение `Sources/Features/ChatV1/ChatV1MessageAuthor.swift` на
/// настоящем JSON сохранённой строки сервера. Запуск — стендом
/// `Tools/test_chatv1_message_author.py` на маке: без симулятора, Xcode и
/// UIKit, настоящий файл хелпера, без копии правил.
final class ChatV1MessageAuthorTests: XCTestCase {
    private func row(_ json: String) -> Data { Data(json.utf8) }

    /// Своё сообщение: автор в строке совпадает с текущим пользователем.
    func testOwnMessageHasAuthorAndIsOwn() throws {
        let author = try XCTUnwrap(ChatV1MessageAuthor.decode(from: row(#"""
        {"id":"m-1","chat_id":"c-1","from_user_id":"owner-1","from_user_name":"Максим","text":"Привет"}
        """#)))
        XCTAssertEqual(author.userID, "owner-1")
        XCTAssertEqual(author.name, "Максим")
        XCTAssertTrue(author.isOwn(currentUserID: "owner-1"))
    }

    /// Чужое сообщение участника группы: роль v1 у него тоже `.user`, но
    /// своим оно не становится — решает `from_user_id`, а не роль.
    func testOtherGroupMemberIsNotOwn() throws {
        let author = try XCTUnwrap(ChatV1MessageAuthor.decode(from: row(#"""
        {"id":"m-2","chat_id":"c-1","from_user_id":"guest-9","from_user_name":"Гость","text":"Я тоже тут"}
        """#)))
        XCTAssertEqual(author.userID, "guest-9")
        XCTAssertFalse(author.isOwn(currentUserID: "owner-1"))
    }

    /// Текущий пользователь неизвестен — своё не угадываем: строка чужая.
    func testUnknownCurrentUserIsNotOwn() throws {
        let author = try XCTUnwrap(ChatV1MessageAuthor.decode(from: row(#"""
        {"id":"m-1","from_user_id":"owner-1","from_user_name":"Максим"}
        """#)))
        XCTAssertFalse(author.isOwn(currentUserID: nil))
        XCTAssertFalse(author.isOwn(currentUserID: ""))
    }

    /// Строка без автора (системная метка, граница сессии): полей нет —
    /// автора нет, своё не выводится.
    func testRowWithoutAuthorFieldsIsNotOwn() throws {
        let author = try XCTUnwrap(ChatV1MessageAuthor.decode(from: row(#"""
        {"id":"m-3","kind":"system","text":"Сессия начата"}
        """#)))
        XCTAssertNil(author.userID)
        XCTAssertNil(author.name)
        XCTAssertFalse(author.isOwn(currentUserID: "owner-1"))
        // Ни автора, ни текущего пользователя: `nil == nil` своим не делает.
        XCTAssertFalse(author.isOwn(currentUserID: nil))
    }

    /// Пустой идентификатор автора — не автор: пустая строка не совпадает с
    /// пользователем, даже если она тоже пустая.
    func testEmptyAuthorIDIsNotOwn() throws {
        let author = try XCTUnwrap(ChatV1MessageAuthor.decode(from: row(#"""
        {"id":"m-4","from_user_id":"","from_user_name":""}
        """#)))
        XCTAssertFalse(author.isOwn(currentUserID: "owner-1"))
        XCTAssertFalse(author.isOwn(currentUserID: ""))
    }

    /// Поле неверного типа — ошибка разбора, а не «поля нет»: автор не
    /// выводится, строка остаётся чужой.
    func testMalformedAuthorFieldIsAnError() {
        XCTAssertNil(
            ChatV1MessageAuthor.decode(from: row(#"{"id":"m-5","from_user_id":42,"from_user_name":"Максим"}"#)),
            "число вместо идентификатора — не идентификатор"
        )
        XCTAssertNil(
            ChatV1MessageAuthor.decode(from: row(#"{"id":"m-6","from_user_id":"owner-1","from_user_name":{"name":"Максим"}}"#)),
            "объект вместо имени — не имя"
        )
        XCTAssertNil(
            ChatV1MessageAuthor.decode(from: row(#"["не объект"]"#)),
            "строка сообщения сервера — объект"
        )
    }

    /// Имя автора приходит уже в строке: своего разбора текста у вида нет.
    func testNameComesFromStoredRowOnly() throws {
        let author = try XCTUnwrap(ChatV1MessageAuthor.decode(from: row(#"""
        {"id":"m-7","from_user_id":"owner-1"}
        """#)))
        XCTAssertNil(author.name)
        XCTAssertTrue(author.isOwn(currentUserID: "owner-1"), "имя для вида не обязательно")
    }
}
