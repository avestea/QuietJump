import Cocoa
import Carbon.HIToolbox.Events

/// The whole switcher, as a small state machine. A "session" starts when the shortcut is first pressed and
/// ends when the modifier is released, Escape is pressed, or a row is clicked.
enum Switcher {
    private(set) static var isActive = false
    /// Every window this session was summoned with, kept so that a character deleted from the filter can
    /// widen the list again without rebuilding it: the list is a snapshot of the moment ⌥ went down and
    /// re-surveying halfway through a session would be a different, worse thing than filtering one.
    private static var all = [SwitcherWindow]()
    /// What the panel is showing: `all`, narrowed by `filter`. Every index (the selection, a click) is
    /// into this one.
    private static var windows = [SwitcherWindow]()
    /// What has been typed this session, exactly as typed. Folded for matching, never for display.
    private static var filter = ""
    private static var selected = 0
    private static var keyMonitor: Any?

    /// Absorbs every keystroke while a session is open: the ones that steer it, the ones that type into the
    /// filter, and the rest. Without this, keys the switcher does not use reach the key window (which is
    /// our own panel) and AppKit beeps at each one.
    static func startAbsorbingKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            guard isActive else { return event }
            if event.type == .keyDown { handleKeyDown(event) }
            return nil
        }
    }

    /// The shortcut fired. Opens the panel if it is closed, advances the selection if it is already open.
    static func trigger(backwards: Bool) {
        // Cleaning mode owns the keyboard. Its tap sits ahead of the hotkey and should have swallowed the
        // keystroke already, but this is worth being sure about: a session summoned by a passing cloth
        // could not be closed, because the modifier release that ends one is being swallowed too.
        guard !KeyboardCleaning.isActive else { return }
        isActive ? cycle(backwards: backwards) : show(backwards: backwards)
    }

    private static func show(backwards: Bool) {
        all = WindowList.build()
        windows = all
        filter = ""
        // Finding nothing is deliberately not a reason to return. It used to be, and the result was a
        // keystroke that did nothing at all, indistinguishable from a shortcut that never registered, in an
        // app whose every failure looks exactly like that one. It opens and says so instead. The session is
        // an ordinary one and ends the ordinary ways: ⌥ up commits nothing, Escape closes it.
        //
        // The frontmost window is the one you are already in, so the first press lands on the one behind it
        // which is the whole point of a switcher.
        selected = windows.isEmpty ? 0
            : backwards ? windows.count - 1 : min(1, windows.count - 1)
        isActive = true
        // The release may already have been and gone. It arrives over the event tap while the press arrives
        // over Carbon's hotkey dispatch, so nothing orders the two against each other: a fast enough ⌥⇥
        // flick, or anything that holds the main thread while the list is built, can land the release
        // first, where it finds no session to close and does nothing. Without this check the panel opens
        // with the modifier already up and no release left to come, which is the one failure that leaves
        // something of ours on screen that the user did not ask to keep.
        //
        // Committing rather than cancelling, because a flick that fast is still someone asking to switch.
        guard NSEvent.modifierFlags.contains(.option) else {
            commit()
            return
        }
        SwitcherPanel.shared.show(windows, selected: selected)
    }

    private static func cycle(backwards: Bool) {
        guard !windows.isEmpty else { return }
        selected = (selected + (backwards ? -1 : 1) + windows.count) % windows.count
        SwitcherPanel.shared.list.select(selected)
    }

    /// Switch to the selected window and close.
    static func commit() {
        guard isActive else { return }
        let target = windows.indices.contains(selected) ? windows[selected] : nil
        end()
        if let target { Focus.focus(target) }
    }

    /// Close without switching.
    static func cancel() {
        guard isActive else { return }
        end()
    }

    private static func end() {
        isActive = false
        all = []
        windows = []
        filter = ""
        selected = 0
        SwitcherPanel.shared.hide()
    }

    // MARK: - acting on a window

    /// Puts the selected window away and leaves the session open.
    ///
    /// Staying open is the point. Both actions mean "not this one", and that is rarely a thing you want to do
    /// exactly once: putting four stale windows away should be four keystrokes with ⌥ held down throughout,
    /// not four summons.
    ///
    /// No row ever leaves the list. A minimized or hidden window still exists and is still switchable (the
    /// list shows both, and picking one brings it back) so the row stays exactly where it is and is redrawn
    /// the way every other window that is not on this Space is drawn. It is not re-sorted down into the group
    /// it now belongs to: the list is the snapshot of the moment ⌥ went down, and rows rearranging themselves
    /// under a selection that is being moved with a held key would be a worse thing than a group being
    /// briefly out of order.
    private static func perform(_ action: WindowAction) {
        guard windows.indices.contains(selected) else { return }
        let target = windows[selected]
        // Asking for what has already happened is not worth a redrawn row: both of these would be silent
        // no-ops against the app, and the list would be left claiming something had come of it.
        switch action {
        case .minimize where target.placement == .minimized: return
        case .hide where target.placement == .hidden: return
        default: break
        }

        action.perform(on: target)
        // Hiding takes the whole app with it, so it lands on every row the app owns rather than on the one
        // that was selected.
        let affected: (SwitcherWindow) -> Bool = action == .hide
            ? { $0.pid == target.pid } : { $0.wid == target.wid }
        replace(where: affected, with: action == .hide ? .hidden : .minimized)
        moveSelection(past: affected)
        SwitcherPanel.shared.update(windows, selected: selected, filter: filter)
    }

    /// Redraws the rows this action landed on as windows that are no longer on this Space. Both lists, so a
    /// filter backspaced away does not restore the row to how it looked before.
    private static func replace(where affected: (SwitcherWindow) -> Bool, with placement: WindowPlacement) {
        all = all.map { affected($0) ? $0.placed(placement) : $0 }
        windows = windows.map { affected($0) ? $0.placed(placement) : $0 }
    }

    /// Moves the selection to the next row this action did not touch, wrapping like ⇥ does.
    ///
    /// Not a nicety. A minimized or hidden window is still switchable, and switching to one restores it, so
    /// a selection left sitting on the row that was just put away would undo the whole thing the moment ⌥ came
    /// up. Moving on is also what the keystroke meant: you are done with that window.
    private static func moveSelection(past affected: (SwitcherWindow) -> Bool) {
        guard !windows.isEmpty else { return }
        for step in 1...windows.count {
            let index = (selected + step) % windows.count
            guard !affected(windows[index]) else { continue }
            selected = index
            return
        }
        // Every row was touched: a single-window list, or every window of the app just hidden. There is
        // nowhere to move to, and the selection stays where it is.
    }

    // MARK: - filtering

    /// Narrows the list to what has been typed and re-lays the panel out around it.
    ///
    /// The selection goes back to the first match rather than trying to follow the window that was selected
    /// before the keystroke: after typing, the top match is what the typing was aiming at and is where the
    /// eye already is. Backspacing the filter away restores the empty-filter meaning of the selection (the
    /// window *behind* the current one) so a filter typed and undone leaves the session as it was found.
    private static func apply(filter newFilter: String) {
        filter = newFilter
        let query = SwitcherWindow.fold(filter)
        windows = query.isEmpty ? all : all.filter { $0.searchText.contains(query) }
        selected = query.isEmpty ? min(1, max(0, windows.count - 1)) : 0
        SwitcherPanel.shared.update(windows, selected: selected, filter: filter)
    }

    /// A character typed into the filter, or nothing if this keystroke is not one.
    ///
    /// `charactersIgnoringModifiers` is what makes this work at all while the shortcut's own modifier is
    /// held down: `characters` would hand back the Option-modified glyph (⌥s is "ß", ⌥u starts a dead key)
    /// and filter the list on that instead of on the letter under the finger.
    private static func typed(_ event: NSEvent) {
        guard event.modifierFlags.isDisjoint(with: [.command, .control]),
              let typed = event.charactersIgnoringModifiers, !typed.isEmpty else { return }
        // The function keys and the arrows arrive here as private-use scalars rather than as anything a
        // person could read back, and a filter made of those would be invisible in the strip above the list.
        let readable = typed.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
        }
        guard readable else { return }
        apply(filter: filter + typed)
    }

    private static func backspace() {
        guard !filter.isEmpty else { return }
        apply(filter: String(filter.dropLast()))
    }

    // MARK: - input

    private static func handleKeyDown(_ event: NSEvent) {
        // Ahead of everything below, because the keys it claims are claimed again down there: a shifted
        // letter is an action here rather than filter text.
        if let action = WindowAction.matching(event) {
            perform(action)
            return
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            cancel()
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            commit()
        case kVK_RightArrow, kVK_DownArrow:
            cycle(backwards: false)
        case kVK_LeftArrow, kVK_UpArrow:
            cycle(backwards: true)
        case kVK_Delete:
            backspace()
        case kVK_Tab:
            // Deliberately NOT cycled here: the registered hotkey already fires for Tab while the modifier
            // is held, and acting on both paths would advance the selection twice per press. It is caught
            // by name rather than left to the default so that it cannot be typed into the filter.
            break
        default:
            typed(event)
        }
    }

    /// Called from the event tap when the modifier holding the session open comes back up.
    static func modifiersReleased() {
        commit()
    }

    /// A row was clicked.
    static func clicked(row: Int) {
        guard isActive, windows.indices.contains(row) else { return }
        selected = row
        commit()
    }
}
