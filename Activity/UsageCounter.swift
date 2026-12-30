// Works out how much each app is using, from what each process has used so far. No system access here.

struct ProcessSample {
    var pid: Int32
    var started: UInt64  // tells apart two processes that had the same number
    var path: String
    var cpuTime: UInt64  // nanoseconds since it started
    var memory: UInt64
}

struct UsageCounter {
    private var before: [Int32: ProcessSample] = [:]
    private var time: UInt64?

    /// Everything since the last call. The first call can't know the CPU use yet, so it says 0.
    mutating func update(_ samples: [ProcessSample], at now: UInt64) -> [AppUsage] {
        let elapsed = time.map { now > $0 ? Double(now - $0) : 0 } ?? 0
        var apps: [String: AppUsage] = [:]
        for sample in samples {
            let owner = Self.owner(of: sample.path)
            var cpu = 0.0
            if elapsed > 0, let old = before[sample.pid], old.started == sample.started, sample.cpuTime > old.cpuTime {
                cpu = Double(sample.cpuTime - old.cpuTime) / elapsed * 100
            }
            apps[owner.path, default: AppUsage(path: owner.path, name: owner.name, cpu: 0, memory: 0, isApp: owner.isApp)].cpu += cpu
            apps[owner.path]!.memory += sample.memory
        }
        before = Dictionary(samples.map { ($0.pid, $0) }) { $1 }
        time = now
        return Array(apps.values)
    }

    /// The outermost app a program is inside, or else the program itself.
    static func owner(of path: String) -> (path: String, name: String, isApp: Bool) {
        let parts = path.split(separator: "/")
        if let app = parts.firstIndex(where: { $0.hasSuffix(".app") && $0.count > 4 }) {
            return ("/" + parts[...app].joined(separator: "/"), String(parts[app].dropLast(4)), true)
        }
        // Some tools are named after their version, such as claude/versions/2.1.0.
        let name = parts.last(where: { $0.first?.isLetter == true && $0 != "versions" && $0 != "bin" }) ?? parts.last ?? "Unknown"
        return (path, name == "com.apple.WebKit.WebContent" ? "Web pages in Safari and others" : String(name), false)
    }

    /// The most CPU and the most memory, `count` of each, and those that are being quit.
    static func top(_ apps: [AppUsage], _ count: Int, keeping kept: Set<String>) -> [AppUsage] {
        let wanted = Set(apps.sorted { $0.cpu > $1.cpu }.prefix(count).map(\.path)).union(apps.sorted { $0.memory > $1.memory }.prefix(count).map(\.path)).union(kept)
        return apps.filter { wanted.contains($0.path) }
    }

    /// Apps that must be left alone: parts of macOS other than its ordinary apps, and Toggles.
    static func isProtected(_ path: String, toggles: String) -> Bool {
        path == toggles || !path.hasSuffix(".app") || path.contains("/../") || (path.hasPrefix("/System/") && !path.hasPrefix("/System/Applications/")) || path.hasPrefix("/usr/")
    }
}
