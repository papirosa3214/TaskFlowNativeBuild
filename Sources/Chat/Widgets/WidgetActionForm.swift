import SwiftUI

/// ActionForm — серверное действие подключённого приложения (11.12.2026).
///
/// В блоке только `action_id`: поля, подписи, кнопки и разрешённые операции
/// приходят с сервера по этому id. Поэтому роль не может нарисовать действие,
/// которого нет, а клиент не хранит ни копии полей, ни прав на исполнение.
/// Нажатия исполняет сервер (`/integration-actions/:id/execute`), форма только
/// показывает, что сервер вернул.
struct ActionFormWidget: View {
    let data: WidgetData
    @Environment(\.tfActionFormEndpoint) private var endpoint

    @State private var action: ActionFormState?
    @State private var values: [String: String] = [:]
    @State private var busy: String?
    @State private var failure: String?
    @State private var done: String?

    private var id: String { data.string("action_id") ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            if let action {
                HStack(alignment: .firstTextBaseline) {
                    Text(action.title)
                        .tfChatText(.body, weight: .semibold)
                        .foregroundStyle(Color.tfChatText)
                    Spacer(minLength: TFSpacing.sm)
                    Text(action.statusText)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfDim)
                }
                ForEach(action.fields) { field in
                    fieldView(field)
                }
                if !action.note.isEmpty {
                    Text(action.note)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                operations(action)
            } else if let failure {
                WidgetEmptyNote(text: failure)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: id) { await load() }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func fieldView(_ field: ActionFormField) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(field.label)
                .tfText(.caption)
                .foregroundStyle(Color.tfDim)
            if field.multiline {
                TextEditor(text: binding(field.key))
                    .tfChatText(.body)
                    .frame(minHeight: 88)
                    .scrollContentBackground(.hidden)
                    .padding(TFSpacing.sm)
                    .background(Color.tfTile, in: RoundedRectangle(cornerRadius: TFRadius.lg))
                    .disabled(busy != nil || action?.canEdit != true)
            } else {
                TextField("", text: binding(field.key))
                    .tfChatText(.body)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(TFSpacing.md)
                    .background(Color.tfTile, in: RoundedRectangle(cornerRadius: TFRadius.lg))
                    .disabled(busy != nil || action?.canEdit != true)
            }
        }
    }

    private func operations(_ action: ActionFormState) -> some View {
        HStack(spacing: TFSpacing.sm) {
            ForEach(action.operations) { operation in
                Button {
                    Task { await run(operation, action: action) }
                } label: {
                    Text(busy == operation.id ? "Минуту…" : operation.label)
                        .tfChatText(.body, weight: .semibold)
                        .padding(.horizontal, TFSpacing.md)
                        .padding(.vertical, TFSpacing.sm)
                        .background(Color.tfTile, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busy != nil)
            }
            if let done {
                Label(done, systemImage: "checkmark")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfGreen)
            }
            Spacer(minLength: 0)
        }
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
    }

    @MainActor
    private func load() async {
        guard let endpoint, !id.isEmpty else { failure = "Действие доступно только в переписке"; return }
        do {
            let state = try await endpoint.load(id)
            action = state
            values = Dictionary(uniqueKeysWithValues: state.fields.map { ($0.key, $0.value) })
            failure = nil
        } catch {
            failure = "Действие недоступно: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func run(_ operation: ActionFormOperation, action: ActionFormState) async {
        guard let endpoint else { return }
        busy = operation.id
        done = nil
        failure = nil
        defer { busy = nil }
        do {
            let state = try await endpoint.execute(id, UUID().uuidString, operation.id, action.revision,
                                                   operation.id == "save" ? values : nil)
            self.action = state
            values = Dictionary(uniqueKeysWithValues: state.fields.map { ($0.key, $0.value) })
            if state.error == nil { done = state.statusText } else { failure = state.note }
        } catch {
            failure = "Не выполнено: \(error.localizedDescription)"
        }
    }
}

/// Что виджету нужно от экрана чата: чтение состояния и исполнение.
struct ActionFormEndpoint: Sendable {
    let load: @Sendable (String) async throws -> ActionFormState
    let execute: @Sendable (String, String, String, Int, [String: String]?) async throws -> ActionFormState
}

struct ActionFormState: Sendable, Equatable {
    let title: String
    let statusText: String
    let note: String
    let revision: Int
    let fields: [ActionFormField]
    let operations: [ActionFormOperation]
    let canEdit: Bool
    /// nil — сервер вернул состояние без отказа; иначе код отказа.
    let error: String?
}

struct ActionFormField: Sendable, Equatable, Identifiable {
    let key: String
    let label: String
    let value: String
    let multiline: Bool
    var id: String { key }
}

struct ActionFormOperation: Sendable, Equatable, Identifiable {
    let id: String
    let label: String
}

private struct ActionFormEndpointKey: EnvironmentKey {
    static let defaultValue: ActionFormEndpoint? = nil
}

extension EnvironmentValues {
    /// nil — блок вне чата (превью, галерея): действия не грузятся.
    var tfActionFormEndpoint: ActionFormEndpoint? {
        get { self[ActionFormEndpointKey.self] }
        set { self[ActionFormEndpointKey.self] = newValue }
    }
}
