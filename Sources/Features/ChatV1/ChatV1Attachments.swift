import Foundation
import Observation

#if canImport(UIKit)
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#endif

/// Вложения композера чата v1: краткоживущее состояние и сама загрузка
/// (`ARCHITECTURE-v1.md` §4.2, §1.4 — файл на функцию).
///
/// Экран держит только это состояние: что уже догружено, сколько загрузок
/// в пути и что не догрузилось. Разбор файлов, правила чата и отправка
/// сообщения остаются на своих местах — здесь нет ни предметной логики, ни
/// второго пути.
///
/// Две гонки, из-за которых вложения терялись (ревью `da2685a1`):
///
/// * **счётчик, а не флаг.** Фото из галереи, файл из «Файлов» и снимок
///   камеры могут догружаться одновременно. Общий `Bool` отпускал отправку,
///   как только заканчивалась первая загрузка, и сообщение уходило без
///   второго файла. Пока счётчик не ноль, `isUploading` держит отправку
///   закрытой (`ChatV1ComposerPolicy.canSend`);
/// * **отправленное уходит списком, а не целиком.** `send()` запоминает `id`
///   вложений на момент нажатия и после успеха снимает только их: файл,
///   догруженный за время запроса, остаётся в ожидании и не стирается.
@MainActor
@Observable
final class ChatV1Attachments {
    /// Догруженное и ещё не отправленное — в порядке добавления.
    private(set) var pending: [ApiChatAttachment] = []
    /// Сколько загрузок сейчас в пути. Счёт, а не признак: одновременных
    /// загрузок бывает больше одной.
    private var uploadsInFlight = 0
    /// Своя беда вложения: не «сообщение не ушло».
    var error: String?

    var count: Int { pending.count }
    var isUploading: Bool { uploadsInFlight > 0 }

    // MARK: - Счёт загрузок

    /// Загрузка началась: пока счётчик не ноль, отправлять нельзя.
    func beginUpload() {
        uploadsInFlight += 1
    }

    /// Загрузка закончилась — и только она одна: остальные продолжают
    /// держать отправку закрытой.
    func endUpload() {
        // Лишний конец (ошибка вызывающего) не должен ни увести счёт в минус,
        // ни заморозить отправку навсегда.
        if uploadsInFlight > 0 { uploadsInFlight -= 1 }
    }

    // MARK: - Ожидание отправки

    func add(_ attachment: ApiChatAttachment) {
        pending.append(attachment)
    }

    func remove(id: String) {
        pending.removeAll { $0.id == id }
    }

    /// `id` вложений на момент нажатия «отправить». Дальше список живёт
    /// отдельно: догруженное во время запроса в него не попадает.
    func idsForSend() -> [String] {
        pending.map(\.id)
    }

    /// Отправка прошла: из ожидания уходит ровно отправленное.
    func removeSent(_ ids: [String]) {
        let sent = Set(ids)
        pending.removeAll { sent.contains($0.id) }
    }

    // MARK: - Ошибка

    func fail(_ message: String) {
        error = message
    }

    func clearError() {
        error = nil
    }
}

#if canImport(UIKit)
extension ChatV1Attachments {
    /// Файл из «Файлов»: грузится прежним путём, своим типом — как у прежнего
    /// экрана (`RoleChatRoomScreen.swift:612-742`).
    func uploadFile(at url: URL, api: APIClient) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        beginUpload()
        defer { endUpload() }
        do {
            let data = try Data(contentsOf: url)
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
                ?? "application/octet-stream"
            let attachment = try await api.uploadRoleChatAttachment(
                fileName: url.lastPathComponent, data: data, mime: mime)
            add(attachment)
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Фото из галереи: JPEG 0.9 — как у прежнего экрана.
    func uploadPhoto(_ item: PhotosPickerItem, api: APIClient) async {
        beginUpload()
        defer { endUpload() }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.9) else { return }
            let attachment = try await api.uploadRoleChatAttachment(
                fileName: "photo.jpg", data: jpeg, mime: "image/jpeg")
            add(attachment)
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Снимок камерой: JPEG 0.9 — как у прежнего экрана.
    func uploadCameraImage(_ image: UIImage, api: APIClient) async {
        beginUpload()
        defer { endUpload() }
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else { return }
        do {
            let attachment = try await api.uploadRoleChatAttachment(
                fileName: "camera.jpg", data: jpeg, mime: "image/jpeg")
            add(attachment)
        } catch {
            fail(error.localizedDescription)
        }
    }
}
#endif
