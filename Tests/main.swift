// Checks the flip logic on made-up events. Nothing is posted to the system, so no permission is needed.
import CoreGraphics

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

let fields: [CGEventField] = [
    .scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1,
    .scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2]
let fixedFields: [CGEventField] = [.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2]
func values(_ e: CGEvent) -> [Double] {
    fields.map { Double(e.getIntegerValueField($0)) } + fixedFields.map { e.getDoubleValueField($0) }
}
func scroll(_ v: Int32, _ h: Int32, continuous: Bool) -> CGEvent {
    let e = CGEvent(scrollWheelEvent2Source: nil, units: continuous ? .pixel : .line, wheelCount: 2, wheel1: v, wheel2: h, wheel3: 0)!
    e.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
    return e
}

for (v, h) in [(1, 0), (-1, 0), (7, 0), (0, 3), (-2, 5)] as [(Int32, Int32)] {
    let e = scroll(v, h, continuous: false), before = values(e)
    check(before.contains { $0 != 0 }, "wheel (\(v), \(h)) has movement to flip")
    check(flipIfWheel(e) && values(e) == before.map { -$0 }, "wheel (\(v), \(h)) is exactly reversed")
}
// Accelerated scrolling: the three measures don't have a fixed ratio, and each must survive.
let fast = scroll(1, 0, continuous: false)
fast.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 2.5)
fast.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 37)
flipIfWheel(fast)
check(fast.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -1
      && fast.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == -2.5
      && fast.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -37, "accelerated wheel keeps its speed")

let pad = scroll(12, -4, continuous: true), padBefore = values(pad)
check(!flipIfWheel(pad) && values(pad) == padBefore, "trackpad is untouched")

let click = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!
check(!flipIfWheel(click) && click.type == .leftMouseDown, "other events are untouched")

print(failures == 0 ? "All passed" : "\(failures) failed")
if failures > 0 { fatalError() }
