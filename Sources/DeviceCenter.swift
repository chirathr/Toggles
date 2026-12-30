import AppKit
import Observation

/// Mice on the Logitech receiver, the MX Master's thumb button, Bluetooth devices and the INZONE headset.
@MainActor @Observable
final class DeviceCenter: Feature {
    private(set) var mice = Mice()
    private(set) var accessories: [Accessory] = []
    private(set) var headset: Headset?
    private(set) var bluetoothMouse = BluetoothMouse.State.none
    private(set) var thumbOn: Bool

    private let settings: Settings
    private let permission: Permission
    private let receiver: any ReceiverLink
    private let bluetooth: any BluetoothMouseLink
    private let headsetLink: any HeadsetPort
    private let accessoryWatch: any AccessorySource
    private var button = ThumbButton()
    private var visibility = Visibility()

    init(settings: Settings, permission: Permission = .inputMonitoring, receiver: any ReceiverLink = Receiver(), bluetooth: any BluetoothMouseLink = BluetoothMouse(),
         headset: any HeadsetPort = HeadsetLink(), accessories: any AccessorySource = AccessoryWatch()) {
        self.settings = settings
        self.permission = permission
        self.receiver = receiver
        self.bluetooth = bluetooth
        headsetLink = headset
        accessoryWatch = accessories
        thumbOn = settings.thumbOn
    }

    func start() {
        receiver.onConnect = { [weak self] in self?.setUpMice() }
        receiver.onDisconnect = { [weak self] in self?.mice.disconnectAll() }
        receiver.onReport = { [weak self] in self?.handle($0) }
        receiver.start()

        bluetooth.onChange = { [weak self] state in
            self?.bluetoothMouse = state
            self?.updateButton()
            if state == .ready { self?.permission.granted() } else if state == .needsPermission { self?.waitForBluetoothMouse() }
        }
        bluetooth.onReport = { [weak self] in self?.handleButton($0) }
        bluetooth.use(thumbOn)
        bluetooth.start()

        headsetLink.onChange = { [weak self] now in if self?.headset != now { self?.headset = now } }
    }

    /// The thumb button works all the time, and the headset only while Devices can be seen. Accessories are needed
    /// even with Devices closed, because its row warns about low batteries.
    func visibilityChanged(from old: Visibility, to now: Visibility) {
        visibility = now
        if now.justOpened(since: old) {
            readAccessories()
            accessoryWatch.watch { [weak self] in self?.readAccessories() }
            if bluetoothMouse == .needsPermission || bluetoothMouse == .failed { bluetooth.use(thumbOn) }
            refreshMice()
        } else if !now.panelOpen, old.panelOpen {
            accessoryWatch.stop()
        }
        if !now.shows(.devices) { headsetLink.close() } else if !old.shows(.devices) { headsetLink.refresh() }
    }

    func secondPassed() {
        if visibility.shows(.devices) { headsetLink.refresh() }
    }

    func macWoke() { setUpMice() }

    func appQuits() {
        if thumbOn { perform(button.release()) }
    }

    // MARK: Thumb button and mice

    func setThumb(on: Bool) {
        thumbOn = on
        settings.thumbOn = on
        if !on {
            perform(button.release())
            button = ThumbButton()
        }
        bluetooth.use(on)
        updateButton()
    }

    private func setUpMice() {
        refreshMice()
        if thumbOn { perform(button.setUpAgain()) }
    }

    private func refreshMice() {
        for slot in Mice.slots { mice.refresh(slot: slot).forEach(receiver.send) }
    }

    private func handle(_ report: [UInt8]) {
        var updated = mice
        updated.handle(report).forEach(receiver.send)
        if updated != mice { mice = updated }  // redraw only when something changed
        updateButton()
        // The receiver calls itself the same as a mouse on Bluetooth, so leave out what it says itself.
        if report.count > 1, Mice.slots.contains(report[1]) { handleButton(report) }
    }

    private func handleButton(_ report: [UInt8]) {
        if thumbOn { perform(button.handle(report)) }
    }

    /// Tells the thumb button logic which mice there are, on the receiver and by Bluetooth.
    private func updateButton() {
        let slots = mice.thumbButtonSlots.union(bluetooth.state == .ready ? [BluetoothMouse.slot] : [])
        if thumbOn, slots != button.slots { perform(button.use(slots: slots)) }
    }

    func allowBluetoothMouse() {
        waitForBluetoothMouse()
        permission.request()
    }

    private func waitForBluetoothMouse() {
        permission.wait(self) { [weak self] in
            if let self, self.bluetoothMouse == .needsPermission { self.bluetooth.use(self.thumbOn) }
        }
    }

    /// Mice on the receiver, without those that are now connected by Bluetooth instead.
    var receiverMice: [Mouse] {
        mice.known.filter { mouse in
            mouse.connected || !accessories.contains { $0.name.lowercased().hasPrefix((mouse.name ?? "").lowercased()) }
        }
    }

    private func readAccessories() {
        let now = accessoryWatch.read()
        if now != accessories { accessories = now }
    }

    private func perform(_ actions: [Action]) {
        for action in actions {
            switch action {
            case .send(let bytes): bytes[1] == BluetoothMouse.slot ? bluetooth.send(bytes) : receiver.send(bytes)
            case .showMissionControl: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
            }
        }
    }
}
