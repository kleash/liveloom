// Draws Liveloom's app icon: a diagonal indigo-to-magenta-to-orange gradient, a woven grid of translucent white tiles
// of unequal sizes, and a concentric-ring "live" mark. 1024 × 1024, opaque (iOS rounds the corners).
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

// Background: deep indigo (top left) through magenta to orange (bottom right). y is up.
let gradient = CGGradient(colorsSpace: sRGB, colors: [color(34, 20, 112), color(190, 30, 140), color(255, 128, 40)] as CFArray,
                          locations: [0, 0.5, 1])!
cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 1024, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// Tiles: two columns whose split differs in each row, so the gaps interlock like a weave.
let margin: CGFloat = 150, gap: CGFloat = 34, side = 1024 - 2 * margin
let rowSplit: CGFloat = 0.56 // top row's share of the height
let topSplit: CGFloat = 0.38, bottomSplit: CGFloat = 0.62 // left tile's share of each row's width
let topH = (side - gap) * rowSplit, bottomH = side - gap - topH
let topY = margin + bottomH + gap
func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
let topLeftW = (side - gap) * topSplit, bottomLeftW = (side - gap) * bottomSplit
let tiles = [
    tile(margin, topY, topLeftW, topH),
    tile(margin + topLeftW + gap, topY, side - gap - topLeftW, topH),
    tile(margin, margin, bottomLeftW, bottomH),
    tile(margin + bottomLeftW + gap, margin, side - gap - bottomLeftW, bottomH),
]
let alphas: [CGFloat] = [0.92, 0.62, 0.70, 0.88]
for (rect, alpha) in zip(tiles, alphas) {
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(30, 0, 50, 0.30))
    cg.addPath(CGPath(roundedRect: rect, cornerWidth: 56, cornerHeight: 56, transform: nil))
    cg.setFillColor(color(255, 255, 255, alpha))
    cg.fillPath()
    cg.restoreGState()
}

// The "live" mark on the large top-right tile: a solid dot inside two rings.
let mark = tiles[1]
let centre = CGPoint(x: mark.midX, y: mark.midY)
let ink = color(176, 30, 120)
cg.setFillColor(ink)
cg.fillEllipse(in: CGRect(x: centre.x - 34, y: centre.y - 34, width: 68, height: 68))
cg.setStrokeColor(ink)
cg.setLineWidth(20)
cg.strokeEllipse(in: CGRect(x: centre.x - 76, y: centre.y - 76, width: 152, height: 152))
cg.setLineWidth(14)
cg.setLineDash(phase: 0, lengths: [20, 18])
cg.strokeEllipse(in: CGRect(x: centre.x - 114, y: centre.y - 114, width: 228, height: 228))

let image = cg.makeImage()!
guard let dest = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { fputs("couldn't write \(output.path)\n", stderr); exit(1) }
