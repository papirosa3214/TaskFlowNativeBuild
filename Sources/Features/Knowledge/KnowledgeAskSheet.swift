import SwiftUI

/// «Спросить базу»: выбор источников, вопрос, ответ модели и источники.
///
/// Шторка системная: раскрывается и закрывается свайпом, кнопок «Готово» и
/// «Закрыть» внизу нет (правило владельца 05.11.2026).
public struct KnowledgeAskSheet: View {
    @State private var viewModel: KnowledgeAskViewModel
    @FocusState private var isQuestionFocused: Bool
    @State private var openedDocument: KnowledgeDocumentRef?
    @State private var openedNoteID: String?

    public init(datasets: [ApiKnowledgeDataset], preselecting: String?, initialQuestion: String = "") {
        _viewModel = State(
            initialValue: KnowledgeAskViewModel(
                datasets: datasets, preselecting: preselecting, question: initialQuestion
            )
        )
    }

    public var body: some View {
        NavigationStack {
            List {
                datasetSection
                Section { questionField }
                if viewModel.errorMessage != nil {
                    Section { TFErrorBanner(viewModel.errorMessage, variant: .block) }
                }
                if let answer = viewModel.answer {
                    answerSections(answer)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(TFSpacing.sm)
            .tfScreenBackground()
            .tint(Color.tfText)
            .navigationTitle("Спросить базу")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $openedNoteID) { id in
                NoteEditorScreen(noteID: id)
            }
            .tfSheet(item: $openedDocument) { KnowledgeDocumentReader(ref: $0) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await viewModel.ask() }
                    } label: {
                        if viewModel.isAsking {
                            TFLoading(.inline)
                        } else {
                            Text("Спросить")
                                .foregroundStyle(Color.tfText)
                        }
                    }
                    .disabled(!viewModel.canAsk)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    private var datasetSection: some View {
        Section {
            ForEach(viewModel.datasets) { dataset in
                let selected = viewModel.selectedDatasetIds.contains(dataset.id)
                Button {
                    viewModel.toggle(dataset)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Color.tfText : Color.tfDim)
                            .accessibilityHidden(true)
                        Text(dataset.name)
                            .tfText(.body)
                            .foregroundStyle(Color.tfText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        } header: {
            Text("Где искать")
                .tfText(.action)
                .foregroundStyle(Color.tfSub)
        } footer: {
            if let hint = viewModel.hintText {
                Text(hint).tfText(.action).foregroundStyle(Color.tfSub)
            }
        }
    }

    private var questionField: some View {
        HStack(spacing: TFSpacing.sm) {
            TextField("Что нужно найти?", text: $viewModel.question, axis: .vertical)
                .lineLimit(1...4)
                .focused($isQuestionFocused)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.search)
                .onSubmit { Task { await viewModel.ask() } }
        }
    }

    @ViewBuilder
    private func answerSections(_ answer: KnowledgeAnswer) -> some View {
        if let text = answer.answer, !text.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text(text)
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                    if let model = answer.model {
                        Text(model)
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                    }
                }
            }
        } else if let hint = answer.hint {
            Section {
                Text(hint).tfText(.action).foregroundStyle(Color.tfSub)
            }
        }

        if answer.chunks.isEmpty {
            Section {
                Text("В выбранных датасетах ничего не нашлось.")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
            }
        } else {
            Section {
                ForEach(Array(answer.chunks.enumerated()), id: \.element.id) { index, chunk in
                    Button { open(chunk) } label: {
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        Text("\(index + 1). \(chunk.title ?? chunk.documentName)")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                        Text(sourceLabel(chunk)).tfText(.caption).foregroundStyle(Color.tfSub)
                        Text(chunk.text)
                            .tfText(.body)
                            .foregroundStyle(Color.tfText)
                            .lineLimit(8)
                    }
                    }
                    .buttonStyle(.plain)
                    .disabled(KnowledgeDocumentDestination.resolve(
                        noteId: chunk.docId, documentId: chunk.ragflowId, datasetId: chunk.datasetId
                    ) == nil)
                }
            } header: {
                Text("Источники")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
            }
        }
    }
    private func sourceLabel(_ chunk: ApiKnowledgeChunk) -> String {
        let dataset = viewModel.datasets.first { $0.id == chunk.datasetId }?.name ?? "AgentMemory"
        return chunk.docId == nil ? dataset : "Дневник · " + dataset
    }

    private func open(_ chunk: ApiKnowledgeChunk) {
        switch KnowledgeDocumentDestination.resolve(noteId: chunk.docId, documentId: chunk.ragflowId, datasetId: chunk.datasetId) {
        case .note(let id): openedNoteID = id
        case .indexed(let id, let datasetId):
            openedDocument = KnowledgeDocumentRef(id: id, title: chunk.title ?? chunk.documentName, datasetId: datasetId, filename: chunk.documentName)
        case nil: break
        }
    }

}
