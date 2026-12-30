// Turns keep-awake on and off for a moment and asks macOS whether it really is on.
import Foundation
import IOKit.pwr_mgt

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func active() -> Int {
    var all: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess,
          let mine = (all?.takeRetainedValue() as? [NSNumber: [[String: Any]]])?[NSNumber(value: getpid())] else { return 0 }
    return mine.filter { $0["AssertType"] as? String == "PreventUserIdleDisplaySleep" }.count
}

let awake = Awake(), now = Date()
check(!awake.isOn && active() == 0, "starts off")
check(awake.start(.forever) && awake.isOn && active() == 1, "macOS keeps the screen on")
check(awake.until == nil && !awake.isOver(now: .distantFuture), "without a time it never ends")
check(awake.start(.halfHour, now: now) && active() == 1, "choosing a time replaces the old request")
check(awake.until == now.addingTimeInterval(1800), "30 minutes is 30 minutes")
check(!awake.isOver(now: now.addingTimeInterval(1799)) && awake.isOver(now: now.addingTimeInterval(1800)), "and then it's over")
awake.stop()
check(!awake.isOn && awake.until == nil && !awake.isOver() && active() == 0, "macOS lets the screen sleep again")
awake.stop()
check(active() == 0, "stopping twice is harmless")
check(AwakeTime.allCases.map(\.label) == ["Until I turn it off", "For 30 minutes", "For 1 hour", "For 2 hours", "For 4 hours", "For 8 hours"], "choices read well")

print(failures == 0 ? "All passed" : "\(failures) failed")
if failures > 0 { fatalError() }
