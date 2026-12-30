// Sends messages to a mouse one at a time. Over Bluetooth, a mouse can miss a message that comes right after another.
// So each one waits for the answer to the one before, and is repeated if no answer comes. No system access here.

struct Outbox {
    typealias Message = HIDPP.Message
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
        guard let first = waiting.first.flatMap(HIDPP.Report.init), let report = HIDPP.Report(report) else { return .nothing }
        let isAnswer = report.feature == first.feature && report.call == first.call
        let isRefusal = report.refusal.map { $0.feature == first.feature && $0.call == first.call && $0.reason != 8 } ?? false  // 8: busy, so ask again
        guard isAnswer || isRefusal else { return .nothing }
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

    /// Everything that hasn't been sent yet, for when there is no time left to wait for answers.
    mutating func empty() -> [Message] {
        defer { waiting = [] }
        return Array(waiting.dropFirst())
    }

    private mutating func sendFirst() -> Step {
        tried = 1
        return .send(waiting[0])
    }
}
