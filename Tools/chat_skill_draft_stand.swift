import Foundation

@main
struct ChatSkillDraftStand {
    static func main() {
        let skill = ChatSlashCommand(id: "review", title: "Ревью", kind: "skill", description: "", invocation: "/skill:review ")
        precondition(skill.insertingSkill(into: "Проверь код") == "/skill:review Проверь код")
        precondition(skill.insertingSkill(into: "", addressedTo: "builder") == "@builder /skill:review ")
        precondition(skill.insertingSkill(into: "@qa /skill:old\nПроверь код", addressedTo: "builder") == "@builder /skill:review Проверь код")
        precondition(skill.insertingSkill(into: "/mcp:read Открой файл") == "/skill:review Открой файл")
        precondition(skill.insertingSkill(into: "/tmp/example") == "/skill:review /tmp/example")
        precondition(skill.insertingSkill(into: "/skill:review", addressedTo: "qa") == "@qa /skill:review ")
        print("Skill command: preserves draft, supports role targeting, replaces previous invocation")
    }
}
