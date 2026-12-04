import Foundation
import NewChatCore

/// Server-owned display snapshot. Counts, boundaries and timing are never inferred here.
public struct ChatToolGroup: Decodable, Equatable, Sendable {
    public struct Tool: Decodable, Equatable, Sendable, Identifiable {
        public let id: String
        public let name: String
        public let status: String
        public let detail: String?
        public let args: String?
        public let output: String?
        public let detailsInline: Bool
        enum CodingKeys: String, CodingKey {
            case id, name, status, detail, args, output
            case detailsInline = "details_inline"
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            status = try c.decode(String.self, forKey: .status)
            detail = try c.decodeIfPresent(String.self, forKey: .detail)
            args = try c.decodeIfPresent(String.self, forKey: .args)
            output = try c.decodeIfPresent(String.self, forKey: .output)
            detailsInline = try c.decodeIfPresent(Bool.self, forKey: .detailsInline) ?? false
        }
    }
    public let groupID: String
    public let title: String
    public let status: String
    public let total: Int
    public let completed: Int
    public let durationMS: Int
    public let summary: String
    public let tools: [Tool]
    enum CodingKeys: String, CodingKey {
        case title, status, total, completed, summary, tools
        case groupID = "group_id"
        case durationMS = "duration_ms"
    }
    static func decode(_ block: MessageBlockV1) -> ChatToolGroup? {
        guard block.type == "tool_group", let data = block.data,
              let group = try? JSONDecoder().decode(Self.self, from: data.encoded()),
              group.groupID == block.blockID,
              !group.title.isEmpty, group.total >= 0,
              group.completed >= 0, group.completed <= group.total,
              group.durationMS >= 0,
              ["running", "done", "error"].contains(group.status),
              group.tools.allSatisfy({ !$0.id.isEmpty && ["running", "done", "error"].contains($0.status) }),
              Set(group.tools.map(\.id)).count == group.tools.count
        else { return nil }
        return group
    }
}
