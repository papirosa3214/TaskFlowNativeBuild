import Foundation

/// Только жизненный цикл системной карточки; состояние работы подтверждает сервер.
struct ChatLiveActivityLifecycle {
    enum Action: Equatable { case none, start, update, finish }
    private(set) var active: Set<String> = []
    private var dismissed: [String: String] = [:]

    func action(key: String, turnID: String, working: Bool, visible: Bool, background: Bool) -> Action {
        if active.contains(key) { return working ? .update : .finish }
        guard working, visible, background, dismissed[key] != turnID else { return .none }
        return .start
    }
    mutating func started(_ key: String) { active.insert(key) }
    mutating func ended(_ key: String) { active.remove(key) }
    mutating func dismissed(_ key: String, turnID: String) {
        active.remove(key)
        dismissed[key] = turnID
    }
}

/// Владельцы общего системного keep-alive: завершение чата не гасит задачу.
struct BackgroundKeepAliveOwners {
    private(set) var owners: Set<String> = []
    mutating func acquire(_ owner: String) -> Bool { owners.insert(owner); return owners.count == 1 }
    mutating func release(_ owner: String) -> Bool { owners.remove(owner); return owners.isEmpty }
}
