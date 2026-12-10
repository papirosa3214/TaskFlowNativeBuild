import Foundation

/// Что выбрано на панели у края раздела «Чаты»: роль или групповые чаты.
public enum RoleSessionScope: Equatable, Sendable {
    case role(String)
    case groups

    private static let groupsKey = "groups"
    public var stored: String {
        switch self {
        case .role(let id): id
        case .groups: Self.groupsKey
        }
    }
    public init(stored: String) {
        self = stored == Self.groupsKey ? .groups : .role(stored)
    }
}

/// Занятое окно контекста сессии для строки списка.
public struct RoleChatContextUsage: Decodable, Equatable, Sendable {
    public let tokens: Int
    public let contextWindow: Int

    public init(tokens: Int, contextWindow: Int) {
        self.tokens = tokens
        self.contextWindow = contextWindow
    }

    enum CodingKeys: String, CodingKey {
        case tokens
        case contextWindow = "context_window"
    }

    public var percent: Int? {
        guard contextWindow > 0 else { return nil }
        return Int((Double(tokens) / Double(contextWindow) * 100).rounded())
    }
    public var label: String? { percent.map { "Контекст \($0)%" } }
}

/// Слот задачи в чате: несколько слотов одной роли различаются номером.
public struct RoleChatSlot: Decodable, Equatable, Sendable {
    public let subtaskID: String
    public let roleID: String
    public let label: String
    public let state: String?

    enum CodingKeys: String, CodingKey {
        case subtaskID = "subtask_id"
        case roleID = "role_id"
        case label, state
    }

    /// Слоты роли с номером. Единственный слот роли адресуется по её имени.
    public static func numbered(for roleID: String, in slots: [RoleChatSlot]?) -> [RoleChatSlot] {
        let own = (slots ?? []).filter { $0.roleID == roleID }
        return own.count > 1 ? own : []
    }
}

/// Данные чата, которые решают, в какой список он попадёт.
public struct RoleSessionCandidate: Sendable {
    public let id: String
    public let kind: String
    public let roomKind: String?
    public let parentChatID: String?
    public let projectID: String?
    public let otherMemberIDs: [String]
    public let lastActivity: String?
    public let branchOfChatID: String?
    /// Папка проекта в каталоге «Групповые чаты»: имя проекта задачи (владелец
    /// 08.11.2026 — проект больше не чат, а папка комнат его задач). Пусто или
    /// `nil` — комната лежит вне папок.
    public let folder: String?
    /// Дочерняя сессия вызова роли (subagent_role_id на сервере): рисуется
    /// ветвью под чатом-родителем, а не отдельной строкой панели.
    public let subagentRoleID: String?

    public init(id: String, kind: String, roomKind: String?, parentChatID: String?, projectID: String?,
                otherMemberIDs: [String], lastActivity: String?, branchOfChatID: String? = nil,
                folder: String? = nil, subagentRoleID: String? = nil) {
        self.id = id
        self.kind = kind
        self.roomKind = roomKind
        self.parentChatID = parentChatID
        self.projectID = projectID
        self.otherMemberIDs = otherMemberIDs
        self.lastActivity = lastActivity
        self.branchOfChatID = branchOfChatID
        self.folder = folder
        self.subagentRoleID = subagentRoleID
    }
}

/// Строка списка сессий: чат и линии дерева слева от него.
public struct RoleSessionRow: Equatable, Sendable {
    /// Что нарисовано на одном уровне вложенности.
    public enum Line: Equatable, Sendable {
        /// Пусто: ветка этого уровня уже закончилась.
        case blank
        /// Вертикаль идёт дальше вниз, к следующей ветке.
        case through
        /// Отвод к строке, ниже есть ещё ветки.
        case branch
        /// Отвод к последней ветке.
        case lastBranch
        /// Отвод без видимого родителя: ни к какой соседней строке не ведёт.
        case detachedBranch
    }

    public let id: String
    /// Пусто — сессия верхнего уровня.
    public let lines: [Line]
}

/// Папка каталога «Групповые чаты»: проект владельца или комнаты вне папок.
public struct RoleSessionGroup: Equatable, Sendable {
    /// Имя проекта; `nil` — комнаты без проекта.
    public let title: String?
    public let ids: [String]

    public init(title: String?, ids: [String]) {
        self.title = title
        self.ids = ids
    }
}

/// Сессии выбранного пункта панели: плоско, свежие сверху, ветки — деревом под
/// своей сессией (владелец 05.11.2026). Топики живут внутри чата проекта, лички
/// ролей показаны отдельно.
public enum RoleSessionList {
    public static func select(_ candidates: [RoleSessionCandidate], scope: RoleSessionScope) -> [String] {
        rows(candidates, scope: scope).map(\.id)
    }

    /// Сколько комнат откроется внутри пункта панели. Тем же отбором, что и у
    /// списка: счётчик строки роли не считает групповые комнаты задач и топики.
    public static func count(_ candidates: [RoleSessionCandidate], scope: RoleSessionScope, excluding: Set<String> = []) -> Int {
        scopedCandidates(candidates, scope: scope).filter { !excluding.contains($0.id) }.count
    }

    private static func scopedCandidates(_ candidates: [RoleSessionCandidate], scope: RoleSessionScope) -> [RoleSessionCandidate] {
        let own = candidates.filter { belongs($0, to: scope) }
        guard case .role = scope else { return own }

        // У помощника видны результаты вызванных им ролей, у исполнителя —
        // его дочерние сессии даже без чата, из которого его позвали.
        var visibleIDs = Set(own.map(\.id))
        var pending = Array(visibleIDs)
        var childrenByParent: [String: [String]] = [:]
        for chat in candidates where chat.subagentRoleID != nil {
            if let parent = branchParentID(of: chat) {
                childrenByParent[parent, default: []].append(chat.id)
            }
        }
        while let id = pending.popLast() {
            for child in childrenByParent[id] ?? [] where visibleIDs.insert(child).inserted {
                pending.append(child)
            }
        }
        return candidates.filter { visibleIDs.contains($0.id) }
    }

    private static func branchParentID(of chat: RoleSessionCandidate) -> String? {
        guard let id = chat.branchOfChatID ?? chat.parentChatID, id != chat.id else { return nil }
        return id
    }

    public static func rows(_ candidates: [RoleSessionCandidate], scope: RoleSessionScope?, excluding: Set<String> = []) -> [RoleSessionRow] {
        let visible = sorted(scope.map { scopedCandidates(candidates, scope: $0) } ?? candidates.filter {
            $0.roomKind != "dm" && ($0.parentChatID == nil || $0.subagentRoleID != nil)
        }).filter { !excluding.contains($0.id) }
        let ids = Set(visible.map(\.id))
        let parent: (RoleSessionCandidate) -> String? = { chat in
            guard let id = branchParentID(of: chat), ids.contains(id) else { return nil }
            return id
        }
        var children: [String: [RoleSessionCandidate]] = [:]
        for chat in visible {
            if let id = parent(chat) { children[id, default: []].append(chat) }
        }
        var result: [RoleSessionRow] = []
        func append(_ chat: RoleSessionCandidate, prefix: [RoleSessionRow.Line], line: RoleSessionRow.Line?) {
            let own: [RoleSessionRow.Line] = line.map { prefix + [$0] } ?? []
            result.append(RoleSessionRow(id: chat.id, lines: own))
            let next: [RoleSessionRow.Line] = line.map { prefix + [$0 == .branch ? .through : .blank] } ?? []
            let branches = children[chat.id] ?? []
            for (index, branch) in branches.enumerated() {
                append(branch, prefix: next, line: index == branches.count - 1 ? .lastBranch : .branch)
            }
        }
        for root in visible where parent(root) == nil {
            let showDetachedBranch: Bool
            if case .role = scope, root.subagentRoleID != nil, branchParentID(of: root) != nil {
                showDetachedBranch = true
            } else {
                showDetachedBranch = false
            }
            append(root, prefix: [], line: showDetachedBranch ? .detachedBranch : nil)
        }
        return result
    }

    /// Каталог «Групповые чаты» папками проектов (§3 спецификации 08.11.2026):
    /// сначала папки и комнаты по свежести, порядок папки — по её самой свежей
    /// комнате; комнаты без проекта идут своей группой с `title == nil`.
    public static func groups(_ candidates: [RoleSessionCandidate], scope: RoleSessionScope) -> [RoleSessionGroup] {
        var order: [String?] = []
        var buckets: [String: [String]] = [:]
        for chat in sorted(candidates.filter { belongs($0, to: scope) }) {
            let title = (chat.folder?.isEmpty == false) ? chat.folder : nil
            let key = title ?? ""
            if buckets[key] == nil { order.append(title) }
            buckets[key, default: []].append(chat.id)
        }
        return order.map { RoleSessionGroup(title: $0, ids: buckets[$0 ?? ""] ?? []) }
    }

    /// Кружок собеседника в строке списка. Внутри экрана конкретной роли он
    /// не нужен: роль уже названа заголовком экрана, и одинаковый кружок у
    /// каждой сессии только шумит (владелец 11.11.2026). В общем списке чатов
    /// аватар остаётся — там он различает роли, внешних агентов и группы.
    public static func showsAvatar(in scope: RoleSessionScope) -> Bool {
        switch scope {
        case .role: return false
        case .groups: return true
        }
    }

    /// «1 комната», «2 комнаты», «5 комнат» — подпись папки в каталоге.
    public static func roomsCount(_ count: Int) -> String {
        let tail = count % 100
        let last = count % 10
        let word: String
        if tail >= 11 && tail <= 14 {
            word = "комнат"
        } else {
            switch last {
            case 1: word = "комната"
            case 2, 3, 4: word = "комнаты"
            default: word = "комнат"
            }
        }
        return "\(count) \(word)"
    }

    /// Время с сервера — строка «ГГГГ-ММ-ДД ЧЧ:ММ:СС»: порядок строк совпадает
    /// с порядком дат. Без сообщений — в конец.
    private static func sorted(_ chats: [RoleSessionCandidate]) -> [RoleSessionCandidate] {
        chats.enumerated()
            .sorted { lhs, rhs in
                let left = lhs.element.lastActivity ?? ""
                let right = rhs.element.lastActivity ?? ""
                return left == right ? lhs.offset < rhs.offset : left > right
            }
            .map(\.element)
    }

    private static func belongs(_ chat: RoleSessionCandidate, to scope: RoleSessionScope) -> Bool {
        // Дочерняя сессия вызова роли показывается в панели её роли-получателя.
        if let subagentRole = chat.subagentRoleID {
            switch scope {
            case .role(let id): return subagentRole == id || subagentRole == "role_" + id
            case .groups: return false
            }
        }
        if chat.roomKind == "dm" || chat.parentChatID != nil { return false }
        let isGroup = chat.roomKind == "common" || chat.kind == "group" || chat.otherMemberIDs.count > 1
        switch scope {
        case .groups: return isGroup
        case .role(let id): return !isGroup && chat.otherMemberIDs == [id]
        }
    }
}
