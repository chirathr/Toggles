import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func shell(_ arguments: [String]) -> (Int32, String) {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh"); process.arguments = arguments; process.standardOutput = pipe; process.standardError = pipe
    try! process.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

let hash = String(repeating: "a1", count: 20), nasty = "/tmp/it's \"odd\" $(touch x) `id` \\ folder"
let install = Steps.install(from: nasty, hash: hash)!
check(shell(["-n", "-c", install]).0 == 0 && shell(["-n", "-c", Steps.remove]).0 == 0, "the commands are valid")
check(shell(["-c", "printf %s " + Steps.quoted(nasty)]).1 == nasty, "odd folder names can't break out")
check(Steps.install(from: "/x", hash: "") == nil && Steps.install(from: "/x", hash: hash.dropLast() + "\"") == nil, "won't install without a proper hash")
var error: NSDictionary?
let script = Steps.asAdministrator("printf %s " + Steps.quoted(nasty), prompt: "a \"b\" \\ c")
check(NSAppleScript(source: script)!.compileAndReturnError(&error), "the password request is valid")
let plain = script.replacingOccurrences(of: " with prompt \"a \\\"b\\\" \\\\ c\" with administrator privileges", with: "")
check(plain != script && NSAppleScript(source: plain)!.executeAndReturnError(&error).stringValue == nasty, "commands arrive unchanged")
check(install.contains(hash) && install.range(of: "codesign")!.lowerBound < install.range(of: "bootstrap")!.lowerBound, "checks the helper before running it")

print(failures == 0 ? "All passed" : "\(failures) failed")
if failures > 0 { fatalError() }
