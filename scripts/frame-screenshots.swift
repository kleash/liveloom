// Composes the App Store marketing images: a headline on the app's gradient with the raw screenshot in a plain
// rounded bezel below it. Raw PNGs come from LiveloomUITests/ScreenshotUITests.swift (see appstore/screenshots.md).
//   swift scripts/frame-screenshots.swift <raw-dir> <out-dir> <width> <height>
import AppKit

// (raw screenshot, output name, headline, sub-caption). "recap-tearing" is the best mid-tear frame, copied by hand from
// the test's recap-tearing-N.png (the tear's timing differs per device).
let shots: [(String, String, String, String?)] = [
    ("collage", "01-collage", "Live Photo collages\nthat move", nil),
    ("result", "02-saved-live-photo", "Saved as a real\nLive Photo", "or as a video or photo"),
    ("layout", "03-templates", "Hearts, film strips\n& scrapbook", nil),
    ("text", "04-text", "Text, emoji &\nanimated stickers", nil),
    ("trim", "05-trim", "Trim, crop and filter\nevery clip", nil),
    ("recap-tearoff", "06-recap", "Your 2026 Recap,\nmonth by month", nil),
    ("recap-tearing", "07-recap-tear-off", "Watch every month\ntear off", nil),
    ("recap-designs", "08-recap-designs", "Photo dump, film reel\nor tear-off", nil),
]

let args = CommandLine.arguments
guard args.count == 5, let W = Int(args[3]), let H = Int(args[4]) else {
    print("usage: frame-screenshots.swift <raw-dir> <out-dir> <width> <height>"); exit(1)
}
let rawDir = URL(fileURLWithPath: args[1]), outDir = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let w = CGFloat(W), h = CGFloat(H)
// The app's brand colours (Style.swift): indigo, magenta, orange.
let brand = [CGColor(red: 0.36, green: 0.27, blue: 0.95, alpha: 1), CGColor(red: 0.93, green: 0.18, blue: 0.56, alpha: 1),
             CGColor(red: 1.0, green: 0.55, blue: 0.2, alpha: 1)]

func draw(_ text: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, top: CGFloat) -> CGFloat {
    let para = NSMutableParagraphStyle()
    para.alignment = .center
    para.lineBreakMode = .byWordWrapping
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                .foregroundColor: NSColor(white: 1, alpha: alpha), .paragraphStyle: para]
    let s = NSAttributedString(string: text, attributes: attrs), width = w * 0.86
    let r = s.boundingRect(with: NSSize(width: width, height: h), options: [.usesLineFragmentOrigin])
    s.draw(with: NSRect(x: (w - width) / 2, y: h - top - ceil(r.height), width: width, height: ceil(r.height)), options: [.usesLineFragmentOrigin])
    return ceil(r.height)
}

for (raw, name, headline, sub) in shots {
    guard let shot = NSImage(contentsOf: rawDir.appendingPathComponent(raw + ".png"))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { print("missing \(raw).png"); exit(1) }
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: brand as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    // Headline (2 lines at most at this size), then the optional sub-caption.
    let fontSize = min(w * 0.075, h * 0.045)
    var top = h * 0.045
    top += draw(headline, size: fontSize, weight: .heavy, alpha: 1, top: top)
    if let sub { top += fontSize * 0.2 + draw(sub, size: fontSize * 0.5, weight: .semibold, alpha: 0.9, top: top + fontSize * 0.2) }
    top += h * 0.03

    // The screenshot in a rounded bezel, as large as fits below the text.
    let bezel = w * 0.022, bottom = h * 0.035
    let maxH = h - top - bottom - 2 * bezel, maxW = w * 0.88 - 2 * bezel
    let scale = min(maxH / CGFloat(shot.height), maxW / CGFloat(shot.width))
    let sw = CGFloat(shot.width) * scale, sh = CGFloat(shot.height) * scale
    let screen = CGRect(x: (w - sw) / 2, y: bottom + bezel, width: sw, height: sh)
    let radius = min(sw, sh) * (sw / sh < 0.72 ? 0.11 : 0.045) // phone (iPhone Duo's cover screen too) vs. tablet corners
    let body = CGPath(roundedRect: screen.insetBy(dx: -bezel, dy: -bezel), cornerWidth: radius + bezel, cornerHeight: radius + bezel, transform: nil)
    ctx.setShadow(offset: CGSize(width: 0, height: -bezel), blur: bezel * 3, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(body); ctx.setFillColor(CGColor(gray: 0.07, alpha: 1)); ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.addPath(body); ctx.setStrokeColor(CGColor(gray: 0.35, alpha: 1)); ctx.setLineWidth(max(2, bezel * 0.12)); ctx.strokePath()
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: screen, cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.clip()
    ctx.interpolationQuality = .high
    ctx.draw(shot, in: screen)
    ctx.restoreGState()

    let out = outDir.appendingPathComponent(name + ".png")
    let dest = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { print("can't write \(out.path)"); exit(1) }
    print(out.path)
}
