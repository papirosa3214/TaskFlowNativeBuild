import SwiftUI

/// Вложения сохранённой строки внутри своего пузыря
/// (`ARCHITECTURE-v1.md` §4.6).
///
/// Это не второй рендерер: фото рисует существующий `ChatAttachmentImage`
/// (миниатюра из того же кэша), прочие файлы — существующий `ChatFileChip`.
/// Своего фона, рамки и лишних настроек вид не добавляет.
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

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            ForEach(visible) { attachment in
                ChatV1AttachmentPreview(attachment: attachment)
            }
        }
    }
}
