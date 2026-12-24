import Foundation

/// One recovery sequence for the open room. A new confirmed connection supersedes
/// the old attempt, so a slow request from a lost socket cannot postpone recovery.
@MainActor
final class ChatV1RoomRefresh {
    private var task: Task<Void, Never>?
    private var generation: UUID?

    func run(
        snapshot: @escaping @MainActor () async -> Void,
        history: @escaping @MainActor () async -> Void,
        extras: @escaping @MainActor () async -> Void
    ) async {
        task?.cancel()
        let id = UUID()
        generation = id
        let current = Task { @MainActor in
            guard !Task.isCancelled else { return }
            await snapshot()
            guard !Task.isCancelled else { return }
            await history()
            guard !Task.isCancelled else { return }
            await extras()
        }
        task = current
        await withTaskCancellationHandler {
            await current.value
        } onCancel: {
            current.cancel()
        }
        if generation == id {
            task = nil
            generation = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        generation = nil
    }
}
