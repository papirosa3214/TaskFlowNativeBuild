import SwiftUI

/// Лента фото одного сообщения: листание пальцем и точки-страницы
/// (`ARCHITECTURE-v1.md` §4.6).
///
/// Это не второй рендерер: страницы — существующий `ChatAttachmentImage`
/// (миниатюра из того же кэша), открытие — общий `ChatV1AttachmentPeek` и
/// системный предпросмотр. Своего загрузчика, своей картинки и своих размеров
/// у ленты нет: рамка — `ChatAttachmentPreviewLayout`, как у одиночного фото.
///
/// Лента показывается только для двух и больше фото; одно фото остаётся
/// одиночным предпросмотром с именем файла.
struct ChatV1ImageGallery: View {
    /// Фото в порядке серверной строки; сюда приходит не меньше двух.
    let images: [ApiChatAttachment]

    @State private var index: Int = 0
    @State private var peek = ChatV1AttachmentPeek()

    var body: some View {
        @Bindable var peek = peek
        TabView(selection: $index) {
            ForEach(Array(images.enumerated()), id: \.element.id) { offset, image in
                Button { Task { await peek.open(image) } } label: {
                    ChatAttachmentImage(
                        attachmentId: image.id,
                        fileName: image.fileName
                    )
                }
                .buttonStyle(.plain)
                .disabled(peek.isLoading)
                .tag(offset)
                .accessibilityLabel("Открыть фото \(offset + 1) из \(images.count)")
            }
        }
        .tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .always : .never))
        .indexViewStyle(.page(backgroundDisplayMode: .automatic))
        .frame(width: ChatAttachmentPreviewLayout.width,
               height: ChatAttachmentPreviewLayout.height)
        .overlay {
            if peek.isLoading { TFLoading(.inline) }
        }
        .quickLookPreview($peek.previewURL)
    }
}
