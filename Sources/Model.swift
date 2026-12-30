import AppKit
import ServiceManagement

/// Connects the settings in the panel to the parts that do the work.
@MainActor
final class Model: ObservableObject {
    @Published var mice = Mice()
    @Published var wheelOn: Bool
    @Published var thumbOn: Bool
    @Published var linesPerTick: Int
    @Published var needsPermission = false
    @Published var awakeOn = false
    @Published var awakeTime: AwakeTime
    @Published var awakeUntil: Date?
    @Published var cupShown: Bool
    @Published var startsAtLogin = false
    @Published var loginProblem: String?

    private let settings = UserDefaults.standard
    private let wheel = Wheel()
    private let receiver = Receiver()
    private var button = ThumbButton()
    private var permissionTimer: Timer?
    private let awake = Awake()
    private var awakeTimer: Timer?
    private lazy var cup = Cup { [weak self] in
        guard let self else { return }
        self.setAwake(on: !self.awakeOn)
    }

    init() {
        settings.register(defaults: ["wheelOn": true, "thumbOn": true, "linesPerTick": 3, "cupShown": true])
        wheelOn = settings.bool(forKey: "wheelOn")
        thumbOn = settings.bool(forKey: "thumbOn")
        linesPerTick = min(max(settings.integer(forKey: "linesPerTick"), 0), 10)
        awakeTime = AwakeTime(rawValue: settings.integer(forKey: "awakeMinutes")) ?? .forever
        cupShown = settings.bool(forKey: "cupShown")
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

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.setUpMice()
                self?.endAwakeIfOver()  // the time may have run out while the Mac was asleep
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.thumbOn { self.perform(self.button.release()) } }
        }
        // The menu bar isn't ready for a second icon until the app has finished opening.
        NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateCup() }
        }
        updateLogin()
    }

    // MARK: Wheel

    func setWheel(on: Bool) {
        wheelOn = on
        settings.set(on, forKey: "wheelOn")
        if on { startWheel() } else { wheel.stop(); permissionGranted() }
    }

    func setLinesPerTick(_ lines: Int) {
        linesPerTick = min(max(lines, 0), 10)
        settings.set(linesPerTick, forKey: "linesPerTick")
        Wheel.linesPerTick.store(linesPerTick, ordering: .relaxed)
    }

    private func startWheel() {
        if wheel.start() { return permissionGranted() }
        needsPermission = true
        guard permissionTimer == nil else { return }
        // Keep trying, so that it starts by itself once the permission is given.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.startWheel() }
        }
    }

    private func permissionGranted() {
        needsPermission = false
        permissionTimer?.invalidate()
        permissionTimer = nil
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
    }

    // MARK: Thumb button and mice

    func setThumb(on: Bool) {
        thumbOn = on
        settings.set(on, forKey: "thumbOn")
        if on { perform(button.use(slots: mice.mxMasterSlots)) } else { perform(button.release()); button = ThumbButton() }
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
        guard thumbOn else { return }
        let masters = mice.mxMasterSlots
        if masters != button.slots { perform(button.use(slots: masters)) }
        perform(button.handle(report))
    }

    private func perform(_ actions: [Action]) {
        for action in actions {
            switch action {
            case .send(let bytes): receiver.send(bytes)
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
        settings.set(time.rawValue, forKey: "awakeMinutes")
        if awakeOn { setAwake(on: true) }  // count from now
    }

    func setCup(shown: Bool) {
        cupShown = shown
        settings.set(shown, forKey: "cupShown")
        updateCup()
    }

    private func updateCup() {
        cup.show(cupShown)
        cup.update(on: awakeOn, detail: awakeDetail)
    }

    var awakeDetail: String {
        guard awakeOn else { return "Off" }
        guard let awakeUntil else { return "On until you turn it off" }
        return "On until \(awakeUntil.formatted(date: .omitted, time: .shortened))"
    }

    private func endAwakeIfOver() {
        if awake.isOver() { setAwake(on: false) }
    }

    private func awakeChanged() {
        awakeOn = awake.isOn
        awakeUntil = awake.until
        updateCup()
        awakeTimer?.invalidate()
        awakeTimer = nil
        guard let until = awake.until else { return }
        let timer = Timer(fire: until, interval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.endAwakeIfOver() }
        }
        RunLoop.main.add(timer, forMode: .common)
        awakeTimer = timer
    }

    // MARK: Panel and login

    func panelOpened() {
        refreshMice()
        updateLogin()
        endAwakeIfOver()
    }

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
