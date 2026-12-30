import Foundation
import IOKit.serial

@MainActor
protocol HeadsetPort: AnyObject {
    var onChange: (Headset?) -> Void { get set }
    func refresh()
    func close()
}

/// The serial port of a Sony INZONE dongle, whose switch must be on PC. Open only while Devices can be seen, so it costs nothing otherwise.
@MainActor
final class HeadsetLink: HeadsetPort {
    /// Nil when there is no dongle, or the headset is off.
    var onChange: (Headset?) -> Void = { _ in }

    private var port: Int32 = -1
    private var source: DispatchSourceRead?
    private var stream = HeadsetStream()
    private var headset = Headset()
    private var unanswered = 0

    /// Call about every second while the headset is of interest. Finds the dongle, and asks one question.
    func refresh() {
        if source == nil, !open() { return onChange(nil) }
        if unanswered >= 3 {
            headset = Headset()
            onChange(nil)
        }
        ask()
    }

    private func ask() {
        unanswered += 1
        let question = headset.nextQuestion
        _ = write(port, question, question.count)
    }

    func close() {
        source?.cancel()  // which also closes the port
        source = nil
        port = -1
    }

    private func open() -> Bool {
        guard let path = Self.findPort() else { return false }
        let new = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC)
        guard new >= 0 else { return false }
        var mode = termios()
        tcgetattr(new, &mode)
        cfmakeraw(&mode)  // plain bytes, without the changes meant for a terminal
        mode.c_cflag |= tcflag_t(CLOCAL | CREAD)
        tcsetattr(new, TCSANOW, &mode)
        var speed: speed_t = 460_800
        _ = ioctl(new, 0x8008_5402, &speed)  // IOSSIOSPEED, which Swift can't see

        port = new
        stream = HeadsetStream()
        headset = Headset()
        unanswered = 0
        let source = DispatchSource.makeReadSource(fileDescriptor: new, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read() } }
        source.setCancelHandler { Darwin.close(new) }
        source.resume()
        self.source = source
        return true
    }

    private func read() {
        var bytes = [UInt8](repeating: 0, count: 512)
        let count = Darwin.read(port, &bytes, bytes.count)
        guard count > 0 else {
            if count < 0, errno == EAGAIN || errno == EINTR { return }
            close()  // unplugged
            return onChange(nil)
        }
        var updated = headset, heard = false
        for message in stream.add(bytes[..<count]) where updated.handle(message) { heard = true }
        guard heard else { return }
        unanswered = 0
        let isNews = updated != headset
        headset = updated
        onChange(updated.connected ? updated : nil)
        if isNews, updated.connected, !updated.isComplete { ask() }  // the rest, without waiting for the next second
    }

    private static func findPort() -> String? {
        var list: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOSerialBSDServiceValue), &list) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(list) }
        while case let service = IOIteratorNext(list), service != 0 {
            defer { IOObjectRelease(service) }
            func number(_ key: String) -> Int? {
                IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? Int
            }
            if number("idVendor") == 0x054C, number("idProduct") == 0x0E53 {
                return IORegistryEntryCreateCFProperty(service, kIOCalloutDeviceKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            }
        }
        return nil
    }
}
