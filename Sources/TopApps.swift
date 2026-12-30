import AppKit
import XPC

/// The apps using the most CPU and memory, from the activity helper. Runs only while its section is open.
@MainActor
final class TopApps: ObservableObject {
    enum Quitting: Equatable { case asked, refused, confirming }

    /// Nil until the first real look.
    @Published private(set) var shown: [AppUsage]?
    @Published private(set) var quitting: [String: Quitting] = [:]
    @Published private(set) var failed = false
    @Published var byMemory = false { didSet { arrange() } }
    @Published var showsTen = false { didSet { arrange() } }
    /// While the pointer is over the list, rows stay where they are, so that a click can't land on the wrong app.
    var isPointedAt = false { didSet { if !isPointedAt, oldValue { arrange() } } }
    private(set) var apps: [AppUsage] = []

    private var connection: xpc_connection_t?
    private var timer: Timer?
    private var looks = 0
    private var askedAt: [String: Date] = [:]
    private var icons: [String: NSImage] = [:]

    private func arrange(keepingOrder: Bool = false) {
        guard looks > 1 else { return }
        if keepingOrder, let shown {
            self.shown = shown.compactMap { old in apps.first { $0.path == old.path } }
        } else {
            shown = Array(apps.sorted { byMemory ? ($0.memory, $1.path) > ($1.memory, $0.path) : ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }.prefix(showsTen ? 10 : 5))
        }
    }

    func start() {
        guard connection == nil else { return }
        failed = false
        let new = xpc_connection_create("local.toggles.activity", nil)
        let id = ObjectIdentifier(new)
        xpc_connection_set_target_queue(new, .main)
        xpc_connection_set_event_handler(new) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.connection.map(ObjectIdentifier.init) == id { self.stop(); self.failed = true } }
        }
        xpc_connection_resume(new)
        connection = new
        refresh()
        // CPU use needs two looks, so take the second one soon.
        schedule(after: 0.7)
    }

    /// Closing the connection also ends the helper.
    func stop() {
        timer?.invalidate()
        timer = nil
        connection.map(xpc_connection_cancel)
        connection = nil
        apps = []
        looks = 0
        shown = nil
        isPointedAt = false
        if !quitting.isEmpty { quitting = [:] }
        askedAt = [:]
        icons = [:]
    }

    func quit(_ app: AppUsage) {
        quitting[app.path] = .asked
        askedAt[app.path] = Date()
        send(quit: app.path, force: false)
    }

    func confirm(_ app: AppUsage, _ on: Bool) { quitting[app.path] = on ? .confirming : .refused }

    func forceQuit(_ app: AppUsage) {
        quitting[app.path] = .asked
        askedAt[app.path] = Date()
        send(quit: app.path, force: true)
    }

    func icon(_ app: AppUsage) -> NSImage? {
        guard app.isApp else { return nil }
        if let known = icons[app.path] { return known }
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        icons[app.path] = icon
        return icon
    }

    private func schedule(after seconds: Double) {
        let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
                self?.schedule(after: 2)
            }
        }
        next.tolerance = 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func send(quit path: String, force: Bool) {
        guard let connection else { return }
        let message = xpc_dictionary_create_empty()
        xpc_dictionary_set_string(message, "quit", path)
        xpc_dictionary_set_bool(message, "force", force)
        xpc_connection_send_message(connection, message)
    }

    private func refresh() {
        guard let connection else { return }
        let id = ObjectIdentifier(connection)
        xpc_connection_send_message_with_reply(connection, xpc_dictionary_create_empty(), .main) { [weak self] reply in
            guard xpc_get_type(reply) == XPC_TYPE_DICTIONARY, let list = xpc_dictionary_get_value(reply, "apps"), xpc_get_type(list) == XPC_TYPE_ARRAY else { return }
            let apps = (0..<xpc_array_get_count(list)).compactMap { AppUsage(xpc_array_get_value(list, $0)) }
            MainActor.assumeIsolated { if let self, self.connection.map(ObjectIdentifier.init) == id { self.update(apps) } }
        }
    }

    private func update(_ now: [AppUsage]) {
        apps = now
        looks += 1
        arrange(keepingOrder: isPointedAt)
        guard !quitting.isEmpty else { return }
        for (path, state) in quitting {
            let waited = Date().timeIntervalSince(askedAt[path] ?? .distantPast)
            if !now.contains(where: { $0.path == path }) || (state == .refused && waited > 40) {
                quitting[path] = nil  // it has gone, or was asked so long ago that it chose to stay
            } else if state == .asked, waited > 6 {
                quitting[path] = .refused
            }
        }
    }
}
