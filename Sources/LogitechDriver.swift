import AppKit
import Observation

/// Mice on a Logitech receiver, and the thumb button of the MX Master, there and over Bluetooth.
/// The battery of a mouse on Bluetooth comes from macOS, so here that mouse is only an addition.
@MainActor @Observable
final class LogitechDriver: DeviceDriver {
    private(set) var devices: [Device] = []

    // What `devices` is made of.
    @ObservationIgnored private(set) var mice = Mice() { didSet { update() } }
    @ObservationIgnored private(set) var bluetoothMouse = BluetoothMouse.State.none { didSet { update() } }
    @ObservationIgnored private(set) var thumbOn: Bool { didSet { update() } }

    private let settings: Settings
    private let permission: Permission
    private let receiver: any ReceiverLink
    private let bluetooth: any BluetoothMouseLink
    @ObservationIgnored private var button = ThumbButton()

    init(settings: Settings, permission: Permission = .inputMonitoring, receiver: any ReceiverLink = Receiver(), bluetooth: any BluetoothMouseLink = BluetoothMouse()) {
        self.settings = settings
        self.permission = permission
        self.receiver = receiver
        self.bluetooth = bluetooth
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
    }

    /// The thumb button works all the time, and the mice announce changes by themselves. They are only asked when the panel opens.
    func visibilityChanged(from old: Visibility, to now: Visibility) {
        guard now.justOpened(since: old) else { return }
        if bluetoothMouse == .needsPermission || bluetoothMouse == .failed { bluetooth.use(thumbOn) }
        refreshMice()
    }

    func macWoke() { setUpMice() }

    func appQuits() {
        if thumbOn { perform(button.release()) }
    }

    // MARK: What the panel shows

    private static let thumb = "thumb"

    private func update() {
        let thumb = DeviceControl(id: Self.thumb, title: "Thumb button", detail: "Opens Mission Control", kind: .switch(thumbOn))
        var now = mice.known.map { mouse in
            Device(id: "receiver-\(mouse.slot)", symbol: "computermouse.fill", name: mouse.name ?? "Mouse", detail: mouse.connected ? nil : "Asleep or off",
                   battery: .init(percent: mouse.percent, charging: mouse.charging), isReachable: mouse.connected,
                   controls: mouse.connected && mouse.hasThumbButton ? [thumb] : [])
        }
        if bluetoothMouse != .none {
            now.append(Device(id: "bluetooth-mouse", symbol: "computermouse.fill", name: "MX Master", controls: [thumb], problem: thumbOn ? bluetoothProblem : nil,
                              product: bluetooth.product, isAddition: true))
        }
        devices = now
    }

    private var bluetoothProblem: Device.Problem? {
        switch bluetoothMouse {
        case .needsPermission: .init(text: "Over Bluetooth, the thumb button needs Input Monitoring.", button: "Allow…", summary: "Needs permission")
        case .failed: .init(text: "Couldn't reach the thumb button. Switch the mouse off and on.")
        case .none, .off, .ready: nil
        }
    }

    /// There is one setting for all mice with a thumb button.
    func set(_ control: DeviceControl, of id: Device.ID) {
        if control.id == Self.thumb, case .switch(let on) = control.kind { setThumb(on: on) }
    }

    func solveProblem(of id: Device.ID) {
        waitForBluetoothMouse()
        permission.request()
    }

    // MARK: Thumb button and mice

    private func setThumb(on: Bool) {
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
        mice.handle(report).forEach(receiver.send)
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

    private func waitForBluetoothMouse() {
        permission.wait(self) { [weak self] in
            if let self, self.bluetoothMouse == .needsPermission { self.bluetooth.use(self.thumbOn) }
        }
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
