import SwiftUI

/// Одноразовый секретный ввод в ленте чата (10.12.2026).
///
/// Виджет `secret_form` — только конверт: идентификатор запроса и подписи.
/// Значения секрета в сообщении, в истории и в базе нет. Владелец вводит его в
/// защищённое поле, и телефон отправляет значение на отдельный маршрут
/// (`POST /api/chats/:chatId/secret-inputs/:id/submit`), который передаёт его
/// защищённому обработчику. После успеха поле блокируется: запрос одноразовый,
/// повтор сервер всё равно отклонит.
///
/// Адрес маршрута виджет не знает: `chatID` и отправку даёт экран чата через
/// окружение `tfSecretInputEndpoint`. Вне переписки (превью, галерея) значения
/// нет — поле показано, но неактивно и честно об этом говорит.
struct SecretFormWidget: View {
    let data: WidgetData
    @Environment(\.tfSecretInputEndpoint) private var endpoint

    @State private var values: [String: String] = [:]
    @State private var busy = false
    @State private var done: String?
    @State private var failure: String?

    @State private var replacementID: String?
    @State private var canRetry = false
    @State private var blocked = false
    @State private var requiresConfirmation = false
    @State private var metadataReady = false
    private var requestID: String { replacementID ?? data.string("secret_request_id") ?? "" }
    private var title: String { data.string("title") ?? "Секрет" }
    private var fieldLabel: String { data.string("field_label") ?? "Значение" }
    private var purpose: String? { data.string("purpose") }

    private var fields: [(id: String, label: String)] {
        guard let rows = data.raw["fields"] as? [[String: Any]], !rows.isEmpty else {
            return [("value", fieldLabel)]
        }
        return rows.compactMap { row in
            guard let id = row["id"] as? String, let label = row["label"] as? String else { return nil }
            return (id, label)
        }
    }
    private var ready: Bool { !fields.isEmpty && fields.allSatisfy { !(values[$0.id] ?? "").isEmpty } }
    var body: some View {
        WidgetCard(title: title) {
            if let purpose, !purpose.isEmpty {
                Text(purpose)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            }
            if let done {
                Label(done, systemImage: "checkmark.shield")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            } else {
                ForEach(fields, id: \.id) { field in
                SecureField(field.label, text: Binding(get: { values[field.id] ?? "" }, set: { values[field.id] = $0 }))
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(busy || endpoint == nil || blocked || !metadataReady)
                    .padding(TFSpacing.md)
                    .background {
                        RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .overlay {
                                LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.02)],
                                               startPoint: .top, endPoint: .bottom)
                                    .clipShape(RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                            }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: TFRadius.lg)
                            .stroke(Color.white.opacity(0.22), lineWidth: 1)
                    }
                }
                if requiresConfirmation {
                    Text("Сохранение постоянное. Если ключ с таким именем уже есть, он будет заменён.")
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                }
                // Кнопка — та же стеклянная, что у формы вопроса: не системная
                // синяя borderedProminent (владелец 18.12.2026).
                TFButton(busy ? "Передаю…" : (requiresConfirmation ? "Сохранить в хранилище" : "Передать защищённо"),
                         variant: .glass,
                         isEnabled: !(busy || endpoint == nil || !ready || blocked || !metadataReady)) {
                    Task { await submit() }
                }
                Text("Значение не попадает в сообщения, модель и журналы. Ввод одноразовый и действует только в этом чате.")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                if endpoint == nil {
                    // Вне переписки отправлять некуда — не делаем вид, что можно.
                    Text("Открывайте эту форму в чате: здесь отправка недоступна.")
                        .tfText(.caption)
                        .foregroundStyle(Color.tfRed)
                }
                if blocked {
                    Button(canRetry ? "Ввести заново" : "Проверить исход операции") {
                        Task { await recover(startFresh: canRetry) }
                    }.disabled(busy)
                }
                if let failure {
                    Text(failure)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfRed)
                }
            }
        }
        .onDisappear { values.removeAll() }
        .task(id: requestID) { await recover(startFresh: false) }
    }

    @MainActor private func recover(startFresh: Bool) async {
        guard let endpoint else { return }
        busy = true
        defer { busy = false }
        do {
            let status: SecretInputStatus
            if startFresh { status = try await endpoint.retry(requestID) }
            else { status = try await endpoint.status(requestID) }
            requiresConfirmation = status.requires_save_confirmation
            metadataReady = true
            canRetry = status.can_retry
            if startFresh {
                values.removeAll(); failure = nil
                blocked = false; replacementID = status.id
            } else if status.state == "used" {
                values.removeAll(); done = "Действие подтверждено сервером."
            } else {
                blocked = status.state != "pending"
                if blocked { failure = canRetry ? "Ввод отклонён. Можно создать новый пустой запрос." : "Исход не подтверждён: повторная передача запрещена." }
            }
        } catch {
            metadataReady = false; blocked = true; canRetry = false
            failure = "Не удалось проверить состояние. Значения повторно не отправлены."
        }
    }

    private func submit() async {
        guard let endpoint, !requestID.isEmpty, metadataReady, ready, !busy, !blocked else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            // Это нажатие явно подписано как постоянное сохранение, если оно требуется серверу.
            let result = try await endpoint.submit(requestID, values, requiresConfirmation)
            values.removeAll()
            done = result.message
        } catch {
            values.removeAll()
            blocked = true
            failure = "Передача не подтверждена. Проверяю состояние без повторной отправки."
            await recover(startFresh: false)
        }
    }
}

/// Что виджету нужно от экрана чата: куда отправлять и как.
struct SecretInputEndpoint: Sendable {
    let chatID: String
    let status: @Sendable (String) async throws -> SecretInputStatus
    let retry: @Sendable (String) async throws -> SecretInputStatus
    let submit: @Sendable (String, [String: String], Bool) async throws -> SecretInputResult
}

struct SecretInputResult: Sendable, Equatable {
    let message: String
}

private struct SecretInputEndpointKey: EnvironmentKey {
    static let defaultValue: SecretInputEndpoint? = nil
}

extension EnvironmentValues {
    /// nil — форма вне чата (превью, галерея виджетов): отправка недоступна.
    var tfSecretInputEndpoint: SecretInputEndpoint? {
        get { self[SecretInputEndpointKey.self] }
        set { self[SecretInputEndpointKey.self] = newValue }
    }
}
