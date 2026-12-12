import OpenUI
import SwiftUI

/// Offline ready snapshots; expressions and interactive previews are evaluated by the server.
struct OpenUIGalleryScreen: View {
    @State private var examples: [OpenUIGalleryExample] = []
    @State private var query = ""
    @State private var failure: String?
    var body: some View {
        List {
            if let failure { Text(failure).foregroundStyle(Color.tfSub) }
            ForEach(libraries, id: \.self) { library in
                Section(library) {
                    ForEach(examples.filter { $0.library == library && (query.isEmpty || $0.component.localizedCaseInsensitiveContains(query)) }) { example in
                        NavigationLink(example.title) { OpenUIGalleryDetail(example: example) }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Найти компонент")
        .navigationTitle("OpenUI")
        .task {
            guard examples.isEmpty else { return }
            do {
                guard let url = Bundle.main.url(forResource: "gallery", withExtension: "json", subdirectory: "OpenUI") else { throw CocoaError(.fileNoSuchFile) }
                examples = try JSONDecoder().decode([OpenUIGalleryExample].self, from: Data(contentsOf: url))
            } catch { failure = "Галерея не загружена: \(error.localizedDescription)" }
        }
    }
    private var libraries: [String] { Array(Set(examples.map(\.library))).sorted() }
}

private struct OpenUIGalleryExample: Decodable, Identifiable {
    let id: String
    let library: String
    let component: String
    let title: String
    let program: String
    let widget: JSONValue
    var snapshot: String { String(data: (try? JSONEncoder().encode(widget)) ?? Data(), encoding: .utf8) ?? "{}" }
}

private struct OpenUIGalleryDetail: View {
    let example: OpenUIGalleryExample
    @State private var interactive = false
    @State private var generation = 0
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.lg) {
                Toggle("Интерактивный пример", isOn: $interactive) // design-system-guard: ignore — чистый системный Toggle по правилу владельца
                Text(interactive ? "Изменения вычисляет сервер. Пример не создаёт сообщений и не вызывает модель." : "Сохранённый пример доступен без сети.")
                    .tfText(.caption).foregroundStyle(Color.tfSub)
                OpenUIWidgetHost(json: example.snapshot, source: interactive ? .preview(library: example.library, program: example.program) : .staticExample)
                    .id("\(interactive)-\(generation)")
                Button("Сбросить пример") { generation += 1 }
                if example.library == "intelligent", ["Title", "Text", "Table"].contains(example.component) {
                    DisclosureGroup("Предпросмотр в SDK OpenUI") {
                        OpenUIView(example.program, isStreaming: false)
                            .openUILibrary(TaskFlowOpenUI.library)
                    }
                }
                DisclosureGroup("Исходный OpenUI") {
                    Text(example.program).font(.tfChat(.mono)).textSelection(.enabled)
                }
            }
            .padding()
        }
        .navigationTitle(example.title)
    }
}
