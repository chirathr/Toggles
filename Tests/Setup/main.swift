import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func shell(_ arguments: [String]) -> (Int32, String) {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh"); process.arguments = arguments; process.standardOutput = pipe; process.standardError = pipe
    try! process.run(); let data = pipe.fileHandleForReading.readDataToEndOfFile(); process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

let hash = String(repeating: "a1", count: 20), jobHash = String(repeating: "b2", count: 32), nasty = "/tmp/it's \"odd\" $(touch x) `id` \\ folder"
let install = Steps.install(from: nasty, helperHash: hash, jobHash: jobHash)!
check(shell(["-n", "-c", install]).0 == 0 && shell(["-n", "-c", Steps.remove]).0 == 0, "the commands are valid")
check(shell(["-c", "printf %s " + Steps.quoted(nasty)]).1 == nasty, "odd folder names can't break out")
check(Steps.install(from: "/x", helperHash: "", jobHash: jobHash) == nil && Steps.install(from: "/x", helperHash: hash, jobHash: "") == nil
      && Steps.install(from: "/x", helperHash: hash.dropLast() + "\"", jobHash: jobHash) == nil, "won't install without proper hashes")
var error: NSDictionary?
let script = Steps.asAdministrator("printf %s " + Steps.quoted(nasty), prompt: "a \"b\" \\ c")
check(NSAppleScript(source: script)!.compileAndReturnError(&error), "the password request is valid")
let plain = script.replacingOccurrences(of: " with prompt \"a \\\"b\\\" \\\\ c\" with administrator privileges", with: "")
check(plain != script && NSAppleScript(source: plain)!.executeAndReturnError(&error).stringValue == nasty, "commands arrive unchanged")
check(Steps.remove.range(of: "last exit code")!.lowerBound < Steps.remove.range(of: "bootout")!.lowerBound && Steps.remove.range(of: "bootout")!.lowerBound < Steps.remove.range(of: "/bin/rm")!.lowerBound,
      "removes the helper only after the fans have been given back")
check(install.range(of: hash)!.lowerBound < install.range(of: "bootstrap")!.lowerBound && install.range(of: jobHash)!.lowerBound < install.range(of: "bootstrap")!.lowerBound, "checks both files before running anything")

// The real check, on a signed copy of this test and a made-up job, in a folder of our own.
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("toggles setup test \(getpid())").path
let program = folder + "/it's a program", job = folder + "/job"
try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
_ = shell(["-c", "cp \(Steps.quoted(CommandLine.arguments[0])) \(Steps.quoted(program)); codesign -f -s - \(Steps.quoted(program)); printf good > \(Steps.quoted(job))"])
let realHash = shell(["-c", "codesign -dvvv \(Steps.quoted(program)) 2>&1 | sed -n 's/^CDHash=//p'"]).1.trimmingCharacters(in: .newlines)
let realJobHash = String(shell(["-c", "shasum -a 256 < \(Steps.quoted(job))"]).1.prefix(64))
func passes(_ helper: String, _ jobHash: String) -> Bool { shell(["-c", Steps.check(program: program, helperHash: helper, job: job, jobHash: jobHash)]).0 == 0 }
check(passes(realHash, realJobHash), "accepts the files that were built")
check(!passes(hash, realJobHash), "refuses another helper")
check(!passes(realHash, jobHash), "refuses another job")
_ = shell(["-c", "printf bad > \(Steps.quoted(job))"])
check(!passes(realHash, realJobHash), "refuses a job that was changed")
_ = shell(["-c", "rm \(Steps.quoted(job))"])
check(!passes(realHash, realJobHash), "refuses a missing job")
try? FileManager.default.removeItem(atPath: folder)

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
