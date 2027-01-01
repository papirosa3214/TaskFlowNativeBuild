import Foundation
import ImageIO
import UIKit

/// Кэш не затрагивает разметку и историю. Телефон не ходит по адресам из чата:
/// запрашивает у своего сервера только публичный хост, без query и пути статьи.
@MainActor
final class ChatSourceIconCache {
    static let shared = ChatSourceIconCache()
    private struct Response: Decodable { let icon: String? }
    private let images = NSCache<NSString, UIImage>()
    private var misses: [String: Date] = [:]
    private var pending: [String: Task<UIImage?, Never>] = [:]
    private let api = APIClient()

    private init() { images.countLimit = 256 }

    func icon(for host: String) async -> UIImage? {
        if let image = images.object(forKey: host as NSString) { return image }
        if let until = misses[host], until > Date() { return nil }
        if let job = pending[host] { return await job.value }
        // Не отбрасываем остальные источники при открытии длинного дайджеста.
        // Ждём свободный слот, без сетевого опроса; отмена абзаца прекращает ожидание.
        while pending.count >= 6, let busy = pending.values.first {
            _ = await busy.value
            guard !Task.isCancelled else { return nil }
            await Task.yield()
            if let image = images.object(forKey: host as NSString) { return image }
            if let job = pending[host] { return await job.value }
            if let until = misses[host], until > Date() { return nil }
        }
        guard !Task.isCancelled else { return nil }
        let job = Task<UIImage?, Never> { [api] in
            guard let response: Response = try? await api.request(.get, "/chat/source-icon", query: [URLQueryItem(name: "host", value: host)], timeout: 12, acceptedErrorStatuses: [401, 403, 404, 429, 500, 502, 503], caching: false),
                  let encoded = response.icon, encoded.utf8.count <= 180_000,
                  let data = Data(base64Encoded: encoded), data.count <= 128 * 1024,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }
        pending[host] = job
        let image = await job.value
        pending[host] = nil
        if let image { images.setObject(image, forKey: host as NSString) }
        else {
            if misses.count >= 256 { misses = misses.filter { $0.value > Date() }; if misses.count >= 256 { misses.removeAll() } }
            misses[host] = Date().addingTimeInterval(60)
        }
        return image
    }
}
