import Cocoa

/// One system reading in the menu bar menu, drawn as a view of its own.
///
/// Both of the ways a plain menu item can be set up are wrong for a number. Enabled, it behaves like a
/// command: it highlights under the pointer and closes the menu if someone clicks the thing they were
/// reading. Disabled, it stops behaving like a command, but macOS then draws it in the grey it uses for
/// switched-off controls, and a reading that looks switched off is worse than one that looks clickable.
///
/// An item carrying a view is neither. The item stays disabled, so it never highlights, never takes a click
/// and is skipped by the arrow keys; the view draws the content itself, so none of the greying applies to
/// it. What it costs is the metrics a menu item would have supplied: see `Appearance.Readout`.
final class UsageRowView: NSView {
    private let symbolName: String
    private var text = NSAttributedString()
    /// Baked against the appearance it was built under, and rebuilt when that stops being the current one,
    /// so a Mac switched between light and dark does not keep the wrong glyph. See `NSImage.symbol`.
    private var glyph: NSImage?
    private var glyphAppearance: NSAppearance.Name?

    /// Drawn top-down, like the switcher's own views.
    override var isFlipped: Bool { true }

    init(symbol: String) {
        symbolName = symbol
        super.init(frame: CGRect(x: 0, y: 0, width: Appearance.Readout.startingWidth,
                                 height: Appearance.Readout.height))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used: this view is never loaded from a nib") }

    /// The reading to show, already formatted. Called once per menu open.
    func show(_ text: NSAttributedString) {
        self.text = text
        // A menu sizes itself to its widest item before it opens, and an item's view is asked for this.
        frame.size = intrinsicContentSize
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Appearance.Readout.leadingInset + Appearance.Readout.glyphSize
               + Appearance.Readout.glyphTextSpacing + ceil(text.size().width)
               + Appearance.Readout.trailingInset,
               height: Appearance.Readout.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let glyphSize = Appearance.Readout.glyphSize
        let glyphFrame = CGRect(x: Appearance.Readout.leadingInset, y: (bounds.height - glyphSize) / 2,
                                width: glyphSize, height: glyphSize)
        currentGlyph()?.draw(in: glyphFrame, from: .zero, operation: .sourceOver, fraction: 1)

        let textX = glyphFrame.maxX + Appearance.Readout.glyphTextSpacing
        // The menu stretches an item's view to the width of the widest item in it, so the room for the text
        // is whatever this view was given rather than what it asked for.
        let textWidth = bounds.width - Appearance.Readout.trailingInset - textX
        guard textWidth > 0 else { return }
        let height = text.size().height
        text.draw(with: CGRect(x: textX, y: (bounds.height - height) / 2, width: textWidth, height: height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func currentGlyph() -> NSImage? {
        let name = effectiveAppearance.name
        guard glyphAppearance != name || glyph == nil else { return glyph }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            glyph = .symbol(symbolName, size: Appearance.Readout.glyphSize,
                            weight: .semibold, color: .labelColor)
        }
        glyphAppearance = name
        return glyph
    }
}
