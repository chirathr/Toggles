import Observation
import ServiceManagement

/// Opens Toggles at login. macOS keeps the setting, which can also be changed in System Settings.
@MainActor @Observable
final class LoginFeature: Feature {
    private(set) var isOn = false
    private(set) var problem: String?

    private let item: any LoginItem

    init(item: any LoginItem = SMAppService.mainApp) { self.item = item }

    func start() { update() }

    /// Does nothing by itself. It may have been changed elsewhere since the panel was last open.
    func visibilityChanged(from old: Visibility, to now: Visibility) {
        if now.justOpened(since: old) { update() }
    }

    func set(on: Bool) {
        problem = nil
        do {
            if on { try item.register() } else { try item.unregister() }
        } catch {
            problem = "Couldn't change this. Use System Settings → General → Login Items."
        }
        if item.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        update()
    }

    private func update() {
        let new = item.status == .enabled
        if new != isOn { isOn = new }
    }
}

protocol LoginItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItem {}
