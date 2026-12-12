import CryptoKit
import Foundation
import NewChatCore
import OpenUI
import OpenUIIntelligentUI
import SwiftUI

@MainActor enum TaskFlowOpenUI {
    static let library = IntelligentUI.library
}

// Strip only the transport fence. The SDK owns the entire language.
struct PhoneProgram {
    let source: String
    let streaming: Bool

    init?(_ text: String, streaming: Bool) {
        guard let newline = text.firstIndex(of: "\n"),
              text[..<newline].trimmingCharacters(in: .whitespaces).lowercased() == "```openui-swift"
        else { return nil }
        var body = text[text.index(after: newline)...]
        let tail = body.lastIndex(of: "\n").map { body.index(after: $0) } ?? body.startIndex
        let end = body[tail...].trimmingCharacters(in: .whitespaces)
        let closed = end == "```"
        if closed || (streaming && (end == "`" || end == "``")) {
            body = body[..<tail]
        }
        source = String(body)
        self.streaming = streaming && !closed
    }
}

struct PhoneOpenUIBlock: View {
    let program: PhoneProgram
    let message: ChatMessageV1
    let blockID: String

    var body: some View {
        // Live and historical block IDs differ. Count only preceding SDK blocks.
        let prior = message.blocks.prefix { $0.blockID != blockID }.filter { block in
            guard case let .text(_, text) = block.kind else { return false }
            return PhoneProgram(text, streaming: false) != nil
        }.count
        let parts = [message.conversationID, message.messageID, String(prior),
                     program.streaming ? "" : program.source]
        let digest = SHA256.hash(data: Data(parts.map { "\($0.utf8.count):\($0)" }.joined().utf8))
        let key = digest.map { String(format: "%02x", $0) }.joined()
        PhoneOpenUISession(program: program, key: key).id(key)
    }
}

private struct PhoneOpenUISession: View {
    let program: PhoneProgram
    let key: String
    @Environment(\.tfFormEndpoint) private var endpoint
    @Environment(\.openURL) private var openURL
    @State private var state: OpenUIState?
    @State private var failure: String?
    @State private var sending = false

    private var file: URL {
        URL.applicationSupportDirectory.appending(path: "OpenUI/\(key).json")
    }

    var body: some View {
        VStack(alignment: .leading) {
            if state != nil {
                OpenUIView(program.source, isStreaming: program.streaming, state: Binding(
                    get: { state ?? OpenUIState([:]) },
                    set: { value in
                        state = value
                        guard !program.streaming else { return }
                        do {
                            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                                    withIntermediateDirectories: true)
                            try Data(value.json.utf8).write(to: file, options: [.atomic, .completeFileProtection])
                        } catch { failure = "Не удалось сохранить состояние формы" }
                    }
                ))
                .openUILibrary(TaskFlowOpenUI.library)
                .onOpenUIAction { handle($0) }
                .disabled(sending)
            }
            if let failure { Text(failure).tfText(.caption).foregroundStyle(Color.tfRed) }
        }
        .onAppear {
            guard state == nil else { return }
            if !program.streaming, FileManager.default.fileExists(atPath: file.path) {
                do { state = try OpenUIState(json: String(contentsOf: file, encoding: .utf8)) }
                catch { failure = "Не удалось открыть сохранённую форму" }
            } else { state = OpenUIState([:]) }
        }
    }

    private func handle(_ event: OpenUIActionEvent) {
        guard !program.streaming, !sending else { return }
        if case let .openURL(url, _) = event {
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "https" || scheme == "http" { openURL(url) }
            return
        }
        guard case let .continueConversation(text, context, _) = event else {
            failure = "Действие не поддерживается"
            return
        }
        guard let endpoint else { failure = "Отправка в чат недоступна"; return }
        let reply = [text, context?.jsonString, event.formState?.json]
            .compactMap { $0 }.joined(separator: "\n")
        sending = true
        failure = nil
        Task {
            defer { sending = false }
            do { try await endpoint.send(reply) }
            catch { failure = error.localizedDescription }
        }
    }
}
