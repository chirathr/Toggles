import Foundation
import XPC

@MainActor
protocol FanSwitch: AnyObject {
    var isInstalled: Bool { get }
    /// Whether this Mac has fans, and a chip that Cool knows.
    var isSupported: Bool { get }
    var onChange: (FanLink.State) -> Void { get set }
    func start()
    func stop()
}

/// Holds a connection to the fan helper, which keeps the fans in Cool mode for as long as it is open.
/// If Toggles quits or crashes, macOS closes it, and the helper gives the fans back.
@MainActor
final class FanLink: FanSwitch {
    enum State: Equatable { case automatic, starting, cool, failed }

    /// Where Fan Helper Setup puts the helper. Toggles can't read it, only see that it is there.
    var isInstalled: Bool { access("/Library/PrivilegedHelperTools/local.toggles.fans", F_OK) == 0 || errno != ENOENT }

    private(set) lazy var isSupported = SensorChip().canCool

    private(set) var state = State.automatic { didSet { if state != oldValue { onChange(state) } } }
    var onChange: (State) -> Void = { _ in }
    private var connection: xpc_connection_t?
    private var retries = 0

    func start() {
        guard connection == nil, isInstalled else { return }
        retries = 1
        connect()
    }

    func stop() {
        let old = connection
        connection = nil
        old.map(xpc_connection_cancel)
        state = .automatic
    }

    private func connect() {
        state = .starting
        let new = xpc_connection_create_mach_service("local.toggles.fans", .main, 0)
        connection = new
        let id = ObjectIdentifier(new)
        xpc_connection_set_event_handler(new) { [weak self] event in
            guard xpc_get_type(event) == XPC_TYPE_ERROR else { return }
            MainActor.assumeIsolated { self?.closed(id) }
        }
        xpc_connection_resume(new)
        // Taking over from macOS needs a few seconds.
        xpc_connection_send_message_with_reply(new, xpc_dictionary_create_empty(), .main) { [weak self] reply in
            let works = xpc_get_type(reply) == XPC_TYPE_DICTIONARY && xpc_dictionary_get_bool(reply, "cool")
            let refused = xpc_get_type(reply) == XPC_TYPE_DICTIONARY && !works
            MainActor.assumeIsolated {
                guard let self, self.isCurrent(id) else { return }
                if works { self.state = .cool }
                if refused { self.fail() }
            }
        }
    }

    private func isCurrent(_ id: ObjectIdentifier) -> Bool { connection.map(ObjectIdentifier.init) == id }

    /// The helper stopped, so macOS has the fans. It may just have been quitting when we called, so try once more.
    private func closed(_ id: ObjectIdentifier) {
        guard isCurrent(id) else { return }
        guard state == .starting, retries > 0 else { return fail() }
        retries -= 1
        connection.map(xpc_connection_cancel)
        connection = nil
        connect()
    }

    private func fail() {
        connection.map(xpc_connection_cancel)
        connection = nil
        state = .failed
    }
}
