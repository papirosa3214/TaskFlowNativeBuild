import AVFoundation
import Foundation

// ═══════════ Серверное превью диктовки: GigaAM-v4 по WebSocket ═══════════
//
// Микрофон (48/44,1 кГц float) → 16 кГц s16le → WebSocket TaskFlow.
// GigaAM выполняет превью и финальное распознавание внутри Linux VM;
// клиент использует тот же внешний адрес и порт, что остальной API.
//
// Протокол сервера — шапка `~/giga/asr_server.py`: бинарные кадры s16le,
// в ответ JSON `{"type":"partial","text":"..."}`, где `text` — ВСЯ фраза
// с начала, а не приращение. Так клиенту не нужно склеивать куски самому
// (на склейке приращений превью уже ломалось в декабре 2026).
public final class ServerPreviewStream: @unchecked Sendable {
    /// Модель на сервере ждёт 16 кГц — единственная частота, которую понимает
    /// экспортированный фронтенд.
    private static let sampleRate: Double = 16_000
    private let lock = NSLock()
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var tasks: [Task<Void, Never>] = []
    /// Задача-отправитель: её надо дождаться перед `flush`, иначе последние
    /// кадры звука уедут уже после запроса финала.
    private var senderTask: Task<Void, Never>?

    public init(session: URLSession = URLSession(configuration: .default)) {
        self.session = session
    }

    /// Использует общий API-путь, сохраняя адрес, порт и префикс прокси.
    public static var endpoint: URL? {
        let url = APIEndpoint.url("/audio/transcribe/stream", base: APIClient.baseURL)
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host != nil else { return nil }
        switch components.scheme {
        case "http": components.scheme = "ws"
        case "https": components.scheme = "wss"
        default: return nil
        }
        return components.url
    }

    /// Открыть поток и начать кормить его кусками микрофона. `onText` приходит
    /// с сетевого потока — вызывающий сам решает, на какой актор его вернуть.
    public func start(
        chunks: AsyncStream<AVAudioPCMBuffer>,
        onText: @escaping @Sendable (String) -> Void
    ) {
        guard let url = Self.endpoint else { return }
        var request = URLRequest(url: url)
        APIClient.applyIdentity(to: &request)
        let socket = session.webSocketTask(with: request)
        self.socket = socket
        socket.resume()

        tasks.append(Task { [weak self, socket] in
            while !Task.isCancelled {
                do {
                    let message = try await socket.receive()
                    guard case .string(let text) = message else { continue }
                    guard let payload = Self.parse(text) else { continue }
                    switch payload.type {
                    case "final":
                        self?.deliverFinal(payload.text)
                        return
                    case "error":
                        self?.deliverFinal(nil)
                        return
                    case "partial":
                        if let value = payload.text { onText(value) }
                    default:
                        continue
                    }
                } catch {
                    self?.deliverFinal(nil)
                    return
                }
            }
        })

        let sender = Task { [weak self, socket] in
            var converter: AVAudioConverter?
            var output: AVAudioFormat?
            for await chunk in chunks {
                if Task.isCancelled { break }
                if converter == nil {
                    converter = AVAudioConverter(from: chunk.format, to: Self.pcmFormat)
                    output = Self.pcmFormat
                }
                guard let converter, let output,
                      let data = Self.pcmData(from: chunk, converter: converter, output: output),
                      !data.isEmpty
                else { continue }
                do {
                    try await socket.send(.data(data))
                } catch {
                    self?.deliverFinal(nil)
                    return
                }
            }
        }
        senderTask = sender
        tasks.append(sender)
    }

    /// Одноразовая расшифровка готовой записи. Не использовать как повтор
    /// уже начатого живого потока: потерянный финал не доказывает, что
    /// сервер не выполнил распознавание.
    public func transcribe(_ buffer: AVAudioPCMBuffer, timeout: Duration = .seconds(30)) async -> String? {
        guard Self.endpoint != nil else { return nil }
        let (chunks, continuation) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        start(chunks: chunks) { _ in }
        continuation.yield(buffer)
        continuation.finish()
        return await finish(timeout: timeout)
    }

    // MARK: - Финал фразы

    private let finalLock = NSLock()
    private var finalText: String?
    private var finalResolved = false
    private var finalWaiter: CheckedContinuation<Void, Never>?

    /// Оборвать поток: микрофон уже не пишет, превью больше не нужно.
    public func cancel() {
        lock.lock()
        let socket = self.socket
        self.socket = nil
        let tasks = self.tasks
        self.tasks.removeAll()
        senderTask = nil
        lock.unlock()
        deliverFinal(nil)
        for task in tasks { task.cancel() }
        socket?.cancel(with: .goingAway, reason: nil)
    }

    /// Закончить фразу по-серверному: `{"type":"flush"}` → ждать `final`.
    ///
    /// `final` — кумулятивная фраза с подтверждённым префиксом и хвостом.
    /// `nil` означает неподтверждённый финал (потеря сокета/таймаут),
    /// а пустая строка — подтверждённую тишину. Не повторять весь инференс.
    public func finish(timeout: Duration = .seconds(15)) async -> String? {
        let resources = lock.withLock { (socket, senderTask) }
        guard let socket = resources.0 else { return nil }
        // The deadline also covers flushing a stalled transport, not just
        // waiting for an already-sent flush response.
        let deadline = Task { [weak self, socket] in
            do { try await Task.sleep(for: timeout) } catch { return }
            self?.deliverFinal(nil)
            socket.cancel(with: .goingAway, reason: nil)
        }
        defer { deadline.cancel() }
        // Сначала даём отправителю вытолкнуть остаток звука: иначе `flush`
        // обгонит последние кадры и сервер закончит фразу без хвоста.
        if let sender = resources.1 {
            await Self.waitCompleted(sender, limit: .seconds(3), socket: socket)
        }
        do { try await socket.send(.string(#"{"type":"flush"}"#)) }
        catch { deliverFinal(nil) }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            finalLock.lock()
            if finalResolved {
                finalLock.unlock()
                continuation.resume()
                return
            }
            finalWaiter = continuation
            finalLock.unlock()
        }
        let text = finalLock.withLock {
            let value = finalText
            finalText = nil
            return value
        }
        cancel()
        return text?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Разбудить ожидающего ровно один раз: и по приходу `final`, и по таймауту.
    private func deliverFinal(_ text: String?) {
        finalLock.lock()
        guard !finalResolved else { finalLock.unlock(); return }
        finalResolved = true
        finalText = text
        let waiter = finalWaiter
        finalWaiter = nil
        finalLock.unlock()
        waiter?.resume()
    }

    /// Подождать задачу, но не дольше лимита: застрявшая отправка не должна
    /// держать стоп диктовки.
    private static func waitCompleted(_ task: Task<Void, Never>, limit: Duration, socket: URLSessionWebSocketTask) async {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { await task.value; return true }
            group.addTask { do { try await Task.sleep(for: limit); return false } catch { return true } }
            if await group.next() == false { task.cancel(); socket.cancel(with: .goingAway, reason: nil) }
            group.cancelAll()
        }
    }

    // MARK: - Разбор ответа

    private struct Payload {
        let type: String
        let text: String?
    }

    private static func parse(_ text: String) -> Payload? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String
        else { return nil }
        return Payload(type: type, text: object["text"] as? String)
    }

    // MARK: - Звук: 48 кГц float → 16 кГц s16le

    /// Профиль ровно тот, что ждёт сервер: моно, 16 бит, 16 кГц.
    static let pcmFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: sampleRate,
        channels: 1,
        interleaved: true
    )!

    /// Один кусок с микрофона в байты PCM s16le.
    ///
    /// Конвертер живёт между вызовами намеренно: в нём состояние
    /// ресемплера, и сброс на каждом куске дал бы щелчки на стыках и потерю
    /// хвоста. Вызывается только из одной задачи-отправителя, поэтому
    /// блокировка не нужна.
    ///
    /// Куски больше `maxPieceFrames` режутся на части: за один вызов
    /// `AVAudioConverter` забирает не больше своего внутреннего буфера
    /// (4096 кадров), а хвост остаётся у него и без следующего вызова
    /// пропадает. Замерено 06.12.2026: без нарезки из 4800 кадров в 16 кГц
    /// доходило ~1365 из 1600 — звук уезжал на ~15 % быстрее, и сервер
    /// слышал ускоренную речь.
    static func pcmData(
        from buffer: AVAudioPCMBuffer,
        converter: AVAudioConverter,
        output: AVAudioFormat
    ) -> Data? {
        var data = Data()
        for piece in pieces(of: buffer) {
            guard let converted = convert(piece, converter: converter, output: output) else { continue }
            data.append(converted)
        }
        return data.isEmpty ? nil : data
    }

    /// Предел кадра на один вызов конвертера (его внутренний буфер).
    private static let maxPieceFrames: AVAudioFrameCount = 4_096

    /// Нарезка входного буфера без копирования звука через формат:
    /// формат берём родной, меняем только длину кадра.
    private static func pieces(of buffer: AVAudioPCMBuffer) -> [AVAudioPCMBuffer] {
        guard buffer.frameLength > maxPieceFrames else { return [buffer] }
        let format = buffer.format
        let bytesPerSample = max(Int(format.streamDescription.pointee.mBitsPerChannel) / 8, 1)
        let source = UnsafeMutableAudioBufferListPointer(
            UnsafeMutablePointer(mutating: buffer.audioBufferList)
        )
        var result: [AVAudioPCMBuffer] = []
        var offset: AVAudioFrameCount = 0
        while offset < buffer.frameLength {
            let count = min(maxPieceFrames, buffer.frameLength - offset)
            guard let piece = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { break }
            piece.frameLength = count
            let target = UnsafeMutableAudioBufferListPointer(piece.mutableAudioBufferList)
            for index in 0..<min(source.count, target.count) {
                guard let from = source[index].mData, let to = target[index].mData else { continue }
                let stride = Int(offset) * Int(source[index].mNumberChannels) * bytesPerSample
                memcpy(to, from.advanced(by: stride), Int(count) * Int(source[index].mNumberChannels) * bytesPerSample)
            }
            result.append(piece)
            offset += count
        }
        return result
    }

    /// Один вызов конвертера на кусок, который он успевает забрать целиком.
    private static func convert(
        _ buffer: AVAudioPCMBuffer,
        converter: AVAudioConverter,
        output: AVAudioFormat
    ) -> Data? {
        let ratio = sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1_024
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
            return nil
        }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: converted, error: &error) { _, state in
            // Один кусок за вызов: остаток ресемплер держит у себя и отдаст
            // на следующем куске — так задержка не растёт с каждым вызовом.
            if supplied {
                state.pointee = .noDataNow
                return nil
            }
            supplied = true
            state.pointee = .haveData
            return buffer
        }
        guard status != .error, let samples = converted.int16ChannelData else { return nil }
        let count = Int(converted.frameLength)
        guard count > 0 else { return nil }
        return Data(bytes: samples[0], count: count * MemoryLayout<Int16>.size)
    }
}
