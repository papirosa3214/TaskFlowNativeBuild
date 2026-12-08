// Стенд расписания рутины Гермеса: проверка «барабанов» без симулятора.
//
// Запуск:
//   swiftc -o /tmp/hermes_schedule_stand \
//     Sources/Features/Routines/HermesScheduleDraft.swift Tools/hermes_schedule_stand.swift \
//     && /tmp/hermes_schedule_stand
//
// Печатает «PASS» и выходит 0, если все проверки прошли.
import Foundation

@main
struct HermesScheduleStand {
    static func main() {
        var failures: [String] = []

        func expect(_ condition: Bool, _ message: String) {
            if !condition { failures.append(message) }
        }

        func draft(_ schedule: String) -> HermesScheduleDraft { HermesScheduleDraft(schedule: schedule) }

        // Интервал в обе стороны.
        expect(draft("30m").mode == .minutes && draft("30m").amount == 30, "30m → каждые 30 минут")
        expect(draft("30m").schedule == "30m", "каждые 30 минут → 30m")
        expect(draft("every 2h").mode == .hours && draft("every 2h").schedule == "2h", "every 2h → 2h")

        // Ежедневный cron и обратное построение.
        let daily = draft("0 9 * * *")
        expect(daily.mode == .daily && daily.hour == 9 && daily.minute == 0, "0 9 * * * → ежедневно 09:00")
        expect(daily.schedule == "0 9 * * *", "ежедневно 09:00 → 0 9 * * *")
        expect(draft("30 8 * * *").schedule == "30 8 * * *", "минуты сохраняются")

        // Будни.
        let weekdays = draft("0 8 * * 1-5")
        expect(weekdays.mode == .weekdays && weekdays.schedule == "0 8 * * 1-5", "1-5 → по будням → 1-5")

        // Конкретные дни: порядок и нормализация (7 → 0, воскресенье).
        let days = draft("0 20 * * 0,1,3")
        expect(days.mode == .days && days.days == [0, 1, 3], "0,1,3 → Пн,Ср,Вс")
        expect(days.schedule == "0 20 * * 0,1,3", "дни собираются в том же порядке")
        let sundayAsSeven = draft("0 20 * * 7")
        expect(sundayAsSeven.days == [0], "7 нормализуется в воскресенье")

        // Чего барабаны не описывают — остаётся «как есть».
        let step = draft("*/15 * * * *")
        expect(step.mode == .custom && step.schedule == "*/15 * * * *", "*/15 остаётся как есть")
        let monthly = draft("0 9 1 * *")
        expect(monthly.mode == .custom, "день месяца — не наши барабаны")

        // Пустое расписание не считается валидным в «как есть».
        expect(HermesScheduleDraft(schedule: "").isValid == false, "пустое расписание не сохраняется")
        var empty = HermesScheduleDraft(schedule: "")
        empty.mode = .days
        empty.days = []
        expect(empty.isValid == false, "дни без выбора не сохраняются")

        if failures.isEmpty {
            print("PASS")
    
        } else {
            for failure in failures { print("FAIL: \(failure)") }
    
        }
    }
}
