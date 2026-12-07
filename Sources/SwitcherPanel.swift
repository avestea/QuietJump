import Cocoa

/// The floating panel. A `.nonactivatingPanel` can become key WITHOUT activating its app, which is what
/// lets an agent app receive keystrokes while the app you are switching away from stays active.
final class SwitcherPanel: NSPanel {
    static let shared = SwitcherPanel()

    let list = SwitcherListView()
    private let filterView = SwitcherFilterView()
    private let hintsView = SwitcherHintsView()
    private let background = NSVisualEffectView()

    /// The screen the session opened on and the width it opened at, both fixed for the length of a session.
    /// Filtering re-lays the panel out on every keystroke, and neither the display it sits on nor the width
    /// it is aimed at should move around underneath the pointer while it does: the width in particular is
    /// what `Appearance.minWidthOnScreen` exists to keep still.
    private var sessionScreen: NSScreen?
    private var sessionWidth: CGFloat = 0

    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: .zero, styleMask: .nonactivatingPanel, backing: .buffered, defer: false)
        isFloatingPanel = true
        animationBehavior = .none
        hidesOnDeactivate = false
        titleVisibility = .hidden
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        // second-highest level, so the panel draws over context menus; .screenSaver would be higher but
        // is reserved territory.
        level = .popUpMenu
        // triggering the switcher during a Space transition should not strand the panel on the old Space.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // keeps this panel out of our own window list, and out of screenshots of "all windows".
        setAccessibilitySubrole(.unknown)
        setAccessibilityLabel("QuietJump")

        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Appearance.windowCornerRadius
        background.layer?.masksToBounds = true
        background.addSubview(list)
        background.addSubview(filterView)
        background.addSubview(hintsView)
        contentView = background
    }

    /// Shows and immediately hides the panel, invisibly, to materialize its backing store and visual
    /// effect state in the WindowServer. The first `orderFront` of a window's life costs several times
    /// what every later one does; spending that at launch keeps it off the first summon. Deliberately not
    /// `makeKey...`: stealing key focus from whatever the user is typing in at launch is not warming up,
    /// it is a bug.
    func warmUp() {
        alphaValue = 0
        orderFrontRegardless()
        orderOut(nil)
        alphaValue = 1
    }

    /// Lays the panel out for `windows` and shows it centred on the screen under the pointer.
    func show(_ windows: [SwitcherWindow], selected: Int) {
        let screen = NSScreen.underPointer
        sessionScreen = screen
        // Nil when the system has no screens to report, which is a moment rather than a state: nothing is
        // visible then, and the placeholder only has to keep the arithmetic below finite.
        let screenFrame = screen?.visibleFrame ?? NSScreen.placeholderVisibleFrame
        // Both bounds are panel widths, so the padding comes off before they meet the row measurements.
        // The screen fraction is applied last and wins outright: on a display narrower than the floor, a
        // panel that fits beats a panel that keeps its shape.
        let widthCeiling = min(screenFrame.width * Appearance.maxWidthOnScreen, Appearance.maxPanelWidth)
        let maxContentWidth = widthCeiling - Appearance.windowPadding * 2
        // The floor is the one bound that scales with the display, and the ceiling always beats it: on a
        // screen wide enough for the two to cross, the panel is pinned at the ceiling rather than driven
        // past it by its own minimum.
        let widthFloor = screenFrame.width * Appearance.minWidthOnScreen
        let minContentWidth = min(widthFloor - Appearance.windowPadding * 2, maxContentWidth)
        // Measured from the whole list, once. A filter narrows what is on screen but must not narrow the
        // panel: rows that reflowed on every keystroke would make the thing twitch while being typed into.
        // The hint line is in the measurement because a panel too narrow for it would truncate the one piece
        // of text here that is the same every time, and so the one whose truncation would be permanent.
        let widest = max(Self.widestRow(windows), SwitcherHintsView.width)
        sessionWidth = min(max(widest, minContentWidth), maxContentWidth)

        layOut(windows, selected: selected, filter: "")
        appearance = NSApp.effectiveAppearance
        makeKeyAndOrderFront(nil)
    }

    /// The same panel, re-laid out around the list as narrowed by what has been typed.
    func update(_ windows: [SwitcherWindow], selected: Int, filter: String) {
        guard isVisible else { return }
        layOut(windows, selected: selected, filter: filter)
    }

    /// Sizes and positions everything from the two things that change during a session: how many rows there
    /// are to show, and whether there is a filter strip above them.
    private func layOut(_ windows: [SwitcherWindow], selected: Int, filter: String) {
        let visible = (sessionScreen ?? .underPointer)?.visibleFrame ?? NSScreen.placeholderVisibleFrame
        let strip = filter.isEmpty ? 0 : Appearance.Filter.height + Appearance.Filter.spacing
        // Unlike the strip this is not conditional: the hints are there for the whole life of the panel, so
        // the list below them never moves under the pointer when one appears or goes.
        let hints = Appearance.Hints.height + Appearance.Hints.spacing
        let maxContentHeight = visible.height * Appearance.maxHeightOnScreen
            - Appearance.windowPadding * 2 - strip - hints
        // A filter that matches nothing still needs one row's worth of panel to say so in.
        let contentHeight = min(Appearance.totalHeight(max(windows.count, 1)), maxContentHeight)

        // The content view is not flipped, so the list sits at the bottom and everything else stacks above
        // it: the strip when there is one, and the hint line at the top either way.
        filterView.isHidden = filter.isEmpty
        filterView.query = filter
        filterView.frame = CGRect(x: Appearance.windowPadding,
                                  y: Appearance.windowPadding + contentHeight + Appearance.Filter.spacing,
                                  width: sessionWidth, height: Appearance.Filter.height)
        hintsView.frame = CGRect(
            x: Appearance.windowPadding,
            y: Appearance.windowPadding + contentHeight + strip + Appearance.Hints.spacing,
            width: sessionWidth, height: Appearance.Hints.height)
        list.frame = CGRect(x: Appearance.windowPadding, y: Appearance.windowPadding,
                            width: sessionWidth, height: contentHeight)
        list.emptyMessage = windows.isEmpty ? Self.emptyMessage(filtered: !filter.isEmpty) : nil
        // The hint line names what can be done to the selected window, and an empty list has none to name.
        // Muted rather than hidden: the space stays reserved, so backspacing a filter until the rows come
        // back does not shift the list up under a pointer that is aimed at it.
        hintsView.isMuted = windows.isEmpty
        list.update(windows, selected: selected)

        let panelSize = CGSize(width: sessionWidth + Appearance.windowPadding * 2,
                               height: contentHeight + Appearance.windowPadding * 2 + strip + hints)
        setContentSize(panelSize)
        setFrameOrigin(CGPoint(x: (visible.width - panelSize.width) / 2 + visible.minX,
                               y: (visible.height - panelSize.height) / 2 + visible.minY))
    }

    func hide() {
        // alpha first: `orderOut` needs the WindowServer and can lag, and a panel still on screen after the
        // switch has visibly happened looks broken.
        alphaValue = 0
        orderOut(nil)
        alphaValue = 1
        list.emptyMessage = nil
        list.update([], selected: 0)
        filterView.query = ""
        filterView.isHidden = true
    }

    /// The typed text is not repeated here: it is in the strip directly above, and quoting it back would
    /// only add a second thing to read to the moment you already know you have mistyped.
    /// Two different nothings, and they are worth telling apart. A filter matching nothing is a list
    /// narrowed too far, and ⌫ is the way out of it. A summon finding nothing is a Mac with no windows on
    /// it, and telling that person there is nothing *matching* would send them looking for a filter they never
    /// typed.
    private static func emptyMessage(filtered: Bool) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: filtered ? "No matching windows" : "No windows", attributes: [
            .font: Appearance.emptyMessageFont,
            .foregroundColor: NSColor.labelColor.withAlphaComponent(Appearance.emptyMessageOpacity),
            .paragraphStyle: paragraph,
        ])
    }

    private static func widestRow(_ windows: [SwitcherWindow]) -> CGFloat {
        let chrome = Appearance.rowHorizontalPadding * 2 + Appearance.iconSize + Appearance.iconTextSpacing
        return windows.reduce(CGFloat.zero) { max($0, ceil($1.labelSize.width) + chrome) }
    }
}

/// Every row is drawn by this one view rather than by a view per window. A switcher is rebuilt from nothing
/// on each summon, so an AppKit view tree would be allocated and torn down each time for no benefit; drawing
/// directly keeps both the allocation churn and the resident footprint to essentially nothing.
final class SwitcherListView: NSView {
    private var windows = [SwitcherWindow]()
    private var selected = 0
    /// Drawn in place of the rows when there are none: either a filter has narrowed the list past the last
    /// match, or the summon itself found nothing. The two say different things: see `emptyMessage(filtered:)`.
    var emptyMessage: NSAttributedString?
    /// How far the list is scrolled down, in points. Only ever non-zero when the windows do not all fit.
    private var scrollOffset: CGFloat = 0

    /// Rows are addressed from the top, so a flipped view keeps the arithmetic honest.
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        // This view is layer-backed by inheritance from the panel's visual effect view, and layer-backed
        // views do not clip by default: without this, a row scrolled half out of the list draws over the
        // panel's padding.
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used: this view is never loaded from a nib") }

    func update(_ windows: [SwitcherWindow], selected: Int) {
        self.windows = windows
        self.selected = selected
        scrollOffset = 0
        scrollSelectionIntoView()
        needsDisplay = true
    }

    func select(_ index: Int) {
        selected = index
        scrollSelectionIntoView()
        needsDisplay = true
    }

    /// The row at a point in this view's coordinates, or nil for the gaps between rows.
    func rowIndex(at point: CGPoint) -> Int? {
        let stride = Appearance.rowHeight + Appearance.interRowSpacing
        let index = Int(floor((point.y + scrollOffset) / stride))
        guard windows.indices.contains(index) else { return nil }
        let top = CGFloat(index) * stride - scrollOffset
        return point.y <= top + Appearance.rowHeight ? index : nil
    }

    private func scrollSelectionIntoView() {
        guard windows.indices.contains(selected) else { return }
        let row = Appearance.rowFrame(selected, width: bounds.width)
        let maxOffset = max(0, Appearance.totalHeight(windows.count) - bounds.height)
        if row.minY - scrollOffset < 0 {
            scrollOffset = row.minY
        } else if row.maxY - scrollOffset > bounds.height {
            scrollOffset = row.maxY - bounds.height
        }
        scrollOffset = min(max(0, scrollOffset), maxOffset)
    }

    override func mouseDown(with event: NSEvent) {
        if let index = rowIndex(at: convert(event.locationInWindow, from: nil)) {
            Switcher.clicked(row: index)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let maxOffset = max(0, Appearance.totalHeight(windows.count) - bounds.height)
        guard maxOffset > 0 else { return }
        scrollOffset = min(max(0, scrollOffset - event.scrollingDeltaY), maxOffset)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if windows.isEmpty, let emptyMessage {
            let size = emptyMessage.size()
            emptyMessage.draw(with: CGRect(x: 0, y: (bounds.height - size.height) / 2,
                                           width: bounds.width, height: size.height),
                              options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            return
        }
        for (index, window) in windows.enumerated() {
            var frame = Appearance.rowFrame(index, width: bounds.width)
            frame.origin.y -= scrollOffset
            // Rows scrolled out of sight cost nothing: neither the highlight, the icon nor the text is
            // touched for them.
            guard frame.intersects(dirtyRect) else { continue }
            // One or the other, never both: the selected row's fill replaces the card's rather than
            // compositing over it.
            if index == selected {
                drawHighlight(frame)
            } else {
                drawCard(frame)
            }
            drawRow(window, frame)
        }
    }

    /// The rounded slab an unselected row sits on. Inset by the same half border width as the highlight, so
    /// a card and the selection that replaces it are the same size and the list does not flinch as the
    /// selection moves down it.
    private func drawCard(_ frame: CGRect) {
        let inset = frame.insetBy(dx: Appearance.highlightBorderWidth / 2, dy: Appearance.highlightBorderWidth / 2)
        Appearance.rowFillColor.setFill()
        NSBezierPath(roundedRect: inset,
                     xRadius: Appearance.rowCornerRadius, yRadius: Appearance.rowCornerRadius).fill()
    }

    private func drawHighlight(_ frame: CGRect) {
        let inset = frame.insetBy(dx: Appearance.highlightBorderWidth / 2, dy: Appearance.highlightBorderWidth / 2)
        let path = NSBezierPath(roundedRect: inset,
                                xRadius: Appearance.rowCornerRadius, yRadius: Appearance.rowCornerRadius)
        Appearance.highlightFillColor.setFill()
        path.fill()
        Appearance.highlightBorderColor.setStroke()
        path.lineWidth = Appearance.highlightBorderWidth
        path.stroke()
    }

    private func drawRow(_ window: SwitcherWindow, _ frame: CGRect) {
        let iconFrame = CGRect(x: frame.minX + Appearance.rowHorizontalPadding,
                               y: frame.minY + Appearance.rowVerticalPadding,
                               width: Appearance.iconSize, height: Appearance.iconSize)
        window.icon?.draw(in: iconFrame, from: .zero, operation: .sourceOver,
                          fraction: window.placement.isElsewhere ? Appearance.elsewhereOpacity : 1)

        let textX = iconFrame.maxX + Appearance.iconTextSpacing
        let textWidth = frame.maxX - Appearance.rowHorizontalPadding - textX
        guard textWidth > 0 else { return }
        let labelHeight = window.labelSize.height
        let textFrame = CGRect(x: textX, y: frame.midY - labelHeight / 2,
                               width: textWidth, height: labelHeight)
        window.label.draw(with: textFrame, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

/// The line at the top of the panel naming what the shortcuts do: the only text here that is the same every
/// time it is drawn, and so the only one worth building once for the life of the process.
///
/// Its content comes from `WindowAction.allCases` rather than from a string written out here, which is the
/// point of it: a legend that has to be kept in step by hand is one that eventually is not.
final class SwitcherHintsView: NSView {
    /// Whether to draw at all. The line names what can be done to the selected window, so with no rows there
    /// is nothing for it to be naming and it would be naming it anyway. It goes quiet rather than away: the
    /// view keeps its frame, and the list below it does not move when the rows come back.
    var isMuted = false {
        didSet { if isMuted != oldValue { needsDisplay = true } }
    }

    private static let text: NSAttributedString = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let line = NSMutableAttributedString()
        for action in WindowAction.allCases {
            if line.length > 0 {
                line.append(NSAttributedString(string: Appearance.Hints.separator))
            }
            // Both ways of closing a window are named, joined tightly enough to read as one key each rather
            // than as two more shortcuts in the row.
            line.append(NSAttributedString(string: action.shortcuts.joined(separator: "/"), attributes: [
                .font: Appearance.Hints.keyFont,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(Appearance.Hints.keyOpacity),
            ]))
            line.append(NSAttributedString(string: " \(action.name)", attributes: [
                .font: Appearance.Hints.font,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(Appearance.Hints.opacity),
            ]))
        }
        line.addAttribute(.paragraphStyle, value: paragraph,
                          range: NSRange(location: 0, length: line.length))
        return line
    }()

    /// What the panel has to be wide enough for. Measured once, alongside the text it measures.
    static let width = ceil(text.size().width)

    override func draw(_ dirtyRect: NSRect) {
        guard !isMuted else { return }
        let height = Self.text.size().height
        Self.text.draw(with: CGRect(x: 0, y: (bounds.height - height) / 2,
                                    width: bounds.width, height: height),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

/// The strip above the list showing what has been typed, drawn as a field to say that it is one.
///
/// A view of its own rather than a row inside the list, so that the list's geometry (row indices, scroll
/// offsets, hit testing) is untouched by whether a filter is on. It is hidden, not removed, when there is
/// nothing typed: hiding costs nothing and keeps the panel's subview set constant for its whole life.
final class SwitcherFilterView: NSView {
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            text = Self.text(query)
            needsDisplay = true
        }
    }
    private var text = NSAttributedString()
    /// The magnifier, baked to a colour. Rebuilt only when the appearance it was baked under stops being
    /// the current one, which in practice means once.
    private var glyph: NSImage?
    private var glyphAppearance: NSAppearance.Name?

    /// Drawn top-down like the list, so both views' arithmetic reads the same way.
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        isHidden = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used: this view is never loaded from a nib") }

    override func draw(_ dirtyRect: NSRect) {
        let field = NSBezierPath(roundedRect: bounds,
                                 xRadius: Appearance.Filter.cornerRadius,
                                 yRadius: Appearance.Filter.cornerRadius)
        Appearance.Filter.fillColor.setFill()
        field.fill()

        let glyphSize = Appearance.Filter.glyphSize
        let glyphFrame = CGRect(x: Appearance.Filter.horizontalPadding,
                                y: (bounds.height - glyphSize) / 2,
                                width: glyphSize, height: glyphSize)
        currentGlyph()?.draw(in: glyphFrame, from: .zero, operation: .sourceOver, fraction: 1)

        let textX = glyphFrame.maxX + Appearance.Filter.glyphTextSpacing
        let textWidth = bounds.width - Appearance.Filter.horizontalPadding - textX
        guard textWidth > 0 else { return }
        let height = text.size().height
        text.draw(with: CGRect(x: textX, y: (bounds.height - height) / 2, width: textWidth, height: height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Baked under the appearance in force, or a dark panel gets the light variant of the glyph. See
    /// `NSImage.symbol` for why baking is the only option here.
    private func currentGlyph() -> NSImage? {
        let name = effectiveAppearance.name
        guard glyphAppearance != name || glyph == nil else { return glyph }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            glyph = .symbol("magnifyingglass", size: Appearance.Filter.glyphSize,
                            weight: .semibold, color: .secondaryLabelColor)
        }
        glyphAppearance = name
        return glyph
    }

    /// Truncated from the *head*, unlike everywhere else in the panel: when a query outgrows the strip, the
    /// characters that matter are the ones just typed.
    private static func text(_ query: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingHead
        return NSAttributedString(string: query, attributes: [
            .font: Appearance.Filter.font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ])
    }
}
