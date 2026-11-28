import SwiftUI

struct ServerInterventionsScreen: View {
    @State private var snapshot: ServerInterventionsSnapshot?
    @State private var scope = "all"
    @State private var loadedScope: String?
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Picker("Область журнала", selection: $scope) {
                    Text("Все").tag("all")
                    Text("Чаты").tag("chat")
                    Text("Задачи").tag("task")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("server-interventions-scope")
            }
            if let error {
                Section {
                    Text(error).tfText(.body).foregroundStyle(Color.tfSub)
                    Button("Повторить") { Task { await load() } }
                }
            }
            if loading && (snapshot == nil || loadedScope != scope) { TFLoading(.inline) }
            if let snapshot, loadedScope == scope {
                Section("Что влияет на работу ролей") {
                    ForEach(snapshot.mechanisms) { mechanism in
                        DisclosureGroup(mechanism.title) {
                            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                                Text(mechanism.scope).tfText(.meta).foregroundStyle(Color.tfSub)
                                Text(mechanism.condition).tfText(.body)
                                Text(mechanism.effect).tfText(.body).foregroundStyle(Color.tfSub)
                            }
                            .textSelection(.enabled)
                        }
                        .tfSettingsListRow()
                    }
                }
                Section {
                    Text(snapshot.coverage).tfText(.caption).foregroundStyle(Color.tfSub)
                        .textSelection(.enabled)
                }
                Section("Журнал подсказок") {
                    if snapshot.events.isEmpty {
                        Text("В этой области записей пока нет").tfText(.body).foregroundStyle(Color.tfSub)
                    }
                    ForEach(snapshot.events) { event in
                        NavigationLink {
                            eventDetails(event)
                        } label: {
                            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                Text(event.title).tfText(.body)
                                Text(event.role + " · " + event.target).tfText(.caption).foregroundStyle(Color.tfSub)
                                Text(event.status).tfText(.meta).foregroundStyle(Color.tfSub)
                                Text(event.createdAt).tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                        }
                        .tfSettingsListRow()
                    }
                }
            }
        }
        .tfSettingsListChrome()
        .tfScreenBackground()
        .tfNativeHeader("Подсказки и автозапуски")
        .accessibilityIdentifier("server-interventions-screen")
        .task(id: scope) { await load() }
        .refreshable { await load() }
    }

    private func eventDetails(_ event: ServerInterventionsSnapshot.Event) -> some View {
        List {
            Section("Контекст") {
                Text(event.role).tfText(.body)
                Text(event.target).tfText(.body)
                Text(event.status).tfText(.caption)
                Text(event.createdAt).tfText(.meta).foregroundStyle(Color.tfSub)
            }
            Section("Точный текст") {
                Text(event.text).tfText(.body).textSelection(.enabled)
            }
        }
        .tfSettingsListChrome()
        .tfScreenBackground()
        .tfNativeHeader(event.title)
    }

    @MainActor
    private func load() async {
        let requestedScope = scope
        loading = true
        defer { if requestedScope == scope { loading = false } }
        do {
            let result = try await APIClient().serverInterventions(scope: requestedScope)
            guard !Task.isCancelled, requestedScope == scope else { return }
            snapshot = result
            loadedScope = requestedScope
            error = nil
        } catch {
            guard !Task.isCancelled, requestedScope == scope else { return }
            self.error = error.localizedDescription
        }
    }
}
