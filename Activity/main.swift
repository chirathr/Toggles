// The activity helper. Toggles' sandbox can't see or quit other programs, so this does it: an XPC service inside Toggles
// that no other program can connect to. It runs as you, not as an administrator, and only while Top apps is open.
//
// It answers two requests: what is using the most, and quit this app. It quits only apps that it has just listed.
// It can't be sandboxed either: macOS then blocks asking an app to quit, and force would be all that is left.

import AppKit
import XPC

@MainActor
final class Activity {
    private var counter = UsageCounter()
    private var paths: [Int32: (started: UInt64, path: String)] = [:]
    private var apps: [String: [NSRunningApplication]] = [:]  // those just listed that may be quit
    private var asked: Set<String> = []  // to quit
    private let toggles = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    private let nanoseconds: Double = {
        var base = mach_timebase_info()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(base.denom)
    }()

    func answer(_ request: xpc_object_t, from peer: xpc_connection_t) {
        if let path = xpc_dictionary_get_string(request, "quit") {
            return quit(String(cString: path), force: xpc_dictionary_get_bool(request, "force"))
        }
        guard let reply = xpc_dictionary_create_reply(request) else { return }
        let list = xpc_array_create_empty()
        for app in top() { xpc_array_append_value(list, app.message) }
        xpc_dictionary_set_value(reply, "apps", list)
        xpc_connection_send_message(peer, reply)
    }

    private func quit(_ path: String, force: Bool) {
        guard let running = apps[path], !UsageCounter.isProtected(path, toggles: toggles) else { return }
        if force {
            guard asked.contains(path) else { return }  // always ask nicely first
            running.forEach { $0.forceTerminate() }
        } else {
            asked.insert(path)
            running.forEach { $0.terminate() }  // the app can still offer to save, or refuse
        }
    }

    private func top() -> [AppUsage] {
        let samples = sample()
        let all = counter.update(samples, at: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        asked.formIntersection(all.map(\.path))
        apps = [:]
        return UsageCounter.top(all, 10, keeping: asked).map { app in
            var app = app
            guard app.isApp, !UsageCounter.isProtected(app.path, toggles: toggles) else { return app }
            let running = samples.filter { $0.path.hasPrefix(app.path + "/Contents/MacOS/") }.compactMap { NSRunningApplication(processIdentifier: $0.pid) }
                .filter { $0.bundleURL?.path == app.path && $0.activationPolicy != .prohibited }
            if !running.isEmpty {
                apps[app.path] = running
                app.canQuit = true
            }
            return app
        }
    }

    /// Your own processes. macOS doesn't tell an ordinary user what the others use.
    private func sample() -> [ProcessSample] {
        var pids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        var seen: [Int32: (started: UInt64, path: String)] = [:]
        let samples = pids.prefix(max(count, 0)).compactMap { pid -> ProcessSample? in
            var usage = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard result == 0, let path = path(of: pid, started: usage.ri_proc_start_abstime) else { return nil }
            seen[pid] = (usage.ri_proc_start_abstime, path)
            return ProcessSample(pid: pid, started: usage.ri_proc_start_abstime, path: path,
                                 cpuTime: UInt64(Double(usage.ri_user_time + usage.ri_system_time) * nanoseconds), memory: usage.ri_phys_footprint)
        }
        paths = seen
        return samples
    }

    private func path(of pid: Int32, started: UInt64) -> String? {
        if let known = paths[pid], known.started == started { return known.path }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}

let activity = MainActor.assumeIsolated { Activity() }
xpc_main { peer in
    xpc_connection_set_target_queue(peer, .main)
    xpc_connection_set_event_handler(peer) { event in
        guard xpc_get_type(event) == XPC_TYPE_DICTIONARY else { exit(0) }  // Top apps was closed, or Toggles has gone
        nonisolated(unsafe) let event = event, peer = peer
        MainActor.assumeIsolated { activity.answer(event, from: peer) }
    }
    xpc_connection_resume(peer)
}
