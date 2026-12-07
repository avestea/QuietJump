import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    /// The readings, one hover off the menu. Held because this is where the sampling now happens: it is the
    /// only part of this menu that costs a wait, and it should cost it only when someone asks to see it.
    private var systemMenu: NSMenu?
    /// Whether Accessibility permission is in place: the one thing that stops this app working, and
    /// otherwise entirely invisible. One fact with two homes, never both on screen at once: granted is worth
    /// being able to check and not worth a line of the menu, so it sits in the System submenu; missing is the
    /// only thing in here worth interrupting someone with, so it comes out to the top with its own rule.
    private var statusMenuItem: NSMenuItem?
    private var statusSeparator: NSMenuItem?
    private var permissionWarningItem: NSMenuItem?
    /// Whether ⌥⇥ is actually reaching this app. The other silent failure, and the one with nothing at all
    /// to notice: the hotkey can be refused because another app already owns it, or the tap that watches for
    /// ⌥ coming back up can be switched off by the system, and both leave an app that looks entirely healthy.
    /// Told the same way as the permission: the good news in the drawer, the bad news at the top.
    private var shortcutMenuItem: NSMenuItem?
    private var shortcutWarningItem: NSMenuItem?
    /// Shared by both warnings above, and drawn only when at least one of them is.
    private var warningSeparator: NSMenuItem?
    private var minimizedMenuItem: NSMenuItem?
    private var elsewhereMenuItem: NSMenuItem?
    private var loginItemMenuItem: NSMenuItem?
    private var awakeMenuItem: NSMenuItem?
    private var cleaningMenuItem: NSMenuItem?
    /// All three are filled in at open time by `Usage.sample`; they hold no text worth keeping between opens.
    private var cpuRow: UsageRowView?
    private var memoryRow: UsageRowView?
    private var diskRow: UsageRowView?
    /// Runs only while Accessibility permission is missing, and is torn down the moment it arrives.
    private var permissionPoll: Timer?
    /// Held for the app's lifetime to keep it out of App Nap. An agent that sits idle between summons is
    /// exactly what App Nap targets, and a napped process answers its first event late, a latency spike on
    /// the first ⌥Tab after a quiet spell, which is the single press this app most needs to be instant.
    /// `AllowingIdleSystemSleep` matters: the plain `.userInitiated` option would keep the Mac awake.
    private var napPreventer: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("launched from \(Bundle.main.bundlePath)")
        // Ahead of everything else this method does, and deliberately ahead of the permission prompt. A
        // copy running from the disk image cannot keep the grant it is about to ask for, so prompting
        // first would teach someone to grant a permission that silently will not survive the next launch.
        guard !isRunningFromUnstableLocation() else {
            reportBadLocationAndQuit()
            return
        }

        Settings.registerDefaults()
        WindowList.setUpAxTimeout()
        Switcher.startAbsorbingKeys()
        installStatusItem()
        // Taken before the permission check rather than after it, because App Nap does not wait for the
        // permission either: an app parked in the poll below is exactly the idle, window-less agent App Nap
        // exists to slow down, and the shortcut has to be instant the moment the grant lands.
        napPreventer = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "switcher must answer the shortcut without wake-up latency")

        if !requestAccessibilityPermission() {
            Log.error("AXIsProcessTrusted = false at launch; prompting and polling")
            waitForAccessibilityPermission()
            return
        }
        Log.info("AXIsProcessTrusted = true at launch")
        finishStartup()
    }

    /// Everything that needs the Accessibility grant, in the order it needs it.
    ///
    /// The shortcut is registered here and not at launch, which is the difference between a half-working
    /// switcher and none. `RegisterEventHotKey` needs no permission, so ⌥⇥ used to work from the first
    /// second of a first launch, while the AX pass, which does need it, returned nothing and the release
    /// watcher, which also does, did not exist. A user still reading the permission dialog got a panel
    /// saying "No windows" that ⌥ up could not close, in front of the very dialog they had to answer.
    private func finishStartup() {
        Hotkey.registerShortcuts()
        _ = Hotkey.installModifierWatcher()
        // Both of these pay one-time costs that would otherwise land on the first summon: materializing the
        // panel's window-server state is AppKit work, and the first window enumeration of the process
        // spends ~50ms warming up frameworks and IPC channels.
        SwitcherPanel.shared.warmUp()
        WindowList.warmUp()
    }

    // MARK: - permission

    /// Whether this copy is somewhere the Accessibility grant cannot survive.
    ///
    /// Two ways in, one symptom. Double-clicking the app inside the mounted disk image runs it from a
    /// read-only volume, and Gatekeeper additionally *translocates* a quarantined app opened from anywhere
    /// that is not /Applications: macOS runs it from a randomized read-only path under /AppTranslocation
    /// which is a different path next time. Either way TCC files the grant against a location this copy
    /// will never have again, so the permission is asked for, given, apparently accepted, and gone by the
    /// next launch. Asking again is the only thing the app can do, and it lands in the same place.
    ///
    /// That is worth refusing to start over, because the failure it leads to is this app's worst one.
    /// Without the grant `finishStartup` never runs, so there is no hotkey and no tap: the icon appears in
    /// the menu bar, everything looks installed, and ⌥⇥ does nothing with nothing on screen to say why.
    ///
    /// The volume is tested for being read-only rather than the path for being under /Volumes, so that a
    /// copy someone deliberately keeps on an external disk is left alone. That is a real install, the path
    /// is stable, and the grant holds.
    private func isRunningFromUnstableLocation() -> Bool {
        let url = Bundle.main.bundleURL
        if url.path.contains("/AppTranslocation/") { return true }
        return (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }

    /// Says the one thing that fixes it, and quits.
    ///
    /// Quitting rather than carrying on without the grant: a menu bar icon for an app that cannot work is
    /// worse than no icon, because it looks like the install succeeded.
    private func reportBadLocationAndQuit() {
        Log.error("running from \(Bundle.main.bundlePath), where the grant cannot persist; refusing to start")
        let alert = NSAlert()
        alert.messageText = "Move QuietJump to your Applications folder"
        alert.informativeText = "QuietJump was opened from the disk image, or from another temporary "
            + "location. It needs Accessibility permission to see your windows, and macOS ties that "
            + "permission to where the app lives: granted here, it would be gone again the next time "
            + "QuietJump opens.\n\nDrag QuietJump onto the Applications shortcut beside it, then open it "
            + "from your Applications folder."
        alert.addButton(withTitle: "Quit")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        NSApp.terminate(nil)
    }

    /// Accessibility is required for two things: reading window titles from other apps, and moving key
    /// focus to their windows. Without it the app can do neither, so there is nothing to fall back to.
    private func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// macOS gives no notification when permission is granted, so the only option is to look. This is the
    /// one timer in the app and it stops as soon as it succeeds.
    private func waitForAccessibilityPermission() {
        permissionPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            Log.info("AXIsProcessTrusted flipped to true; completing startup")
            timer.invalidate()
            self?.permissionPoll = nil
            self?.finishStartup()
        }
    }

    // MARK: - menu bar

    /// The app's entire interface when the switcher is not on screen: the switches, what the machine is
    /// doing, and the way out.
    ///
    /// The readings used to be the top four lines of it, on the grounds that they are the only reason to open
    /// this menu twice. That is still true and it was still not worth what it cost: four lines that can only
    /// be read, above a menu that is otherwise five switches and a quit, so the menu was mostly numbers for
    /// everyone who came to flip something. They are behind one item now: the person who came for a number
    /// spends a hover they were making anyway, and everyone else gets a menu half the height.
    ///
    /// It also moves the one expensive thing in the app off the path everybody takes. Sampling CPU means
    /// blocking for the length of the measurement window (see `Usage`) and this menu used to hold itself
    /// closed for it on every single open. Now it is the submenu that waits, and only for someone who went
    /// looking.
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item

        let menu = NSMenu()
        menu.delegate = self

        // Only ever on screen when the app is not working, and then above everything else in the menu:
        // nothing below it means anything while the permission is missing.
        let warning = menu.addItem(withTitle: "Accessibility: NOT granted, open Settings…",
                                   action: #selector(openAccessibilitySettings), keyEquivalent: "")
        warning.target = self
        warning.image = Self.symbol("exclamationmark.triangle.fill", color: .systemOrange)
        permissionWarningItem = warning

        // Same treatment, and directly below it, because it is the same kind of news: the app is running and
        // not working. The title is filled in when the menu opens, since this one has a reason to give.
        let shortcutWarning = menu.addItem(withTitle: "", action: #selector(retryShortcut),
                                           keyEquivalent: "")
        shortcutWarning.target = self
        shortcutWarning.image = Self.symbol("exclamationmark.triangle.fill", color: .systemOrange)
        shortcutWarningItem = shortcutWarning

        let separator = NSMenuItem.separator()
        menu.addItem(separator)
        warningSeparator = separator

        menu.addItem(makeSystemItem())
        menu.addItem(.separator())

        // No section header over these. It was earning its line when there were two sections to tell apart;
        // with the readings behind their own item, everything left in this menu is a switch and saying so
        // costs a row of a menu that is being made shorter.
        minimizedMenuItem = addToggle(to: menu, title: "Include minimized windows",
                                      symbol: "rectangle.arrowtriangle.2.inward",
                                      action: #selector(toggleMinimizedWindows))
        elsewhereMenuItem = addToggle(to: menu, title: "Include other Spaces and hidden apps",
                                      symbol: "macwindow.on.rectangle",
                                      action: #selector(toggleWindowsElsewhere))
        loginItemMenuItem = addToggle(to: menu, title: "Open at login", symbol: "power",
                                      action: #selector(toggleLoginItem))
        awakeMenuItem = addToggle(to: menu, title: "Keep the Mac awake",
                                  symbol: "cup.and.saucer",
                                  action: #selector(toggleWakefulness))
        cleaningMenuItem = addToggle(to: menu, title: "Keyboard cleaning mode",
                                     symbol: "keyboard",
                                     action: #selector(toggleKeyboardCleaning))

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit QuietJump", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q")
        item.menu = menu

        // The tap can be turned off from the overlay as well as from here, so the menu bar has to follow the
        // mode rather than own it. Wakefulness is only ever set from this menu, but it reports the same way
        // so that the icon has one path into it rather than two.
        KeyboardCleaning.onChange = { [weak self] in self?.refreshStatusItemIcon() }
        Wakefulness.onChange = { [weak self] in self?.refreshStatusItemIcon() }
        refreshStatusItemIcon()
    }

    /// The readings, and the permission, behind one hover.
    ///
    /// A submenu rather than a section, because the things in it are alike in the way that matters here: all
    /// four are looked at and none of them is set. What is left in the menu proper does something when it is
    /// clicked, which is a useful rule for a menu to be able to state about itself.
    ///
    /// The submenu carries the delegate as well, so that opening it is what triggers the sampling. That is
    /// the whole point of the move: the wait is now paid by the person who went to see a number rather than
    /// by everyone who opened the menu to flip a switch.
    private func makeSystemItem() -> NSMenuItem {
        let submenu = NSMenu()
        submenu.delegate = self
        systemMenu = submenu

        cpuRow = addReadout(to: submenu, symbol: "cpu")
        memoryRow = addReadout(to: submenu, symbol: "memorychip")
        diskRow = addReadout(to: submenu, symbol: "internaldrive")

        let separator = NSMenuItem.separator()
        submenu.addItem(separator)
        statusSeparator = separator
        let status = submenu.addItem(withTitle: "Accessibility: granted",
                                     action: #selector(openAccessibilitySettings), keyEquivalent: "")
        status.target = self
        status.image = Self.symbol("checkmark.circle.fill", color: .systemGreen)
        statusMenuItem = status

        let shortcut = submenu.addItem(withTitle: "Shortcut: ⌥⇥ registered", action: nil, keyEquivalent: "")
        shortcut.image = Self.symbol("checkmark.circle.fill", color: .systemGreen)
        shortcutMenuItem = shortcut

        // Which build is actually running: the one question the two rows above cannot answer, and the
        // one worth having when a change seems not to have taken. It belongs in here rather than in the
        // menu proper for the reason the readings do: it is read and never set, and a menu kept
        // deliberately short should not spend a permanent row on it. Fixed at build time, so
        // `menuWillOpen` has nothing to refresh.
        let version = submenu.addItem(withTitle: "Version \(Self.version)", action: nil, keyEquivalent: "")
        version.image = Self.symbol("tag")

        let item = NSMenuItem(title: "System", action: nil, keyEquivalent: "")
        item.image = Self.symbol("speedometer")
        item.submenu = submenu
        return item
    }

    private func addToggle(to menu: NSMenu, title: String, symbol: String, action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = Self.symbol(symbol)
        return item
    }

    /// A number to read rather than something to press. The item is disabled so that it cannot be clicked,
    /// highlighted or arrowed onto, and it carries a view so that being disabled costs it none of its
    /// contrast, and `UsageRowView` draws the row itself. Nothing in a menu can be one of those without the
    /// other.
    private func addReadout(to menu: NSMenu, symbol: String) -> UsageRowView {
        let view = UsageRowView(symbol: symbol)
        let item = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.view = view
        return view
    }

    /// Three parts, in falling order of how much they are worth looking at: the percentage, which is the
    /// whole reading at a glance and is set to be read from across the room; what it is a percentage of; and
    /// the absolute figures, quiet enough to ignore until they are the thing you came for.
    ///
    /// The percentage leads rather than trails so that the three rows line up as a column of numbers, which is the
    /// point of a monospaced digit font, which is otherwise wasted on values that start at different offsets.
    /// The three parts are separated by weight and size rather than by greying anything down. `labelColor`
    /// (white on a dark menu, black on a light one) carries all three, and the hierarchy is made with alpha
    /// off that one colour instead of with `secondaryLabelColor`: the system's secondary grey is mixed for
    /// body text under a full-brightness heading, and applied to a whole row of 11pt figures it reads as
    /// switched off rather than as subordinate.
    private static func readout(_ label: String, percent: Double?, detail: String?) -> NSAttributedString {
        let text = NSMutableAttributedString(string: percent.map(Self.percent) ?? "—", attributes: [
            .font: Appearance.Readout.valueFont,
            .foregroundColor: percent.map(Self.tint) ?? NSColor.labelColor,
        ])
        // A tab rather than spaces, against a tab stop at a fixed width: see `valueColumnWidth`. Spaces put
        // each label wherever its number happened to end, which is what left three labels starting in three
        // different places.
        text.append(NSAttributedString(string: "\t\(label)", attributes: [
            .font: Appearance.Readout.labelFont,
            .foregroundColor: NSColor.labelColor,
        ]))
        if let detail {
            text.append(NSAttributedString(string: "   \(detail)", attributes: [
                .font: Appearance.Readout.detailFont,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(0.7),
            ]))
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .left,
                                        location: Appearance.Readout.valueColumnWidth)]
        // Without this, a tab past the last stop falls back to the default interval and the label lands
        // somewhere else entirely, only reachable if a value ever outgrows the column, which is exactly the
        // case that would otherwise be silent.
        paragraph.defaultTabInterval = Appearance.Readout.valueColumnWidth
        paragraph.lineBreakMode = .byTruncatingTail
        text.addAttribute(.paragraphStyle, value: paragraph,
                          range: NSRange(location: 0, length: text.length))
        return text
    }

    /// Colour is spent only where it says something. A machine at 40% of anything is unremarkable and gets
    /// the same ink as the words next to it; the thresholds are where a reading stops being background
    /// information and starts being the reason the menu was opened.
    private static func tint(_ percent: Double) -> NSColor {
        switch percent {
        case ..<75: .labelColor
        case ..<90: .systemOrange
        default: .systemRed
        }
    }

    /// The menu bar icon doubles as the indicator for the two modes that change what the machine does rather
    /// than what this app shows. Both are otherwise invisible, and both are worth being reminded of: a dead
    /// keyboard needs an obvious cause, and a Mac that has stopped sleeping should say so before the battery
    /// does.
    ///
    /// Cleaning wins when both are on. It is the more urgent of the two by a distance (the keyboard is not
    /// answering *now*) and it is the one whose way out is this icon being clicked.
    private func refreshStatusItemIcon() {
        guard let button = statusItem?.button else { return }
        let cleaning = KeyboardCleaning.isActive
        let awake = Wakefulness.isActive
        let image = cleaning ? Self.symbol("keyboard")
            : awake ? Self.symbol("cup.and.saucer")
            : NSImage(named: "menubar")
        if let image {
            image.isTemplate = true
            image.size = NSSize(width: 18, height: 18)
            button.image = image
            button.title = ""
        } else {
            button.image = nil
            button.title = cleaning ? "⌨" : awake ? "☕" : "⇥"
        }
        // The one piece of state worth shouting about, and the menu bar's only way of shouting. Staying
        // awake changes the glyph but not the colour: worth noticing, not worth alarm.
        button.appearsDisabled = false
        button.contentTintColor = cleaning ? .controlAccentColor : nil
        cleaningMenuItem?.state = cleaning ? .on : .off
        awakeMenuItem?.state = awake ? .on : .off
    }

    private static func symbol(_ name: String, color: NSColor? = nil) -> NSImage? {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        guard let color else { return image }
        // A palette colour only survives on a non-template image; a template one is recoloured by the menu.
        let coloured = image.withSymbolConfiguration(
            NSImage.SymbolConfiguration(paletteColors: [color]))
        coloured?.isTemplate = false
        return coloured
    }

    // MARK: - actions

    @objc private func toggleMinimizedWindows() {
        Settings.showsMinimizedWindows.toggle()
        Log.info("showsMinimizedWindows = \(Settings.showsMinimizedWindows)")
    }

    @objc private func toggleWindowsElsewhere() {
        Settings.showsWindowsElsewhere.toggle()
        Log.info("showsWindowsElsewhere = \(Settings.showsWindowsElsewhere)")
    }

    /// Approval is a state this app cannot toggle its way out of: once someone has switched the login item
    /// off in System Settings, only System Settings can switch it back on, so the item takes them there
    /// instead of registering again and appearing to do nothing.
    @objc private func toggleLoginItem() {
        let status = LoginItem.status
        guard status != .requiresApproval else {
            LoginItem.openSystemSettings()
            return
        }
        do {
            try LoginItem.setEnabled(status != .enabled)
        } catch {
            Log.error("could not \(status == .enabled ? "unregister" : "register") login item: \(error)")
            let alert = NSAlert()
            alert.messageText = status == .enabled
                ? "Could not stop opening QuietJump at login"
                : "Could not set QuietJump to open at login"
            alert.informativeText = "\(error.localizedDescription)\n\nIt can also be set by hand in "
                + "System Settings → General → Login Items."
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { LoginItem.openSystemSettings() }
        }
    }

    @objc private func toggleWakefulness() {
        Wakefulness.toggle()
    }

    @objc private func toggleKeyboardCleaning() {
        if KeyboardCleaning.isActive {
            KeyboardCleaning.stop()
            return
        }
        guard KeyboardCleaning.start() else {
            // The tap needs the same Accessibility permission the switcher does, so this is only reachable
            // when the app is not working at all, but a menu item that visibly does nothing is worse than
            // being told why.
            let alert = NSAlert()
            alert.messageText = "Keyboard cleaning mode needs Accessibility permission"
            alert.informativeText = "Disabling the keyboard uses the same permission the switcher does. "
                + "Grant it in System Settings → Privacy & Security → Accessibility."
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { openAccessibilitySettings() }
            return
        }
    }

    /// What the warning says, which is the reason rather than the symptom: the two failures look the same
    /// from the keyboard and want opposite things done about them.
    private static func title(for health: Hotkey.Health) -> String {
        switch health {
        case .working: "Shortcut: ⌥⇥ registered"
        case .shortcutTaken: "⌥⇥ is taken by another app: click to try again"
        case .watcherMissing: "⌥ release is not being seen: click to try again"
        }
    }

    /// Both failures are the kind that stop being true, so the warning is a button rather than a notice:
    /// see `Hotkey.retry`. Silence on success is the report: the shortcut works again, which is the only
    /// thing that was wanted. Only a second failure is worth a dialog, and only because the thing to do
    /// about it is not in this app.
    @objc private func retryShortcut() {
        let before = Hotkey.health
        Hotkey.retry()
        guard Hotkey.health != .working else { return }
        let alert = NSAlert()
        alert.messageText = before == .watcherMissing
            ? "The ⌥ release still is not being seen"
            : "⌥⇥ is still not available"
        alert.informativeText = before == .watcherMissing
            ? "The event tap that watches for ⌥ coming back up could not be restarted. Quitting and "
                + "reopening QuietJump will rebuild it."
            : "Another app has registered ⌥⇥ system-wide: a window manager, a hotkey tool, or another "
                + "switcher. Quit or reconfigure it, then try again."
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// The marketing version and nothing else: the build number would be a second figure to read where
    /// one answers the question.
    private static let version = Bundle.main
        .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"

    @objc private func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Everything shown here is state owned elsewhere (the defaults, the tap, the system's permission
    /// record) so it is read at open time rather than cached and kept in step.
    func menuWillOpen(_ menu: NSMenu) {
        // The submenu asks for one thing and pays for it here. Nothing else in this method applies to it,
        // and the readings are wanted nowhere else.
        guard menu !== systemMenu else {
            showUsage()
            return
        }

        // Two items per fact, and the check decides which of the two exists this time round. The titles and
        // glyphs are fixed at build time wherever an item has only one thing to say.
        let trusted = AXIsProcessTrusted()
        // Only worth reporting on the shortcut while permission is in place. Without it the tap cannot exist
        // at all, so a second warning here would be the same fault told twice, and the permission is the one
        // of the two with something to do about it. `isReady` covers the second between a grant landing and
        // the poll acting on it, where the shortcut is not registered yet and there is nothing wrong.
        let health = trusted && Hotkey.isReady ? Hotkey.health : .working
        let shortcutBroken = health != .working

        permissionWarningItem?.isHidden = trusted
        shortcutWarningItem?.isHidden = !shortcutBroken
        shortcutWarningItem?.title = Self.title(for: health)
        warningSeparator?.isHidden = trusted && !shortcutBroken

        statusMenuItem?.isHidden = !trusted
        shortcutMenuItem?.isHidden = !trusted || shortcutBroken
        statusSeparator?.isHidden = !trusted

        minimizedMenuItem?.state = Settings.showsMinimizedWindows ? .on : .off
        elsewhereMenuItem?.state = Settings.showsWindowsElsewhere ? .on : .off
        cleaningMenuItem?.state = KeyboardCleaning.isActive ? .on : .off
        awakeMenuItem?.state = Wakefulness.isActive ? .on : .off

        // The one thing in this menu the system can change behind our back, so the check mark is read from
        // it rather than from anything kept here. `.requiresApproval` is shown as off (which is what it
        // behaves like) and says in the title where the switch that is actually off lives.
        let loginStatus = LoginItem.status
        loginItemMenuItem?.state = loginStatus == .enabled ? .on : .off
        loginItemMenuItem?.title = loginStatus == .requiresApproval
            ? "Open at login: allow in Login Items…" : "Open at login"
    }

    /// The 100ms is the price of a CPU percentage that means "now" rather than "averaged since boot". It is
    /// paid on the way into the System submenu and nowhere else, so the menu itself opens at once, and the
    /// wait falls on the one person it is buying something for.
    ///
    /// Deliberately still synchronous. Sampling in the background when the menu opens and letting the rows
    /// fill in later would hide the wait completely, and would cost a placeholder wide enough that the real
    /// readings still fit: a menu sizes itself to its widest item before it opens and cannot grow after
    /// that, so a row that starts as a dash and arrives as a figure is a row that gets clipped. A tenth of a
    /// second, once, when you went looking for a number is the cheaper of the two.
    private func showUsage() {
        guard let usage = Usage.sample() else {
            for (row, label) in [(cpuRow, "CPU"), (memoryRow, "Memory"), (diskRow, "Disk")] {
                row?.show(Self.readout(label, percent: nil, detail: "unavailable"))
            }
            return
        }
        cpuRow?.show(Self.readout("CPU", percent: usage.cpu, detail: nil))
        memoryRow?.show(Self.readout(
            "Memory", percent: Self.share(usage.memoryUsed, of: usage.memoryTotal),
            detail: "\(Self.bytes(usage.memoryUsed)) of \(Self.bytes(usage.memoryTotal))"))
        // A volume that will not describe itself leaves the row saying so rather than showing a zero, which
        // is a reading and would be a wrong one.
        diskRow?.show(usage.disk.map {
            Self.readout("Disk", percent: Self.share($0.used, of: $0.total),
                         detail: "\(Self.fileBytes($0.used)) of \(Self.fileBytes($0.total)) used")
        } ?? Self.readout("Disk", percent: nil, detail: "unavailable"))
    }

    private static func share(_ part: UInt64, of whole: UInt64) -> Double? {
        guard whole > 0 else { return nil }
        return Double(part) / Double(whole) * 100
    }

    /// A decimal place below 10% and none above it: the low end is where an idle machine spends its time and
    /// the detail is worth something, while nobody cares whether it is at 43% or 43.2%.
    /// The locale matters: `ByteCountFormatter` below is locale-aware, so a bare `String(format:)` here would
    /// mix "4.2%" with "8,75 GB" for anyone whose decimal separator is a comma.
    private static func percent(_ value: Double) -> String {
        let clamped = max(0, value)
        return String(format: clamped < 10 ? "%.1f%%" : "%.0f%%", locale: .current, clamped)
    }

    /// Binary units for RAM, which is how every tool that reports it counts, and how the machine is sold.
    private static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }

    /// Decimal units for storage, which is how Finder, System Settings and the label on the drive count it.
    /// The two styles disagree by 7% at this scale, so a disk reported in the memory style would quietly
    /// contradict every other place the same number appears.
    private static func fileBytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
    }
}
