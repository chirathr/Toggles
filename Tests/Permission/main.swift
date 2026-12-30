// Checks who hears about a permission, with a pretend one. macOS is never asked, and System Settings never opened.
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

/// Something that needs the permission, and waits for it in the same way as the wheel and Stay active do.
@MainActor final class Part {
    let permission: Permission, works: () -> Bool
    var isWaiting = false, starts = 0, tries = 0

    init(_ permission: Permission, works: @escaping () -> Bool) {
        self.permission = permission
        self.works = works
    }

    func start() {
        tries += 1
        isWaiting = !works()
        if isWaiting {
            permission.wait(self) { [unowned self] in if isWaiting { start() } }
        } else {
            starts += 1
            permission.granted()
        }
    }
}

MainActor.assumeIsolated {
    var given = false, answer = false, asked = 0, pages: [String] = []
    @MainActor func new() -> Permission {
        Permission(page: "Page", check: { given }, ask: { asked += 1; return answer }, openPage: { pages.append($0.absoluteString) })
    }

    // Everything that waits is told, and only once.
    let several = new(), ids = (0..<3).map { _ in NSObject() }
    var told = [0, 0, 0]
    for (index, id) in ids.enumerated() { several.wait(id) { told[index] += 1 } }
    several.wait(ids[0]) { told[0] += 10 }
    check(told == [0, 0, 0], "nobody is told too early")
    several.granted()
    several.granted()
    check(told == [10, 1, 1], "everything that waits is told once, in the way it asked last")

    // Both ways round: whoever finds out first, the other one starts too.
    for wheelFirst in [true, false] {
        given = false
        let permission = new(), wheel = Part(permission) { given }, pointer = Part(permission) { permission.isGiven }
        wheel.start()
        pointer.start()
        wheel.start()  // it tries again every 10 seconds
        check(!permission.isGiven && wheel.isWaiting && pointer.isWaiting && wheel.starts + pointer.starts == 0, "both wait")
        given = true
        check(permission.isGiven && wheel.isWaiting && pointer.isWaiting, "just looking tells nobody")
        (wheelFirst ? wheel : pointer).start()
        check(!wheel.isWaiting && !pointer.isWaiting, "\(wheelFirst ? "the wheel" : "stay active") finds out, and both work")
        check(wheel.starts == 1 && pointer.starts == 1, "each starts once")
        permission.granted()
        check(wheel.starts == 1 && pointer.starts == 1, "and hears nothing more")

        given = false
        pointer.start()
        given = true
        wheel.start()
        check(pointer.starts == 2 && !pointer.isWaiting, "taken away and given again, it is told again")
    }

    // The check can say yes while the wheel still doesn't work. That must not go round in circles.
    given = true
    let permission = new(), wheel = Part(permission) { false }, pointer = Part(permission) { permission.isGiven }
    wheel.start()
    pointer.start()
    check(wheel.tries == 2 && wheel.isWaiting && pointer.starts == 1, "one that still fails is tried once, and waits again")

    // Nobody hears about a permission they no longer wait for.
    given = false
    let stopped = Part(permission) { given }
    stopped.start()
    stopped.isWaiting = false
    given = true
    permission.granted()
    check(stopped.tries == 1, "one that was turned off in the meantime stays off")

    // Asking.
    given = false
    let asking = new(), thumb = Part(asking) { given }
    thumb.start()
    asking.request()
    check(asked == 1 && pages == ["x-apple.systempreferences:com.apple.preference.security?Page"] && thumb.isWaiting, "without a yes, its page in System Settings opens")
    given = true
    answer = true
    asking.request()
    check(asked == 2 && pages.count == 1 && thumb.starts == 1, "with a yes, it starts, and no page opens")
    Permission(page: "Other", check: { true }, openPage: { pages.append($0.absoluteString) }).request()
    check(pages.count == 2 && pages[1].hasSuffix("?Other"), "without a question to ask, the page opens right away")
}

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
