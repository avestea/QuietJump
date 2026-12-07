import Cocoa

/// Swallows every key event so the keyboard can be wiped down without typing into whatever is in front.
/// Pointer input is deliberately untouched, because it is the way back out.
///
/// Three ways out, in the order you are likely to reach for them: click the overlay, click the menu bar
/// item, or kill the app. That last one matters more than it looks: a tap belongs to the process that
/// created it, so if this app crashes or is force-quit the keyboard comes straight back on its own. There is
/// no state left anywhere to un-wedge.
///
/// For the same reason the mode is never persisted: relaunching into a dead keyboard would be a genuinely
/// bad time, and "quit and reopen" is the first thing anyone tries.
enum KeyboardCleaning {
    private(set) static var isActive = false
    private static var tap: CFMachPort?
    private static var runLoopSource: CFRunLoopSource?
    private static var overlay: CleaningOverlay?
    /// Told the menu bar so it can redraw its icon and check mark.
    static var onChange: (() -> Void)?

    /// Keys, modifiers, and the system-defined events behind the media and brightness keys, since a cloth dragged
    /// across a keyboard hits the function row as hard as anything else. 14 is `NX_SYSDEFINED`, which has no
    /// `CGEventType` case of its own.
    private static let eventMask =
        CGEventMask(1 << CGEventType.keyDown.rawValue)
        | CGEventMask(1 << CGEventType.keyUp.rawValue)
        | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        | CGEventMask(1 << 14)

    @discardableResult
    static func toggle() -> Bool {
        if isActive {
            stop()
        } else {
            _ = start()
        }
        return isActive
    }

    /// Returns false if the tap could not be created, which in practice means Accessibility permission is
    /// missing, and the caller has a menu item to put back.
    @discardableResult
    static func start() -> Bool {
        guard !isActive else { return true }
        // Unlike the modifier watcher this one is NOT `.listenOnly`: returning nil from the callback is what
        // actually drops the event, and a listen-only tap is not allowed to.
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, _ in
                switch type {
                case .tapDisabledByTimeout, .tapDisabledByUserInput:
                    // The failure that matters: the keyboard quietly comes back to life while the overlay
                    // still says it is off. Worse than either state on its own, so put the tap back.
                    DispatchQueue.main.async { KeyboardCleaning.reEnableTap() }
                    return Unmanaged.passUnretained(event)
                default:
                    return nil
                }
            },
            userInfo: nil) else {
            Log.error("keyboard cleaning tap could NOT be created (no Accessibility permission)")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.runLoopSource = source
        isActive = true

        // A switcher session that was open when this started would be stranded: the modifier release that
        // normally closes it is about to stop arriving.
        Switcher.cancel()

        let overlay = CleaningOverlay()
        overlay.show()
        self.overlay = overlay

        Log.info("keyboard cleaning mode ON")
        onChange?()
        return true
    }

    static func stop() {
        guard isActive else { return }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        overlay?.orderOut(nil)
        overlay = nil
        isActive = false
        Log.info("keyboard cleaning mode OFF")
        onChange?()
    }

    private static func reEnableTap() {
        guard let tap, isActive, !CGEvent.tapIsEnabled(tap: tap) else { return }
        Log.error("keyboard cleaning tap was disabled by the system; re-enabling")
        CGEvent.tapEnable(tap: tap, enable: true)
    }
}

/// The way out that does not depend on finding the menu bar, which a full-screen app hides, and which is a
/// long way from the pointer if you are holding the machine at an angle to clean it.
final class CleaningOverlay: NSPanel {
    private let content = CleaningOverlayView()

    /// Nothing here is focusable, and there are no keystrokes to receive in any case.
    override var canBecomeKey: Bool { false }

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Appearance.Cleaning.panelSize),
                   styleMask: .nonactivatingPanel, backing: .buffered, defer: false)
        isFloatingPanel = true
        animationBehavior = .none
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        // Above the switcher's own `.popUpMenu` level, and above a full-screen app: this has to be reachable
        // from wherever you happened to be when you started cleaning.
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        setAccessibilitySubrole(.unknown)
        setAccessibilityLabel("Keyboard cleaning mode")

        let background = NSVisualEffectView(frame: content.frame)
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Appearance.windowCornerRadius
        background.layer?.masksToBounds = true
        content.frame = CGRect(origin: .zero, size: Appearance.Cleaning.panelSize)
        content.autoresizingMask = [.width, .height]
        background.addSubview(content)
        contentView = background
    }

    func show() {
        let visible = NSScreen.underPointer?.visibleFrame ?? NSScreen.placeholderVisibleFrame
        let size = Appearance.Cleaning.panelSize
        setFrameOrigin(CGPoint(x: visible.midX - size.width / 2,
                               y: visible.minY + Appearance.Cleaning.bottomInset))
        appearance = NSApp.effectiveAppearance
        orderFrontRegardless()
    }
}

/// Real subviews rather than the hand-drawn approach the switcher's rows take. That view redraws on every
/// frame of a live session and earns the drawing code; this one is static chrome with a hover state, where
/// letting AppKit own the symbol's tinting and the labels' dark-mode colours is the less breakable choice.
final class CleaningOverlayView: NSView {
    private let glyph = NSImageView()
    private let title = NSTextField(labelWithString: "Keyboard cleaning mode")
    private let subtitle = NSTextField(wrappingLabelWithString:
        "Keys are disabled. Click here, or use the menu bar icon, to switch them back on.")

    private var isHighlighted = false { didSet { needsDisplay = true } }
    private var hoverArea: NSTrackingArea?

    init() {
        super.init(frame: CGRect(origin: .zero, size: Appearance.Cleaning.panelSize))
        wantsLayer = true

        glyph.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(
                pointSize: Appearance.Cleaning.glyphSize, weight: .regular))
        glyph.contentTintColor = .labelColor
        glyph.imageScaling = .scaleProportionallyUpOrDown

        title.font = Appearance.Cleaning.titleFont
        title.textColor = .labelColor
        subtitle.font = Appearance.Cleaning.subtitleFont
        subtitle.textColor = .secondaryLabelColor

        for view in [glyph, title, subtitle] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        let padding = Appearance.Cleaning.padding
        NSLayoutConstraint.activate([
            glyph.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
            glyph.topAnchor.constraint(equalTo: topAnchor, constant: padding + 2),
            glyph.widthAnchor.constraint(equalToConstant: Appearance.Cleaning.glyphSize),
            glyph.heightAnchor.constraint(equalToConstant: Appearance.Cleaning.glyphSize),

            title.leadingAnchor.constraint(equalTo: glyph.trailingAnchor,
                                           constant: Appearance.Cleaning.glyphTextSpacing),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
            title.topAnchor.constraint(equalTo: topAnchor, constant: padding),

            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used: this view is never loaded from a nib") }

    /// The labels would otherwise swallow the click that is the entire point of this panel.
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHighlighted = true }
    override func mouseExited(with event: NSEvent) { isHighlighted = false }

    /// The click that ends the mode. `mouseDown` rather than `mouseUp` so that a click which drifts into a
    /// drag still counts: this is being aimed at by someone holding a cloth.
    override func mouseDown(with event: NSEvent) {
        KeyboardCleaning.stop()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isHighlighted else { return }
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Appearance.windowCornerRadius,
                     yRadius: Appearance.windowCornerRadius).fill()
    }
}
