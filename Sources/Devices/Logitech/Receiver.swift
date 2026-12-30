import IOKit.hid

@MainActor
protocol ReceiverLink: AnyObject {
    var onConnect: () -> Void { get set }
    var onDisconnect: () -> Void { get set }
    var onReport: ([UInt8]) -> Void { get set }
    func start()
    func send(_ bytes: [UInt8])
}

/// The control channel of a Logitech Bolt receiver. It carries no typing, movement or normal clicks,
/// and macOS needs no permission for it.
///
/// Uses only one receiver at a time. Mice are known by their slot, and another receiver has other mice in the same slots.
@MainActor
final class Receiver: ReceiverLink {
    var onConnect: () -> Void = {}
    var onDisconnect: () -> Void = {}
    var onReport: ([UInt8]) -> Void = { _ in }

    private var device: IOHIDDevice?
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

    func send(_ bytes: [UInt8]) {
        guard let device else { return }
        IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(bytes[0]), bytes, bytes.count)
    }

    /// Must stay alive afterwards: the callbacks below, which run on the main thread, point to it.
    func start() {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: 0x046D, kIOHIDProductIDKey: 0xC548,        // Logitech Bolt receiver...
            kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 1,  // ...and only its control channel
        ] as CFDictionary)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { me, _, _, device in
            nonisolated(unsafe) let me = me, device = device
            MainActor.assumeIsolated {
                Unmanaged<Receiver>.fromOpaque(me!).takeUnretainedValue().use(device)
            }
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { me, _, _, device in
            nonisolated(unsafe) let me = me, device = device
            MainActor.assumeIsolated {
                Unmanaged<Receiver>.fromOpaque(me!).takeUnretainedValue().unplugged(device)
            }
        }, me)
        IOHIDManagerRegisterInputReportCallback(manager, { me, _, sender, _, _, bytes, count in
            nonisolated(unsafe) let me = me, sender = sender
            let report = Array(UnsafeBufferPointer(start: bytes, count: count))
            MainActor.assumeIsolated {
                let receiver = Unmanaged<Receiver>.fromOpaque(me!).takeUnretainedValue()
                guard let device = receiver.device, sender == Unmanaged.passUnretained(device).toOpaque() else { return }  // a second receiver
                receiver.onReport(report)
            }
        }, me)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func use(_ new: IOHIDDevice) {
        guard device == nil else { return }
        device = new
        onConnect()
    }

    private func unplugged(_ old: IOHIDDevice) {
        guard device === old else { return }
        device = nil
        onDisconnect()
        let others = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        if let next = others.first(where: { $0 !== old }) { use(next) }
    }
}
