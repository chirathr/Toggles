import Foundation
import IOKit.hid
import os

@MainActor
protocol BluetoothMouseLink: AnyObject {
    var state: BluetoothMouse.State { get }
    /// Nil when there is no mouse.
    var model: MouseModel? { get }
    var product: Device.Product? { get }
    var onChange: (BluetoothMouse.State) -> Void { get set }
    var onReport: ([UInt8]) -> Void { get set }
    func start()
    func use(_ on: Bool)
    func send(_ bytes: [UInt8])
    func finish()
}

/// The control channel of a mouse that is connected by Bluetooth, if it is one of `MouseModel.all`. Any other mouse is left alone.
///
/// There, the channel is part of the same device as movement and clicks, so macOS wants the Input Monitoring permission.
/// Only the control messages are asked for. Movement and clicks never reach this app, and don't wake it either.
@MainActor
final class BluetoothMouse: BluetoothMouseLink {
    enum State { case none, off, needsPermission, ready, failed }

    /// How a mouse is addressed when there is no receiver in between.
    nonisolated static let slot: UInt8 = 0xFF

    private(set) var state = State.none { didSet { if state != oldValue { onChange(state) } } }
    var onChange: (State) -> Void = { _ in }
    var onReport: ([UInt8]) -> Void = { _ in }

    private(set) var model: MouseModel?
    var product: Device.Product? {
        func number(_ key: String) -> Int? { device.flatMap { IOHIDDeviceGetProperty($0, key as CFString) as? Int } }
        guard let maker = number(kIOHIDVendorIDKey), let product = number(kIOHIDProductIDKey) else { return nil }
        return .init(maker: maker, number: product)
    }

    private let permission: Permission
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var device: IOHIDDevice?
    private var queue: IOHIDQueue?
    private var wanted = false
    private var outbox = Outbox()
    private var answerTimer: Timer?
    private let log = Logger(subsystem: "local.toggles", category: "bluetooth mouse")

    init(permission: Permission = .inputMonitoring) { self.permission = permission }

    /// Watches for the mouse, which needs no permission. Must stay alive afterwards: the callbacks, which run on the main
    /// thread, point to it.
    func start() {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: 0x046D, kIOHIDTransportKey: "Bluetooth Low Energy", kIOHIDDeviceUsagePageKey: 0xFF43, kIOHIDDeviceUsageKey: 0x0202,
        ] as CFDictionary)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { me, _, _, device in
            nonisolated(unsafe) let me = me, device = device
            MainActor.assumeIsolated { Unmanaged<BluetoothMouse>.fromOpaque(me!).takeUnretainedValue().connected(device) }
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { me, _, _, device in
            nonisolated(unsafe) let me = me, device = device
            MainActor.assumeIsolated { Unmanaged<BluetoothMouse>.fromOpaque(me!).takeUnretainedValue().disconnected(device) }
        }, me)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    /// Opens or closes the channel: on while any feature needs it. Call again to try once more, such as after the permission has been given.
    func use(_ on: Bool) {
        wanted = on
        guard let device else { return }
        if on { open(device) } else { finish(); close(device); state = .off }
    }

    /// Sends what is still waiting, such as giving a button back, because the channel is about to be closed. Usually there is nothing.
    /// The mouse misses a message that comes right after another, so it leaves some time before each, and sends the last one twice.
    func finish() {
        guard queue != nil, let device else { return }
        let left = outbox.empty()
        for bytes in left + left.suffix(1) {
            usleep(60_000)
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(bytes[0]), bytes, bytes.count)
        }
    }

    func send(_ bytes: [UInt8]) {
        if queue != nil { perform(outbox.add(bytes)) }
    }

    private func perform(_ step: Outbox.Step) {
        switch step {
        case .nothing: break
        case .send(let bytes):
            guard let device else { return }
            let result = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(bytes[0]), bytes, bytes.count)
            note("sent", bytes, result == kIOReturnSuccess ? "" : "error \(String(UInt32(bitPattern: result), radix: 16))")
        case .gaveUp:
            if let device { close(device) }
            return failed("no answer")
        }
        // The timer runs only while an answer is expected.
        answerTimer?.invalidate()
        answerTimer = !outbox.isWaiting ? nil : Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.perform(self.outbox.timedOut())
            }
        }
    }

    /// Used only during setup, while an answer is expected, so normal button presses are not logged.
    private func note(_ what: String, _ bytes: [UInt8], _ more: String = "") {
        let start = bytes.prefix(8).map { String($0, radix: 16) }.joined(separator: " ")
        log.notice("\(what, privacy: .public) \(start, privacy: .public) \(more, privacy: .public)")
    }

    private func connected(_ new: IOHIDDevice) {
        guard device == nil, let name = IOHIDDeviceGetProperty(new, kIOHIDProductKey as CFString) as? String,
              let model = MouseModel.all.model(of: name) else { return }
        device = new
        self.model = model
        state = .off
        use(wanted)
    }

    private func disconnected(_ old: IOHIDDevice) {
        guard device === old else { return }
        close(old)
        device = nil
        model = nil
        state = .none
    }

    private func open(_ device: IOHIDDevice) {
        guard queue == nil else { return }
        guard permission.isGiven else { state = .needsPermission; return }
        let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else { return failed("couldn't open: \(String(UInt32(bitPattern: result), radix: 16))") }

        // The one element that holds a whole control message, coming in.
        let elements = IOHIDDeviceCopyMatchingElements(device, [kIOHIDElementUsagePageKey: 0xFF43] as CFDictionary, 0) as? [IOHIDElement] ?? []
        guard let messages = elements.first(where: { IOHIDElementGetType($0).rawValue <= kIOHIDElementTypeInput_ScanCodes.rawValue && IOHIDElementGetReportCount($0) == HIDPP.longLength - 1 }),
              let queue = IOHIDQueueCreate(kCFAllocatorDefault, device, 16, IOOptionBits(kIOHIDQueueOptionsTypeEnqueueAll)) else {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            return failed("no control channel among \(elements.count) elements")
        }
        IOHIDQueueAddElement(queue, messages)
        IOHIDQueueRegisterValueAvailableCallback(queue, { me, _, _ in
            nonisolated(unsafe) let me = me
            MainActor.assumeIsolated { Unmanaged<BluetoothMouse>.fromOpaque(me!).takeUnretainedValue().read() }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDQueueScheduleWithRunLoop(queue, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDQueueStart(queue)
        self.queue = queue
        log.notice("ready")
        state = .ready
    }

    private func read() {
        while let queue, let value = IOHIDQueueCopyNextValueWithTimeout(queue, 0) {
            let length = IOHIDValueGetLength(value)
            guard length == HIDPP.longLength - 1 else { log.notice("odd message of \(length) bytes"); continue }
            let report = HIDPP.restored(UnsafeBufferPointer(start: IOHIDValueGetBytePtr(value), count: length), slot: Self.slot)
            if outbox.isWaiting {
                note("heard", report)
                perform(outbox.heard(report))
            }
            onReport(report)
        }
    }

    private func close(_ device: IOHIDDevice) {
        outbox = Outbox()
        answerTimer?.invalidate()
        answerTimer = nil
        guard let queue else { return }
        IOHIDQueueStop(queue)
        IOHIDQueueUnscheduleFromRunLoop(queue, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        self.queue = nil
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func failed(_ reason: String) {
        log.notice("\(reason, privacy: .public)")
        state = .failed
    }
}
