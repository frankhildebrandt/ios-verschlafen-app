// Run from the repository root with: swift Tools/StoreCapture/Compose.swift <raw-png-directory>
// Place unmodified simulator captures in the artwork. Nothing here is an app dependency.
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift Tools/StoreCapture/Compose.swift <raw-png-directory>\n".utf8))
    exit(64)
}

let working = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let raw = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let output = working.appendingPathComponent("AppStore/Screenshots/de-DE")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let width: CGFloat = 1206
let height: CGFloat = 2622
let peach = NSColor(srgbRed: 1, green: 0.72, blue: 0.44, alpha: 1)
let lilac = NSColor(srgbRed: 0.77, green: 0.73, blue: 1, alpha: 1)
let mint = NSColor(srgbRed: 0.55, green: 0.9, blue: 0.81, alpha: 1)

func read(_ path: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(path as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fatalError("Missing or unreadable image at \(path.path)") }
    return image
}

func render(_ name: String, _ draw: (CGContext) -> Void) {
    let destination = output.appendingPathComponent(name + ".png")
    let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
                            bytesPerRow: Int(width) * 4, space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.interpolationQuality = .high
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    draw(context)
    NSGraphicsContext.restoreGraphicsState()
    let target = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(target, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(target))
    print(destination.lastPathComponent)
}

func heading(_ string: String, at top: CGFloat, size: CGFloat, ink: NSColor) {
    func style(_ size: CGFloat) -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: size, weight: .bold)
        let rounded = NSFont(descriptor: font.fontDescriptor.withDesign(.rounded)!, size: size)!
        return NSAttributedString(string: string, attributes: [.font: rounded, .foregroundColor: ink, .kern: -0.024 * size])
    }
    let text = style(min(size, (width - 100) * size / style(size).size().width))
    text.draw(at: CGPoint(x: round((width - text.size().width) / 2),
                          y: round(height - top - text.size().height / 2)))
}

struct Shot {
    var source: String
    var name: String
    var line1: String
    var line2: String
    var tint: NSColor
    init(_ source: String, _ name: String, _ line1: String, _ line2: String, _ tint: NSColor) {
        (self.source, self.name, self.line1, self.line2, self.tint) = (source, name, line1, line2, tint)
    }
}

let sky = read(working.appendingPathComponent("Verschlafen/Assets.xcassets/Alpennacht.imageset/Alpennacht.png"))
let shots = [
    Shot("compact", "01-Uebersicht", "Der Wecker für", "Langschläfer.", peach),
    Shot("math", "02-Mathe", "Erst rechnen.", "Dann ist Ruhe.", peach),
    Shot("steps", "03-Schritte", "Mit 100 Schritten", "in den Tag.", mint),
    Shot("snooze", "04-Snooze", "Du bestimmst,", "wann Schluss ist.", lilac),
    Shot("captcha", "05-Schuetteln", "Kurz schütteln,", "weiterschlummern.", peach),
    Shot("weekend", "06-Wochenende", "Am Wochenende", "erst um neun.", lilac),
    Shot("holidays", "07-Urlaub", "Der Wecker macht", "auch mal Urlaub.", mint),
    Shot("songs", "08-Wecksongs", "Drei Songs zum", "Wachwerden.", peach)
]
for shot in shots {
    autoreleasepool {
        let capture = read(raw.appendingPathComponent(shot.source + ".png"))
        precondition(capture.width == Int(width) && capture.height == Int(height))
        render(shot.name) { ctx in
            let skyWidth = height * CGFloat(sky.width) / CGFloat(sky.height)
            ctx.draw(sky, in: CGRect(x: (width - skyWidth) * 0.63, y: 0, width: skyWidth, height: height))
            let colors = [NSColor(srgbRed: 0.025, green: 0.045, blue: 0.115, alpha: 0.10).cgColor,
                          NSColor(srgbRed: 0.015, green: 0.03, blue: 0.13, alpha: 0.25).cgColor,
                          NSColor(srgbRed: 0.025, green: 0.045, blue: 0.115, alpha: 0.16).cgColor]
            let wash = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: [0, 0.45, 1])!
            ctx.drawLinearGradient(wash, start: CGPoint(x: 0, y: height), end: .zero, options: [])
            heading(shot.line1, at: 137, size: 106, ink: .white)
            heading(shot.line2, at: 264, size: 119, ink: shot.tint)

            let screenWidth: CGFloat = 970
            let screenHeight = round(screenWidth * height / width)
            let rect = CGRect(x: (width - screenWidth) / 2, y: 94, width: screenWidth, height: screenHeight)
            func roundRect(pad: CGFloat) -> CGPath {
                CGPath(roundedRect: rect.insetBy(dx: -pad, dy: -pad),
                       cornerWidth: 132 + pad, cornerHeight: 132 + pad, transform: nil)
            }
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -19), blur: 45, color: NSColor.black.withAlphaComponent(0.55).cgColor)
            ctx.addPath(roundRect(pad: 15))
            ctx.setFillColor(NSColor(srgbRed: 0.02, green: 0.03, blue: 0.055, alpha: 1).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(roundRect(pad: 16))
            ctx.setLineWidth(4)
            ctx.setStrokeColor(shot.tint.withAlphaComponent(0.65).cgColor)
            ctx.strokePath()
            ctx.addPath(roundRect(pad: 0))
            ctx.clip()
            ctx.draw(capture, in: rect)
        }
    }
}
