import Foundation
import IOKit.pwr_mgt

enum AwakeTime: Int, CaseIterable, Identifiable {  // in minutes
    case forever = 0, halfHour = 30, oneHour = 60, twoHours = 120, fourHours = 240, eightHours = 480

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .forever: "Until I turn it off"
        case .halfHour: "For 30 minutes"
        case .oneHour: "For 1 hour"
        default: "For \(rawValue / 60) hours"
        }
    }
}

/// Keeps the Mac and its screen from sleeping when idle, with macOS's own mechanism for it.
/// macOS cancels it if the app quits or crashes. Closing the lid still puts a MacBook to sleep.
final class Awake {
    private var assertion: IOPMAssertionID?
    private(set) var until: Date?

    var isOn: Bool { assertion != nil }

    /// Starts, or starts again with a new time. Returns whether it worked.
    func start(_ time: AwakeTime, now: Date = Date()) -> Bool {
        stop()
        var id: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "MouseMenu: Keep Mac awake" as CFString, &id) == kIOReturnSuccess else { return false }
        assertion = id
        until = time == .forever ? nil : now.addingTimeInterval(Double(time.rawValue) * 60)
        return true
    }

    func stop() {
        if let assertion { IOPMAssertionRelease(assertion) }
        assertion = nil
        until = nil
    }

    func isOver(now: Date = Date()) -> Bool {
        guard let until else { return false }
        return now >= until
    }
}
