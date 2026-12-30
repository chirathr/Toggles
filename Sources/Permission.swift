import AppKit
import ApplicationServices
import IOKit.hid

/// Something that only the user can allow, in System Settings.
///
/// macOS doesn't say when it has been allowed. So whoever finds out calls `granted`, which tells everything that waits for it.
@MainActor
final class Permission {
    /// For the wheel, and for moving the pointer. macOS 27 calls it System & App Protection Override.
    /// The check meant for moving the pointer, CGPreflightPostEventAccess, keeps its first answer until the app restarts. This one doesn't.
    static let accessibility = Permission(page: "Privacy", check: { AXIsProcessTrusted() })

    /// For the thumb button over Bluetooth. macOS shows its question only once, so afterwards only the settings can help.
    static let inputMonitoring = Permission(page: "Privacy_ListenEvent", check: { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted },
                                            ask: { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) })

    private let page: String
    private let check: () -> Bool
    private let ask: () -> Bool
    private let openPage: (URL) -> Void
    private var waiting: [ObjectIdentifier: () -> Void] = [:]

    /// `ask` returns whether it is allowed. Without it, the settings are opened right away.
    init(page: String, check: @escaping () -> Bool, ask: @escaping () -> Bool = { false }, openPage: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        self.page = page
        self.check = check
        self.ask = ask
        self.openPage = openPage
    }

    var isGiven: Bool { check() }

    /// Asks for it, or else opens the page in System Settings where it can be given.
    func request() {
        if ask() { return granted() }
        openPage(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(page)")!)
    }

    /// Calls `then` once, when the permission turns out to have been given. Waiting again replaces the earlier call.
    /// By then `who` may no longer need it, so `then` has to check.
    func wait(_ who: AnyObject, then: @escaping () -> Void) { waiting[ObjectIdentifier(who)] = then }

    /// Call when something that needs the permission has worked, which is the best proof that it has been given.
    func granted() {
        let ready = waiting.values
        waiting = [:]  // first, because some may have to wait again
        ready.forEach { $0() }
    }
}
