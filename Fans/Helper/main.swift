// The fan helper. It runs as an administrator, because macOS lets nobody else set the fans, so it does very little.
//
// It takes no instructions. While Toggles keeps a connection open, the fans run in Cool mode. Without one, macOS is in
// charge. The most another program could do with it is choose between those two.

import Foundation
import IOKit.pwr_mgt
import XPC

final class Helper: @unchecked Sendable {  // everything happens on one queue
    static let name = "local.toggles.fans"
    let queue = DispatchQueue(label: name)
    private let control = FanControl(chip: FanWriter())
    private var peers: [ObjectIdentifier: xpc_connection_t] = [:]  // those that asked for Cool
    private var open: Set<ObjectIdentifier> = []  // all of them. Any program can connect, so there is a limit
    /// The last question of each. Any earlier ones are dropped, so that nobody can fill the memory with them.
    private var unanswered: [ObjectIdentifier: (peer: xpc_connection_t, question: xpc_object_t)] = [:]
    private var listener: xpc_connection_t?
    private var timer: DispatchSourceTimer?
    private var signals: [DispatchSourceSignal] = []
    private var powerPort: io_connect_t = 0
    private var asleep = false

    func run() {
        control.end()  // in case an earlier run was cut short
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler { self.quit() }
            source.resume()
            signals.append(source)
        }
        watchSleep()
        let listener = xpc_connection_create_mach_service(Self.name, queue, UInt64(XPC_CONNECTION_MACH_SERVICE_LISTENER))
        xpc_connection_set_event_handler(listener) { event in
            if xpc_get_type(event) == XPC_TYPE_CONNECTION { self.accept(event) }
        }
        xpc_connection_resume(listener)
        self.listener = listener
        quitWhenIdle()
    }

    private func accept(_ peer: xpc_connection_t) {
        guard open.count < 4 else { return xpc_connection_cancel(peer) }
        let id = ObjectIdentifier(peer)
        open.insert(id)
        xpc_connection_set_target_queue(peer, queue)
        xpc_connection_set_event_handler(peer) { event in
            if xpc_get_type(event) == XPC_TYPE_DICTIONARY {
                // The contents don't matter. The answer, once it is known, says whether Cool mode is on.
                self.peers[id] = peer
                self.unanswered[id] = (peer, event)
                if self.control.inControl { self.answer(true) } else { self.start() }
            } else {  // Toggles has let go, quit or crashed
                self.open.remove(id)
                self.unanswered[id] = nil
                if self.peers.removeValue(forKey: id) != nil, self.peers.isEmpty { self.stop() }
            }
        }
        xpc_connection_resume(peer)
    }

    private func answer(_ cool: Bool) {
        for (peer, question) in unanswered.values {
            guard let reply = xpc_dictionary_create_reply(question) else { continue }
            xpc_dictionary_set_bool(reply, "cool", cool)
            xpc_connection_send_message(peer, reply)
        }
        unanswered = [:]
    }

    /// Does nothing if it is already starting, or until the Mac wakes. The queue stays free while macOS lets go of the
    /// fans, so quitting, sleep and lost connections are always dealt with at once.
    private func start() {
        guard timer == nil, !asleep, !peers.isEmpty else { return }
        guard control.begin() else { return stop() }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { if self.control.step() { self.scheduleStep() } else { self.stop() } }
        self.timer = timer
        scheduleStep()
        timer.resume()
    }

    private func scheduleStep() {
        if control.inControl { answer(true) }
        timer?.schedule(deadline: .now() + control.pace, leeway: .milliseconds(control.inControl ? 300 : 50))
    }

    /// Back to macOS first. Then tell Toggles, by answering and closing the connections.
    private func stop() {
        release()
        answer(false)
        for peer in peers.values { xpc_connection_send_barrier(peer) { xpc_connection_cancel(peer) } }  // once the answer has gone
        peers = [:]
        quitWhenIdle()
    }

    @discardableResult
    private func release() -> Bool {
        timer?.cancel()
        timer = nil
        return control.end()
    }

    /// If the fans couldn't be given back, it says it failed. macOS then starts it again, and it tries again.
    private func quit() { exit(release() ? 0 : 1) }

    /// macOS starts the helper again when it is needed.
    private func quitWhenIdle() {
        queue.asyncAfter(deadline: .now() + 10) { if self.peers.isEmpty { self.quit() } }
    }

    private func watchSleep() {
        var port: IONotificationPortRef?
        var notifier: io_object_t = 0
        powerPort = IORegisterForSystemPower(Unmanaged.passUnretained(self).toOpaque(), &port, { me, _, message, argument in
            Unmanaged<Helper>.fromOpaque(me!).takeUnretainedValue().power(message, argument)
        }, &notifier)
        if let port { IONotificationPortSetDispatchQueue(port, queue) }
    }

    private func power(_ message: UInt32, _ argument: UnsafeMutableRawPointer?) {
        switch message {
        case 0xE000_0270:  // may it sleep? always
            IOAllowPowerChange(powerPort, Int(bitPattern: argument))
        case 0xE000_0280:  // going to sleep
            asleep = true
            release()
            IOAllowPowerChange(powerPort, Int(bitPattern: argument))
        case 0xE000_0300:  // awake again
            asleep = false
            start()
        default: break
        }
    }
}

let helper = Helper()
helper.queue.async { helper.run() }
dispatchMain()
