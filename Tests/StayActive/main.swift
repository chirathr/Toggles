// Checks when the pointer would be moved. It is never moved here.
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

check(StayActive.remaining(of: 60, idle: 0) == 60, "waits the whole pause after you touch something")
check(StayActive.remaining(of: 60, idle: 45) == 15, "waits for the rest of it")
check(StayActive.remaining(of: 60, idle: 60) == nil && StayActive.remaining(of: 60, idle: 900) == nil, "then it is time")
check(StayActive.remaining(of: 60, idle: 58.5) == 1.5, "never less than a second")
check(StayActiveTime.one.pause() == 60 && StayActiveTime.four.pause() == 240, "fixed pauses")
let random = (0..<2000).map { _ in StayActiveTime.random.pause() }
check(random.allSatisfy { (60...240).contains($0) } && random.max()! - random.min()! > 120, "random pauses are between 1 and 4 minutes")
check(StayActiveTime.allCases.map(\.label) == ["Off", "Every minute", "Every 2 minutes", "Every 4 minutes", "Every 1–4 minutes"], "labels")

// Without the permission, an attempt fails before the pointer is touched, and says so. That is how attempts are counted here.
MainActor.assumeIsolated {
    var idle = 0.0, attempts = 0, timers: [Timer] = []
    let never = Permission(page: "Test", check: { false }, openPage: { _ in })
    let pointer = StayActive(permission: never, idle: { idle }, timers: Timers { timers.append($0) })
    pointer.onResult = { _ in attempts += 1 }
    /// Lets the timer end, which nothing else does, and returns how long the next one is.
    @MainActor func wait(idle now: Double) -> Double {
        idle = now
        timers.last!.fire()
        return timers.last!.fireDate.timeIntervalSinceNow
    }
    func isAbout(_ seconds: Double, _ expected: Double) -> Bool { abs(seconds - expected) < 1 }

    idle = 20
    pointer.start(.two)
    check(isAbout(timers[0].fireDate.timeIntervalSinceNow, 100), "it first waits for the rest of the pause")
    for (now, rest) in [(0.0, 120.0), (3, 117), (90, 30), (110, 10), (1, 119)] {
        check(isAbout(wait(idle: now), rest) && attempts == 0, "touched \(Int(now)) seconds ago: no attempt, but \(Int(rest)) more seconds")
    }
    check(isAbout(wait(idle: 120), 120) && attempts == 1, "untouched for all of it: one attempt, and then the whole pause again")
    check(isAbout(wait(idle: 2), 118) && attempts == 1, "touched again: no other attempt")
    check(timers.count == 8 && timers.filter(\.isValid).count == 1, "with one timer at a time")
    pointer.stop()
    check(timers.allSatisfy { !$0.isValid }, "and none once it is off")
}

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
