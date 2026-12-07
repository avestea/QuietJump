import Foundation

/// Holds the Mac awake while it is on, so that a long unattended job (a build, a sync, a coding agent
/// working through a task list) keeps running instead of stopping dead when the idle timer fires. System
/// sleep does not slow a background process down, it suspends it: the CPU is off, and nothing resumes until
/// something wakes the machine.
///
/// Only *system* sleep is held off. The display is left entirely alone and goes dark on its usual schedule,
/// which is the useful half of the trade: a Mac with its panel off and its cores working draws a fraction
/// of what an awake one does. Whether a dark display also locks is the user's own Lock Screen setting, and
/// not something this app reaches into.
///
/// Two kinds of sleep it cannot stop, both by the OS's design: closing the lid, and the emergency sleep at
/// critical battery. So this keeps an unattended job alive; it does not make a laptop on battery immortal.
///
/// The mechanism is the same `beginActivity` the app already holds to stay out of App Nap, which is the
/// point: that one is created as `.userInitiatedAllowingIdleSystemSleep` *precisely* so an idle switcher
/// does not pin an idle Mac awake, and this is the single flag it leaves out. It is held as its own activity
/// rather than by re-creating that one with different options, so that toggling this can never drop the app
/// back into App Nap for the moment in between.
///
/// Not persisted, for the same reason keyboard cleaning is not: it is a mode you turn on for the length of a
/// job, and a Mac that quietly stopped sleeping three weeks ago is a flat battery with nothing on screen to
/// explain it. It also cannot outlive the process (an assertion belongs to whoever made it) so quitting or
/// force-quitting hands the machine back its own timers with nothing left behind to undo.
enum Wakefulness {
    private(set) static var isActive = false
    private static var activity: NSObjectProtocol?
    /// Told the menu bar so it can redraw its icon and check mark.
    static var onChange: (() -> Void)?

    static func toggle() {
        if isActive { stop() } else { start() }
    }

    static func start() {
        guard !isActive else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: .idleSystemSleepDisabled,
            reason: "keeping the Mac awake for unattended work")
        isActive = true
        Log.info("stay awake on")
        onChange?()
    }

    static func stop() {
        guard let activity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
        isActive = false
        Log.info("stay awake off")
        onChange?()
    }
}
