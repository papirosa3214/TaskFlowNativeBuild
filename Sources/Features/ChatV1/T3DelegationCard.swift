import NewChatCore
import SwiftUI

/// Внешний аналог карточки вызова субагента. Не показывает служебный
/// результат инструмента; оригинальный тред хранится и выполняется в T3.
struct T3DelegationCard: View {
    let link: T3StepLink
    @Environment(T3ExternalCatalogStore.self) private var catalog: T3ExternalCatalogStore?
    @Environment(\.openRoute) private var openRoute
    @State private var expanded = false

    private var host: T3HostCatalog? { catalog?.hosts.first { $0.host.id == link.hostId } }
    private var provider: T3Provider? { host?.providers.first { $0.instanceId == link.providerInstanceId } }
    private var title: String { provider?.displayName ?? link.providerInstanceId }
    private var machine: String { host?.host.label ?? link.hostId }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: TFSpacing.sm) {
                    T3DriverIcon(driver: provider?.driver ?? "", side: 36, avatar: true)
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        Text(title).tfText(.body).foregroundStyle(Color.tfText).lineLimit(1)
                        Text("Внешний агент · " + machine)
                            .tfText(.meta).foregroundStyle(Color.tfSub).lineLimit(1)
                        Text(link.model).tfText(.meta).foregroundStyle(Color.tfSub).lineLimit(1)
                        Text(T3Presentation.status(T3DelegationPresentation.statusTitle(link.status)))
                            .tfText(.meta).foregroundStyle(Color.tfText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .tfText(.meta).foregroundStyle(Color.tfSub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Раскрыто" : "Свёрнуто")
            .accessibilityIdentifier("chat.t3.delegation.disclosure")

            Button {
                openRoute?(.t3Thread(hostID: link.hostId, threadID: link.threadId))
            } label: {
                Label("Открыть тред T3 Code", systemImage: "arrow.up.forward.square")
                    .tfText(.action).foregroundStyle(Color.tfText)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.t3.delegation.open")

            if expanded {
                if let run = link.runId, !run.isEmpty {
                    T3DelegationActions(link: link)
                        .id(T3DelegationRunIdentity(host: link.hostId, thread: link.threadId, run: run))
                } else {
                    Text("T3 ещё не сообщил идентификатор хода")
                        .tfText(.meta).foregroundStyle(Color.tfSub)
                }
            }
        }
        .padding(TFSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tfDim.opacity(0.025), in: RoundedRectangle(cornerRadius: TFRadius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.lg).strokeBorder(Color.tfStroke, lineWidth: 1)
        }
        .accessibilityIdentifier("chat.t3.delegation")
    }
}

private struct T3DelegationRunIdentity: Hashable {
    let host: String
    let thread: String
    let run: String
}

/// Только раскрытая карточка читает существующий bounded snapshot/NDJSON.
/// Не подписываемся на соседний тред, не запускаем модель и не выполняем
/// решения разрешений. При закрытии SwiftUI отменяет задачу.
private struct T3DelegationActions: View {
    let link: T3StepLink
    @State private var store: T3ExternalThreadStore
    @State private var snapshotError: String?
    @State private var loading = true

    init(link: T3StepLink) {
        self.link = link
        _store = State(initialValue: T3ExternalThreadStore(
            key: T3ThreadKey(hostID: link.hostId, threadID: link.threadId)
        ))
    }

    private var active: Bool { T3DelegationPresentation.isActive(link.status) }
    private var actions: [T3ProjectedItem] {
        store.projection.rows.filter {
            T3DelegationPresentation.isVisibleAction(thread: $0.sourceThreadId,
                run: $0.item.runId, type: $0.item.type, link: link)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text("Действия").tfText(.meta).foregroundStyle(Color.tfSub)
            if let error = snapshotError ?? store.streamError {
                Text(error).tfText(.meta).foregroundStyle(Color.tfSub)
            }
            if actions.isEmpty {
                Text(loading ? "Загрузка…" : "Нет доступных действий этого хода")
                    .tfText(.meta).foregroundStyle(Color.tfSub)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        ForEach(actions) { projected in
                            let item = projected.item
                            let state = T3TimelineRow.stepState(item)
                            RoleLiveStepRow(step: RoleChatLiveStep(
                                id: item.id, tool: T3TimelineRow.stepTitle(item),
                                detail: nil,
                                status: state == "running" ? .running : state == "error" ? .error : .done
                            ), showsDetail: false)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .task(id: active) {
            loading = true
            snapshotError = nil
            do {
                try await store.refresh()
                loading = false
                if active { await store.follow() }
            } catch is CancellationError {
                return
            } catch {
                loading = false
                snapshotError = error.localizedDescription
            }
        }
    }
}
