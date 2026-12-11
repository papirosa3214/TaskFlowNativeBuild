"""Focused host checks of production role filters and folder visibility."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
models = root / "Sources/Core/Models"

with tempfile.TemporaryDirectory() as temp:
    main = Path(temp) / "main.swift"
    main.write_text(r'''
import Foundation

let sections = [
    ChatSection(id: "hidden", name: "Первый", position: 0, chatIDs: ["parent", "both"]),
    ChatSection(id: "visible", name: "Второй", position: 1, chatIDs: ["both", "other"]),
]
let visibility = ChatSectionVisibility(hiddenTabs: ["hidden"], rolesHidingSectionChats: ["owner-role"])
precondition(visibility.visibleTabs(sections).map(\.id) == ["visible"])
precondition(sections[0].chatIDs == ["parent", "both"] && sections[1].chatIDs == ["both", "other"])
precondition(visibility.excludedChatIDs(forRole: nil, sections: sections).isEmpty)
precondition(visibility.excludedChatIDs(forRole: "another-role", sections: sections).isEmpty)
let excluded = visibility.excludedChatIDs(forRole: "owner-role", sections: sections)
precondition(excluded == ["parent", "both", "other"])
let encoded = ChatSectionVisibility.encodeIDs(["b", "a"])
precondition(encoded == "a,b" && ChatSectionVisibility.decodeIDs(encoded) == ["a", "b"])

func chat(_ id: String, role: String, parent: String? = nil, subagent: String? = nil) -> RoleSessionCandidate {
    RoleSessionCandidate(id: id, kind: "direct", roomKind: nil, parentChatID: parent,
                         projectID: nil, otherMemberIDs: [role], lastActivity: nil, subagentRoleID: subagent)
}
let chats = [chat("parent", role: "owner-role"), chat("free", role: "owner-role"),
             chat("child", role: "another-role", parent: "parent", subagent: "another-role")]
let scope = RoleSessionScope.role("owner-role")
precondition(RoleSessionList.rows(chats, scope: scope).map(\.id) == ["parent", "child", "free"])
let visibleRole = RoleSessionList.rows(chats, scope: scope, excluding: excluded)
precondition(Set(visibleRole.map(\.id)) == ["child", "free"])
precondition(visibleRole.first { $0.id == "child" }?.lines == [.detachedBranch])
precondition(RoleSessionList.count(chats, scope: scope, excluding: excluded) == 2)
precondition(RoleSessionList.rows(chats, scope: nil).contains { $0.id == "parent" })
let unread = ChatCatalogSection.unread
precondition(ChatCatalogSection.tabIDs(sections) == ["", unread, "hidden", "visible"])
precondition(ChatCatalogSection.selection(unread, available: []) == unread)
precondition(ChatCatalogSection.selection("vanished", available: sections) == "")
precondition(ChatCatalogSection.selection("visible", available: sections) == "visible")
precondition(ChatCatalogSection.unreadIncludes(2, roomKind: "personal", taskID: nil, archived: false))
precondition(ChatCatalogSection.unreadIncludes(1, roomKind: "common", taskID: nil, archived: false))
precondition(ChatCatalogSection.unreadIncludes(1, roomKind: nil, taskID: nil, archived: false))
precondition(!ChatCatalogSection.unreadIncludes(0, roomKind: "personal", taskID: nil, archived: false))
precondition(!ChatCatalogSection.unreadIncludes(2, roomKind: "personal", taskID: nil, archived: true))
precondition(!ChatCatalogSection.unreadIncludes(1, roomKind: "task", taskID: nil, archived: false))
precondition(!ChatCatalogSection.unreadIncludes(1, roomKind: nil, taskID: "t", archived: false))
print("Chat visibility: hidden tabs, legacy memberships, role isolation, main list, orphan branch, and unread tab passed")
''')
    binary = Path(temp) / "test"
    subprocess.run(["swiftc", str(models / "ChatSection.swift"),
                    str(models / "RoleSessionList.swift"), str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
