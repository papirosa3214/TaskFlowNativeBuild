import Foundation
import Observation

enum OpenUIWidgetSource: Equatable, Sendable {
    case message(chatID: String, messageID: String, index: Int)
    case preview(library: String, program: String)
    case staticExample
}

/// One request at a time; retains newer drafts while an older input is in flight.
@MainActor @Observable
final class OpenUIWidgetState {
    private(set) var widget: OpenUIWidget
    private(set) var busy = false
    private(set) var failure: String?
    private(set) var effects: [JSONValue] = []
    private(set) var effectID = 0
    private var drafts = OpenUIInputDrafts()
    private var previewState: [String: JSONValue] = [:]
    private let source: OpenUIWidgetSource
    private let api: APIClient
    private var worker: Task<Void, Never>?
    private var pendingPresses: [String] = []
    private var retryEvent: OpenUIEvent?
    private var retrySequence: Int?

    init(widget: OpenUIWidget, source: OpenUIWidgetSource, api: APIClient = APIClient()) {
        self.widget = widget; self.source = source; self.api = api
    }
    var interactive: Bool { source != .staticExample }
    func value(_ node: OpenUINode, field: String = "value") -> JSONValue {
        drafts.value(nodeID: node.id, field: field) ?? node.props[field] ?? .null
    }
    func receive(_ seed: OpenUIWidget) {
        guard seed.source_id == widget.source_id, seed.revision > widget.revision else { return }
        widget = seed
    }
    func change(_ node: OpenUINode, field: String = "value", value: JSONValue) {
        guard interactive, node.events.contains("change") else { return }
        if retryEvent == nil { failure = nil }
        _ = drafts.set(nodeID: node.id, field: field, value: value)
        start()
    }
    func press(_ node: OpenUINode) {
        guard interactive, !busy, failure == nil, node.events.contains("press") else { return }
        pendingPresses.append(node.id); start()
    }
    func retry() { failure = nil; start() }
    func clearEffects() { effects = [] }
    private func start() {
        guard worker == nil, failure == nil else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            defer { self.busy = false; self.worker = nil }
            self.busy = true
            // Coalesce typing; no timer or background loop remains after the queue drains.
            try? await Task.sleep(for: .milliseconds(150))
            while !Task.isCancelled {
                let change = self.drafts.next
                var event: OpenUIEvent
                let sequence: Int?
                if let retained = self.retryEvent { event = retained; sequence = self.retrySequence }
                else if let change {
                    sequence = change.sequence
                    event = OpenUIEvent(node_id: change.nodeID, event: "change", field: change.field, value: change.value, revision: self.widget.revision, request_id: UUID().uuidString)
                } else if let nodeID = self.pendingPresses.first {
                    sequence = nil
                    event = OpenUIEvent(node_id: nodeID, event: "press", revision: self.widget.revision, request_id: UUID().uuidString)
                } else { return }
                self.retryEvent = event; self.retrySequence = sequence
                do {
                    switch self.source {
                    case let .message(chatID, messageID, index):
                        let result = try await self.api.openUIEvent(chatID: chatID, messageID: messageID, index: index, event: event)
                        self.receive(result.widget)
                        self.effects = result.effects; self.effectID += 1
                    case let .preview(library, program):
                        event.revision = nil; event.request_id = nil
                        let result = try await self.api.openUIPreview(library: library, program: program, state: self.previewState, event: event)
                        self.widget = result.widget; self.previewState = result.state
                    case .staticExample: return
                    }
                    if let sequence { self.drafts.acknowledge(through: sequence) }
                    else if !self.pendingPresses.isEmpty { self.pendingPresses.removeFirst() }
                    self.retryEvent = nil; self.retrySequence = nil
                } catch {
                    if case APIError.conflict = error {
                        // A rejected revision did not execute. Refresh before constructing a new event.
                        if case let .message(chatID, messageID, index) = self.source,
                           let current = try? await self.api.openUIWidget(chatID: chatID, messageID: messageID, index: index) { self.receive(current) }
                        self.retryEvent = nil; self.retrySequence = nil
                    } else if case APIError.server(let status, _) = error, status == 422 {
                        // Validation is a definite rejection; the user can edit the field and submit again.
                        if let sequence { self.drafts.acknowledge(through: sequence) }
                        else if !self.pendingPresses.isEmpty { self.pendingPresses.removeFirst() }
                        self.retryEvent = nil; self.retrySequence = nil
                    }
                    // An uncertain transport failure retains the original id for idempotent retry.
                    self.failure = error.localizedDescription
                    return
                }
            }
        }
    }
    func load() async {
        do {
            switch source {
            case let .message(chatID, messageID, index): receive(try await api.openUIWidget(chatID: chatID, messageID: messageID, index: index))
            case let .preview(library, program):
                let result = try await api.openUIPreview(library: library, program: program)
                widget = result.widget; previewState = result.state
            case .staticExample: break
            }
        } catch { failure = error.localizedDescription }
    }
}
