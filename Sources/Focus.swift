import Cocoa

/// Brings a window to the front. There is no public API that does it, and no single private one either.
/// It takes three calls in a fixed order, none of which substitutes for another. See README.md for where
/// each of them is published.
enum Focus {
    /// Where every cross-process call in this file and in `WindowAction` runs.
    ///
    /// Its own queue rather than the shared global one, because the switch itself is the one thing in this
    /// app that must not queue behind anything: the window scans fan out across that global pool a few
    /// dozen threads at a time, each parked on an app that may take a full second to answer, and the raise
    /// below has to get a thread while that is going on. Concurrent, so a slow app cannot make the next
    /// switch wait for it either.
    static let queue = DispatchQueue(
        label: "com.alexvestea.QuietJump.focus", qos: .userInteractive, attributes: .concurrent)

    /// Everything here is Mach IPC into another process, so it runs off the main thread: a beach-balling
    /// app must not be able to freeze the switcher.
    static func focus(_ window: SwitcherWindow) {
        let wid = window.wid
        let pid = window.pid
        let placement = window.placement
        queue.async {
            // Resolved once and reused: this is the expensive part (it enumerates the app's windows), and
            // both the un-minimize and the raise below need it.
            let element = axElement(wid: wid, pid: pid)
            // Both of these have to happen before the window is fronted, not after: a window still in the
            // Dock or belonging to a hidden app is not somewhere key focus can be moved to, so raising it
            // first would leave the switch half done.
            if placement == .minimized, let element {
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            if placement == .hidden {
                // Fronting a hidden app does not unhide it (hiding survives activation, which is the whole
                // point of ⌘H) so its windows would stay off screen and the switch would visibly do
                // nothing. The LaunchServices fault this costs is paid on this thread, only for a window
                // that is actually hidden, and never on the path that draws the panel.
                NSRunningApplication(processIdentifier: pid)?.unhide()
            }
            raise(wid: wid, pid: pid, element: element)
        }
    }

    /// Fronts the owning process, moves key focus to `wid`, and raises it within its app's own stack.
    private static func raise(wid: CGWindowID, pid: pid_t, element: AXUIElement?) {
        var psn = ProcessSerialNumber()
        guard getProcessForPid(pid, &psn) == noErr else { return }
        // 1. front the process and raise this window (only this one, not the app's whole stack).
        _SLPSSetFrontProcessWithOptions(&psn, wid, CPSOption.userGenerated)
        // 2. make it key. The public APIs cannot move key focus across apps: since macOS 14
        //    `NSRunningApplication.activate` is only an advisory request.
        makeKeyWindow(&psn, wid)
        // 3. raise it within the app's own window stack.
        if let element {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
    }

    /// There is no wid → AX element API, so the owning app's windows are enumerated and matched by wid.
    /// Shared with `WindowAction`, which needs the same element to close or minimize one.
    static func axElement(wid: CGWindowID, pid: pid_t) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
            let elements = value as? [AXUIElement] else { return nil }
        return elements.first {
            var id = CGWindowID(0)
            return _AXUIElementGetWindow($0, &id) == .success && id == wid
        }
    }
}
