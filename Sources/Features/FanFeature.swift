import AppKit
import Observation

/// Lets macOS set the fans, or keeps them on Cool with the fan helper.
@MainActor @Observable
final class FanFeature: Feature {
    private(set) var isCool: Bool
    private(set) var state = FanLink.State.automatic
    private(set) var helperInstalled: Bool
    private(set) var isSupported: Bool
    private(set) var wasChanged = false

    private let settings: Settings
    private let fans: any FanSwitch
    private let isUntouched: () -> Bool

    init(settings: Settings, fans: any FanSwitch = FanLink(), isUntouched: @escaping () -> Bool = OwnCode.isUntouched) {
        self.settings = settings
        self.fans = fans
        self.isUntouched = isUntouched
        isCool = settings.coolFans && fans.isSupported
        helperInstalled = fans.isInstalled
        isSupported = fans.isSupported
    }

    func start() {
        fans.onChange = { [weak self] state in
            self?.state = state
            if state == .failed { self?.isCool = false }  // so that Cool can be chosen again. The setting is kept
        }
        checkHelper()
        if isCool { fans.start() }
    }

    /// The fans stay on Cool while hidden. Whether the helper is there matters only to someone looking.
    func visibilityChanged(from old: Visibility, to now: Visibility) {
        if now.showsPanel, !old.showsPanel { checkHelper() }
    }

    func secondPassed() { checkHelper() }

    func set(cool: Bool) {
        isCool = cool
        settings.coolFans = cool
        fans.stop()
        if cool { fans.start() }
    }

    /// Opens the app that installs or removes the helper, because this one is sandboxed and can't.
    func setUpHelper() {
        set(cool: false)
        wasChanged = !isUntouched()
        guard !wasChanged else { return }
        let setup = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Fan Helper Setup.app")
        NSWorkspace.shared.openApplication(at: setup, configuration: NSWorkspace.OpenConfiguration())
    }

    private func checkHelper() {
        let installed = fans.isInstalled
        if installed != helperInstalled { helperInstalled = installed }
        if !installed, isCool { set(cool: false) }
    }
}
