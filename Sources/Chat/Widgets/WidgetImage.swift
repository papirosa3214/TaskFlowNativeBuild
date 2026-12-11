import SwiftUI

/// Картинка в ленте (владелец 11.12.2026: у их демо есть фото, у нас не было).
///
/// Только по ссылке из данных блока: файл в сообщении не несём, вложение —
/// отдельный путь. Загрузка обычным `AsyncImage`: ссылки на внешние картинки
/// авторизации не требуют. Пропорции — по `aspect` (ширина/высота), без него
/// 16:10: блок не прыгает, пока картинка едет.
struct WidgetImage: View {
    let data: WidgetData

    private var url: URL? {
        guard let raw = data.string("url"), let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { return nil }
        return url
    }

    private var aspect: CGFloat {
        guard let raw = data.string("aspect") else { return 1.6 }
        let parts = raw.split(separator: ":")
        if parts.count == 2, let w = Double(parts[0]), let h = Double(parts[1]), w > 0, h > 0 {
            return CGFloat(w / h)
        }
        if let value = data.number("aspect"), value > 0 { return CGFloat(value) }
        return 1.6
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .aspectRatio(aspect, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: TFRadius.lg))
                    case .empty:
                        RoundedRectangle(cornerRadius: TFRadius.lg)
                            .fill(Color.tfTile)
                            .aspectRatio(aspect, contentMode: .fit)
                            .overlay { ProgressView().controlSize(.small) }
                    default:
                        WidgetEmptyNote(text: "Картинка не загрузилась")
                    }
                }
                .accessibilityLabel(data.string("alt") ?? data.string("title") ?? "Картинка")
            } else {
                WidgetEmptyNote(text: "У картинки нет ссылки")
            }
            if let caption = data.string("caption") ?? data.string("title") {
                Text(caption)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
