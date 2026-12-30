import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
typealias Counter = NetworkReadings.Counter
let old = Counter(name: "en0", received: 1000, sent: 500)

let speeds = NetworkReadings.speeds(from: old, to: Counter(name: "en0", received: 5000, sent: 1500), seconds: 2)
check(speeds?.download == 2000 && speeds?.upload == 500, "works out the speeds")
check(NetworkReadings.speeds(from: nil, to: old, seconds: 1) == nil, "not from one look")
check(NetworkReadings.speeds(from: old, to: Counter(name: "en5", received: 9000, sent: 900), seconds: 1) == nil, "not across a change of connection")
check(NetworkReadings.speeds(from: old, to: Counter(name: "en0", received: 0, sent: 900), seconds: 1) == nil, "not if the counter started again")
check(NetworkReadings.speeds(from: old, to: old, seconds: 0) == nil, "not without time passing")
check([nil, 0, 400, 45_000, 999_499, 999_500, 1_234_567, 9_960_000, 112_000_000].map(NetworkReadings.text)
    == ["–", "0 KB/s", "0 KB/s", "45 KB/s", "999 KB/s", "1.0 MB/s", "1.2 MB/s", "10 MB/s", "112 MB/s"], "shows speeds")
var now = NetworkReadings()
check(now.linkText == nil, "no link")
for (speed, text) in [(561_600_000, "562 Mbps"), (1_000_000_000, "1 Gbps"), (2_500_000_000, "2.5 Gbps"), (10_000_000_000, "10 Gbps")] as [(UInt64, String)] {
    now.linkSpeed = speed
    check(now.linkText == text, "link of \(text)")
}

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
