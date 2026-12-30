// ThumbButton: the button under the thumb rest of an MX Master mouse opens Mission Control.
// Needs no permission. It talks only to the control channel of a Logitech Bolt receiver, which carries
// no typing, movement or normal clicks. Sandboxed, with USB access and nothing else.

import AppKit
import IOKit.hid

var button = ThumbButton()
var receiver: IOHIDDevice?

func perform(_ actions: [Action]) {
    for action in actions {
        switch action {
        case .send(let bytes):
            if let receiver { IOHIDDeviceSetReport(receiver, kIOHIDReportTypeOutput, CFIndex(bytes[0]), bytes, bytes.count) }
        case .showMissionControl:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
        }
    }
}

func setUpAllMice() {
    for slot in ThumbButton.slots { perform(button.setUp(slot: slot)) }
}

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey: 0x046D, kIOHIDProductIDKey: 0xC548,           // Logitech Bolt receiver...
    kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 1,     // ...and only its control channel
] as CFDictionary)
IOHIDManagerRegisterDeviceMatchingCallback(manager, { _, _, _, device in
    receiver = device
    button = ThumbButton()
    setUpAllMice()
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, _ in receiver = nil }, nil)
IOHIDManagerRegisterInputReportCallback(manager, { _, _, _, _, _, bytes, count in
    perform(button.handle(Array(UnsafeBufferPointer(start: bytes, count: count))))
}, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { exit(1) }

let wake = NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in setUpAllMice() }

CFRunLoopRun()
