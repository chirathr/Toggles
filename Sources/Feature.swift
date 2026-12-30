/// A part of Toggles that works by itself. Features don't know each other: `Model` tells all of them what happens.
@MainActor
protocol Feature: AnyObject {
    /// Called once, when the app opens. Nothing can be seen yet, except the menu bar.
    func start()
    /// Called whenever something else can be seen. It has no default, so that every feature has to say what it does while hidden.
    func visibilityChanged(from old: Visibility, to now: Visibility)
    /// Called about every second while the panel can be seen, but not when it has just appeared. All features share this one timer.
    func secondPassed()
    /// The Mac has slept.
    func macWoke()
    /// The last chance to put something back.
    func appQuits()
}

extension Feature {
    func start() {}
    func secondPassed() {}
    func macWoke() {}
    func appQuits() {}
}
