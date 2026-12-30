// Logitech's control messages, called "HID++". Only this file knows how they are built. No system access here, so it can be
// tested on its own.
//
//   from us or a mouse, 20 bytes:  [0x11, slot, feature, function << 4 | tag, 16 values]
//   from the receiver, 7 bytes:    [0x10, slot, what happened, 4 values]
//
// A slot is a mouse's position on the receiver, or 0xFF over Bluetooth. What a mouse can do is split into features, whose
// numbers differ between mice. So each one is asked first where they are, which is what its feature 0 is for.

enum HIDPP {
    typealias Message = [UInt8]

    /// We put one on each question, and the mouse repeats it in the reply. Mice and all features hear every reply, so each
    /// tag has one owner. Two can't have the same number: that doesn't compile. What a mouse says by itself has tag 0.
    enum Tag: UInt8 {
        // Mice.swift
        case findName = 0x1, findBattery = 0x2, nameLength = 0x3, battery = 0x4, namePart1 = 0x5, namePart2 = 0x6, namePart3 = 0x7
        // ThumbButton.swift
        case thumbButton = 0xB, thumbStatus = 0xC
        // For new features: rename one of these.
        case free8 = 0x8, free9 = 0x9, freeA = 0xA, freeD = 0xD, freeE = 0xE, freeF = 0xF
    }

    /// Which function of a feature, and who asks.
    struct Call: Equatable {
        fileprivate let byte: UInt8
        init(_ function: UInt8, _ tag: Tag) { byte = function << 4 | tag.rawValue }
        fileprivate init(byte: UInt8) { self.byte = byte }
    }

    // MARK: Building

    /// Asks where a mouse has a feature. That number is the same for all mice, and is in Logitech's documentation.
    static func find(_ feature: UInt16, on slot: UInt8, _ tag: Tag) -> Message {
        ask(slot, 0, Call(0, tag), [UInt8(feature >> 8), UInt8(feature & 0xFF)])
    }

    /// Only reads. For everything that changes a mouse, use `change`.
    static func ask(_ slot: UInt8, _ feature: UInt8, _ call: Call, _ values: [UInt8] = []) -> Message {
        long(slot, feature, call, values)
    }

    /// Changes something on the mouse. The same bytes as `ask`, with another name to make it easy to see. Only for a `MouseFeature`.
    static func change(_ slot: UInt8, _ feature: UInt8, _ call: Call, _ values: [UInt8]) -> Message {
        long(slot, feature, call, values)
    }

    private static func long(_ slot: UInt8, _ feature: UInt8, _ call: Call, _ values: [UInt8]) -> Message {
        let start = [0x11, slot, feature, call.byte] + values
        return start + [UInt8](repeating: 0, count: longLength - start.count)
    }

    // MARK: Reading

    static let longLength = 20

    /// Puts back the start of a mouse's message, which macOS leaves out over Bluetooth. Some mice call themselves 0 there.
    static func restored(_ rest: some Collection<UInt8>, slot: UInt8) -> Message { [0x11, slot] + rest.dropFirst() }

    struct Report {
        private let bytes: Message

        /// Nil if it is too short or something else.
        init?(_ bytes: Message) {
            guard bytes.count >= 7, bytes[0] == 0x10 || bytes[0] == 0x11 else { return nil }
            self.bytes = bytes
        }

        var slot: UInt8 { bytes[1] }
        var feature: UInt8 { bytes[2] }
        var call: Call { Call(byte: bytes[3]) }
        var function: UInt8 { bytes[3] >> 4 }
        /// At least 3.
        var values: [UInt8] { Array(bytes[4...]) }

        var isFromReceiver: Bool { bytes[0] == 0x10 }
        /// From the mouse itself, and not an error.
        var isFromMouse: Bool { !isFromReceiver && feature != 0x8F && feature != 0xFF }
        /// The mouse says this by itself. Anything else is a reply, to us or to some other program.
        var isAnnouncement: Bool { isFromMouse && bytes[3] & 0x0F == 0 }

        /// The answer to `find`. 0 if the mouse doesn't have that feature.
        func found(_ tag: Tag) -> UInt8? { isFromMouse && feature == 0 && call == Call(0, tag) ? bytes[4] : nil }

        /// An error: what was asked, and why that didn't work.
        var refusal: (feature: UInt8, call: Call, reason: UInt8)? {
            guard feature == (isFromReceiver ? 0x8F : 0xFF) else { return nil }
            return (bytes[3], Call(byte: bytes[4]), bytes[5])
        }
    }
}
