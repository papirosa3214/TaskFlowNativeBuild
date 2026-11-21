import Foundation

/// Host-тест правила владельца для кнопок HTML-панелей в чате v1.
/// Компилируется вместе с `Sources/Core/Models/User.swift`, без симулятора.
@main
struct PanelCommandPermissionHostTests {
    static func main() {
        expect(UserRole.owner.allowsPanelCommands(isReadOnlyRoom: false),
               "владелец в обычном чате должен запускать команды панели")
        expect(!UserRole.owner.allowsPanelCommands(isReadOnlyRoom: true),
               "владелец в чате только для чтения не должен запускать команды")
        expect(!UserRole.agent.allowsPanelCommands(isReadOnlyRoom: false),
               "агент не должен запускать команды панели")
        expect(!UserRole.orchestrator.allowsPanelCommands(isReadOnlyRoom: false),
               "оркестратор не должен запускать команды панели")
        expect(!UserRole.custom("owner").allowsPanelCommands(isReadOnlyRoom: false),
               "произвольная роль с текстом owner не даёт право владельца")
        print("PASS panel command permission")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fatalError("RED: " + message) }
    }
}
