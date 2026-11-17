import QuickLook
import SwiftUI

/// Одно вложение сохранённой строки: вид и тап-открытие
/// (`ARCHITECTURE-v1.md` §4.6).
///
/// Загрузка начинается только по тапу и идёт существующим
/// `APIClient.downloadAttachment(id:)` — `AsyncImage` на auth-URL здесь нет.
/// Состояние загрузки, ошибка и предпросмотр живут локально: это не новые
/// функции экрана и не второй загрузчик.
///
/// Повторный тап, пока файл в пути, игнорируется. Имя файла превращается в
/// путь только последним компонентом (`lastPathComponent`). Ошибка создания
/// или записи временного файла показывается тем же сообщением с повтором.
struct ChatV1AttachmentPreview: View {
    let attachment: ApiChatAttachment

    @State private var previewURL: URL?
    @State private var isLoading = false
    @State private var failure: String?

    private let api = APIClient()

    private var isImage: Bool {
        attachment.mime?.hasPrefix("image/") == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Button { open() } label: {
                if isImage {
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        ChatAttachmentImage(
                            attachmentId: attachment.id,
                            fileName: attachment.fileName
                        )
                        Text(attachment.fileName)
                            .tfText(.caption)
                            .foregroundStyle(Color.tfSub)
                            .lineLimit(1)
                    }
                } else {
                    ChatFileChip(fileName: attachment.fileName)
                }
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .overlay {
                if isLoading { TFLoading(.inline) }
            }
            .accessibilityLabel("Открыть \(attachment.fileName)")

            if let failure {
                HStack(spacing: TFSpacing.sm) {
                    Text(failure)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfRed)
                    Button("Повторить") { open() }
                        .disabled(isLoading)
                }
            }
        }
        // Системный предпросмотр: своего окна просмотра не заводим.
        .quickLookPreview($previewURL)
    }

    /// Тап: скачивание только сейчас; повторный тап в пути не запускает
    /// вторую загрузку.
    private func open() {
        guard !isLoading else { return }
        failure = nil
        isLoading = true
        Task { @MainActor in
            defer { isLoading = false }
            do {
                let data = try await api.downloadAttachment(id: attachment.id)
                previewURL = try Self.writeTemporary(data, fileName: attachment.fileName)
            } catch {
                failure = "Не удалось открыть файл"
            }
        }
    }

    /// Временный файл для QuickLook. Имя — только последний компонент пути;
    /// пустое имя становится `attachment`.
    private static func writeTemporary(_ data: Data, fileName: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("taskflow-chat-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safeName = URL(fileURLWithPath: fileName).lastPathComponent
        let url = directory.appendingPathComponent(safeName.isEmpty ? "attachment" : safeName)
        try data.write(to: url, options: .atomic)
        return url
    }
}
