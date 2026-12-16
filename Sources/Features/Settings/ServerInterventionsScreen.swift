import SwiftUI

struct ServerInterventionsScreen: View {
    @State private var snapshot: ServerInterventionsSnapshot?
    @State private var scope = "all"
    @State private var loadedScope: String?
    @State private var loading = false
    @State private var savingId: String?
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
                        HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                            DisclosureGroup(mechanism.title) {
                                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                                    Text(mechanism.scope).tfText(.meta).foregroundStyle(Color.tfSub)
                                    Text(mechanism.condition).tfText(.body)
                                    Text(mechanism.effect).tfText(.body).foregroundStyle(Color.tfSub)
                                    if mechanism.settingKey == nil, let enabled = mechanism.enabled {
                                        Text(enabled ? "Действует всегда" : "Выключено").tfText(.meta).foregroundStyle(Color.tfSub)
                                    }
                                }
                                .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            mechanismControl(mechanism)
                        }
                        .tfSettingsListRow()
                    }
                }
                Section {
                    Text(snapshot.coverage).tfText(.caption).foregroundStyle(Color.tfSub)
                        .textSelection(.enabled)
                }
                if let limits = snapshot.limits, !limits.isEmpty {
                    Section {
                        ForEach(limits) { limit in
                            DisclosureGroup {
                                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                                    Text(limit.scope).tfText(.meta).foregroundStyle(Color.tfSub)
                                    if !limit.description.isEmpty {
                                        Text(limit.description).tfText(.body).foregroundStyle(Color.tfSub)
                                    }
                                    if let related = limit.relatedMechanisms, !related.isEmpty {
                                        Text("Связанные подсказки: " + related.map(\.title).joined(separator: ", "))
                                            .tfText(.meta).foregroundStyle(Color.tfSub)
                                    }
                                    if let group = limit.group {
                                        NavigationLink {
                                            ServerSettingsScreen(scope: .group(group))
                                        } label: {
                                            Text("Изменить в параметрах сервера")
                                                .tfText(.body)
                                                .foregroundStyle(Color.tfText)
                                        }
                                        .accessibilityIdentifier("server-intervention-limit-edit-" + limit.id)
                                    }
                                }
                                .textSelection(.enabled)
                            } label: {
                                HStack(spacing: TFSpacing.sm) {
                                    Text(limit.title).tfText(.body)
                                    Spacer()
                                    Text(limit.current)
                                        .tfText(.meta)
                                        .foregroundStyle(Color.tfSub)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                            .tfSettingsListRow()
                        }
                    } header: {
                        Text("Ограничения и лимиты")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                            .accessibilityAddTraits(.isHeader)
                            .textCase(nil)
                    } footer: {
                        Text("Значения берутся из «Параметров сервера». Откройте ограничение, чтобы перейти к изменению.")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                            .textCase(nil)
                    }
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

    @ViewBuilder
    private func mechanismControl(_ mechanism: ServerInterventionsSnapshot.Mechanism) -> some View {
        if mechanism.toggleable == true, mechanism.settingKey != nil {
            if savingId == mechanism.id {
                TFLoading(.inline)
            }
            TFToggle(isOn: Binding(
                get: { mechanism.enabled ?? false },
                set: { next in Task { await setMechanism(mechanism, next) } }
            ))
            .labelsHidden()
            .disabled(savingId != nil || loading)
            .accessibilityLabel(mechanism.title)
            .accessibilityIdentifier("server-intervention-toggle-" + mechanism.id)
        } else if let enabled = mechanism.enabled {
            Text(enabled ? "вкл" : "выкл").tfText(.meta).foregroundStyle(Color.tfSub)
        }
    }

    @MainActor
    private func setMechanism(_ mechanism: ServerInterventionsSnapshot.Mechanism, _ enabled: Bool) async {
        guard let key = mechanism.settingKey, savingId == nil else { return }
        savingId = mechanism.id
        defer { savingId = nil }
        do {
            try await APIClient().updateServerSetting(key: key, value: .bool(enabled))
            await load()
        } catch {
            self.error = "Не удалось переключить «" + mechanism.title + "»: " + error.localizedDescription
        }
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
