// WheelFlip: reverses the mouse wheel and leaves the trackpad alone.
// It asks macOS for scroll events only. It never sees keys, clicks or the screen,
// and is sandboxed with no network or file access. The one thing it stores is how far a tick scrolls.

import CoreGraphics
import Foundation

// Lines per tick: from "-linesPerTick N" when opened with it, else the last one used, else 3.
// Limited to 0...10, so a bad value can't do anything odd.
let settings = UserDefaults.standard
settings.register(defaults: ["linesPerTick": 3])
let linesPerTick = min(max(settings.integer(forKey: "linesPerTick"), 0), 10)
settings.set(linesPerTick, forKey: "linesPerTick")

var tap: CFMachPort?

let callback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        // macOS paused us. Resume, or quit if the permission has been taken away.
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            if !CGEvent.tapIsEnabled(tap: tap) { exit(0) }
        }
    } else {
        flipIfWheel(event, linesPerTick: Int64(linesPerTick))
    }
    return Unmanaged.passUnretained(event)
}

tap = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .tailAppendEventTap,
    options: .defaultTap,
    eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,  // scroll events only
    callback: callback,
    userInfo: nil)

guard let tap else {
    CFUserNotificationDisplayNotice(
        30, kCFUserNotificationCautionAlertLevel, nil, nil, nil,
        "WheelFlip needs permission" as CFString,
        "Add WheelFlip in System Settings → Privacy & Security → System & App Protection Override, then open it again." as CFString,
        nil)
    exit(1)
}

CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
CFRunLoopRun()
