// Pretend hardware for testing the real features. No mouse, headset, fan, sensor, permission or login setting is ever touched.
import AppKit
import Observation
import ServiceManagement

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

func finish() -> Never {
    print(failures == 0 ? "All passed" : "\(failures) failed")
    exit(failures == 0 ? 0 : 1)
}

/// Holds timers without ever starting them, so that a test decides when the time has passed.
@MainActor final class FakeTime {
    private var all: [Timer] = []
    var timers: Timers { Timers { [unowned self] in all.append($0) } }
    var running: [Timer] { all.filter(\.isValid) }
    /// In seconds, of those that repeat.
    var pauses: [Double] { running.map(\.timeInterval) }
    func pass() { running.forEach { $0.fire() } }
}

/// A permission that a test gives and takes away.
@MainActor final class FakePermission {
    var given: Bool, requests = 0
    private(set) lazy var permission = Permission(page: "Test", check: { [unowned self] in given }, openPage: { [unowned self] _ in requests += 1 })
    init(given: Bool) { self.given = given }
}

@MainActor final class FakeWheel: ScrollEvents {
    let permission: FakePermission
    var tries = 0, works = false
    init(_ permission: FakePermission) { self.permission = permission }
    func start() -> Bool { tries += 1; works = permission.given; return works }
    func stop() { works = false }
}

@MainActor final class FakeFans: FanSwitch {
    var isInstalled = true, isSupported = true, onChange: (FanLink.State) -> Void = { _ in }
    var state = FanLink.State.automatic { didSet { if state != oldValue { onChange(state) } } }
    func start() { if isInstalled { state = .starting } }
    func stop() { state = .automatic }
}

@MainActor final class FakeSensors: SensorReader {
    var values = Readings(cpu: 50, watts: 8, memoryUsed: 18, memoryTotal: 36, battery: MacBattery(percent: 80, minutesLeft: 90))
    /// What has been read since the last look.
    private var log: [String] = []
    var batteryChanged: () -> Void = {}, pressureChanged: () -> Void = {}

    func reads() -> [String] { defer { log = [] }; return log }
    func watchBattery(_ changed: @escaping () -> Void) { batteryChanged = changed }
    func watchPressure(_ changed: @escaping @MainActor () -> Void) { pressureChanged = changed }
    func pressure() -> MemoryPressure { log.append("pressure"); return values.pressure }
    func battery() -> MacBattery? { log.append("battery"); return values.battery }
    func cpu() -> Double? { log.append("cpu"); return values.cpu }
    func watts() -> Double? { log.append("watts"); return values.watts }
    func readMemory(into now: inout Readings) {
        log.append("memory")
        (now.memoryUsed, now.memoryTotal) = (values.memoryUsed, values.memoryTotal)
    }
    func readAll(battery: MacBattery?, details: Bool) -> Readings {
        log.append(details ? "all and details" : "all")
        var now = values
        now.battery = battery
        return now
    }
}

@MainActor final class FakeReceiver: ReceiverLink {
    var onConnect: () -> Void = {}, onDisconnect: () -> Void = {}, onReport: ([UInt8]) -> Void = { _ in }
    var starts = 0, sent: [[UInt8]] = []
    func start() { starts += 1 }
    func send(_ bytes: [UInt8]) { sent.append(bytes) }

    func hear(_ bytes: [UInt8]) { onReport(bytes + [UInt8](repeating: 0, count: 20 - bytes.count)) }
    /// An MX Master says its name, and where its thumb button is.
    func connectMaster(slot: UInt8 = 1) {
        let name = Array("MX Master 3S".utf8)
        onConnect()
        hear([0x11, slot, 0, 0x01, 3])
        hear([0x11, slot, 3, 0x03, UInt8(name.count)])
        hear([0x11, slot, 3, 0x15] + name)
        hear([0x11, slot, 0, 0x0B, 9])
    }
    /// Whether the last message about the button says that its presses come to us, or go back to normal. Nil if there was none.
    var buttonIsOurs: Bool? { sent.buttonIsOurs }
}

extension [[UInt8]] {
    var buttonIsOurs: Bool? { last { $0[2] == 9 && $0[3] == 0x3B }.map { $0[6] == 3 } }
}

@MainActor final class FakeBluetoothMouse: BluetoothMouseLink {
    var state = BluetoothMouse.State.none { didSet { if state != oldValue { onChange(state) } } }
    var onChange: (BluetoothMouse.State) -> Void = { _ in }, onReport: ([UInt8]) -> Void = { _ in }
    var model = MouseModel.all.first, product: Device.Product?
    var starts = 0, uses: [Bool] = [], sent: [[UInt8]] = [], finishedAfter: Int?
    func start() { starts += 1 }
    func use(_ on: Bool) { uses.append(on) }
    func finish() { finishedAfter = sent.count }
    func send(_ bytes: [UInt8]) { sent.append(bytes) }

    /// The mouse says where its thumb button is.
    func answer() { onReport([0x11, BluetoothMouse.slot, 0, 0x0B, 9] + [UInt8](repeating: 0, count: 15)) }
    var buttonIsOurs: Bool? { sent.buttonIsOurs }
}

@MainActor final class FakeHeadset: HeadsetPort {
    var onChange: (Headset?) -> Void = { _ in }
    var questions = 0, isOpen = false
    func refresh() { questions += 1; isOpen = true }
    func close() { isOpen = false }
}

@MainActor final class FakeAccessories: AccessorySource {
    var list: [Accessory] = [], reads = 0, changed: (() -> Void)?
    func read() -> [Accessory] { reads += 1; return list }
    func watch(_ changed: @escaping @MainActor () -> Void) { self.changed = changed }
    func stop() { changed = nil }
}

/// Devices that don't exist, with every kind of control and a problem. Writes down what it is told.
@MainActor @Observable final class MadeUpDriver: DeviceDriver {
    var devices: [Device]
    @ObservationIgnored private(set) var heard: [String] = []
    init(_ devices: Device...) { self.devices = devices }

    /// What it was told since the last time.
    func news() -> [String] { defer { heard = [] }; return heard }

    func start() { heard.append("start") }
    func visibilityChanged(from old: Visibility, to now: Visibility) { heard.append(now.shows(.devices) ? "seen" : "hidden") }
    func secondPassed() { heard.append("second") }
    func macWoke() { heard.append("woke") }
    func appQuits() { heard.append("quit") }
    func solveProblem(of id: Device.ID) { heard.append("solve \(id)") }
    func set(_ control: DeviceControl, of id: Device.ID) {
        heard.append("\(control.id) of \(id)")
        guard let device = devices.firstIndex(where: { $0.id == id }), let old = devices[device].controls.firstIndex(where: { $0.id == control.id }) else { return }
        devices[device].controls[old] = control
    }

    static let lamp = Device(id: "lamp", symbol: "lightbulb.fill", name: "Desk Lamp", detail: "Made up", battery: .init(percent: 64), controls: [
        DeviceControl(id: "motion", title: "Turn on by itself", detail: "When someone is there", kind: .switch(true)),
        DeviceControl(id: "colour", title: "Colour", kind: .choice(1, of: ["Cold", "Warm", "Like the sky outside"])),
        DeviceControl(id: "light", title: "Brightness", detail: "40%", kind: .slider(40, in: 0...100)),
    ], problem: .init(text: "The lamp is too warm. It should be off for a while.", button: "Turn off…", summary: "Too warm"))
}

@MainActor final class FakeLogin: LoginItem {
    struct Refused: Error {}
    nonisolated(unsafe) var status = SMAppService.Status.notRegistered, refuses = false
    nonisolated func register() throws { if refuses { throw Refused() }; status = .enabled }
    nonisolated func unregister() throws { status = .notRegistered }
}

/// Settings in a throwaway place. A path, because a plain name would leave a file behind in Preferences.
struct FakeStore {
    private let folder = URL.temporaryDirectory.appending(path: "toggles-tests-\(UUID().uuidString)")
    private var place: String { folder.appending(path: "test").path }
    var settings: Settings { Settings(UserDefaults(suiteName: place)!) }

    init() { try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    func remove() {
        UserDefaults(suiteName: place)!.removePersistentDomain(forName: place)
        try! FileManager.default.removeItem(at: folder)
    }
}

/// The whole app, with everything real except what touches the Mac.
@MainActor final class FakeMac {
    let accessibility: FakePermission, inputMonitoring = FakePermission(given: false)
    let wheel: FakeWheel, fans = FakeFans(), sensors = FakeSensors(), login = FakeLogin()
    let receiver = FakeReceiver(), bluetooth = FakeBluetoothMouse(), headset = FakeHeadset(), accessories = FakeAccessories()
    let pointer: StayActive
    let time = (wheel: FakeTime(), awake: FakeTime(), pointer: FakeTime(), readings: FakeTime(), second: FakeTime(), apps: FakeTime(), network: FakeTime())
    /// How long nobody has touched the Mac, and what the clock says.
    var idle = 0.0, clock = Date()
    private(set) var model: Model!
    private(set) var logitech: LogitechDriver!

    init(_ settings: Settings, allowed: Bool = true, prepare: (FakeMac) -> Void = { _ in }) {
        accessibility = FakePermission(given: allowed)
        wheel = FakeWheel(accessibility)
        var idle: () -> Double = { 0 }, clock: () -> Date = { Date() }
        pointer = StayActive(permission: accessibility.permission, idle: { idle() }, timers: time.pointer.timers)
        prepare(self)
        logitech = LogitechDriver(settings: settings, permission: inputMonitoring.permission, receiver: receiver, bluetooth: bluetooth)
        model = Model(
            wheel: WheelFeature(settings: settings, permission: accessibility.permission, wheel: wheel, timers: time.wheel.timers),
            devices: DeviceCenter(drivers: [logitech, BluetoothBatteryDriver(source: accessories), InzoneDriver(link: headset)]),
            awake: AwakeFeature(settings: settings, permission: accessibility.permission, pointer: pointer, timers: time.awake.timers, clock: { clock() }),
            fans: FanFeature(settings: settings, fans: fans, isUntouched: { false }),
            readings: ReadingsFeature(settings: settings, sensors: sensors, timers: time.readings.timers),
            login: LoginFeature(item: login),
            topApps: TopApps(service: "local.toggles.tests.none", isUntouched: { true }, timers: time.apps.timers),  // there is no such helper
            network: NetworkWatch(timers: time.network.timers),
            timers: time.second.timers)
        idle = { [unowned self] in self.idle }
        clock = { [unowned self] in self.clock }
        model.start()
    }

    /// Every timer that is running, except the one that ends Keep awake.
    var timers: [Timer] { [time.wheel, time.pointer, time.readings, time.second, time.apps, time.network].flatMap(\.running) }

    /// Sent only within this program.
    func screen(on: Bool) {
        NSWorkspace.shared.notificationCenter.post(name: on ? NSWorkspace.screensDidWakeNotification : NSWorkspace.screensDidSleepNotification, object: nil)
    }
    func wake() { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil) }
    func quit() { NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil) }
}
