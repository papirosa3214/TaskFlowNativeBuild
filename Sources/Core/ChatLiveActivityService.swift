import ActivityKit
import Foundation
import UIKit

/// ActivityKit — отдельный потребитель коротких серверных проекций. Ни один
/// транспорт/редьюсер чата не переносится сюда и не объединяется с другим.
@MainActor
enum ChatLiveActivityService {
    enum Source: String { case session, room }
    private final class Entry {
        let source: Source
        let id: String
        let load: @MainActor () async throws -> ChatActivitySnapshot
        var visible = true
        var snapshot: ChatActivitySnapshot?
        var activity: Activity<ChatActivityAttributes>?
        var watcher: Task<Void, Never>?
        var failures = 0
        var loading = false
        init(source: Source, id: String, load: @escaping @MainActor () async throws -> ChatActivitySnapshot) {
            self.source = source; self.id = id; self.load = load
        }
        var key: String { "\(source.rawValue):\(id)" }
        var owner: String { "chat-activity:\(key)" }
    }
    private static var entries: [String: Entry] = [:]
    private static var lifecycle = ChatLiveActivityLifecycle()
    private static var loop: Task<Void, Never>?
    private static var observers: [NSObjectProtocol] = []
    private static var background = false

    static func showSession(id: String) {
        let api = SessionAPIClient()
        show(source: .session, id: id) { try await api.liveActivity(sessionID: id) }
    }
    static func showRoom(id: String) {
        let api = APIClient()
        show(source: .room, id: id) {
            let response: Envelope = try await api.request(.get, "/chats/\(id)/live-activity", timeout: 10)
            return response.activity
        }
    }
    private struct Envelope: Decodable { let activity: ChatActivitySnapshot }

    private static func show(source: Source, id: String, load: @escaping @MainActor () async throws -> ChatActivitySnapshot) {
        installObservers()
        let key = "\(source.rawValue):\(id)"
        if let entry = entries[key] { entry.visible = true }
        else { entries[key] = Entry(source: source, id: id, load: load) }
        ensureLoop()
        refresh(source: source, id: id)
    }
    static func hide(source: Source, id: String?) {
        guard let id, let entry = entries["\(source.rawValue):\(id)"] else { return }
        entry.visible = false
        if entry.activity == nil { entries.removeValue(forKey: entry.key) }
    }
    static func refresh(source: Source, id: String?) {
        guard let id, let entry = entries["\(source.rawValue):\(id)"] else { return }
        Task { await refresh(entry) }
    }

    /// Восстановление после перезапуска приложения — только по ActivityKit,
    /// без второго локального хранилища состояния работы.
    static func restore() {
        installObservers()
        for activity in Activity<ChatActivityAttributes>.activities
        where activity.activityState == .active || activity.activityState == .stale {
            guard let source = Source(rawValue: activity.attributes.kind) else { continue }
            if UIApplication.shared.applicationState == .active {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
                continue
            }
            let id = activity.attributes.chatID
            if source == .session { showSession(id: id) } else { showRoom(id: id) }
            guard let entry = entries["\(source.rawValue):\(id)"] else { continue }
            if entry.activity?.id == activity.id { continue }
            entry.visible = false
            entry.snapshot = activity.content.state.snapshot
            entry.activity = activity
            lifecycle.started(entry.key)
            watch(entry, activity: activity)
            BackgroundKeepAlive.shared.start(owner: entry.owner)
        }
    }

    private static func installObservers() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        // request выполняется синхронно при уходе с экрана, пока приложение
        // ещё не background. В фоне iOS не разрешает обычный Activity.request.
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                background = true
                for entry in entries.values where entry.visible { startIfNeeded(entry) }
                ensureLoop()
            }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                background = false
                for entry in Array(entries.values) {
                    if entry.activity != nil { await finish(entry, state: nil, immediate: true) }
                }
                ensureLoop()
            }
        })
    }
    private static func ensureLoop() {
        guard loop == nil else { return }
        loop = Task {
            defer { loop = nil }
            while !Task.isCancelled {
                let current = entries.values.filter { $0.activity != nil || ($0.visible && !background) }
                if current.isEmpty { return }
                for entry in current { await refresh(entry) }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }
    private static func refresh(_ entry: Entry) async {
        guard entries[entry.key] === entry, !entry.loading else { return }
        entry.loading = true
        defer { entry.loading = false }
        do {
            let snapshot = try await entry.load()
            guard entries[entry.key] === entry, !Task.isCancelled else { return }
            entry.failures = 0
            entry.snapshot = snapshot
            switch lifecycle.action(key: entry.key, turnID: snapshot.turnID, working: snapshot.working, visible: entry.visible, background: background) {
            case .start: startIfNeeded(entry)
            case .update:
                guard let activity = entry.activity else { return }
                var state = content(snapshot)
                // Таймер всего непрерывного периода работы, а не инструмента.
                state.snapshot.startedAt = activity.content.state.snapshot.startedAt
                if state != activity.content.state {
                    await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(30)))
                } else if (activity.content.staleDate ?? .distantPast).timeIntervalSinceNow < 15 {
                    await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(30)))
                }
            case .finish:
                var state = content(snapshot)
                if let previous = entry.activity?.content.state {
                    state.snapshot.startedAt = previous.snapshot.startedAt
                    state.snapshot.avatarSlug = previous.snapshot.avatarSlug
                    state.snapshot.explanation = snapshot.explanation ?? previous.snapshot.explanation
                }
                state.endedAt = Date()
                await finish(entry, state: state, immediate: false)
            case .none: break
            }
        } catch {
            entry.failures += 1
            Diag.log("[ChatActivity] снимок недоступен: %@", entry.key)
            // Сбой сети не выдаём за завершение; фон не остаётся бесконечно.
            if entry.failures >= 3, let activity = entry.activity {
                var state = activity.content.state
                state.snapshot.working = false
                state.snapshot.actionTitle = "Нет связи"
                state.snapshot.actionSymbol = "wifi.slash"
                state.endedAt = Date()
                await finish(entry, state: state, immediate: false)
            }
        }
    }
    private static func startIfNeeded(_ entry: Entry) {
        guard UIApplication.shared.applicationState != .background,
              let snapshot = entry.snapshot, snapshot.startedAt > 0,
              lifecycle.action(key: entry.key, turnID: snapshot.turnID, working: snapshot.working, visible: entry.visible, background: background) == .start else { return }
        do {
            let activity = try Activity.request(
                attributes: ChatActivityAttributes(kind: entry.source.rawValue, chatID: entry.id),
                content: ActivityContent(state: content(snapshot), staleDate: Date().addingTimeInterval(30)), pushType: nil)
            entry.activity = activity
            lifecycle.started(entry.key)
            watch(entry, activity: activity)
            BackgroundKeepAlive.shared.start(owner: entry.owner)
        } catch { Diag.log("[ChatActivity] не удалось начать: %@", String(describing: error)) }
    }
    private static func watch(_ entry: Entry, activity: Activity<ChatActivityAttributes>) {
        entry.watcher?.cancel()
        entry.watcher = Task {
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled, entry.activity?.id == activity.id else { return }
                if state == .dismissed || state == .ended {
                    lifecycle.dismissed(entry.key, turnID: entry.snapshot?.turnID ?? "")
                    entry.activity = nil
                    BackgroundKeepAlive.shared.stop(owner: entry.owner)
                    if !entry.visible { entries.removeValue(forKey: entry.key) }
                    return
                }
            }
        }
    }
    private static func finish(_ entry: Entry, state: ChatActivityAttributes.ContentState?, immediate: Bool) async {
        guard let activity = entry.activity else { return }
        entry.activity = nil
        entry.watcher?.cancel(); entry.watcher = nil
        lifecycle.ended(entry.key)
        BackgroundKeepAlive.shared.stop(owner: entry.owner)
        let value = state.map { ActivityContent(state: $0, staleDate: nil) }
        await activity.end(value, dismissalPolicy: immediate ? .immediate : .after(Date().addingTimeInterval(60)))
        if !entry.visible { entries.removeValue(forKey: entry.key) }
    }
    private static func content(_ snapshot: ChatActivitySnapshot) -> ChatActivityAttributes.ContentState {
        func style(_ group: TFChatTypeGroup) -> ChatActivityTypography.Style {
            let face = TFTypeFace.saved(for: .chat, group: group.rawValue)
            return .init(regular: face.names?.regular, bold: face.names?.bold, size: Double(group.size))
        }
        return .init(snapshot: snapshot, typography: .init(heading: style(.heading), body: style(.body), meta: style(.meta)), endedAt: nil)
    }
}
