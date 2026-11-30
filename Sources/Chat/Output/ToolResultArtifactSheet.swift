import SwiftUI

/// Что открыть в шторке полного вывода: идентификатор артефакта — он же
/// идентификатор шторки.
struct ToolResultArtifactRequest: Identifiable {
    let id: String
}

/// Шторка «Полный вывод» (MAK-160, владелец 30.11.2026).
///
/// Когда вывод инструмента больше серверного предела, в ленту приходит
/// сводка, а полный текст лежит на сервере артефактом. Раньше владелец видел
/// этот текст глазами в шторке шага; теперь он открывается здесь — кусками,
/// потому что целиком вывод бывает на сотни килобайт.
///
/// Чтение постраничное: первый кусок при открытии, дальше «Показать ещё»
/// дописывает следующий. Смещения приходят от сервера (`next_offset`), сам
/// клиент их не считает: серверные символы и `String.count` в Swift — не одно
/// и то же.
struct ToolResultArtifactSheet: View {
    private let artifactID: String
    private let api = APIClient()
    @Environment(\.dismiss) private var dismiss
    @State private var reader: ToolResultArtifactText
    @State private var isLoading = false
    @State private var failure: String?

    init(artifactID: String) {
        self.artifactID = artifactID
        _reader = State(initialValue: ToolResultArtifactText(id: artifactID))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.md) {
                    if let failure {
                        // Причина отказа — текстом, а не кодом ответа: «404»
                        // владельцу ничего не говорит (срок хранения 7 дней).
                        Text(failure)
                            .tfChatText(.meta)
                            .foregroundStyle(Color.tfSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("artifact.failure")
                    }
                    if !reader.text.isEmpty {
                        Text(reader.text)
                            .font(.tfChat(.mono, design: .monospaced))
                            .foregroundStyle(Color.tfText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(TFSpacing.sm)
                            .background(Color.tfCard, in: RoundedRectangle(cornerRadius: TFRadius.md))
                            .accessibilityIdentifier("artifact.text")
                    }
                    if let range = reader.loadedRange {
                        Text("символы \(range.lowerBound.formatted())–\(range.upperBound.formatted()) из \(reader.totalChars.formatted())")
                            .tfChatText(.meta)
                            .foregroundStyle(Color.tfSub)
                            .accessibilityIdentifier("artifact.progress")
                    }
                    // «Показать ещё» — только пока сервер говорит, что текст
                    // не кончился (`next_offset` не `null`); после отказа
                    // кнопка остаётся и работает повтором.
                    if !reader.isComplete {
                        TFButton(isLoading ? "Загружаем…" : "Показать ещё",
                                 icon: "arrow.down",
                                 variant: .secondary,
                                 isEnabled: !isLoading) {
                            Task { await loadNext() }
                        }
                        .accessibilityIdentifier("artifact.more")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.vertical, TFSpacing.md)
            }
            .tfNativeHeader("Полный вывод", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            // Один запрос при открытии: `next_offset` есть только у
            // непрочитанного, поэтому повторный показ шторки не ходит в сеть.
            .task {
                if reader.text.isEmpty, failure == nil { await loadNext() }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func loadNext() async {
        guard !isLoading, let offset = reader.nextOffset else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let chunk = try await api.toolResult(id: artifactID, offset: offset)
            // Не продолжение — значит ответ не тот, что ждали: смещение не
            // двигаем, иначе кусок лёг бы дважды.
            if reader.append(chunk) { failure = nil }
        } catch {
            failure = Self.message(for: error)
        }
    }

    /// Понятное объяснение вместо кода ошибки.
    static func message(for error: Error) -> String {
        guard let apiError = error as? APIError else { return error.localizedDescription }
        switch apiError {
        case .notFound:
            return "Артефакт не найден или срок хранения истёк"
        case .forbidden:
            return "Полный вывод доступен только владельцу"
        case .server(let status, _) where status == 404:
            return "Артефакт не найден или срок хранения истёк"
        case .server(let status, _) where status == 410:
            return "Срок хранения полного вывода истёк"
        default:
            return apiError.localizedDescription
        }
    }
}
