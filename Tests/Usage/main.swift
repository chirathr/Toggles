import Darwin
import XPC

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
let second: UInt64 = 1_000_000_000, mb: UInt64 = 1_048_576
func process(_ pid: Int32, _ path: String, cpu: Double, _ memory: UInt64 = 100, started: UInt64 = 1) -> ProcessSample {
    ProcessSample(pid: pid, started: started, path: path, cpuTime: UInt64(cpu * Double(second)), memory: memory * mb)
}
let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
let tab = "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"

check(UsageCounter.owner(of: tab) == ("/Applications/Google Chrome.app", "Google Chrome", true), "a helper belongs to the outermost app")
check(UsageCounter.owner(of: "/opt/homebrew/bin/node") == ("/opt/homebrew/bin/node", "node", false), "a tool is itself")
check(UsageCounter.owner(of: "/Users/x/.local/share/claude/versions/2.1.0").name == "claude", "a tool named after its version gets a real name")
check(UsageCounter.owner(of: "").name == "Unknown" && UsageCounter.owner(of: "/.app/x").isApp == false, "odd paths are fine")

var counter = UsageCounter()
var apps = counter.update([process(1, chrome, cpu: 50), process(2, tab, cpu: 10), process(3, "/usr/bin/yes", cpu: 5)], at: 10 * second)
check(apps.count == 2 && apps.allSatisfy { $0.cpu == 0 }, "the first look can't know the CPU use")
check(apps.first { $0.isApp }?.memory == 200 * mb, "adds up the memory")
apps = counter.update([process(1, chrome, cpu: 51), process(2, tab, cpu: 12), process(3, "/usr/bin/yes", cpu: 7)], at: 12 * second)
check(apps.first { $0.isApp }.map { abs($0.cpu - 150) < 0.01 } == true, "adds up the CPU use of an app")
check(apps.first { !$0.isApp }.map { abs($0.cpu - 100) < 0.01 } == true, "a whole core is 100%")
apps = counter.update([process(1, chrome, cpu: 40), process(3, "/usr/bin/yes", cpu: 90, started: 2), process(9, tab, cpu: 99)], at: 14 * second)
check(apps.allSatisfy { $0.cpu == 0 }, "new processes, reused numbers and time going backwards count as 0")
check(counter.update([process(1, chrome, cpu: 60)], at: 14 * second)[0].cpu == 0, "no time passed")

let many = (1...40).map { AppUsage(path: "/a\($0)", name: "a", cpu: Double($0), memory: UInt64(41 - $0), isApp: false) }
let top = Set(UsageCounter.top(many, 10, keeping: ["/a20", "/gone"]).map(\.path))
check(top.count == 21 && top.contains("/a40") && top.contains("/a1") && top.contains("/a20"), "the most of each, and those being quit")

let toggles = "/Applications/Toggles.app"
for path in ["/System/Library/CoreServices/Finder.app", "/System/Library/CoreServices/Dock.app", toggles, "/usr/bin/yes", "/opt/homebrew/bin/node", "", "/System/Applications/../Library/CoreServices/Finder.app"] {
    check(UsageCounter.isProtected(path, toggles: toggles), "won't quit \(path.isEmpty ? "nothing" : path)")
}
check(!["/Applications/Slack.app", "/System/Applications/Utilities/Terminal.app", "/Users/x/Applications/Y.app"].contains { UsageCounter.isProtected($0, toggles: toggles) }, "ordinary apps can be quit")

var sent = AppUsage(path: "/Applications/A.app", name: "Ä 1", cpu: 12.34, memory: 2_147_483_648, isApp: true); sent.canQuit = true
check(AppUsage(sent.message) == sent && AppUsage(xpc_null_create()) == nil && AppUsage(xpc_dictionary_create_empty()) == nil, "survives the trip from the helper")
check(sent.cpuText == "12%" && sent.memoryText == "2.0 GB", "shows large numbers")
sent.cpu = 3.14; sent.memory = 512 * mb
check(sent.cpuText == "3.1%" && sent.memoryText == "512 MB", "shows small numbers")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
