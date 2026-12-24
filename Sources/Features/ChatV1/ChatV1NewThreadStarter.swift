import SwiftUI

/// Начало обычного треда Помощника. Это только представление:
/// тот же композер, серверный выбор среды до первого сообщения.
struct ChatV1NewThreadStarter: View {
    let workspace: ChatWorkspaceChoice
    @State private var machines: [RemoteMachine] = []
    @State private var machineLoadFailed = false
    @State private var showsMachines = false
    @State private var selectingMachine = false
    private let api = APIClient()

    private var selectedMachine: RemoteMachine? {
        machines.first { $0.id == (workspace.environmentID ?? "server-110") && $0.revokedAt == nil }
    }
    private var machineTitle: String {
        workspace.environmentID == nil ? "Linux-ВМ" : selectedMachine?.имяДляЧеловека ?? workspace.environmentName
    }


    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: TFSpacing.xl) {
                VStack(spacing: TFSpacing.xs) {
                    Text(workspace.selected == nil ? "Что будем создавать?" : "Что будем создавать")
                        .tfTypeFont(size: 22, weight: .medium)
                        .foregroundStyle(Color.tfText)
                        .multilineTextAlignment(.center)

                    ChatWorkspaceMenu(choice: workspace) {
                        if workspace.selected != nil {
                            HStack(spacing: TFSpacing.xs) {
                                Text("в")
                                Text(workspace.title).underline()
                                    .lineLimit(1).truncationMode(.middle)
                                Text("?")
                            }
                            .tfTypeFont(size: 22, weight: .medium)
                            .foregroundStyle(Color.tfText)
                        } else {
                            Text("Выбрать рабочую папку").underline()
                                .tfTypeFont(size: 19, weight: .medium)
                                .foregroundStyle(Color.tfSub)
                        }
                    }
                    .frame(minHeight: 44)
                    .disabled(workspace.state == nil && workspace.errorText == nil)
                }

                Button { showsMachines = true } label: {
                    HStack(spacing: TFSpacing.sm) {
                        Image(systemName: "desktopcomputer")
                        Text("на " + machineTitle)
                        Image(systemName: "chevron.right") // design-system-guard: ignore — центральная ссылка, не строка списка
                            .tfTypeFont(size: TFIconSize.xs, weight: .semibold)
                        Circle()
                            .fill(selectedMachine.map { $0.online ? Color.tfGreen : Color.tfCoral } ?? Color.tfDim)
                            .frame(width: 6, height: 6)
                    }
                    .tfText(.body)
                    .foregroundStyle(Color.tfSub)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Машина: " + machineTitle + ", " + (selectedMachine.map { $0.online ? "на связи" : "нет связи" } ?? "статус неизвестен"))
                .accessibilityHint("Выбрать машину исполнения")
                .accessibilityIdentifier("chat.newThread.machine")
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: workspace.state != nil) { await loadMachines() }
        .tfSheet(isPresented: $showsMachines) {
            NavigationStack {
                List {
                    Section {
                        ForEach(machines.filter { $0.revokedAt == nil }) { machine in
                            let environment = workspace.remoteEnvironments.first { $0.id == machine.id }
                            let roots = environment?.roots ?? []
                            Button {
                                let id = machine.isLocalServer ? nil : machine.id
                                Task {
                                    selectingMachine = true
                                    defer { selectingMachine = false }
                                    if await workspace.selectEnvironment(id, root: roots.first) { showsMachines = false }
                                }
                            } label: {
                                HStack(spacing: TFSpacing.sm) {
                                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                        Text(machine.имяДляЧеловека).tfText(.body)
                                        Text(machine.isLocalServer ? "Сервер TaskFlow" : (roots.isEmpty ? "Исполнение пока недоступно" : "Рабочие папки Mac"))
                                            .tfText(.caption)
                                            .foregroundStyle(Color.tfSub)
                                    }
                                    Spacer()
                                    Image(systemName: machine.online ? "desktopcomputer" : "exclamationmark.triangle")
                                        .foregroundStyle(machine.online ? Color.tfGreen : Color.tfDim)
                                        .accessibilityLabel(machine.online ? "На связи" : "Нет связи")
                                    if machine.id == (workspace.environmentID ?? "server-110") {
                                        Image(systemName: "checkmark").foregroundStyle(Color.tfText)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(selectingMachine || !machine.isLocalServer && roots.isEmpty || workspace.environmentLocked)
                            .tfSettingsListRow(background: .clear)
                        }
                        if let error = workspace.errorText {
                            Text(error).tfText(.caption).foregroundStyle(Color.tfRed)
                        }
                        if machines.isEmpty {
                            Text(machineLoadFailed ? "Не удалось получить список машин" : "Список машин загружается")
                                .tfText(.body).foregroundStyle(Color.tfSub)
                            if machineLoadFailed {
                                Button("Повторить") { Task { await loadMachines() } }
                            }
                        }
                    } footer: {
                        Text("Машина закрепляется за тредом после первого сообщения. Навыки и память Помощника остаются на сервере.")
                            .tfText(.caption).foregroundStyle(Color.tfSub)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .tfScreenBackground()
                .navigationTitle("Машина")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Готово") { showsMachines = false }
                    }
                }
                .refreshable { await loadMachines() }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func loadMachines() async {
        do {
            let loaded: [RemoteMachine] = try await api.request(.get, "/machines")
            guard !Task.isCancelled else { return }
            machines = loaded
            machineLoadFailed = false
            await workspace.loadRemoteEnvironments()
        } catch {
            guard !Task.isCancelled else { return }
            machines = []
            machineLoadFailed = true
        }
    }
}
