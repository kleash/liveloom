// Puts marketing images side by side, each <height> px tall, for docs/assets/hero.png.
//   swift scripts/make-hero.swift <out.png> <height> <image>...
import AppKit

let a = CommandLine.arguments
guard a.count > 3, let H = Int(a[2]) else { print("usage: make-hero.swift <out.png> <height> <image>..."); exit(1) }
let images = a.dropFirst(3).map { NSImage(contentsOfFile: $0)!.cgImage(forProposedRect: nil, context: nil, hints: nil)! }
let widths = images.map { Int((Double($0.width) * Double(H) / Double($0.height)).rounded()) }, gap = H / 40
let W = widths.reduce(0, +) + gap * (images.count - 1)
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)! // transparent gaps
ctx.interpolationQuality = .high
var x = 0
for (img, w) in zip(images, widths) {
    let r = CGRect(x: x, y: 0, width: w, height: H)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: CGFloat(w) * 0.06, cornerHeight: CGFloat(w) * 0.06, transform: nil)); ctx.clip()
    ctx.draw(img, in: r)
    ctx.restoreGState()
    x += w + gap
}
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[1]) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
guard CGImageDestinationFinalize(dest) else { print("can't write \(a[1])"); exit(1) }
print("\(W)x\(H) -> \(a[1])")
