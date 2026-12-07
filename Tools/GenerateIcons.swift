// Draws the two images this app ships (the app icon and the menu bar icon) and writes them to
// Resources/. Run it with `swift Tools/GenerateIcons.swift` from the repository root.
//
// The icons are generated rather than drawn in a design tool for two reasons. The first is provenance:
// every pixel here comes from code in this repository, so there is nothing in the bundle whose licence
// has to be traced back to someone else. The second is that the icon is a picture of the panel, and the
// panel is defined by numbers in `Appearance.swift`, and proportions below are taken from those numbers, so
// the icon keeps looking like the app instead of drifting away from it one redesign at a time.
//
// Everything is laid out in a 1024pt square and scaled down from there, which is how the icns sizes are
// produced. The menu bar icon is a separate drawing at its own size; see `menuBarIcon`.

import AppKit

// MARK: - the palette

/// The panel is a dark translucent slab over whatever you were looking at, and the icon is that slab with
/// the desktop behind it left out. Slightly blue rather than neutral grey: a grey icon in the Dock reads as
/// a system utility that shipped with the machine, and this one did not.
let backgroundTop = NSColor(srgbRed: 0.208, green: 0.227, blue: 0.294, alpha: 1)
let backgroundBottom = NSColor(srgbRed: 0.055, green: 0.063, blue: 0.086, alpha: 1)

/// The selected row. In the app this is the system accent colour, which the user chooses and the icon
/// cannot follow, so the icon commits to the macOS default blue. It is the only saturated thing in the
/// drawing and it is what the icon is *for*: a switcher is a list with one row picked out of it.
let accentTop = NSColor(srgbRed: 0.239, green: 0.608, blue: 1.0, alpha: 1)
let accentBottom = NSColor(srgbRed: 0.039, green: 0.420, blue: 0.910, alpha: 1)

/// Rows, and the two shapes on them. `Appearance` fills a row with `labelColor` at 0.09 and dims what sits
/// on it; these are the same idea pushed harder, because an icon is looked at for a moment at 32pt rather
/// than read at 16pt with the eye already on it.
let rowFill = NSColor(white: 1, alpha: 0.10)
let rowGlyph = NSColor(white: 1, alpha: 0.42)
let rowText = NSColor(white: 1, alpha: 0.26)
let selectedGlyph = NSColor(white: 1, alpha: 0.95)
let selectedText = NSColor(white: 1, alpha: 0.72)

// MARK: - the geometry, in 1024pt units

/// macOS gives every app icon the same rounded square on the same grid, and an icon that picks its own
/// size or corner sits visibly wrong in a Dock full of ones that did not. 824pt of artwork centred in
/// 1024pt with a corner radius of 185.4pt is that grid.
let canvas: CGFloat = 1024
let plateInset: CGFloat = 100
let plateSide = canvas - plateInset * 2

/// Panel edge to the first row, as `Appearance.windowPadding` is to the panel.
let platePadding: CGFloat = 96
let rowCount = 3
let rowSpacing: CGFloat = 64
/// Whatever is left over once the three rows and their two gaps have their share.
let rowHeight = (plateSide - platePadding * 2 - rowSpacing * CGFloat(rowCount - 1)) / CGFloat(rowCount)

/// Both radii are 0.225 of the height they round off: the plate's is Apple's number and the row's is the
/// ratio `Appearance` already uses (10pt on a 44pt row). That they agree is luck, but it is worth keeping:
/// one corner shape repeated at two scales is what makes the drawing look designed rather than assembled.
let rowRadius = rowHeight * 0.225

/// The app icon and title bar drawn on each row, in the proportions `Appearance` gives them: the icon is
/// 0.68 of the row's height and sits a tenth of it in from the edge, and the title clears the icon by the
/// same gap the app leaves. The title bar's *length* is the one invented number in the drawing: three
/// different lengths are what say "these are titles" rather than "these are three identical bars".
let glyphInset = rowHeight * 0.227
let glyphSide = rowHeight * 0.68
let glyphTextSpacing = rowHeight * 0.18
let textHeight = rowHeight * 0.26
let textLengths: [CGFloat] = [300, 380, 240]

/// Which row is picked. The middle one, so the icon is symmetrical and the highlight lands in the centre
/// where a glance at 32pt goes first.
let selectedRow = 1

// MARK: - drawing

/// Apple's rounded square is a superellipse, not a rectangle with circular corners. The difference is small
/// and completely visible: circular corners meet the straight edges at a step in curvature that reads as a
/// slightly wrong shape next to every other icon in the Dock. Sampling the curve is the shortest way to the
/// right one.
func squirclePath(in rect: CGRect) -> CGPath {
    // The exponent that puts the sampled curve closest to a 185.4pt corner on an 824pt square. Corners get
    // squarer as it rises; 5 is the value Apple's shape sits at.
    let exponent: CGFloat = 5
    let a = rect.width / 2, b = rect.height / 2
    let centre = CGPoint(x: rect.midX, y: rect.midY)
    let path = CGMutablePath()
    let steps = 720
    for step in 0...steps {
        let theta = CGFloat(step) / CGFloat(steps) * 2 * .pi
        let cosine = cos(theta), sine = sin(theta)
        // The superellipse in polar form: the sign carries the quadrant, the magnitude the curve.
        let x = centre.x + a * pow(abs(cosine), 2 / exponent) * (cosine < 0 ? -1 : 1)
        let y = centre.y + b * pow(abs(sine), 2 / exponent) * (sine < 0 ? -1 : 1)
        step == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
    }
    path.closeSubpath()
    return path
}

func fillVertically(_ context: CGContext, _ path: CGPath, _ top: NSColor, _ bottom: NSColor) {
    let colors = [bottom.cgColor, top.cgColor] as CFArray
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) else { return }
    let box = path.boundingBox
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: box.midX, y: box.minY),
        end: CGPoint(x: box.midX, y: box.maxY),
        options: []
    )
    context.restoreGState()
}

func fill(_ context: CGContext, _ rect: CGRect, radius: CGFloat, _ color: NSColor) {
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.setFillColor(color.cgColor)
    context.fillPath()
}

/// The frame of the row at `index`, counting down from the top of the plate.
func rowFrame(_ index: Int) -> CGRect {
    let left = plateInset + platePadding
    let width = plateSide - platePadding * 2
    let top = plateInset + plateSide - platePadding
    let y = top - CGFloat(index + 1) * rowHeight - CGFloat(index) * rowSpacing
    return CGRect(x: left, y: y, width: width, height: rowHeight)
}

/// - Parameter detailed: whether to draw the app icon and title on each row. At 32pt and below those two
///   shapes are under a pixel and a half tall, so they cannot be seen, and they only fog the rows they sit on
///   into a grey smear. Below that threshold the icon becomes three cards and a highlight, which is the
///   part of it that survives being that small.
func drawAppIcon(in context: CGContext, detailed: Bool) {
    let plate = CGRect(x: plateInset, y: plateInset, width: plateSide, height: plateSide)
    let path = squirclePath(in: plate)

    // The shadow every macOS icon casts, which is what lifts the plate off the Dock rather than letting it
    // sit flat on it. Drawn under an opaque shape, so it never shows through the artwork.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 34,
                      color: NSColor(white: 0, alpha: 0.38).cgColor)
    context.addPath(path)
    context.setFillColor(backgroundBottom.cgColor)
    context.fillPath()
    context.restoreGState()

    fillVertically(context, path, backgroundTop, backgroundBottom)

    // A hairline of light just inside the edge, brightest along the top. Without it the plate's edge dies
    // into a dark Dock and the icon loses its shape at exactly the sizes it is usually seen at.
    context.saveGState()
    context.addPath(path)
    context.setStrokeColor(NSColor(white: 1, alpha: 0.14).cgColor)
    context.setLineWidth(3)
    context.strokePath()
    context.restoreGState()

    for index in 0..<rowCount {
        let frame = rowFrame(index)
        let selected = index == selectedRow
        let rowPath = CGPath(roundedRect: frame, cornerWidth: rowRadius, cornerHeight: rowRadius,
                             transform: nil)

        if selected {
            fillVertically(context, rowPath, accentTop, accentBottom)
            // The app draws a border around the selected row; here it is a lit top edge instead. A ring at
            // icon scale would only thicken the one shape that is already the loudest in the drawing.
            context.saveGState()
            context.addPath(rowPath)
            context.setStrokeColor(NSColor(white: 1, alpha: 0.28).cgColor)
            context.setLineWidth(4)
            context.strokePath()
            context.restoreGState()
        } else {
            context.addPath(rowPath)
            context.setFillColor(rowFill.cgColor)
            context.fillPath()
        }

        guard detailed else { continue }

        let glyph = CGRect(x: frame.minX + glyphInset, y: frame.midY - glyphSide / 2,
                           width: glyphSide, height: glyphSide)
        fill(context, glyph, radius: glyphSide * 0.225, selected ? selectedGlyph : rowGlyph)

        let text = CGRect(x: glyph.maxX + glyphTextSpacing, y: frame.midY - textHeight / 2,
                          width: textLengths[index], height: textHeight)
        fill(context, text, radius: textHeight / 2, selected ? selectedText : rowText)
    }
}

// MARK: - the menu bar icon

/// The menu bar icon is the app icon with everything removed that cannot survive 18pt: no plate, no colour,
/// no app icons, no titles. What is left is three rows with the middle one filled, which is still the whole
/// idea: a list of windows with one of them picked.
///
/// It replaces an icon of a window with two arrows through it. Arrows are the obvious drawing for a
/// switcher and the wrong one for this app: they say "cycle between two things", and this app is a list you
/// look at and choose from. The outlined rows also read as a list at a glance in a menu bar full of
/// outlined glyphs, where a solid block would not.
///
/// Drawn at 18pt because that is the size `AppDelegate` sets on it, but written to a PDF, so the menu bar
/// gets a vector to scale at whatever the display asks for.
func drawMenuBarIcon(in context: CGContext, side: CGFloat) {
    // Every number here was picked by looking at the result at 36px, which is the size that matters: the
    // menu bar on a Retina display. The gap is wider than it looks like it should be on paper, because an
    // outlined row and the gap under it are the same kind of thin dark line, and at this size two rows a
    // hairline apart close up into one striped block.
    let inset: CGFloat = 2
    let stroke: CGFloat = 1
    let width = side - inset * 2
    let gap: CGFloat = 1.5
    let height = (side - inset * 2 - gap * CGFloat(rowCount - 1)) / CGFloat(rowCount)
    let radius: CGFloat = 1.4

    context.setFillColor(NSColor.black.cgColor)
    context.setStrokeColor(NSColor.black.cgColor)
    context.setLineWidth(stroke)

    for index in 0..<rowCount {
        let y = side - inset - CGFloat(index + 1) * height - CGFloat(index) * gap
        let frame = CGRect(x: inset, y: y, width: width, height: height)
        if index == selectedRow {
            context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius,
                                   transform: nil))
            context.fillPath()
        } else {
            // Stroked shapes straddle their path, so the outline has to come in by half its width or the
            // outer rows end up a hair wider than the filled one between them.
            let outline = frame.insetBy(dx: stroke / 2, dy: stroke / 2)
            context.addPath(CGPath(roundedRect: outline, cornerWidth: radius, cornerHeight: radius,
                                   transform: nil))
            context.strokePath()
        }
    }
}

// MARK: - output

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let resources = root.appendingPathComponent("Resources")

func writePNG(side: Int, to url: URL) {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("could not make a \(side)pt context")
    }
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(side) / canvas, y: CGFloat(side) / canvas)
    drawAppIcon(in: context, detailed: side >= 128)
    guard let image = context.makeImage() else { fatalError("could not render at \(side)pt") }
    let bitmap = NSBitmapImageRep(cgImage: image)
    bitmap.size = NSSize(width: side, height: side)
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("could not encode \(side)pt")
    }
    try! data.write(to: url)
}

// Every size macOS asks for. The list is not optional: a bundle that ships only some of them gets the rest
// by downscaling the nearest one it has, which is exactly the blur the small drawing above exists to avoid.
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("app.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    writePNG(side: base, to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(side: base * 2, to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

let icns = resources.appendingPathComponent("app.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try! iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
try? FileManager.default.removeItem(at: iconset)

let menuBarSide: CGFloat = 18
let pdf = resources.appendingPathComponent("menubar.pdf")
var mediaBox = CGRect(x: 0, y: 0, width: menuBarSide, height: menuBarSide)
guard let consumer = CGDataConsumer(url: pdf as CFURL),
      let pdfContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
    fatalError("could not open \(pdf.path)")
}
pdfContext.beginPDFPage(nil)
drawMenuBarIcon(in: pdfContext, side: menuBarSide)
pdfContext.endPDFPage()
pdfContext.closePDF()

print("wrote \(icns.path)")
print("wrote \(pdf.path)")
