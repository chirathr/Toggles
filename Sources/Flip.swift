import CoreGraphics

/// Reverses a scroll event in place if it came from a mouse wheel.
/// Trackpads (and Magic Mouse) scroll "continuously" and are left alone.
///
/// macOS normally makes a tick move further the faster ticks arrive, so two mice with different wheels feel
/// different. With `linesPerTick` above 0, every tick moves that many lines instead. 0 keeps macOS's speed.
/// Returns whether the event was changed.
@discardableResult
func flipIfWheel(_ event: CGEvent, linesPerTick: Int64) -> Bool {
    guard event.type == .scrollWheel,
          event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return false }

    let axes: [(line: CGEventField, fixed: CGEventField, point: CGEventField)] = [
        (.scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1),  // vertical
        (.scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2),  // horizontal
    ]
    // Read everything first: setting a line delta makes macOS recalculate the other two.
    let old = axes.map {
        (line: event.getIntegerValueField($0.line), fixed: event.getDoubleValueField($0.fixed), point: event.getIntegerValueField($0.point))
    }
    for (axis, was) in zip(axes, old) {
        if linesPerTick > 0 {
            // A slow tick can be a fraction of a line, so take the direction from whichever measure has one.
            let direction = was.line != 0 ? was.line.signum() : was.fixed != 0 ? (was.fixed > 0 ? 1 : -1) : was.point.signum()
            event.setIntegerValueField(axis.line, value: -direction * linesPerTick)  // macOS works out the other two
        } else {
            event.setIntegerValueField(axis.line, value: -was.line)
            event.setDoubleValueField(axis.fixed, value: -was.fixed)
            event.setIntegerValueField(axis.point, value: -was.point)
        }
    }
    return true
}
