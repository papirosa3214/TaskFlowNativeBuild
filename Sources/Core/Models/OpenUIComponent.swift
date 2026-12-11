import Foundation

/// Already evaluated by the server. No OpenUI language, AST or evaluator lives here.
struct OpenUIWidget: Codable, Equatable, Sendable {
    let type: String
    let version: Int
    let library: String
    let source_id: String
    let revision: Int
    let root: OpenUINode

    /// Full-screen preview belongs to the race overview, not to chart-only responses.
    var isF1RaceOverview: Bool {
        guard library == "f1", root.name == "Stack" else { return false }
        func contains(_ node: OpenUINode, name: String) -> Bool {
            node.name == name || node.slots.values.joined().contains { contains($0, name: name) }
        }
        return contains(root, name: "Car3D") && contains(root, name: "CircuitMap")
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        version = try c.decode(Int.self, forKey: .version)
        library = try c.decode(String.self, forKey: .library)
        source_id = try c.decode(String.self, forKey: .source_id)
        revision = try c.decode(Int.self, forKey: .revision)
        guard type == "openui", version == 1, revision >= 0 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unsupported native OpenUI snapshot"))
        }
        root = try c.decode(OpenUINode.self, forKey: .root)
    }
}

struct OpenUINode: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let props: [String: JSONValue]
    let slots: [String: [OpenUINode]]
    let bindings: [String: String]
    let events: [String]

    init(id: String, name: String, props: [String: JSONValue] = [:], slots: [String: [OpenUINode]] = [:], bindings: [String: String] = [:], events: [String] = []) {
        self.id = id; self.name = name; self.props = props
        self.slots = slots; self.bindings = bindings; self.events = events
    }
    init(from decoder: Decoder) throws {
        guard decoder.codingPath.count <= 100 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "OpenUI tree too deep"))
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        props = try c.decode([String: JSONValue].self, forKey: .props)
        slots = try c.decodeIfPresent([String: [OpenUINode]].self, forKey: .slots) ?? [:]
        bindings = try c.decodeIfPresent([String: String].self, forKey: .bindings) ?? [:]
        events = try c.decodeIfPresent([String].self, forKey: .events) ?? []
    }
    func text(_ key: String, fallback: String = "") -> String { props[key]?.openUIText ?? fallback }
    func number(_ key: String, fallback: Double = 0) -> Double { props[key]?.openUINumber ?? fallback }
    func flag(_ key: String) -> Bool { props[key] == .bool(true) }
    func array(_ key: String) -> [JSONValue] { if case let .array(a) = props[key] { return a }; return [] }
    func children(_ key: String = "children") -> [OpenUINode] { slots[key] ?? [] }
}

extension JSONValue {
    var openUIText: String? {
        switch self {
        case let .string(s): return s
        case let .number(n): return n.formatted(.number.grouping(.never))
        case let .bool(b): return b ? "true" : "false"
        default: return nil
        }
    }
    var openUINumber: Double? { if case let .number(n) = self { return n }; return nil }
    var openUIObject: [String: JSONValue] { if case let .object(o) = self { return o }; return [:] }
    var openUIArray: [JSONValue] { if case let .array(a) = self { return a }; return [] }
}

/// Draft input and its acknowledgement sequence, not domain state or expression evaluation.
struct OpenUIInputDrafts {
    struct Change: Equatable, Sendable {
        let nodeID: String
        let field: String
        let value: JSONValue
        let sequence: Int
    }
    private var changes: [String: Change] = [:]
    private var sequence = 0
    var count: Int { changes.count }
    var next: Change? { changes.values.min { $0.sequence < $1.sequence } }
    mutating func set(nodeID: String, field: String, value: JSONValue) -> Int {
        sequence += 1
        changes[nodeID + "\u{0}" + field] = Change(nodeID: nodeID, field: field, value: value, sequence: sequence)
        return sequence
    }
    func value(nodeID: String, field: String) -> JSONValue? { changes[nodeID + "\u{0}" + field]?.value }
    mutating func acknowledge(through sequence: Int) { changes = changes.filter { $0.value.sequence > sequence } }
}

struct OpenUIEvent: Codable, Sendable {
    let node_id: String
    let event: String
    var field: String?
    var value: JSONValue?
    var revision: Int?
    var request_id: String?
}
struct OpenUIEventResult: Decodable, Sendable {
    let widget: OpenUIWidget
    let effects: [JSONValue]
    let duplicate: Bool?
}
struct OpenUIPreviewResult: Decodable, Sendable {
    let widget: OpenUIWidget
    let state: [String: JSONValue]
}
