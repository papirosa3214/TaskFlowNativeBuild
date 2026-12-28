import Foundation
import NewChatCore

/// Converts T3's authoritative projected items into the same row contract as
/// the native conversation. All IDs are scoped by the source thread.
enum T3ChatPresentation {
    static let ownerID = "t3:owner"

    static func rowID(_ projected: T3ProjectedItem) -> String {
        "\(projected.sourceThreadId.utf8.count):\(projected.sourceThreadId)\(projected.sourceItemId)"
    }

    static func project(_ state: T3ThreadState, providers: [T3Provider], ownerName: String?) -> [ChatV1ExternalRow] {
        T3TimelineRow.group(state.rows).compactMap { row in
            guard let first = row.items.first else { return nil }
            let item = first.item
            let id = rowID(first)
            let latest = item.messageId.flatMap { state.messages[$0] }
            let owner = item.type == "user_message" && (latest?.createdBy ?? item.createdBy) == "user"
            let role: MessageRoleV1
            let blocks: [MessageBlockV1]
            let streaming: Bool
            var rawText: String? = nil
            if row.actions {
                role = .assistant
                blocks = row.items.map { projected in
                    let step = projected.item
                    let status = T3TimelineRow.stepState(step)
                    return MessageBlockV1(blockID: step.id, type: "step", revision: 1,
                        status: status == "running" ? .streaming : .complete,
                        kind: .step(MessageStepV1(title: T3TimelineRow.stepTitle(step), state: status,
                            detail: step.input ?? step.fileName ?? step.prompt,
                            output: step.output ?? step.message ?? step.failure?.message)))
                }
                streaming = blocks.contains { $0.status == .streaming }
            } else {
                role = item.type == "user_message" ? .user :
                    item.type == "system_message" || item.type == "system_notice" ? .system : .assistant
                streaming = latest?.streaming ?? item.streaming ?? false
                let text = item.type == "proposed_plan" ? item.markdown ?? "" :
                    item.type == "system_notice" ? item.message ?? "" : state.text(for: item)
                rawText = text
                blocks = [MessageBlockV1(blockID: item.id, revision: 1,
                    status: streaming ? .streaming : .complete, text: text)]
            }
            let message = ChatMessageV1(conversationID: state.key.threadID, messageID: id,
                revision: 1, eventSeq: item.ordinal ?? 0, role: role,
                status: streaming ? .streaming : .complete,
                origin: MessageOriginV1(kind: owner ? .owner : role == .system ? .internal : .legacy,
                    runID: item.runId, inputMessageID: nil), blocks: blocks)
            let sender = item.linkedSender ?? latest?.linkedSender
            let providerID = sender?.providerInstanceId ??
                item.runId.flatMap { state.runs[$0]?.providerInstanceId } ?? state.thread?.providerInstanceId
            let provider = providers.first { $0.instanceId == providerID }
            let providerName = sender?.title ?? provider?.displayName ?? providerID ?? "T3 Code"
            let author = owner ? ChatV1MessageAuthor(userID: ownerID, name: ownerName) :
                ChatV1MessageAuthor(userID: providerID.map { "t3:provider:" + $0 }, name: providerName)
            let footer = !row.actions && role == .assistant ?
                ChatV1ExternalFooter(name: providerName, driver: provider?.driver, at: latest?.updatedAt ?? item.updatedAt) : nil
            return ChatV1ExternalRow(message: message, author: author, text: rawText, footer: footer)
        }
    }
}

/// Visual grouping follows T3's already ordered projection. No new persisted
/// messages, no extra task step lifecycle or execution.
struct T3TimelineRow: Identifiable {
    let items: [T3ProjectedItem]
    let actions: Bool
    var id: T3ProjectedItem.Key { items[0].id }

    static func group(_ items: [T3ProjectedItem]) -> [Self] {
        var result: [Self] = []
        var run: [T3ProjectedItem] = []
        func flush() {
            if !run.isEmpty { result.append(Self(items: run, actions: true)); run = [] }
        }
        for item in items {
            if actionTypes.contains(item.item.type) { run.append(item) }
            else {
                flush()
                if item.item.isMessage || ["proposed_plan", "system_notice"].contains(item.item.type) {
                    result.append(Self(items: [item], actions: false))
                }
            }
        }
        flush()
        return result
    }

    private static let actionTypes: Set<String> = [
        "command_execution", "file_change", "file_search", "web_search", "dynamic_tool", "subagent", "error", "checkpoint"
    ]

    static func stepTitle(_ item: T3TurnItem) -> String {
        if let title = item.title, !title.isEmpty { return title }
        if let name = item.toolName, !name.isEmpty { return name }
        switch item.type {
        case "command_execution": return "Команда"
        case "file_change": return item.fileName ?? "Изменение файла"
        case "file_search": return "Поиск файлов"
        case "web_search": return "Поиск в интернете"
        case "subagent": return "Вызов агента"
        case "error": return "Ошибка"
        case "checkpoint": return "Контрольная точка"
        default: return item.type
        }
    }

    static func stepState(_ item: T3TurnItem) -> String {
        switch item.status {
        case "running", "pending", "queued", "starting", "waiting": return "running"
        case "failed", "error", "cancelled": return "error"
        default: return "done"
        }
    }
}

