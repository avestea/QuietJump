import Cocoa

/// The things the switcher can do to a window other than switch to it.
///
/// Key, name and effect are one declaration on purpose. The hint line at the top of the panel is built from
/// these cases rather than written out beside them, so a shortcut cannot be changed without the label above
/// the list changing with it: the failure this app is least able to afford is a legend that lies.
///
/// Both of these are reversible from this same panel, which lists minimized and hidden windows, and that is
/// the rule for what belongs here rather than a coincidence. Closing a window and quitting an app are the two
/// that cannot be taken back, and both are left to the app's own ⌘W and ⌘Q, chords that cannot be fired by
/// accident with ⌥ held, and that report honestly, which is more than this app could do for them.
///
/// Closing was here briefly. There is no close action on an AX window, so the only way through Accessibility
/// is to press the button a person would have clicked. And Safari accepts that press, returns success, and
/// leaves the window open. Since nothing waits for an answer, the row vanished from the list while the window
/// stayed on screen: the list saying one thing and the screen another is the one failure that undermines
/// every other row in it.
enum WindowAction: CaseIterable {
    case minimize
    case hide

    /// As shown in the hint line, and as matched below.
    var shortcuts: [String] {
        switch self {
        case .minimize: ["⇧M"]
        case .hide: ["⇧H"]
        }
    }

    var name: String {
        switch self {
        case .minimize: "minimize"
        case .hide: "hide app"
        }
    }

    /// The action a keystroke asks for, or nil if it asks for none.
    ///
    /// Shift is what lifts these out of the filter's namespace, and it is free to do so because matching
    /// folds case: `M` and `m` narrow the list identically, so a shifted letter carries no filtering meaning
    /// to take away. The test is on the modifier and not on the letter's case, which matters: Caps Lock
    /// reports `.capsLock` rather than `.shift`, so someone typing a filter in capitals cannot fire these.
    ///
    /// What this costs is one collision: a filter begun with a capital. `M` for Mail, `H` for Home, and each
    /// acts on the selected window instead of narrowing the list, and the selected window at that moment is
    /// the one *behind* the one being reached for. Affordable only because both announce themselves by
    /// dimming the row in front of you and are undone from this same list. Nothing that fails that test is
    /// on a letter, which is why nothing else is here at all.
    static func matching(_ event: NSEvent) -> WindowAction? {
        guard event.modifierFlags.contains(.shift),
              event.modifierFlags.isDisjoint(with: [.command, .control]) else { return nil }
        // The letter under the finger rather than the key's position, so the hint line reads the same as the
        // keyboard on a layout where M and H are not where ANSI puts them.
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "m": return .minimize
        case "h": return .hide
        default: return nil
        }
    }

    /// Everything here is blocking IPC into another process, the same reason `Focus` runs off the main
    /// thread, and the same consequence if it did not: an app taking its time to answer would hold up the
    /// panel that is still on screen and still being typed into.
    ///
    /// Nothing reports back, and both of these can afford that. The row does not disappear on either. It is
    /// redrawn as a window that is elsewhere, which is what it now is, so an app that ignores the request
    /// leaves a row that is one summon stale rather than a row describing a window that is still there.
    func perform(on window: SwitcherWindow) {
        let wid = window.wid
        let pid = window.pid
        Focus.queue.async {
            switch self {
            case .minimize:
                guard let element = Focus.axElement(wid: wid, pid: pid) else { return }
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            case .hide:
                // Hiding is an app-level thing (there is no per-window equivalent) so this takes every
                // window the app owns with it, which is why the caller redraws them all.
                NSRunningApplication(processIdentifier: pid)?.hide()
            }
        }
    }
}
