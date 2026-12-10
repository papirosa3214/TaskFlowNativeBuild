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

    @State private var value = ""
    @State private var busy = false
    @State private var done: String?
    @State private var failure: String?

    private var requestID: String { data.string("secret_request_id") ?? "" }
    private var title: String { data.string("title") ?? "Секрет" }
    private var fieldLabel: String { data.string("field_label") ?? "Значение" }
    private var purpose: String? { data.string("purpose") }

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
                SecureField(fieldLabel, text: $value, prompt: Text(fieldLabel).foregroundStyle(Color.tfDim))
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .disabled(busy || endpoint == nil)
                    .padding(TFSpacing.md)
                    .background(Color.tfTile, in: RoundedRectangle(cornerRadius: TFRadius.lg))
                Button {
                    Task { await submit() }
                } label: {
                    Text(busy ? "Передаю…" : "Передать защищённо")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || endpoint == nil || value.isEmpty)
                Text("Значение не попадает в сообщения, модель и журналы. Ввод одноразовый и действует только в этом чате.")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                if endpoint == nil {
                    // Вне переписки отправлять некуда — не делаем вид, что можно.
                    Text("Открывайте эту форму в чате: здесь отправка недоступна.")
                        .tfText(.caption)
                        .foregroundStyle(Color.tfRed)
                }
                if let failure {
                    Text(failure)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfRed)
                }
            }
        }
    }

    private func submit() async {
        guard let endpoint, !requestID.isEmpty else { return }
        busy = true
        failure = nil
        defer { busy = false }
        do {
            let result = try await endpoint.submit(requestID, value)
            value = ""
            done = result.message
        } catch {
            value = ""
            failure = error.localizedDescription
        }
    }
}

/// Что виджету нужно от экрана чата: куда отправлять и как.
struct SecretInputEndpoint: Sendable {
    let chatID: String
    let submit: @Sendable (String, String) async throws -> SecretInputResult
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
