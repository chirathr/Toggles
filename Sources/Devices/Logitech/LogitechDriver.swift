import AppKit
import Observation

/// Mice on a Logitech receiver, and what can be changed on some of them, there and over Bluetooth.
/// Which mice and what is in MouseModel.swift. Here, no feature is known by name.
/// The battery of a mouse on Bluetooth comes from macOS, so here that mouse is only an addition.
@MainActor @Observable
final class LogitechDriver: DeviceDriver {
    private(set) var devices: [Device] = []

    // What `devices` is made of.
    @ObservationIgnored private(set) var mice = Mice() { didSet { update() } }
    @ObservationIgnored private(set) var bluetoothMouse = BluetoothMouse.State.none { didSet { update() } }
    /// One for all mice that have it, so there is one setting, too.
    @ObservationIgnored private(set) var features: [any MouseFeature] = []
    /// While it isn't, a reply that arrives late says nothing about the mice of the next receiver.
    @ObservationIgnored private var isPluggedIn = false

    private let settings: Settings
    private let models: [MouseModel]
    private let permission: Permission
    private let receiver: any ReceiverLink
    private let bluetooth: any BluetoothMouseLink

    init(settings: Settings, models: [MouseModel] = MouseModel.all, permission: Permission = .inputMonitoring,
         receiver: any ReceiverLink = Receiver(), bluetooth: any BluetoothMouseLink = BluetoothMouse()) {
        self.settings = settings
        self.models = models
        self.permission = permission
        self.receiver = receiver
        self.bluetooth = bluetooth
        for type in models.flatMap(\.features) where !features.contains(where: { Swift.type(of: $0) == type }) {
            features.append(type.init(settings))
        }
    }

    func start() {
        receiver.onConnect = { [weak self] in
            self?.isPluggedIn = true
            self?.setUpMice()
        }
        receiver.onDisconnect = { [weak self] in
            self?.isPluggedIn = false
            self?.mice.disconnectAll()
            self?.updateSlots()  // so that no feature takes the mice of another receiver for these
        }
        receiver.onReport = { [weak self] in if self?.isPluggedIn == true { self?.handle($0) } }
        receiver.start()

        bluetooth.onChange = { [weak self] state in
            self?.bluetoothMouse = state
            self?.updateSlots()
            if state == .ready { self?.permission.granted() } else if state == .needsPermission { self?.waitForBluetoothMouse() }
        }
        bluetooth.onReport = { [weak self] report in self?.tellFeatures { $0.handle(report) } }
        useBluetooth()
        bluetooth.start()
    }

    /// The features work all the time, and the mice announce changes by themselves. They are only asked when the panel opens.
    func visibilityChanged(from old: Visibility, to now: Visibility) {
        guard now.justOpened(since: old) else { return }
        if bluetoothMouse == .needsPermission || bluetoothMouse == .failed { useBluetooth() }
        refreshMice()
    }

    func macWoke() { setUpMice() }

    func appQuits() {
        tellFeatures { $0.release() }
        bluetooth.finish()
    }

    // MARK: What the panel shows

    private func update() {
        var now = mice.known.map { mouse in
            Device(id: "receiver-\(mouse.slot)", symbol: "computermouse.fill", name: mouse.name ?? "Mouse", detail: mouse.connected ? nil : "Asleep or off",
                   battery: .init(percent: mouse.percent, charging: mouse.charging), isReachable: mouse.connected,
                   controls: mouse.connected ? features(of: model(of: mouse)).map(\.control) : [])
        }
        if bluetoothMouse != .none, let model = bluetooth.model {
            let features = features(of: model)
            now.append(Device(id: "bluetooth-mouse", symbol: "computermouse.fill", name: model.name, controls: features.map(\.control),
                              problem: bluetoothProblem(for: features.filter(\.isOn)), product: bluetooth.product, isAddition: true))
        }
        devices = now
    }

    private func bluetoothProblem(for features: [any MouseFeature]) -> Device.Problem? {
        guard !features.isEmpty else { return nil }
        let names = features.map { "the \($0.control.title.lowercased())" }.joined(separator: " and ")
        return switch bluetoothMouse {
        case .needsPermission: .init(text: "Over Bluetooth, \(names) need\(features.count == 1 ? "s" : "") Input Monitoring.", button: "Allow…", summary: "Needs permission")
        case .failed: .init(text: "Couldn't reach \(names). Switch the mouse off and on.")
        case .none, .off, .ready: nil
        }
    }

    func set(_ control: DeviceControl, of id: Device.ID) {
        guard let index = features.firstIndex(where: { $0.control.id == control.id }) else { return }
        let actions = features[index].set(control.kind)
        features[index].save(in: settings)
        update()
        if features[index].isOn {
            perform(actions, for: features[index])
        } else {
            perform(features[index].release(), for: features[index])
            _ = features[index].use(slots: [])  // so that it is set up afresh when it is turned on again
        }
        useBluetooth()
        updateSlots()
    }

    func solveProblem(of id: Device.ID) {
        waitForBluetoothMouse()
        permission.request()
    }

    // MARK: Which mice have which features

    /// Nil for most mice, and until a mouse has said its name, since it may be a different one.
    private func model(of mouse: Mouse) -> MouseModel? { mouse.currentName.flatMap(models.model) }

    private func features(of model: MouseModel?) -> [any MouseFeature] {
        features.filter { model?.has($0) == true }
    }

    /// The mice on which this feature may change something, on the receiver and by Bluetooth.
    private func slots(for feature: any MouseFeature) -> Set<UInt8> {
        var slots = Set(mice.known.filter { model(of: $0)?.has(feature) == true }.map(\.slot))
        if bluetooth.state == .ready, bluetooth.model?.has(feature) == true { slots.insert(BluetoothMouse.slot) }
        return slots
    }

    private func updateSlots() {
        for index in features.indices where features[index].isOn {
            let slots = slots(for: features[index])
            if slots != features[index].slots { perform(features[index].use(slots: slots), for: features[index]) }
        }
    }

    // MARK: Talking to them

    private func setUpMice() {
        refreshMice()
        tellFeatures { $0.setUpAgain() }
    }

    private func refreshMice() {
        for slot in Mice.slots { mice.refresh(slot: slot).forEach(receiver.send) }
    }

    private func handle(_ report: HIDPP.Message) {
        mice.handle(report).forEach(receiver.send)
        updateSlots()
        // The receiver calls itself the same as a mouse on Bluetooth, so leave out what it says itself.
        if let slot = HIDPP.Report(report)?.slot, Mice.slots.contains(slot) { tellFeatures { $0.handle(report) } }
    }

    private func tellFeatures(_ news: (inout any MouseFeature) -> [Action]) {
        for index in features.indices where features[index].isOn { perform(news(&features[index]), for: features[index]) }
    }

    /// Bluetooth needs a permission, so it is used only while something is on.
    private func useBluetooth() { bluetooth.use(features.contains(where: \.isOn)) }

    private func waitForBluetoothMouse() {
        permission.wait(self) { [weak self] in
            if let self, self.bluetoothMouse == .needsPermission { self.useBluetooth() }
        }
    }

    private func perform(_ actions: [Action], for feature: any MouseFeature) {
        for action in actions {
            switch action {
            case .send(let message):
                // Whatever a feature says, no other mouse is ever sent it.
                guard let slot = HIDPP.Report(message)?.slot, slots(for: feature).contains(slot) else { continue }
                slot == BluetoothMouse.slot ? bluetooth.send(message) : receiver.send(message)
            case .showMissionControl: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
            }
        }
    }
}
