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
    check(flipIfWheel(e, linesPerTick: 0) && values(e) == before.map { -$0 }, "wheel (\(v), \(h)) is exactly reversed")
}
// Accelerated scrolling: the three measures don't have a fixed ratio, and each must survive.
let fast = scroll(1, 0, continuous: false)
fast.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 2.5)
fast.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 37)
flipIfWheel(fast, linesPerTick: 0)
check(fast.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -1
      && fast.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == -2.5
      && fast.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -37, "accelerated wheel keeps its speed")

// Fixed ticks: however fast or slow the wheel turned, the result is the same.
func tick(line: Int64, fixed: Double, point: Int64, lines: Int64) -> [Double] {
    let e = scroll(1, 0, continuous: false)
    e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: line)
    e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: fixed)
    e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: point)
    flipIfWheel(e, linesPerTick: lines)
    return values(e)
}
let normal = tick(line: 1, fixed: 1, point: 10, lines: 3)
print("       one 3-line tick is", normal)
check(normal[0] == -3 && normal[4] == -3 && normal[1] < 0 && normal[2] == 0 && normal[3] == 0, "tick is 3 lines, reversed, vertical only")
check(tick(line: 9, fixed: 9.4, point: 94, lines: 3) == normal, "fast tick is the same size")
check(tick(line: 0, fixed: 0.1, point: 1, lines: 3) == normal, "slow, part-line tick is the same size")
check(tick(line: -1, fixed: -1, point: -10, lines: 3) == normal.map { -$0 }, "other direction mirrors it")
check(tick(line: 1, fixed: 1, point: 10, lines: 5)[0] == -5, "tick size can be changed")
let side = scroll(0, 2, continuous: false)
flipIfWheel(side, linesPerTick: 3)
check(values(side)[0] == 0 && values(side)[2] == -3, "sideways tick stays sideways")

let pad = scroll(12, -4, continuous: true), padBefore = values(pad)
check(!flipIfWheel(pad, linesPerTick: 3) && values(pad) == padBefore, "trackpad is untouched")

let click = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!
check(!flipIfWheel(click, linesPerTick: 3) && click.type == .leftMouseDown, "other events are untouched")

print(failures == 0 ? "All passed" : "\(failures) failed")
if failures > 0 { fatalError() }
