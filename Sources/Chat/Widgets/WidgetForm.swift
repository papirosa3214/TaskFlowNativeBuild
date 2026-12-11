import SwiftUI

/// Что форме и кнопкам нужно от экрана чата: куда отправить собранный текст.
/// Вне переписки (превью, галерея) окружения нет — поля видны, отправка честно
/// недоступна.
struct FormEndpoint: Sendable {
    let chatID: String
    let send: @Sendable (String) async throws -> Void
}

private struct FormEndpointKey: EnvironmentKey {
    static let defaultValue: FormEndpoint? = nil
}

extension EnvironmentValues {
    var tfFormEndpoint: FormEndpoint? {
        get { self[FormEndpointKey.self] }
        set { self[FormEndpointKey.self] = newValue }
    }
}

// MARK: - Form

/// `form` — поля ввода и выбора с кнопкой (11.12.2026).
///
/// Значения остаются в сообщении: сервер не создаёт действий, ответ владельца
/// уходит обычным текстом в чат — так у формы нет прав шире, чем у обычной
/// реплики. Секреты сюда не просим: для них есть `secret_form`.
struct FormWidget: View {
    let data: WidgetData
    @Environment(\.tfFormEndpoint) private var endpoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var values: [String: String] = [:]
    @State private var busy = false
    @State private var sent = false
    @State private var failure: String?

    private struct Field: Identifiable {
        let id: String
        let label: String
        let kind: String
        let placeholder: String?
        let options: [String]
    }

    private var fields: [Field] {
        (data.raw["fields"] as? [[String: Any]] ?? []).compactMap { raw in
            guard let name = raw["name"] as? String, let label = raw["label"] as? String else { return nil }
            return Field(id: name, label: label,
                         kind: (raw["kind"] as? String) ?? "text",
                         placeholder: raw["placeholder"] as? String,
                         options: (raw["options"] as? [String]) ?? [])
        }
    }

    private var submitLabel: String { data.string("submit_label") ?? data.string("submitLabel") ?? "Отправить" }

    private var filled: Bool {
        fields.allSatisfy { !(values[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            if let title = data.string("title") {
                Text(title)
                    .tfChatText(.body, weight: .semibold)
                    .foregroundStyle(Color.tfChatText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(fields) { field in
                fieldView(field)
            }
            SubmitButton(label: submitLabel, done: sent, busy: busy, enabled: filled && endpoint != nil) {
                Task { await submit() }
            }
            if let failure {
                Text(failure)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfRed)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func fieldView(_ field: Field) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(field.label)
                .tfText(.caption)
                .foregroundStyle(Color.tfDim)
            switch field.kind {
            case "select":
                Picker(field.label, selection: Binding(
                    get: { values[field.id] ?? field.options.first ?? "" },
                    set: { values[field.id] = $0 }
                )) {
                    ForEach(field.options, id: \.self) { option in
                        Text(option).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .tint(Color.tfChatText)
            case "number":
                TextField(field.placeholder ?? "", text: Binding(
                    get: { values[field.id] ?? "" },
                    set: { values[field.id] = $0 }
                ))
                .keyboardType(.decimalPad)
                .tfChatField()
            default:
                TextField(field.placeholder ?? "", text: Binding(
                    get: { values[field.id] ?? "" },
                    set: { values[field.id] = $0 }
                ))
                .tfChatField()
            }
        }
        .disabled(sent || busy)
    }

    private func submit() async {
        guard let endpoint, !busy, !sent else { return }
        busy = true
        failure = nil
        defer { busy = false }
        let text = fields.map { field in
            let value = (values[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(field.label): \(value)"
        }.joined(separator: ", ")
        do {
            try await endpoint.send(text)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { sent = true }
        } catch {
            failure = "Не отправлено: \(error.localizedDescription)"
        }
    }
}

/// Кнопка отправки: пока идёт отправка — кольцо, после успеха — галочка.
/// Приём взят из `SubmitView` (SwiftUI-Animations, Apache-2.0): сжатие в круг
/// пружиной и галочка внутри; перспектива и вращающиеся орбиты оттуда не
/// переносились — в ленте они лишние.
struct SubmitButton: View {
    let label: String
    let done: Bool
    let busy: Bool
    let enabled: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: TFSpacing.xs) {
                if done {
                    Image(systemName: "checkmark")
                        .tfTypeFont(size: 15, weight: .semibold)
                } else if busy {
                    ProgressView().controlSize(.small)
                } else {
                    Text(label).tfChatText(.body, weight: .medium)
                }
            }
            .foregroundStyle(Color.tfChatText)
            .padding(.horizontal, TFSpacing.lg)
            .padding(.vertical, TFSpacing.sm)
            .background(Color.tfTile, in: Capsule())
            .scaleEffect(done ? 0.94 : 1)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || done || busy)
        .opacity(enabled || done ? 1 : 0.5)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: done)
    }
}

/// Поле ввода формы: та же плитка и радиус, что у полей интерфейса, но без
/// отдельного компонента — форма не тянет за собой экранные стили.
private struct ChatFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.tfChat(.body))
            .padding(.horizontal, TFSpacing.md)
            .padding(.vertical, TFSpacing.sm)
            .background(Color.tfTile, in: RoundedRectangle(cornerRadius: TFRadius.lg))
    }
}

private extension View {
    func tfChatField() -> some View { modifier(ChatFieldModifier()) }
}

// MARK: - Buttons

/// `buttons` — ряд кнопок-вариантов: нажатие отправляет подпись как ответ.
struct ButtonsWidget: View {
    let data: WidgetData
    @Environment(\.tfFormEndpoint) private var endpoint
    @State private var sent: String?
    @State private var failure: String?

    private var buttons: [(label: String, tone: String?)] {
        (data.raw["buttons"] as? [[String: Any]] ?? []).compactMap { raw in
            guard let label = raw["label"] as? String else { return nil }
            return (label, raw["tone"] as? String)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if let title = data.string("title") {
                Text(title)
                    .tfChatText(.body, weight: .semibold)
                    .foregroundStyle(Color.tfChatText)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: TFSpacing.xs) {
                    ForEach(Array(buttons.enumerated()), id: \.offset) { _, button in
                        Button {
                            Task { await send(button.label) }
                        } label: {
                            Text(button.label)
                                .tfChatText(.caption, weight: sent == button.label ? .semibold : .regular)
                                .foregroundStyle(Color.tfChatText)
                                .padding(.horizontal, TFSpacing.md)
                                .padding(.vertical, TFSpacing.xs)
                                .background(Color.tfTile, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(endpoint == nil || sent != nil)
                    }
                }
            }
            if let failure {
                Text(failure).tfText(.caption).foregroundStyle(Color.tfRed)
            }
        }
    }

    private func send(_ label: String) async {
        guard let endpoint, sent == nil else { return }
        do {
            try await endpoint.send(label)
            sent = label
        } catch {
            failure = "Не отправлено: \(error.localizedDescription)"
        }
    }
}
