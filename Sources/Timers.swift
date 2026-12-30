import Foundation

/// Makes and starts timers. Tests replace `run`, so that they can let the time pass by themselves.
@MainActor
struct Timers {
    /// Also while a control is being used, which stops ordinary timers.
    var run: @MainActor (Timer) -> Void = { RunLoop.main.add($0, forMode: .common) }

    /// The tolerance lets macOS combine it with other work.
    func once(after seconds: Double, tolerance: Double, _ action: @escaping @MainActor () -> Void) -> Timer {
        start(Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { action() } }, tolerance)
    }

    func every(_ seconds: Double, from first: Date? = nil, tolerance: Double, _ action: @escaping @MainActor () -> Void) -> Timer {
        start(Timer(fire: first ?? Date(timeIntervalSinceNow: seconds), interval: seconds, repeats: true) { _ in MainActor.assumeIsolated { action() } }, tolerance)
    }

    private func start(_ timer: Timer, _ tolerance: Double) -> Timer {
        timer.tolerance = tolerance
        run(timer)
        return timer
    }
}
