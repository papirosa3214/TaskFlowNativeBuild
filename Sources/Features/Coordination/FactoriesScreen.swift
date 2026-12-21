import SwiftUI

struct FactoriesScreen: View {
    private struct GraphTarget: Identifiable { let id: String; var version: Int? = nil }

    private let api = APIClient()
    @State private var graphs: [ApiFactoryTemplateSummary] = []
    @State private var selected: GraphTarget?
    @State private var showCreate = false
    @State private var createdGraph: GraphTarget?
    @State private var isLoading = true
    @State private var loadFailed = false

    var body: some View {
        List {
            if isLoading && graphs.isEmpty {
                TFLoading(.block)
            } else if loadFailed && graphs.isEmpty {
                Button("Не удалось загрузить графы. Повторить") {
                    Task { await load() }
                }
            } else if graphs.isEmpty {
                Text("Графов пока нет")
                    .tfText(.body)
                    .foregroundStyle(Color.tfSub)
            } else {
                ForEach(graphs) { graph in
                    Button { selected = GraphTarget(id: graph.slug) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(graph.name)
                                .tfText(.listTitle)
                                .foregroundStyle(Color.tfText)
                                .lineLimit(2)
                            if let description = graph.description, !description.isEmpty {
                                Text(description)
                                    .tfText(.meta)
                                    .foregroundStyle(Color.tfSub)
                                    .lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .modifier(TFDirectoryCardAppearance())
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("factories.openGraph.\(graph.slug)")
                }
            }
        }
        .listStyle(.plain)
        .tfScreenBackground()
        .navigationTitle("Фабрики")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Создать граф", systemImage: "plus") { showCreate = true }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .tfSheet(isPresented: $showCreate, onDismiss: openCreatedGraph) {
            FactoryGraphInfoSheet(title: "Новый граф", name: "", description: "") { name, description in
                do {
                    let graph = try await FactoryWorkflowModel.createGraph(name: name, description: description)
                    createdGraph = GraphTarget(id: graph.slug, version: graph.version)
                    return nil
                } catch { return error.localizedDescription }
            }
        }
        .fullScreenCover(item: $selected, onDismiss: { Task { await load() } }) { graph in
            TaskWorkflowFullScreen(graphSlug: graph.id, graphVersion: graph.version)
        }
    }

    private func openCreatedGraph() {
        guard let graph = createdGraph else { return }
        createdGraph = nil
        selected = graph
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            graphs = try await api.factoryTemplates().filter(FactoryGraphCatalog.isPersonalGraph).latestBySlug
            loadFailed = false
        } catch {
            if !Task.isCancelled { loadFailed = true }
        }
    }
}

struct FactoryGraphInfoSheet: View {
    let title: String
    let save: (String, String) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var description: String
    @State private var failure: String?
    @State private var saving = false

    init(title: String, name: String, description: String, save: @escaping (String, String) async -> String?) {
        self.title = title
        self.save = save
        _name = State(initialValue: name)
        _description = State(initialValue: description)
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Название", text: $name)
                TextField("Описание", text: $description, axis: .vertical)
                if let failure { Text(failure).foregroundStyle(Color.tfRed) }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        saving = true
                        Task {
                            failure = await save(cleanName, description.trimmingCharacters(in: .whitespacesAndNewlines))
                            saving = false
                            if failure == nil { dismiss() }
                        }
                    }
                    .disabled(cleanName.isEmpty || saving)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }
}
