import Cocoa

/// Every visual constant in one place, so that the views below (which all draw themselves rather than
/// composing AppKit controls) can be read for what they draw instead of for what size they draw it at.
///
/// The panel is sized for a list read at a glance with a modifier held down: rows large enough to hit with
/// the pointer without aiming, and type large enough that a window is identified without being read. Every
/// number here follows from that one decision, and the ones that do not are noted where they sit.
enum Appearance {
    /// Panel edge to the first/last row.
    static let windowPadding: CGFloat = 18
    static let windowCornerRadius: CGFloat = 23
    static let rowCornerRadius: CGFloat = 10
    /// Row edge to the icon, vertically.
    static let rowVerticalPadding: CGFloat = 7
    /// Row edge to the icon, horizontally.
    static let rowHorizontalPadding: CGFloat = 10
    static let iconTextSpacing: CGFloat = 8
    /// Wide enough to read as a gap between two things rather than as a seam in one thing: every row is
    /// drawn as its own filled card, and a card needs air around it or the list closes back up into a slab.
    static let interRowSpacing: CGFloat = 6
    static let iconSize: CGFloat = 30
    static let fontSize: CGFloat = 16
    static let highlightBorderWidth: CGFloat = 2

    static let rowHeight = iconSize + rowVerticalPadding * 2

    /// The panel never grows past these fractions of the screen it is shown on.
    static let maxWidthOnScreen: CGFloat = 0.7
    static let maxHeightOnScreen: CGFloat = 0.8
    /// The panel's width is pinned to this range, both measured across the whole panel rather than its
    /// contents. The floor stops a list of short app names rendering a cramped little box; the ceiling stops
    /// one long window title stretching the panel across the display and dragging every other row's text out
    /// with it. Past it the title truncates with an ellipsis instead.
    ///
    /// The floor is a fraction of the display and the ceiling is not, which is deliberate. What the floor
    /// prevents is a panel that looks lost on the screen it is drawn on, and "lost" is a proportion: 440pt is
    /// a third of a small display and a sixth of a large one. Scaling costs nothing in steadiness: a
    /// switcher is aimed at from muscle memory, and a display does not change width mid-session, so a
    /// fraction holds just as still as a constant.
    ///
    /// The ceiling limits a line of text, and `fontSize` is fixed, so it has nothing to scale against: a
    /// wider panel set in the same 16pt does not read better, it only fits more characters before truncating
    /// and pads the rest with whitespace. 660pt is around 65 characters of title, which is about as far as a
    /// line can run and still be taken in at a glance. Should the font ever scale with the display, this has
    /// to start scaling with it.
    ///
    /// Where the two cross (past 2200pt of width) the ceiling wins and the panel is simply always
    /// `maxPanelWidth`. The screen fraction above still wins outright on a display too narrow for either.
    static let minWidthOnScreen: CGFloat = 0.3
    static let maxPanelWidth: CGFloat = 660

    static let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)

    /// A row reads "Ghostty — some window title". The app name is what you scan for, so the window's own
    /// title is set smaller, lighter and slightly muted: present when you need to tell two windows of the
    /// same app apart, but not competing for attention when you don't.
    static let descriptionFontSize: CGFloat = 14
    static let descriptionFont = NSFont.systemFont(ofSize: descriptionFontSize, weight: .regular)
    static let descriptionOpacity: CGFloat = 0.75

    /// Every row sits on one of these, so the list reads as a stack of separate things rather than as text
    /// on the panel's material. It is the same value the filter strip is filled with, which is deliberate:
    /// there are only two kinds of surface in this panel, and they should look like two kinds and not four.
    ///
    /// It does not dim for a window that is elsewhere, though the icon and text on it do. The card is the
    /// container rather than the content, and a list of cards at three different strengths reads as damage
    /// rather than as distance.
    static var rowFillColor: NSColor { .labelColor.withAlphaComponent(0.09) }

    /// The selected row is filled with this *instead of* `rowFillColor`, not on top of it: two translucent
    /// fills stacked would come out lighter than the accent colour asked for.
    static var highlightFillColor: NSColor { .controlAccentColor.withAlphaComponent(0.2) }
    static var highlightBorderColor: NSColor { .controlAccentColor }

    /// What a row is drawn at when its window is not on this Space: minimized, hidden, or on another Space.
    /// Icon and text both, so the whole row recedes together rather than one half of it looking switched off.
    /// Low enough to be told apart from a full-strength row at a glance, high enough to still be read.
    static let elsewhereOpacity: CGFloat = 0.55

    // MARK: - the filter strip

    /// The strip above the list, showing what has been typed. It is on screen only while something has been,
    /// so none of this is paid for by a summon that goes straight to a release of ⌥.
    ///
    /// It is drawn as a filled field rather than as bare text on the panel's material for one reason: it is
    /// the only part of this app that is an *input*, and a box is how macOS says so everywhere else.
    enum Filter {
        static let height: CGFloat = 30
        /// Between the strip and the first row of the list.
        static let spacing: CGFloat = 8
        static let cornerRadius: CGFloat = 8
        static let horizontalPadding: CGFloat = 9
        static let glyphSize: CGFloat = 14
        static let glyphTextSpacing: CGFloat = 7
        static let font = NSFont.systemFont(ofSize: 15, weight: .medium)
        static var fillColor: NSColor { .labelColor.withAlphaComponent(0.09) }
    }

    // MARK: - the hint line

    /// The single line above the list naming what can be done to the selected window. Permanent chrome, and
    /// the only text in this app that is not about your windows, so it is set as small and as quiet as it
    /// can be and still be read, and it sits at the very top where the eye passes over it on the way down to
    /// the rows rather than between them and the filter.
    ///
    /// It exists because these shortcuts are otherwise undiscoverable. Nothing about a switcher suggests you
    /// can close a window from it, and a feature nobody finds may as well not have been built.
    enum Hints {
        static let height: CGFloat = 14
        /// Between the hint line and whatever is under it: the filter strip, or the list itself.
        static let spacing: CGFloat = 12
        static let font = NSFont.systemFont(ofSize: 11, weight: .regular)
        /// The key is set a step heavier than the word it goes with, which is what separates one pair from
        /// the next without spending a separator glyph or any colour on it.
        static let keyFont = NSFont.systemFont(ofSize: 11, weight: .semibold)
        static let opacity: CGFloat = 0.4
        static let keyOpacity: CGFloat = 0.6
        /// Between one shortcut and the next. Wide, because it is the only thing grouping the pairs.
        static let separator = "     "
    }

    /// What stands in for the rows when a filter matches nothing. Set smaller and lighter than a row: it is
    /// an answer to what was typed, not something to pick.
    static let emptyMessageFont = NSFont.systemFont(ofSize: 14, weight: .regular)
    static let emptyMessageOpacity: CGFloat = 0.6

    // MARK: - the keyboard cleaning overlay

    /// Sized to be unmissable without covering much: this sits on screen for as long as it takes to wipe a
    /// keyboard, over whatever you were doing.
    enum Cleaning {
        static let panelSize = CGSize(width: 340, height: 132)
        static let padding: CGFloat = 22
        static let glyphSize: CGFloat = 34
        static let glyphTextSpacing: CGFloat = 14
        static let titleFont = NSFont.systemFont(ofSize: 17, weight: .semibold)
        static let subtitleFont = NSFont.systemFont(ofSize: 13, weight: .regular)
        /// Distance from the bottom of the screen. Low enough to stay clear of what you are working on, high
        /// enough not to collide with the Dock.
        static let bottomInset: CGFloat = 140
    }

    // MARK: - the menu bar readouts

    /// A readout in the menu is a view drawn by hand rather than a menu item title (see `UsageRowView` for
    /// why) so it has to bring the metrics that a menu item would otherwise have supplied.
    enum Readout {
        /// What macOS gives an ordinary menu item at the system menu font size.
        static let height: CGFloat = 22
        /// Where the glyph starts, and how far the text sits from it. A menu keeps a column on the left for
        /// checkmarks and another for images, and an item's view is handed the whole width including both,
        /// so nothing lines these rows up with the ordinary items beside them except this one number.
        ///
        /// Which is why it is not round: it was measured off a screenshot rather than guessed at, and it has
        /// been measured twice. It is 11pt smaller than it was, and the reason is worth writing down because
        /// it will happen again to anyone who moves these rows. **A menu reserves the checkmark column only
        /// when something in that menu can be checked.** These rows used to sit in the menu proper, among
        /// five toggles, so there was a state column ahead of the images and everything started 11pt further
        /// in. In the System submenu nothing is checkable, the column is not there, and a drawn row that
        /// still allowed for it stood out to the right of the two status lines under it.
        ///
        /// So: adding a single checkable item to that submenu will silently push every real item right and
        /// leave these three where they are. Anything that changes the glyph size wants re-measuring too.
        static let leadingInset: CGFloat = 14
        static let trailingInset: CGFloat = 14
        /// What a readout row starts at, before its first reading arrives and it sizes itself to that
        /// instead: see `UsageRowView.show`. It only has to be a plausible menu width, and it is here in
        /// its own right: the panel's floor stood in for it once, which was a shared number rather than a
        /// shared reason, and the two have no business moving together.
        static let startingWidth: CGFloat = 440
        static let glyphSize: CGFloat = 15
        static let glyphTextSpacing: CGFloat = 6.5

        /// A menu sets its own items in 13pt, and the reading matches it exactly: the readings are the
        /// reason the menu opens, but a block of type larger than the commands under it reads as a heading
        /// for them rather than as a section of its own. Weight alone carries the emphasis, which is what
        /// lets the size belong to the rest of the menu, and the two supporting parts step down from there.
        static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        static let labelFont = NSFont.systemFont(ofSize: 12, weight: .medium)
        static let detailFont = NSFont.systemFont(ofSize: 11, weight: .regular)

        /// The gutter between the value column and the label that follows it.
        static let valueLabelSpacing: CGFloat = 8

        /// How much room the value column keeps, so that every label begins in the same place.
        ///
        /// Measured from the widest string that can *ever* stand there rather than from whatever is there
        /// now, which is the whole point. Sizing to the current readings would re-align the labels every
        /// time a number gained a digit, and "Critical" arriving is precisely the moment you least want a
        /// menu rearranging itself. The monospaced digits already hold the numbers still; this holds
        /// everything to their right still as well.
        ///
        /// Every reading here is a percentage, so the width is the width of the longest one that can occur:
        /// "100%" at 40pt, ahead of the one-decimal form the low end uses. Measured rather than reasoned
        /// about: a word-valued row briefly lived here and "Serious" turned out to beat both "Critical" and
        /// "100%", which is not what any of the three look like they should do.
        static let valueColumnWidth: CGFloat = {
            let widest = ["100%", "9.9%"]
                .map { ($0 as NSString).size(withAttributes: [.font: valueFont]).width }
                .max() ?? 0
            return ceil(widest) + valueLabelSpacing
        }()
    }

    /// Rows are laid out in a flipped view, so `index` counts down from the top.
    static func rowFrame(_ index: Int, width: CGFloat) -> CGRect {
        CGRect(x: 0, y: CGFloat(index) * (rowHeight + interRowSpacing), width: width, height: rowHeight)
    }

    static func totalHeight(_ rowCount: Int) -> CGFloat {
        guard rowCount > 0 else { return 0 }
        return CGFloat(rowCount) * rowHeight + CGFloat(rowCount - 1) * interRowSpacing
    }
}

extension NSImage {
    /// An SF Symbol with a colour baked into it, for the views here that draw their own images.
    ///
    /// Baking is not a shortcut around the template mechanism, it is the only thing that works: a template
    /// image comes out black from `draw(in:)`, because template-ness is honoured by the controls that draw
    /// images and not by drawing itself. And because a baked colour is a resolved one, this has to be called
    /// with the appearance it is for made current: see the callers, which cache the result against the
    /// appearance they built it under.
    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = false
        return image
    }
}

extension NSScreen {
    /// The screen the pointer is on, which is the one the user is looking at. Falls back to the main screen.
    ///
    /// Nil only when the system reports no screens at all, which is a real state and not a theoretical one:
    /// it happens midway through a display reconfiguration and on a Mac whose only display has been
    /// disconnected. This used to end in `screens[0]`, which traps on exactly that empty list.
    static var underPointer: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? main ?? screens.first
    }

    /// Somewhere to lay a panel out when there is no screen to ask. Nothing is on screen in that state, so
    /// the only job here is to keep the arithmetic finite until a screen comes back.
    static let placeholderVisibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
}
