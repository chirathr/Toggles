// Sends messages to a mouse one at a time. Over Bluetooth, a mouse can miss a message that comes right after another.
// So each one waits for the answer to the one before, and is repeated if no answer comes. No system access here.

struct Outbox {
    typealias Message = [UInt8]
    enum Step: Equatable { case nothing, send(Message), gaveUp }
    static let tries = 6

    private var waiting: [Message] = []  // the first one has been sent
    private var tried = 0

    /// True while an answer is expected.
    var isWaiting: Bool { !waiting.isEmpty }

    mutating func add(_ message: Message) -> Step {
        waiting.append(message)
        return waiting.count == 1 ? sendFirst() : .nothing
    }

    /// Call with everything the mouse says.
    mutating func heard(_ report: Message) -> Step {
        guard let first = waiting.first, report.count >= 6 else { return .nothing }
        let isAnswer = report[2] == first[2] && report[3] == first[3]
        let isRefusal = report[2] == 0xFF && report[3] == first[2] && report[4] == first[3]
        let isBusy = isRefusal && report[5] == 8  // then it is worth asking again
        guard isAnswer || (isRefusal && !isBusy) else { return .nothing }
        waiting.removeFirst()
        return waiting.isEmpty ? .nothing : sendFirst()
    }

    /// Call when no answer has come for a while.
    mutating func timedOut() -> Step {
        guard let first = waiting.first else { return .nothing }
        guard tried < Self.tries else {
            waiting = []
            return .gaveUp
        }
        tried += 1
        return .send(first)
    }

    private mutating func sendFirst() -> Step {
        tried = 1
        return .send(waiting[0])
    }
}
