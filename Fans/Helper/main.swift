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
    private var peers: [ObjectIdentifier: xpc_connection_t] = [:]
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
        guard peers.count < 4 else { return xpc_connection_cancel(peer) }
        let id = ObjectIdentifier(peer)
        xpc_connection_set_target_queue(peer, queue)
        xpc_connection_set_event_handler(peer) { event in
            if xpc_get_type(event) == XPC_TYPE_DICTIONARY {
                // The contents don't matter. The answer says whether Cool mode is on.
                self.peers[id] = peer
                let works = self.timer != nil || self.start()
                if let reply = xpc_dictionary_create_reply(event) {
                    xpc_dictionary_set_bool(reply, "cool", works)
                    xpc_connection_send_message(peer, reply)
                }
                if !works { xpc_connection_send_barrier(peer) { self.stop() } }  // after the answer has gone
            } else {  // Toggles has let go, quit or crashed
                self.peers[id] = nil
                if self.peers.isEmpty { self.stop() }
            }
        }
        xpc_connection_resume(peer)
    }

    private func start() -> Bool {
        guard !asleep else { return true }  // starts on waking
        guard control.begin() else { return false }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(300))
        timer.setEventHandler { if !self.control.step() { self.stop() } }
        timer.resume()
        self.timer = timer
        return true
    }

    /// Back to macOS. Closing the connections tells Toggles.
    private func stop() {
        timer?.cancel()
        timer = nil
        control.end()
        peers.values.forEach(xpc_connection_cancel)
        peers = [:]
        quitWhenIdle()
    }

    private func quit() {
        control.end()
        exit(0)
    }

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
            timer?.cancel()
            timer = nil
            control.end()
            IOAllowPowerChange(powerPort, Int(bitPattern: argument))
        case 0xE000_0300:  // awake again
            asleep = false
            if !peers.isEmpty, timer == nil, !start() { stop() }
        default: break
        }
    }
}

let helper = Helper()
helper.queue.async { helper.run() }
dispatchMain()
