import Foundation
import ServiceManagement

/// What persists between launches. Deliberately `UserDefaults` and nothing more: there is no settings window
/// to keep in sync and no file to parse: the menu bar is the only place any of this is ever set.
///
/// Keyboard cleaning mode is pointedly NOT here. See `KeyboardCleaning`. Neither is whether the app opens at
/// login, which is the system's record rather than ours: see `LoginItem`.
enum Settings {
    private static let minimizedKey = "showsMinimizedWindows"
    private static let elsewhereKey = "showsWindowsElsewhere"

    /// Both of these widen the list beyond the current Space, and both are paid for by the same second
    /// `CGWindowListCopyWindowInfo` pass over every window on the system, so turning one off saves nothing
    /// while the other is on. What each additionally costs is an AX read for every app that owns one of the
    /// windows it brings in and nothing on screen, which is the part that scales with how the machine is
    /// being used rather than with how many windows are open.
    static var showsMinimizedWindows: Bool {
        get { UserDefaults.standard.bool(forKey: minimizedKey) }
        set { UserDefaults.standard.set(newValue, forKey: minimizedKey) }
    }

    /// Windows on other Spaces, and windows of apps hidden with ⌘H. Grouped as one setting because they are
    /// one idea from where the user sits (a window that is open but not in front of them) and because
    /// neither can be found without the other's pass.
    static var showsWindowsElsewhere: Bool {
        get { UserDefaults.standard.bool(forKey: elsewhereKey) }
        set { UserDefaults.standard.set(newValue, forKey: elsewhereKey) }
    }

    /// `bool(forKey:)` reports false for a key that was never written, so the defaults have to be registered
    /// rather than assumed, otherwise a first launch silently differs from every later one.
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [minimizedKey: true, elsewhereKey: true])
    }
}

/// Whether macOS launches the app at login.
///
/// Not a setting of ours and deliberately not stored as one: the record lives with the system, which is also
/// the only thing that can act on it, and the user can turn it off in System Settings → General → Login Items
/// without this app being running to hear about it. So it is read back from `SMAppService` every time the
/// menu opens rather than mirrored into `UserDefaults`, where the copy would go quietly wrong.
///
/// This matters more for this app than for most. A switcher that is not running is not a switcher that is
/// slow, it is a keystroke that does nothing, and the app is invisible when it works, so there is nothing to
/// notice missing until the shortcut fails.
enum LoginItem {
    /// `.enabled`, `.notRegistered`, or `.requiresApproval`, the last meaning the registration is on record
    /// but switched off by hand in System Settings, which only the user can undo. Costs a round trip to the
    /// service management daemon, so it is read on the menu-open path and nowhere else.
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    /// Throws whatever `SMAppService` throws: the caller has a check mark to leave alone and something to say.
    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
        Log.info("login item \(enabled ? "registered" : "unregistered")")
    }

    /// The only way out of `.requiresApproval`: an app cannot re-enable itself once the user has switched it
    /// off, and registering again from here would silently do nothing.
    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
