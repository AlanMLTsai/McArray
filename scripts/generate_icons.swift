// Draw the exact glyph 行 (U+884C) for the shared input-source template icon.
// macOS supplies the color and the cursor indicator's background.
import AppKit
import CoreText

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: generate-icons <project Images directory>")
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let font = CTFontCreateWithName("PingFangTC-Semibold" as CFString, 13, nil)
var character: UniChar = 0x884C
var glyph: CGGlyph = 0
guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1), glyph != 0,
      let glyphPath = CTFontCreatePathForGlyph(font, glyph, nil) else {
    fatalError("The system font cannot draw 行.")
}

func makeIcon(width: Int, height: Int, scale: Int, template: Bool) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale,
        pixelsHigh: height * scale, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: width, height: height)
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    // NSGraphicsContext already maps point size to pixel size, including @2x.
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    let glyphBounds = glyphPath.boundingBoxOfPath
    let glyphHeight = bounds.height * (template ? 0.76 : 0.62)
    let factor = glyphHeight / glyphBounds.height
    var transform = CGAffineTransform(a: factor, b: 0, c: 0, d: factor,
        tx: bounds.midX - glyphBounds.midX * factor,
        ty: bounds.midY - glyphBounds.midY * factor)
    let centeredGlyph = glyphPath.copy(using: &transform)!
    if template {
        // Leave the background transparent. A badge here would also appear inside
        // the system's blue cursor indicator. Winding fill preserves overlapping strokes.
        context.setFillColor(NSColor.black.cgColor)
        context.addPath(centeredGlyph)
        context.fillPath(using: .winding)
    } else {
        let badge = bounds.insetBy(dx: bounds.width / 16, dy: bounds.height / 16)
        let radius = badge.width * 0.22
        context.addPath(CGPath(roundedRect: badge, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(NSColor(white: 0.94, alpha: 1).cgColor)
        context.fillPath()
        context.addPath(centeredGlyph)
        context.setFillColor(NSColor(white: 0.12, alpha: 1).cgColor)
        context.fillPath()
    }
    return bitmap
}

for scale in [1, 2] {
    let name = scale == 1 ? "Array30-InputMenu.tiff" : "Array30-InputMenu@2x.tiff"
    let bitmap = makeIcon(width: 22, height: 16, scale: scale, template: true)
    try bitmap.representation(using: .tiff, properties: [:])!.write(to: output.appendingPathComponent(name))
}
let appIcons = output.appendingPathComponent("OpenVanilla.xcassets/AppIcon.appiconset", isDirectory: true)
for size in [16, 32, 64, 128, 256, 512, 1024] {
    let bitmap = makeIcon(width: size, height: size, scale: 1, template: false)
    try bitmap.representation(using: .png, properties: [:])!.write(to: appIcons.appendingPathComponent("\(size)X\(size).png"))
}
print("Generated 行 icons: 22×16 / 44×32 template TIFF and seven application PNG sizes.")
