import Foundation

/// Вид сохранённой строки по её же полям: чем строка является в ленте.
///
/// Порядок проверок — порядок прежней комнаты
/// (`RoleChatRoomScreen.swift:2158`): карточка обращения, чип памяти, метка
/// новой сессии, служебная строка, обычная реплика.
enum ChatV1SavedRowKind: Equatable, Sendable {
    /// Обращение роли к роли: строка целиком заменяется карточкой.
    case coordination
    /// Тихий чип наблюдателя памяти вместо пузыря ответа.
    case memoryUpdate
    /// Разделитель «новая сессия».
    case sessionMarker
    /// Ответ служебной подсказки сторожа — тихая строка без пузыря.
    case serviceTurn
    /// Обычная реплика: пузырь ответа со своей работой и подписью.
    case message

    static func kind(of row: RoleChatMessage) -> ChatV1SavedRowKind {
        if row.coordination != nil { return .coordination }
        if row.memoryUpdate != nil { return .memoryUpdate }
        if row.isSessionMarker { return .sessionMarker }
        if row.serviceTurn != nil { return .serviceTurn }
        return .message
    }
}

/// Поля сохранённой строки, которые сервер уже положил в её JSON.
///
/// Разметку здесь никто не собирает («тонкий клиент без нагрева»): это чтение
/// готовых полей теми же моделями, что у прежней комнаты
/// (`Sources/Core/Models/RoleChat.swift`). Конверта `blocks_v1` адаптер не
/// касается — живой текст по-прежнему рисует ядро v1, а эти поля только
/// добавляют вид вокруг него: карточку обращения, чип памяти, служебную
/// строку, карточку сдачи, полосу работы, расход и подпись «кто ответил,
/// сколько думал».
///
/// Одна строка модели на строку ленты: копий полей нет, `RoleWorkBar` и
/// подпись ответа получают ту же `RoleChatMessage`, что и в прежней комнате.
struct ChatV1MessageSavedDetails: Sendable {
    /// Строка прежней комнаты целиком — только из сохранённого JSON.
    let row: RoleChatMessage

    var coordination: RoleChatCoordination? { row.coordination }
    var memoryUpdate: RoleChatMemoryUpdate? { row.memoryUpdate }
    var serviceTurn: String? { row.serviceTurn }
    var handoff: RoleChatHandoff? { row.handoff }
    var steps: RoleChatSteps? { row.steps }
    var replyToMessageID: String? { row.replyToMessageID }
    var replyToSenderName: String? { row.replyToSenderName }

    var kind: ChatV1SavedRowKind { ChatV1SavedRowKind.kind(of: row) }

    /// Ничего сверх живого текста: строка рисуется как раньше, без обвязки.
    /// Подпись автора (`from_user_name`) — тоже обвязка: без неё у ответа роли
    /// нет строки «кто ответил, сколько думал».
    var isEmpty: Bool {
        coordination == nil
            && memoryUpdate == nil
            && !row.isSessionMarker
            && serviceTurn == nil
            && handoff == nil
            && steps == nil
            && replyToMessageID == nil
            && row.fromUserName == nil
    }

    /// Разбор сохранённого JSON строки.
    ///
    /// Черновик сюда не попадает: у него своя форма (`blocks_v1` без полей
    /// серверной строки). Нераспознанная строка даёт `nil` — вид ленты при
    /// этом прежний, ошибка чтения метаданных не роняет ленту.
    static func decode(from payload: Data) -> ChatV1MessageSavedDetails? {
        guard let row = try? JSONDecoder().decode(RoleChatMessage.self, from: payload) else {
            return nil
        }
        let details = ChatV1MessageSavedDetails(row: row)
        return details.isEmpty ? nil : details
    }

    /// Длительность хода — прежняя формулировка комнаты
    /// (`RoleChatRoomScreen.turnDuration`): меньше минуты — секунды.
    static func turnDuration(_ ms: Int) -> String {
        let seconds = max(1, ms / 1000)
        return seconds < 60 ? "\(seconds) с" : "\(seconds / 60) мин \(seconds % 60) с"
    }
}
