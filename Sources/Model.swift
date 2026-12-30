import AppKit
import ServiceManagement

/// Connects the settings in the panel to the parts that do the work.
@MainActor
final class Model: ObservableObject {
    @Published var mice = Mice()
    @Published var accessories: [Accessory] = []
    @Published var headset: Headset?
    @Published var bluetoothMouse = BluetoothMouse.State.none
    @Published var wheelOn: Bool
    @Published var thumbOn: Bool
    @Published var linesPerTick: Int
    @Published var needsPermission = false
    @Published var awakeOn = false
    @Published var awakeTime: AwakeTime
    @Published var awakeUntil: Date?
    @Published var shown: Set<BarPart>
    @Published var readings = Readings()
    @Published var coolFans: Bool
    @Published var fanState = FanLink.State.automatic
    @Published var fanHelperInstalled = FanLink.isInstalled
    /// Stays as it is when the panel closes, but nothing is read then. All closed when the app opens.
    @Published var open: Set<PanelPart> = []
    @Published var stayActive = StayActiveTime.off
    @Published var stayActiveFailed = false
    @Published var startsAtLogin = false
    @Published var loginProblem: String?

    let topApps = TopApps()
    let network = NetworkWatch()
    private let settings: Settings
    private let accessibility = Permission.accessibility
    private let inputMonitoring = Permission.inputMonitoring
    private let wheel = Wheel()
    private let receiver = Receiver()
    private let bluetooth = BluetoothMouse()
    private let headsetLink = HeadsetLink()
    private var button = ThumbButton()
    private var permissionTimer: Timer?
    private let awake = Awake()
    private let pointer = StayActive()
    private var awakeTimer: Timer?
    private let fans = FanLink()
    private let sensors = Sensors()
    private var sensorTimer: Timer?
    private var visibility = Visibility() { didSet { if visibility != oldValue { visibilityChanged(from: oldValue) } } }

    init(settings: Settings = Settings()) {
        self.settings = settings
        wheelOn = settings.wheelOn
        thumbOn = settings.thumbOn
        linesPerTick = settings.linesPerTick
        coolFans = settings.coolFans
        awakeTime = settings.awakeTime
        shown = settings.shown
    }

    /// Called once, when the app opens.
    func start() {
        Wheel.linesPerTick.store(linesPerTick, ordering: .relaxed)
        Wheel.onPause = { [weak self] in if self?.wheelOn == true { self?.startWheel() } }
        if wheelOn { startWheel() }

        receiver.onConnect = { [weak self] in self?.setUpMice() }
        receiver.onDisconnect = { [weak self] in self?.mice.disconnectAll() }
        receiver.onReport = { [weak self] in self?.handle($0) }
        receiver.start()

        bluetooth.onChange = { [weak self] state in
            self?.bluetoothMouse = state
            self?.updateButton()
            if state == .ready { self?.inputMonitoring.granted() } else if state == .needsPermission { self?.waitForBluetoothMouse() }
        }
        bluetooth.onReport = { [weak self] in self?.handleButton($0) }
        bluetooth.use(thumbOn)
        bluetooth.start()

        headsetLink.onChange = { [weak self] now in if self?.headset != now { self?.headset = now } }

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.setUpMice()
                self?.endAwakeIfOver()  // the time may have run out while the Mac was asleep
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.thumbOn { self.perform(self.button.release()) } }
        }
        for (name, isOn) in [(NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.screensDidWakeNotification, true)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.visibility.screenOn = isOn }
            }
        }
        pointer.onResult = { [weak self] in self?.pointerMoved($0) }
        fans.onChange = { [weak self] state in
            self?.fanState = state
            if state == .failed { self?.coolFans = false }  // so that Cool can be chosen again. The setting is kept
        }
        checkFanHelper()
        if coolFans { fans.start() }
        sensors.watchBattery { [weak self] in self?.readBattery() }
        sensors.watchPressure { [weak self] in self?.readPressure() }
        readPressure()
        readBattery()
        updateSensors()
        updateLogin()
    }

    // MARK: Wheel

    func setWheel(on: Bool) {
        wheelOn = on
        settings.wheelOn = on
        if on { startWheel() } else { wheel.stop(); stopRetrying() }
    }

    func setLinesPerTick(_ lines: Int) {
        settings.linesPerTick = lines
        linesPerTick = settings.linesPerTick
        Wheel.linesPerTick.store(linesPerTick, ordering: .relaxed)
    }

    private func startWheel() {
        if wheel.start() {
            stopRetrying()
            return accessibility.granted()  // working is the real proof
        }
        needsPermission = true
        accessibility.wait(wheel) { [weak self] in if self?.needsPermission == true { self?.startWheel() } }
        guard permissionTimer == nil else { return }
        // Keep trying, so that it starts by itself once the permission is given.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.startWheel() }
        }
        permissionTimer?.tolerance = 5
    }

    private func stopRetrying() {
        needsPermission = false
        permissionTimer?.invalidate()
        permissionTimer = nil
    }

    func openPrivacySettings() { accessibility.request() }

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
        inputMonitoring.request()
    }

    private func waitForBluetoothMouse() {
        inputMonitoring.wait(bluetooth) { [weak self] in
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
        let now = sensors.accessories()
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

    // MARK: Keep awake (always off when the app opens)

    func setAwake(on: Bool) {
        if on { _ = awake.start(awakeTime) } else { awake.stop() }
        awakeChanged()
    }

    func setAwakeTime(_ time: AwakeTime) {
        awakeTime = time
        settings.awakeTime = time
        if awakeOn { setAwake(on: true) }  // count from now
    }

    var awakeDetail: String {
        guard awakeOn else { return "Off" }
        let active = stayActive == .off ? "" : ", staying active"
        guard let awakeUntil else { return (active.isEmpty ? "On until you turn it off" : "On") + active }
        return "On until \(awakeUntil.formatted(date: .omitted, time: .shortened))\(active)"
    }

    /// Works only while the Mac is kept awake, so choosing it turns that on. Always off when the app opens.
    func setStayActive(_ time: StayActiveTime) {
        stayActive = time
        if time != .off, !awakeOn { setAwake(on: true) } else { updatePointer() }
    }

    private func updatePointer() {
        let time = awakeOn ? stayActive : .off
        stayActiveFailed = time != .off && !accessibility.isGiven
        pointer.start(time)
        if stayActiveFailed { waitToMovePointer() } else if time != .off { accessibility.granted() }
    }

    private func pointerMoved(_ worked: Bool) {
        if stayActiveFailed == worked { stayActiveFailed = !worked }
        if worked { accessibility.granted() } else if !accessibility.isGiven { waitToMovePointer() }
    }

    private func waitToMovePointer() {
        accessibility.wait(pointer) { [weak self] in if self?.stayActiveFailed == true { self?.updatePointer() } }
    }

    private func endAwakeIfOver() {
        if awake.isOver() { setAwake(on: false) }
    }

    private func awakeChanged() {
        awakeOn = awake.isOn
        awakeUntil = awake.until
        updatePointer()
        awakeTimer?.invalidate()
        awakeTimer = nil
        guard let until = awake.until else { return }
        let timer = Timer(fire: until, interval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.endAwakeIfOver() }
        }
        RunLoop.main.add(timer, forMode: .common)
        awakeTimer = timer
    }

    // MARK: Fans

    func setFans(cool: Bool) {
        coolFans = cool
        settings.coolFans = cool
        fans.stop()
        if cool { fans.start() }
    }

    /// Opens the app that installs or removes the helper, because this one is sandboxed and can't.
    func setUpFanHelper() {
        setFans(cool: false)
        let setup = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Fan Helper Setup.app")
        NSWorkspace.shared.openApplication(at: setup, configuration: NSWorkspace.OpenConfiguration())
    }

    private func checkFanHelper() {
        let installed = FanLink.isInstalled
        if installed != fanHelperInstalled { fanHelperInstalled = installed }
        if !installed, coolFans { setFans(cool: false) }
    }

    // MARK: Readings and menu bar

    func set(_ part: BarPart, shown isShown: Bool) {
        if isShown { shown.insert(part) } else { shown.remove(part) }
        settings.set(part, shown: isShown)
        updateSensors()
        readBattery()
    }

    /// Reads now, and then as often as what can be seen needs.
    private func updateSensors() {
        sensorTimer?.invalidate()
        sensorTimer = nil
        guard let pause = visibility.readingPause(numbersInMenuBar: !shown.isDisjoint(with: [.cpu, .power, .memory])) else { return }
        readSensors()
        let timer = Timer(timeInterval: pause, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readSensors() }
        }
        timer.tolerance = visibility.showsPanel ? 0.1 : 5  // lets macOS combine it with other work
        RunLoop.main.add(timer, forMode: .common)
        sensorTimer = timer
    }

    private func readSensors() {
        var now = readings
        if visibility.showsPanel {
            now = sensors.readAll(battery: readings.battery, details: visibility.shows(.details))
            checkFanHelper()
            if visibility.shows(.devices) { headsetLink.refresh() }
        } else {
            if shown.contains(.cpu) { now.cpu = Readings.steady(now.cpu, sensors.cpu(), within: 2) }
            if shown.contains(.power) { now.watts = Readings.steady(now.watts, sensors.watts(), within: 1) }
            if shown.contains(.memory) { sensors.readMemory(into: &now) }
        }
        if now != readings { readings = now }
    }

    /// macOS says when this changes, also with the screen off, and it isn't read again when the screen comes on.
    private func readBattery() {
        guard visibility.panelOpen || shown.contains(.battery) else { return }
        let now = sensors.battery()
        if now != readings.battery { readings.battery = now }
    }

    private func readPressure() {
        let now = sensors.pressure()
        if now != readings.pressure { readings.pressure = now }
    }

    // MARK: Panel and login

    func toggle(_ part: PanelPart) {
        var now = open
        if now.remove(part) == nil {
            if part.isSection { now = now.filter { !$0.isSection } }
            now.insert(part)
        }
        open = now
        visibility.open = now
    }

    /// The one place that starts and stops what is needed only while it can be seen.
    private func visibilityChanged(from old: Visibility) {
        let now = visibility
        if now.panelOpen != old.panelOpen { panelOpenChanged() }
        if !now.shows(.devices) { headsetLink.close() }
        let appeared = [.details, .devices].contains { now.shows($0) && !old.shows($0) }
        if appeared || now.showsPanel != old.showsPanel || now.showsMenuBar != old.showsMenuBar { updateSensors() }
        if now.shows(.apps) { topApps.start() } else { topApps.stop() }
        if now.shows(.network) { network.start() } else { network.stop() }
    }

    /// Accessories are needed even with Devices closed, because its row warns about low batteries.
    private func panelOpenChanged() {
        guard visibility.panelOpen else { return sensors.stopWatchingAccessories() }
        readBattery()
        readAccessories()
        sensors.watchAccessories { [weak self] in self?.readAccessories() }
    }

    func panelOpened() {
        visibility.panelOpen = true
        if needsPermission { startWheel() }
        if stayActiveFailed, accessibility.isGiven { updatePointer() }
        if bluetoothMouse == .needsPermission || bluetoothMouse == .failed { bluetooth.use(thumbOn) }
        refreshMice()
        updateLogin()
        endAwakeIfOver()
    }

    func panelClosed() { visibility.panelOpen = false }

    func setStartsAtLogin(_ on: Bool) {
        loginProblem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginProblem = "Couldn't change this. Use System Settings → General → Login Items."
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        updateLogin()
    }

    private func updateLogin() { startsAtLogin = SMAppService.mainApp.status == .enabled }
}
