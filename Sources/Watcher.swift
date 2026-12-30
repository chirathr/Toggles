import Foundation
import Observation

/// Calls `update` with what `read` returns: now, and again once after each change to something observable that `read` used.
@MainActor
final class Watcher<Value> {
    private let read: () -> Value, update: (Value) -> Void

    init(_ read: @escaping () -> Value, update: @escaping (Value) -> Void) {
        self.read = read
        self.update = update
        look()
    }

    private func look() {
        // A change is announced just before it happens, and only the first one. So look again on the next turn, when it and any
        // others have happened. Nothing can get lost: everything here is on the main thread.
        update(withObservationTracking(read) { [weak self] in DispatchQueue.main.async { self?.look() } })
    }
}
