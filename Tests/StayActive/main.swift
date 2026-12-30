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

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
