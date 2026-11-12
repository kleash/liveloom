// Draws Liveloom's app icon: a diagonal indigo-to-magenta-to-orange gradient behind one bold mark, a 2 × 2 basket weave
// of white bands (a loom's over-and-under, read as four collage tiles). 1024 × 1024, opaque (iOS rounds the corners).
// Usage: swift scripts/make-icon.swift Liveloom/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else { fputs("usage: swift scripts/make-icon.swift <out.png>\n", stderr); exit(2) }
let output = URL(fileURLWithPath: CommandLine.arguments[1])

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

let size = 1024
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let cg = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let deviceSpace = cg.ctm

// Background: deep indigo (top left) through magenta to orange (bottom right), always in device space. y is up.
let gradient = CGGradient(colorsSpace: sRGB, colors: [color(34, 20, 112), color(190, 30, 140), color(255, 128, 40)] as CFArray,
                          locations: [0, 0.5, 1])!
func background() {
    cg.saveGState()
    cg.concatenate(cg.ctm.inverted())
    cg.concatenate(deviceSpace)
    cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 1024, y: 0),
                          options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    cg.restoreGState()
}
background()

// The mark: two horizontal and two vertical bands, each ending just past the band it passes under.
// Kept axis-aligned on whole pixels: a tilt leaves hairlines where the over-and-under clips meet.
cg.translateBy(x: 512, y: 512)
let width: CGFloat = 220, pitch: CGFloat = 286, overhang: CGFloat = 74, gap: CGFloat = 24, corner: CGFloat = 54
let length = pitch + width + 2 * overhang
let offsets = [-pitch / 2, pitch / 2] // band centres from the middle
let horizontal = offsets.map { CGRect(x: -length / 2, y: $0 - width / 2, width: length, height: width) }
let vertical = offsets.map { CGRect(x: $0 - width / 2, y: -length / 2, width: width, height: length) }
let over = color(255, 255, 255), under = color(255, 222, 238) // under: a warm white, so the weave reads at 60 px

// A band with a gap of background around it, so the band it crosses looks cut where it passes underneath.
func band(_ rect: CGRect, _ fill: CGColor, within clip: CGRect? = nil) {
    cg.saveGState()
    if let clip { cg.clip(to: clip) }
    cg.saveGState()
    cg.addPath(CGPath(roundedRect: rect.insetBy(dx: -gap, dy: -gap), cornerWidth: corner + gap, cornerHeight: corner + gap, transform: nil))
    cg.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
    cg.clip(using: .evenOdd) // only the ring: repainting under the band itself would leave hairlines at the clip's edges
    background()
    cg.restoreGState()
    cg.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
    cg.setFillColor(fill)
    cg.fillPath()
    cg.restoreGState()
}

horizontal.forEach { band($0, over) }
vertical.forEach { band($0, under) }
// Over-under: at the top-left and bottom-right crossings the horizontal band goes back on top (y is up).
for (h, v) in [(horizontal[1], vertical[0]), (horizontal[0], vertical[1])] {
    band(h, over, within: CGRect(x: v.minX - gap, y: h.minY - gap, width: v.width + 2 * gap, height: h.height + 2 * gap))
}

let image = cg.makeImage()!
guard let dest = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { fputs("couldn't write \(output.path)\n", stderr); exit(1) }
