import Cocoa
import Carbon.HIToolbox

// File-scope rather than members of `Hotkey`: the Carbon handler below has to convert to a C function
// pointer, and a closure that reaches for a type's static storage counts as capturing context.
private let hotkeySignature = OSType(0x616C7874) // 'alxt'
private let forwardsId: UInt32 = 1
private let backwardsId: UInt32 = 2

/// Option+Tab to summon and advance, Option+Shift+Tab to go back, release Option to switch.
///
/// Two mechanisms, because one shortcut has two halves. `RegisterEventHotKey` is a system-wide hotkey that
/// needs no permission and cannot be swallowed by the frontmost app, so it owns the key press. It says
/// nothing about the modifier coming back UP, though, so a `.flagsChanged` event tap watches for that, and
/// a tap does need Accessibility permission, which is why it is installed only once permission is granted.
enum Hotkey {
    private static var handler: EventHandlerRef?
    /// Keyed by id rather than a flat list, so that a retry can tell which half is missing and ask again for
    /// only that one.
    private static var refs = [UInt32: EventHotKeyRef]()
    /// The last thing `RegisterEventHotKey` said when it refused, kept so the menu can name the problem
    /// rather than merely report one.
    private static var lastFailure: OSStatus = noErr
    private static var flagsTap: CFMachPort?

    /// The two halves of the shortcut, in one place because `retry` walks the same list `registerShortcuts`
    /// does.
    private static let shortcuts: [(keyCode: UInt32, modifiers: UInt32, id: UInt32)] = [
        (UInt32(kVK_Tab), UInt32(optionKey), forwardsId),
        (UInt32(kVK_Tab), UInt32(optionKey | shiftKey), backwardsId),
    ]

    /// Works without any permission, so it is registered at launch.
    static func registerShortcuts() {
        guard handler == nil else { return }
        let target = GetEventDispatcherTarget()
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(target, { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let backwards = id.id == backwardsId
            DispatchQueue.main.async { Switcher.trigger(backwards: backwards) }
            return noErr
        }, 1, &spec, nil, &handler)

        registerMissing()
    }

    /// Asks for whichever shortcuts are not already held. Idempotent, so `retry` can call it as often as
    /// someone is willing to click.
    private static func registerMissing() {
        for shortcut in shortcuts where refs[shortcut.id] == nil {
            register(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, id: shortcut.id)
        }
    }

    private static func register(keyCode: UInt32, modifiers: UInt32, id: UInt32) {
        var ref: EventHotKeyRef?
        let hotKeyId = EventHotKeyID(signature: hotkeySignature, id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyId, GetEventDispatcherTarget(),
                                         UInt32(kEventHotKeyNoOptions), &ref)
        // A hotkey another app already owns fails here with eventHotKeyExistsErr (-9878), and the only
        // symptom is a shortcut that does nothing.
        if status == noErr, let ref {
            Log.info("hotkey \(id) registered (keyCode \(keyCode), modifiers \(modifiers))")
            refs[id] = ref
        } else {
            Log.error("hotkey \(id) FAILED to register: OSStatus \(status)")
            lastFailure = status
        }
    }

    // MARK: - health

    /// Everything the shortcut needs in order to work, and which part of it is missing when it does not.
    ///
    /// Worth being able to ask, because both halves fail *silently* and look identical from the outside: the
    /// app launches, the menu bar icon appears, Accessibility reports itself granted, and ⌥⇥ does nothing.
    /// Until this existed the only way to tell the two apart, or to find out that either had happened,
    /// was `log show`.
    enum Health: Equatable {
        case working
        /// `RegisterEventHotKey` refused, almost always with `eventHotKeyExistsErr` (-9878): another app
        /// already owns ⌥⇥ system-wide. The press is never seen at all, so nothing happens.
        case shortcutTaken(OSStatus)
        /// The `.flagsChanged` tap is gone or has been switched off. The press is seen but the release is
        /// not, so the panel opens and then will not close: a worse symptom than nothing happening, and an
        /// even less obvious cause.
        case watcherMissing
    }

    /// Whether the shortcut has been asked for at all. False until the Accessibility grant lands, since
    /// nothing here is registered before it. A health report on a shortcut nobody has asked for yet would
    /// read as "another app has taken ⌥⇥" for the second between the grant and the poll noticing it.
    static var isReady: Bool { handler != nil }

    /// Read on the menu-open path and nowhere else. Both checks are local: a dictionary count and one cheap
    /// syscall.
    static var health: Health {
        guard refs.count == shortcuts.count else { return .shortcutTaken(lastFailure) }
        guard let flagsTap, CGEvent.tapIsEnabled(tap: flagsTap) else { return .watcherMissing }
        return .working
    }

    /// Another go at whichever half is missing.
    ///
    /// Worth offering rather than only reporting, because both failures are the kind that stop being true.
    /// A hotkey is refused because some other app held it *at that moment*, and that app may since have
    /// quit; a tap switched off by the system comes straight back when asked. Neither can be reached from
    /// anywhere else once the app is running, short of quitting and relaunching it, which is what someone
    /// would otherwise be reduced to guessing at.
    static func retry() {
        // `registerShortcuts` rather than `registerMissing`, so that a retry also installs the Carbon
        // handler if it is somehow not there: registering a hotkey whose presses nothing dispatches would
        // report success and change nothing.
        registerShortcuts()
        if flagsTap == nil {
            _ = installModifierWatcher()
        } else {
            reEnableTapIfNeeded()
        }
        Log.info("shortcut retried; health is now \(health)")
    }

    /// Listen-only, and only for `.flagsChanged`: the tap never sees a keystroke, so it cannot interfere
    /// with typing or with input methods, and it is not subject to Secure Input.
    static func installModifierWatcher() -> Bool {
        guard flagsTap == nil else { return true }
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.flagsChanged.rawValue),
            callback: { _, type, event, _ in
                switch type {
                case .flagsChanged:
                    let modifiers = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue))
                    if !modifiers.contains(.option) {
                        DispatchQueue.main.async {
                            if Switcher.isActive { Switcher.modifiersReleased() }
                        }
                    } else if !Switcher.isActive {
                        // Option just went down. If Tab follows, the summon will want the window list,
                        // so start building it now, and the ~100ms a human takes to roll from one key to the
                        // next covers the whole build. Reading `isActive` off-main is a benign race: it
                        // only ever skips a prefetch during an already-open session, which needs none.
                        // Option pressed for anything else costs one deduplicated background build.
                        WindowList.prefetch()
                    }
                case .tapDisabledByUserInput, .tapDisabledByTimeout:
                    // A dead tap is invisible from the outside: the symptom is a panel that appears and
                    // never goes away. Re-enable it rather than leave the switcher stuck.
                    DispatchQueue.main.async { Hotkey.reEnableTapIfNeeded() }
                default:
                    break
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: nil)
        // tapCreate returns nil when Accessibility permission has not been granted.
        guard let tap else {
            Log.error("modifier event tap could NOT be created (no Accessibility permission)")
            return false
        }
        Log.info("modifier event tap installed")
        flagsTap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        return true
    }

    static func reEnableTapIfNeeded() {
        guard let flagsTap, !CGEvent.tapIsEnabled(tap: flagsTap) else { return }
        CGEvent.tapEnable(tap: flagsTap, enable: true)
    }
}
