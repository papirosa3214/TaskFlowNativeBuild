import Foundation
import NewChatCore

/// Diagnostic state only, not a second feed or parser. No response text is stored
/// or logged. A small, bounded set correlates the first decoded WS text (or the
/// explicitly labeled recovered snapshot) with SwiftUI viewport/draw milestones.
@MainActor
final class ChatV1FirstResponseTiming {
    static let shared = ChatV1FirstResponseTiming(
        now: { ProcessInfo.processInfo.systemUptime }, emit: { ClientLog.shared.add($0) })

    private struct Key: Hashable {
        let chat: String
        let message: String
    }
    private struct Entry {
        let origin: MessageOriginV1
        let start: TimeInterval
        var firstOutput: Bool = false
        var firstText: TimeInterval?
        var textSource: String?
        var viewport: Bool = false
        var displayed: Bool = false
        var blockTypes: [String: String] = [:]
    }
    private let now: () -> TimeInterval
    private let emit: (String) -> Void
    private var entries: [Key: Entry] = [:]
    private var order: [Key] = []
    private static let capacity = 128

    init(now: @escaping () -> TimeInterval, emit: @escaping (String) -> Void) {
        self.now = now
        self.emit = emit
    }

    func outgoing(chatID: String, localID: String, savedID: String? = nil, queued: Bool = false) {
        let stage = savedID == nil ? "send" : "send_accepted"
        var line = "first-response stage=\(stage) chat=\(Self.label(chatID)) local=\(Self.label(localID))"
        if let savedID { line += " input=\(Self.label(savedID)) queued=\(queued ? 1 : 0)" }
        emit(line)
    }

    func receive(_ event: MessageEventV1, wireAt: TimeInterval? = nil) {
        let key = Key(chat: event.conversationID, message: event.messageID)
        switch event.payload {
        case .messageStart(let message):
            inspect(message, source: "ws_start", wireAt: wireAt)
        case .messageComplete(let message), .messageError(let message, _, _):
            inspect(message, source: "ws_completion", wireAt: wireAt)
        case .blockStart(let block), .blockComplete(let block):
            guard let entry = entries[key], entry.firstText == nil || !entry.firstOutput else { return }
            remember(block.blockID, type: block.type, key: key)
            noteContent(block.content, kind: block.type, key: key, source: "ws", wireAt: wireAt)
        case .blockUpdate:
            // Метаданные действия не являются первым текстом или выводом.
            return
        case .blockDelta(let delta):
            guard let entry = entries[key], entry.firstText == nil || !entry.firstOutput else { return }
            // Old envelopes can identify the kind with an earlier block.start.
            // An untyped late delta is never assumed to be visible text.
            let kind = delta.blockType ?? entry.blockTypes[delta.blockID] ?? "unknown"
            noteContent(delta.appendText, kind: kind, key: key, source: "ws", wireAt: wireAt)
        }
    }

    func snapshot(_ message: ChatMessageV1) {
        inspect(message, source: "snapshot")
    }

    private func inspect(_ message: ChatMessageV1, source: String, wireAt: TimeInterval? = nil) {
        guard message.role == .assistant else { return }
        let key = Key(chat: message.conversationID, message: message.messageID)
        if entries[key] == nil {
            if order.count == Self.capacity { entries.removeValue(forKey: order.removeFirst()) }
            order.append(key)
            let entry = Entry(origin: message.origin, start: wireAt ?? now())
            entries[key] = entry
            emit(prefix("message_seen", key: key, entry: entry) + " source=\(source)" + dispatchStamp(wireAt))
        }
        let receiptSource = source == "ws_start" ? "ws" : source
        for block in message.blocks {
            guard let entry = entries[key], entry.firstText == nil || !entry.firstOutput else { break }
            remember(block.blockID, type: block.type, key: key)
            noteContent(block.content, kind: block.type, key: key, source: receiptSource, wireAt: wireAt)
        }
    }

    private func remember(_ blockID: String, type: String, key: Key) {
        guard type == "text" || type == "thinking", var entry = entries[key], entry.blockTypes.count < 16 else { return }
        entry.blockTypes[blockID] = type
        entries[key] = entry
    }

    private func noteContent(_ text: String, kind: String, key: Key, source: String, wireAt: TimeInterval?) {
        guard kind == "text" || kind == "thinking", var entry = entries[key],
              text.unicodeScalars.contains(where: { !CharacterSet.whitespacesAndNewlines.contains($0) }) else { return }
        let timestamp = wireAt ?? now()
        if !entry.firstOutput {
            entry.firstOutput = true
            emit(prefix("first_output_rx", key: key, entry: entry) + " source=\(source) kind=\(kind) start_ms=\(ms(timestamp - entry.start))" + dispatchStamp(wireAt))
        }
        if kind == "text", entry.firstText == nil {
            entry.firstText = timestamp
            entry.textSource = source
            entry.blockTypes.removeAll(keepingCapacity: false)
            emit(prefix("first_text_rx", key: key, entry: entry) + " source=\(source) start_ms=\(ms(timestamp - entry.start))" + dispatchStamp(wireAt))
        }
        entries[key] = entry
    }

    func tracks(chatID: String, messageID: String) -> Bool {
        entries[Key(chat: chatID, message: messageID)] != nil
    }

    func awaitingDisplay(chatID: String, messageID: String) -> Bool {
        entries[Key(chat: chatID, message: messageID)]?.displayed == false
    }

    func visible(chatID: String, messageID: String, basis: String) {
        let key = Key(chat: chatID, message: messageID)
        guard var entry = entries[key], !entry.viewport else { return }
        entry.viewport = true
        entries[key] = entry
        emitDisplay("first_text_viewport", key: key, entry: entry, basis: basis)
    }

    func displayed(chatID: String, messageID: String, basis: String, glyphDrawAt: TimeInterval? = nil) {
        let key = Key(chat: chatID, message: messageID)
        guard var entry = entries[key], !entry.displayed else { return }
        entry.displayed = true
        entries[key] = entry
        emitDisplay("first_text_display", key: key, entry: entry, basis: basis, glyphDrawAt: glyphDrawAt)
    }

    private func emitDisplay(_ stage: String, key: Key, entry: Entry, basis: String, glyphDrawAt: TimeInterval? = nil) {
        let timestamp = now()
        // If a completed reply was caught up via history after a lost socket,
        // no client reception time was observed: report only the UI observation.
        let source = entry.textSource ?? "recovered_view"
        var line = prefix(stage, key: key, entry: entry) + " source=\(source) basis=\(basis) start_ms=\(ms(timestamp - entry.start))"
        if let received = entry.firstText { line += " text_rx_ms=\(ms(timestamp - received))" }
        if let glyphDrawAt {
            line += " draw_to_view_ms=\(ms(timestamp - glyphDrawAt))"
            if let received = entry.firstText { line += " text_rx_to_draw_ms=\(ms(glyphDrawAt - received))" }
        }
        emit(line)
    }

    private func prefix(_ stage: String, key: Key, entry: Entry) -> String {
        "first-response stage=\(stage) chat=\(Self.label(key.chat)) message=\(Self.label(key.message)) run=\(Self.label(entry.origin.runID)) input=\(Self.label(entry.origin.inputMessageID))"
    }

    private func dispatchStamp(_ wireAt: TimeInterval?) -> String {
        wireAt.map { " wire_to_log_ms=\(ms(now() - $0))" } ?? ""
    }

    private func ms(_ seconds: TimeInterval) -> Int { Int(max(0, seconds * 1_000).rounded()) }

    private static func label(_ value: String?) -> String {
        guard let value else { return "-" }
        // Do not allow arbitrary wire strings to inject lines into client-log.
        return String(value.prefix(128).map { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.:".contains($0)) ? $0 : "_" })
    }
}
