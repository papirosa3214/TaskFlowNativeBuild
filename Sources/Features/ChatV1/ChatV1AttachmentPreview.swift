import Observation
import QuickLook
import SwiftUI

/// Загрузка вложения по тапу: один путь и на одиночный предпросмотр, и на
/// ленту фото (`ARCHITECTURE-v1.md` §4.6).
///
/// Скачивание идёт существующим `APIClient.downloadAttachment(id:)` —
/// `AsyncImage` на auth-URL здесь нет. Состояние локально у владельца вида:
/// это не новое состояние экрана и не второй загрузчик.
@MainActor
@Observable
final class ChatV1AttachmentPeek {
    /// Готовый временный файл для системного предпросмотра.
    var previewURL: URL?
    /// Идёт скачивание: повторный тап его не запускает.
    private(set) var isLoading = false
    /// Своя беда открытия: не «сообщение не ушло».
    private(set) var failure: String?

    private let api = APIClient()

    /// Тап: скачивание только сейчас; повторный тап в пути игнорируется.
    func open(_ attachment: ApiChatAttachment) async {
        guard !isLoading else { return }
        failure = nil
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await api.downloadAttachment(id: attachment.id)
            previewURL = try Self.writeTemporary(data, fileName: attachment.fileName)
        } catch {
            failure = "Не удалось открыть файл"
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

/// Одно вложение сохранённой строки: вид и тап-открытие
/// (`ARCHITECTURE-v1.md` §4.6).
///
/// Загрузка — общий `ChatV1AttachmentPeek`; своя картинка — существующий
/// `ChatAttachmentImage` (миниатюра из того же кэша), файл — `ChatFileChip`.
/// Повторный тап, пока файл в пути, игнорируется. Ошибка создания или записи
/// временного файла показывается тем же сообщением с повтором.
struct ChatV1AttachmentPreview: View {
    let attachment: ApiChatAttachment

    @State private var peek = ChatV1AttachmentPeek()

    var body: some View {
        @Bindable var peek = peek
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Button { Task { await peek.open(attachment) } } label: {
                if attachment.isImage {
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
            .disabled(peek.isLoading)
            .overlay {
                if peek.isLoading { TFLoading(.inline) }
            }
            .accessibilityLabel("Открыть \(attachment.fileName)")

            if let failure = peek.failure {
                HStack(spacing: TFSpacing.sm) {
                    Text(failure)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfRed)
                    Button("Повторить") { Task { await peek.open(attachment) } }
                        .disabled(peek.isLoading)
                }
            }
        }
        // Системный предпросмотр: своего окна просмотра не заводим.
        .quickLookPreview($peek.previewURL)
    }
}
