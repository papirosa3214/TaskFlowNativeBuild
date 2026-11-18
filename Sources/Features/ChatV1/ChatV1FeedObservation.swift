import Foundation

/// Lifecycle одного наблюдения; содержимое и порядок снимков задаёт LocalStore.
enum ChatV1FeedObservation {
    @MainActor
    static func run<Updates: AsyncSequence>(
        _ updates: Updates,
        onSnapshot: (Updates.Element) -> Void,
        onFailure: () -> Void
    ) async {
        do {
            for try await snapshot in updates {
                guard !Task.isCancelled else { return }
                onSnapshot(snapshot)
            }
            guard !Task.isCancelled else { return }
            onFailure()
        } catch {
            guard !Task.isCancelled else { return }
            onFailure()
        }
    }
}
