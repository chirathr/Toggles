import AppKit
import Observation

/// Creates the features, and tells all of them what happens. To add one, add it here and to the panel.
@MainActor @Observable
final class Model {
    let wheel: WheelFeature
    let devices: DeviceCenter
    let awake: AwakeFeature
    let fans: FanFeature
    let readings: ReadingsFeature
    let login: LoginFeature
    let topApps: TopApps
    let network: NetworkWatch

    /// Stays as it is when the panel closes, but nothing works for it then. All closed when the app opens.
    private(set) var open: Set<PanelPart> = []

    private let features: [any Feature]
    private let timers: Timers
    private var secondTimer: Timer?
    private var visibility = Visibility() { didSet { if visibility != oldValue { visibilityChanged(from: oldValue) } } }

    convenience init(settings: Settings = Settings()) {
        self.init(wheel: WheelFeature(settings: settings), devices: DeviceCenter(settings: settings), awake: AwakeFeature(settings: settings),
                  fans: FanFeature(settings: settings), readings: ReadingsFeature(settings: settings), login: LoginFeature(), topApps: TopApps(), network: NetworkWatch())
    }

    init(wheel: WheelFeature, devices: DeviceCenter, awake: AwakeFeature, fans: FanFeature, readings: ReadingsFeature, login: LoginFeature,
         topApps: TopApps, network: NetworkWatch, timers: Timers = Timers()) {
        (self.wheel, self.devices, self.awake, self.fans) = (wheel, devices, awake, fans)
        (self.readings, self.login, self.topApps, self.network) = (readings, login, topApps, network)
        self.timers = timers
        features = [wheel, devices, awake, fans, readings, login, topApps, network]
    }

    /// Called once, when the app opens.
    func start() {
        features.forEach { $0.start() }
        let workspace = NSWorkspace.shared.notificationCenter
        when(NSWorkspace.didWakeNotification, from: workspace) { $0.features.forEach { $0.macWoke() } }
        when(NSWorkspace.screensDidSleepNotification, from: workspace) { $0.visibility.screenOn = false }
        when(NSWorkspace.screensDidWakeNotification, from: workspace) { $0.visibility.screenOn = true }
        when(NSApplication.willTerminateNotification, from: .default) { $0.features.forEach { $0.appQuits() } }
    }

    func panelOpened() { visibility.panelOpen = true }
    func panelClosed() { visibility.panelOpen = false }

    func toggle(_ part: PanelPart) {
        var now = open
        if now.remove(part) == nil {
            if part.isSection { now = now.filter { !$0.isSection } }
            now.insert(part)
        }
        open = now
        visibility.open = now
    }

    /// The one place that says what can be seen, and that has a timer for it: none while the panel is closed or the screen is off.
    private func visibilityChanged(from old: Visibility) {
        features.forEach { $0.visibilityChanged(from: old, to: visibility) }
        secondTimer?.invalidate()  // a second counts from the last change
        secondTimer = !visibility.showsPanel ? nil : timers.every(1, tolerance: 0.1) { [weak self] in self?.features.forEach { $0.secondPassed() } }
    }

    private func when(_ name: Notification.Name, from center: NotificationCenter, _ action: @escaping @MainActor (Model) -> Void) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { action(self) } } }
    }
}
