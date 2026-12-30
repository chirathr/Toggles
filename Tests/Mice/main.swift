// Plays made-up mouse messages through the tracking logic. Nothing is sent to a real mouse.
import Darwin

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func msg(_ b: [UInt8]) -> [UInt8] { Array((b + [UInt8](repeating: 0, count: 20)).prefix(20)) }

/// Every message that Mice wanted to send. Checked at the end.
var sent: [[UInt8]] = []
func tell(_ mice: inout Mice, _ report: [UInt8]) -> [[UInt8]] { let next = mice.handle(report); sent += next; return next }

/// Pretends to be a mouse: answers every request until there are none left.
func answer(_ requests: [[UInt8]], name: String, percent: UInt8, state: UInt8 = 0, to mice: inout Mice) {
    var queue = requests, asked = 0
    sent += requests
    while !queue.isEmpty && asked < 50 {
        let q = queue.removeFirst(); asked += 1
        let letters = Array(name.utf8)
        let reply: [UInt8]
        switch (q[2], q[3] >> 4) {
        case (0, 0): reply = [q[5] == 0x05 ? 3 : 8]
        case (3, 0): reply = [UInt8(letters.count)]
        case (3, 1): reply = Array(letters.dropFirst(Int(q[4])).prefix(16))
        case (8, 1): reply = [percent, 8, state]
        default: reply = []
        }
        queue += tell(&mice, msg(Array(q[0...3]) + reply))
    }
}

var mice = Mice()
func masters() -> [UInt8] { mice.known.filter { $0.currentName?.hasPrefix("MX Master") == true }.map(\.slot) }
check(mice.known.isEmpty && mice.refresh(slot: 1).count == 2, "starts empty and asks for name and battery")
answer(mice.refresh(slot: 1), name: "MX Master 3S", percent: 60, to: &mice)
answer(mice.refresh(slot: 2), name: "LIFT VERTICAL ERGONOMIC MOUSE", percent: 100, to: &mice)
check(mice.known.map(\.name) == ["MX Master 3S", "Lift Vertical Ergonomic"], "reads and tidies names, including long ones")
check(mice.known.map(\.percent) == [60, 100] && mice.known.allSatisfy { $0.connected && !$0.charging }, "reads batteries")
check(masters() == [1], "knows which one is the MX Master")
check(mice.refresh(slot: 1) == [msg([0x11, 1, 8, 0x14])], "afterwards asks for the battery only")
_ = mice.handle(msg([0x11, 1, 8, 0x00, 15, 2, 1]))
check(mice.known[0].percent == 15 && mice.known[0].charging, "notices battery announcements and charging")
_ = mice.handle([0x10, 1, 0x8F, 8, 0x14, 0x04, 0])
check(!mice.known[0].connected && mice.known[0].percent == 15, "asleep: disconnected, last battery kept")
check(mice.handle(msg([0x11, 1, 4, 0x00, 1])).count == 2 && mice.known[0].connected, "waking up refreshes it")
_ = mice.handle([0x10, 2, 0x41, 0x10, 0x42, 0, 0])
check(!mice.known[1].connected, "notices a disconnect")
answer(mice.handle([0x10, 2, 0x41, 0x10, 0x02, 0, 0]), name: "Other Mouse", percent: 5, to: &mice)
check(mice.known[1].name == "Other" && mice.known[1].percent == 5, "a different mouse in the same slot replaces it")
let reconnect = mice.handle([0x10, 1, 0x41, 0x10, 0x02, 0, 0])
check(masters().isEmpty, "a new connection isn't treated as an MX Master until it says so")
answer(reconnect, name: "MX Master 3S", percent: 60, to: &mice)
check(masters() == [1], "and is once it does")
_ = mice.handle([0x10, 1, 0x41, 0x10, 0x02, 0, 0])  // reconnects, but its replies are lost
let again = mice.handle(msg([0x11, 1, 4, 0x00, 1]))
check(again.count == 2, "asks again if a reconnecting mouse's replies were lost")
answer(again, name: "MX Master 3S", percent: 60, to: &mice)
check(masters() == [1] && mice.handle(msg([0x11, 1, 4, 0x00, 1])).isEmpty, "until it has answered")
_ = mice.handle([0x10, 5, 0x8F, 0, 0x01, 0x09, 0])
check(mice.known.count == 2, "empty slots aren't listed")
let before = mice.known
check(mice.handle(msg([0x11, 1, 9, 0x3B, 0, 0xC3, 3])).isEmpty && mice.known == before, "replies meant for the thumb button are ignored")
_ = mice.handle(msg([0x11, 1, 8, 0x14, 200]))
check(mice.known[0].percent == nil, "an impossible battery level isn't shown")
var odd = Mice()
answer(odd.refresh(slot: 1), name: "A\u{1B}[31mB\n", percent: 50, to: &odd)
check(odd.known.first?.name == "A[31mB", "odd characters are removed from names")
for n in 0...20 { for v in [UInt8(0), 1, 3, 8, 0x11, 0xFF] { for s in UInt8(0)...7 {
    var r = [UInt8](repeating: v, count: n); if n > 1 { r[0] = 0x11; r[1] = s }; _ = tell(&odd, r) } } }
check(true, "survives junk of every length")
// Function and tag. The first two ask feature 0 where the name and the battery are.
let questions: [UInt8] = [0x01, 0x02, 0x03, 0x14, 0x15, 0x16, 0x17]
check(sent.count > 40 && sent.allSatisfy { $0.count == 20 && questions.contains($0[3]) && ($0[3] > 0x02 || $0[2] == 0) }, "only asks for names and batteries, whatever it hears")
mice.disconnectAll()
check(mice.known.allSatisfy { !$0.connected }, "unplugging the receiver disconnects all")
check(mice.known.map(\.name) == ["MX Master 3S", "Other"] && mice.known[1].percent == 5, "their last names and batteries are kept")
check(masters().isEmpty && mice.refresh(slot: 1).count == 2, "but another receiver may have other mice, so everything is asked again")
check(mice.handle(msg([0x11, 1, 3, 0x15] + Array("MX Master 3S".utf8))).isEmpty && masters().isEmpty, "and an old reply doesn't count as the answer")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
