import Foundation

// Общее русское склонение по числу — «1 задача / 2 задачи / 5 задач».
//
// MAK-200: разбор исключения 11–14 был скопирован в `DirectoryPluralize`,
// `DirectoryDate.formatDaysLeft`, `TodayDate.formatDaysLeft`,
// `TaskDateText.ruDayWord`, `ProjectCard.docWord`,
// `RoleChatRoomScreen.participantsWord`, `TaskCardContent.pluralActions` и
// `TaskActivityFeed.pluralService`. Теперь правило одно — здесь.
enum DirectoryPluralize {

    /// Общее правило: 11–14 всегда форма «пяти»; иначе по последней цифре.
    static func word(_ n: Int, one: String, two: String, five: String) -> String {
        let hundred = n % 100
        if hundred >= 11 && hundred <= 14 { return five }
        switch n % 10 {
        case 1: return one
        case 2...4: return two
        default: return five
        }
    }

    /// «1 задача / 2 задачи / 5 задач».
    static func taskWord(_ n: Int) -> String {
        word(n, one: "задача", two: "задачи", five: "задач")
    }

    /// «1 документ / 2 документа / 5 документов».
    static func documentWord(_ n: Int) -> String {
        word(n, one: "документ", two: "документа", five: "документов")
    }

    /// «1 участник / 2 участника / 5 участников».
    static func participantWord(_ n: Int) -> String {
        word(n, one: "участник", two: "участника", five: "участников")
    }

    /// «1 день / 2 дня / 5 дней» — для «осталось N дней».
    static func dayWord(_ n: Int) -> String {
        word(n, one: "день", two: "дня", five: "дней")
    }
}
