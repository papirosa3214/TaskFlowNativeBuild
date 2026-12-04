import SwiftUI

/// One server group, one disclosure. Its identity does not depend on progress.
struct ChatV1ToolGroupView: View {
    let group: ChatToolGroup
    let identity: ChatMessageV1RenderRow.Identity
    @Environment(\.chatV1FeedExpansion) private var shared
    @StateObject private var own = RoleFeedExpansion()
    @State private var selected: ChatToolGroup.Tool?
    @AppStorage(RoleWorkDetailLevel.storageKey) private var detailLevel = RoleWorkDetailLevel.standard

    var body: some View {
        if detailLevel != .minimal { groupBody }
    }

    @ViewBuilder
    private var groupBody: some View {
        let store = shared ?? own
        let key = RoleFeedExpansionKey.actions(row: identity.messageID, group: group.groupID)
        DisclosureGroup(isExpanded: Binding(
            get: { store.isExpanded(key) },
            set: { value in if store.isExpanded(key) != value { store.toggle(key) } }
        )) {
            ForEach(group.tools) { tool in
                Button { selected = tool } label: {
                    RoleLiveStepRow(step: Self.step(tool), showsDetail: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Показать аргументы, результат и ошибки")
            }
        } label: {
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text(group.title).tfText(.body)
                Text(group.summary).tfText(.meta).foregroundStyle(Color.tfSub)
            }
        }
        .hintAnchor(HintAnchorID.roleActions)
        .tfSheet(item: $selected) { tool in
            ChatV1ToolGroupDetail(tool: tool, identity: identity)
        }
    }

    fileprivate static func step(_ tool: ChatToolGroup.Tool) -> RoleChatLiveStep {
        var step = RoleChatLiveStep(id: tool.id, tool: tool.name, detail: tool.detail,
            status: RoleChatLiveStep.Status(rawValue: tool.status) ?? .error)
        step.args = tool.args
        step.output = tool.output
        return step
    }
}

/// Same authenticated per-tool endpoint and detail renderer used by the work bar.
private struct ChatV1ToolGroupDetail: View {
    let tool: ChatToolGroup.Tool
    let identity: ChatMessageV1RenderRow.Identity
    @State private var loaded: RoleChatLiveStep?
    @State private var failed = false
    @State private var attempt = 0
    private let api = APIClient()

    var body: some View {
        Group {
            if tool.detailsInline {
                RoleLiveDetailSheet(detail: .step(ChatV1ToolGroupView.step(tool)))
            } else if let loaded {
                RoleLiveDetailSheet(detail: .step(loaded))
            } else if failed {
                VStack(spacing: TFSpacing.md) {
                    Text("Не удалось загрузить подробности инструмента.").tfText(.body)
                    Button("Повторить") { attempt += 1 }
                }
            } else {
                TFLoading(.inline)
            }
        }
        .task(id: attempt) {
            guard !tool.detailsInline else { return }
            failed = false
            do {
                loaded = try await api.messageStep(chatID: identity.conversationID,
                    messageID: identity.messageID, stepID: tool.id)
            } catch is CancellationError {
                return
            } catch {
                failed = true
            }
        }
    }
}
