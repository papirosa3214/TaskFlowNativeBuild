import XCTest
@testable import TaskFlow

/// Вид задачи «рутина» — LOCK-routine-task-kind-20261116.
///
/// Владелец 16.11.2026: «рутины надо отдельными задачами показывать… чтобы
/// понятно было, что это запланированная автоматика». Сервер помечает карточку,
/// созданную рутиной, полем `routine_title`; клиент обязан это поле прочитать и
/// не выдумывать ярлык там, где рутины не было.
final class RoutineTaskBadgeTests: XCTestCase {
    private func task(_ json: String) throws -> ApiTask {
        try JSONDecoder().decode(ApiTask.self, from: Data(json.utf8))
    }

    /// Карточка из рутины несёт название рутины — по нему рисуется ярлык.
    func testRoutineTitleIsDecoded() throws {
        let task = try task(#"""
        {"id":"t1","title":"Собрать отчёт","priority":1,"status":"active","pinned":0,
         "routine_title":"Утренний отчёт"}
        """#)

        XCTAssertEqual(task.routineTitle, "Утренний отчёт")
    }

    /// Обычная карточка поля не имеет — ярлыка быть не должно.
    func testRegularTaskHasNoRoutineTitle() throws {
        let task = try task(#"""
        {"id":"t2","title":"Обычная задача","priority":1,"status":"active","pinned":0}
        """#)

        XCTAssertNil(task.routineTitle)
    }

    /// Пустая строка от сервера равна отсутствию рутины: иначе на карточке
    /// появился бы ярлык «рутина · » с пустым названием.
    func testEmptyRoutineTitleIsTreatedAsAbsent() throws {
        let task = try task(#"""
        {"id":"t3","title":"Задача","priority":1,"status":"active","pinned":0,"routine_title":""}
        """#)

        XCTAssertNil(task.routineTitle)
    }
}
