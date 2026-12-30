// Plays the outbox against a made-up mouse that misses messages. Nothing is sent to a real mouse.
import Darwin

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func msg(_ b: [UInt8]) -> [UInt8] { b + [UInt8](repeating: 0, count: 20 - b.count) }

let one = msg([0x11, 0xFF, 0, 0x0B, 0x1B, 0x04]), two = msg([0x11, 0xFF, 0, 0x0C, 0x1D, 0x4B])
var box = Outbox()
check(!box.isWaiting && box.timedOut() == .nothing && box.heard(one) == .nothing, "starts with nothing to do")
check(box.add(one) == .send(one) && box.add(two) == .nothing, "sends one message and holds the next")
check(box.heard(msg([0x11, 0xFF, 9, 0x00, 0, 0xC3])) == .nothing && box.isWaiting, "a button press isn't an answer")
check(box.timedOut() == .send(one), "asks again if no answer comes")
check(box.heard(msg([0x11, 0xFF, 0xFF, 0, 0x0B, 8])) == .nothing && box.timedOut() == .send(one), "and if the mouse is busy")
check(box.heard(msg([0x11, 0xFF, 0, 0x0B, 9])) == .send(two), "then sends the next")
check(box.heard(msg([0x11, 0xFF, 0xFF, 0, 0x0C, 2])) == .nothing && !box.isWaiting, "a refusal is an answer too")
_ = box.add(one); _ = box.add(two)
var asked = 1; while case .send = box.timedOut() { asked += 1 }
check(asked == Outbox.tries && !box.isWaiting && box.add(two) == .send(two), "gives up in the end, and can start afresh")
box = Outbox(); check(box.empty().isEmpty, "nothing is left when nothing is waiting")
_ = box.add(one); check(box.empty().isEmpty && !box.isWaiting, "or when the only message has been sent")
_ = box.add(one); _ = box.add(two); _ = box.add(one)
check(box.empty() == [two, one] && !box.isWaiting, "hands over what hasn't been sent, in order, when there is no time to wait")
for n in 0...20 { for v in [UInt8(0), 0xFF, 0x11] { _ = box.heard([UInt8](repeating: v, count: n)) } }
check(true, "survives junk of every length")

// The whole setup, with a mouse that hears only every third message.
var button = ThumbButton(), outbox = Outbox(), heard = 0, redirected = false, pending: [[UInt8]] = []
func run(_ step: Outbox.Step) { if case .send(let m) = step { pending.append(m) } }
func perform(_ actions: [Action]) { for case .send(let m) in actions { run(outbox.add(m)) } }
perform(button.use(slots: [0xFF]))
for _ in 0..<40 {
    if pending.isEmpty { run(outbox.timedOut()) }
    guard !pending.isEmpty else { break }
    let m = pending.removeFirst(); heard += 1
    guard heard % 3 == 0 else { continue }
    if m[2] == 9, m[3] == 0x3B { redirected = true }
    let reply = m[2] == 0 ? msg([0x11, 0xFF, 0, m[3], m[3] == 0x0B ? 9 : 4]) : m
    run(outbox.heard(reply)); perform(button.handle(reply))
}
check(redirected && !outbox.isWaiting, "sets up the thumb button with a mouse that misses most messages")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
