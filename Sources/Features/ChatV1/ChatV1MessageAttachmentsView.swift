import SwiftUI

/// Вложения сохранённой строки внутри своего пузыря
/// (`ARCHITECTURE-v1.md` §4.6).
///
/// Это не второй рендерер: фото рисует существующий `ChatAttachmentImage`
/// (миниатюра из того же кэша), прочие файлы — существующий `ChatFileChip`.
/// Своего фона, рамки и лишних настроек вид не добавляет.
///
/// Одно фото — одиночный предпросмотр `ChatV1AttachmentPreview` (с именем
/// файла). Два и больше — лента `ChatV1ImageGallery`: листание пальцем и
/// точки-страницы, без подписи под каждой картинкой. Файлы не-фото идут
/// ниже в порядке серверной строки.
///
/// Голос пока не становится обычным файлом: отбор — существующий признак
/// `ApiChatAttachment.isVoiceRecording` (`audio/*` или `.m4a`). Голосовой
/// пузырь — отдельный шаг, здесь такие вложения не рисуются.
struct ChatV1MessageAttachmentsView: View {
    /// Вложения в порядке серверной строки.
    let attachments: [ApiChatAttachment]

    /// Обычные вложения — всё, что не голосовое.
    private var visible: [ApiChatAttachment] {
        attachments.filter { !$0.isVoiceRecording }
    }

    /// Фото ленты и одиночного предпросмотра.
    private var images: [ApiChatAttachment] {
        visible.filter(\.isImage)
    }

    /// Остальные файлы — чипами.
    private var files: [ApiChatAttachment] {
        visible.filter { !$0.isImage }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if images.count == 1, let image = images.first {
                ChatV1AttachmentPreview(attachment: image)
            } else if images.count > 1 {
                ChatV1ImageGallery(images: images)
            }
            ForEach(files) { attachment in
                ChatV1AttachmentPreview(attachment: attachment)
            }
        }
    }
}
