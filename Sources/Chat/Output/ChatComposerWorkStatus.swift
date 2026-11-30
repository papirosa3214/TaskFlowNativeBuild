import Foundation

/// Секундомер хода и семя словечка для пилюли над полем ввода — чистая логика
/// без SwiftUI.
///
/// Начало хода приходит с сервера (`GET /api/chats/:id/live-activity` →
/// `activity.startedAt` и `activity.turnID`): только сервер знает, идёт ли
/// работа и когда она началась. Местное `Date()` при появлении экрана давало
/// сброс таймера при каждом входе в чат и оставляло «работает» после ответа
/// роли (владелец 30.11.2026). Семя словечка — секунды серверного начала хода,
/// поэтому у каждого хода своё первое слово.
///
/// Отдельный файл — чтобы правило проверялось на хосте стендом
/// `Tools/test_chat_composer_work_status.py` (без симулятора, правило владельца
/// 25.10.2026).
enum ChatComposerWorkStatus {
    /// «0:42» — сколько идёт ход. Минуты не переполняются в часы: ход бывает
    /// дольше часа, и «62:05» читается лучше, чем «1:02:05» в узкой пилюле.
    static func clock(from start: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Начало текущего хода по серверной проекции — то, что показывает пилюля.
    ///
    /// `nil` — счётчика нет: работа не идёт или сервер не назвал начало (время
    /// не выдумываем). Тот же ход — прежняя отметка остаётся: запоздавший ответ
    /// сети не должен перезапускать секундомер.
    static func turnStart(
        working: Bool,
        turnID: String,
        startedAt: Double,
        shownTurnID: String?,
        shownStart: Date?
    ) -> Date? {
        guard working else { return nil }
        if let shownStart, shownTurnID == turnID { return shownStart }
        return startedAt > 0 ? Date(timeIntervalSince1970: startedAt) : nil
    }

    /// Семя перебора словечек: у каждого хода своё первое слово.
    static func seed(for start: Date) -> Int {
        Int(start.timeIntervalSince1970)
    }
}
