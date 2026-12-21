import SwiftUI

/// Выбор задачи для существующего редактора графа. Сам выбор ничего не запускает.
struct FactoriesScreen: View {
    var projectID: String? = nil

    private struct GraphTarget: Identifiable {
        let id: String
    }

    private let api = APIClient()
    @State private var tasks: [ApiTask] = []
    @State private var selected: GraphTarget?
    @State private var isLoading = true
    @State private var loadFailed = false

    var body: some View {
        List {
            if isLoading && tasks.isEmpty {
                TFLoading(.block)
            } else if loadFailed && tasks.isEmpty {
                Button("Не удалось загрузить задачи. Повторить") {
                    Task { await load() }
                }
            } else if tasks.isEmpty {
                Text("Нет задач для рабочего процесса")
                    .tfText(.body)
                    .foregroundStyle(Color.tfSub)
            } else {
                Section("Выбрать задачу") {
                    ForEach(tasks) { task in
                        Button {
                            selected = GraphTarget(id: task.id)
                        } label: {
                            Label(task.title, systemImage: "point.3.connected.trianglepath.dotted")
                        }
                        .accessibilityIdentifier("factories.openGraph.\(task.id)")
                    }
                }
            }
        }
        .navigationTitle("Фабрики")
        .task { await load() }
        .refreshable { await load() }
        .fullScreenCover(item: $selected) { target in
            TaskWorkflowFullScreen(taskID: target.id)
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let available = try await api.tasks(includeChildren: true, service: true)
            tasks = available.filter { projectID == nil || $0.projectId == projectID }
            loadFailed = false
        } catch {
            if !Task.isCancelled { loadFailed = true }
        }
    }
}
