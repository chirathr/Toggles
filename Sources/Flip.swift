import CoreGraphics

/// Reverses a scroll event in place if it came from a mouse wheel.
/// Trackpads (and Magic Mouse) scroll "continuously" and are left alone.
/// Returns whether the event was changed.
@discardableResult
func flipIfWheel(_ event: CGEvent) -> Bool {
    guard event.type == .scrollWheel,
          event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return false }

    let axes: [(line: CGEventField, fixed: CGEventField, point: CGEventField)] = [
        (.scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1),  // vertical
        (.scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2),  // horizontal
    ]
    for axis in axes {
        // Read everything first: setting the line delta makes macOS recalculate the other two.
        let line = event.getIntegerValueField(axis.line)
        let fixed = event.getDoubleValueField(axis.fixed)
        let point = event.getIntegerValueField(axis.point)
        event.setIntegerValueField(axis.line, value: -line)
        event.setDoubleValueField(axis.fixed, value: -fixed)
        event.setIntegerValueField(axis.point, value: -point)
    }
    return true
}
