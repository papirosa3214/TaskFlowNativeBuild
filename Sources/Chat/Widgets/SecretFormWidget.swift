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
    @State private var confirmed = false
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
                    .background(Color.tfTile, in: RoundedRectangle(cornerRadius: TFRadius.lg))
                }
                if requiresConfirmation {
                    let consentLabel = "Сохранить в хранилище постоянно, заменив прежние значения при совпадении имён"
                    HStack(spacing: TFSpacing.md) {
                        Text(consentLabel)
                            .tfText(.body)
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                        TFToggle(isOn: $confirmed)
                            .accessibilityLabel(consentLabel)
                    }
                    .disabled(busy || blocked)
                }
                Button {
                    Task { await submit() }
                } label: {
                    Text(busy ? "Передаю…" : "Передать защищённо")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || endpoint == nil || !ready || blocked || !metadataReady || (requiresConfirmation && !confirmed))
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
        .onDisappear { values.removeAll(); confirmed = false }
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
                values.removeAll(); confirmed = false; failure = nil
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
        guard let endpoint, !requestID.isEmpty else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            let result = try await endpoint.submit(requestID, values, confirmed)
            values.removeAll()
            done = result.message
        } catch {
            values.removeAll()
            confirmed = false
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

/// Only request metadata is polled; entered values live inside the presented sheet.
struct SecretInputPill: View {
    let chatID: String
    let api: APIClient
    @State private var pending: [PendingSecretInput] = []
    @State private var opened: PendingSecretInput?
    var body: some View {
        Group {
            if let request = pending.first {
                Button { opened = request } label: {
                    Label("Защищённый ввод: " + request.title, systemImage: "lock.shield")
                }
                .buttonStyle(.bordered)
            }
        }
        .tfSheet(item: $opened, onDismiss: { Task { await refresh() } }) { request in
            SecretFormWidget(data: WidgetData(raw: [
                "secret_request_id": request.id, "title": request.title, "purpose": request.purpose,
                "fields": request.fields.map { ["id": $0.id, "label": $0.label] }
            ]))
            .padding()
            .environment(\.tfSecretInputEndpoint, SecretInputEndpoint(chatID: chatID,
                status: { try await api.secretInputStatus(chatID: chatID, requestID: $0) },
                retry: { try await api.retrySecretInput(chatID: chatID, requestID: $0) }
            ) { id, values, confirmed in
                try await api.submitSecretInput(chatID: chatID, requestID: id, values: values, confirmed: confirmed)
            })
        }
        .task(id: chatID) {
            while !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { break }
            }
        }
    }
    @MainActor private func refresh() async {
        do { pending = try await api.pendingSecretInputs(chatID: chatID) }
        catch { pending = [] }
    }
}
