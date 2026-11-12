import AVFoundation
import CoreImage
import UIKit

/// The Recap Reel's timeline, in frames at 30 fps: a "2026" card that tears away to January, each month full screen
/// (the next tearing in under it), the moving collage, and an end card.
enum Reel {
    static let intro = 24, month = 24, tear = 8, collage = 60, end = 30

    static func frameCount(months n: Int) -> Int { intro + n * month + collage + end }
    /// The frame month `k` starts at (it shows under the page before it from `tear` frames earlier).
    static func monthStart(_ k: Int) -> Int { intro + k * month }
}

/// The Recap Reel: a silent 9:16 video at `quality` of `items` (up to 12, one per month in order): an intro card with the
/// year rolling in, each month full screen for 0.8 s (its photo, or its clip's trimmed span, slowly pushed in, its
/// month's name coming on, a row of 12 dots), page tears between them, then the collage (`layout`, `style`, `overlays`)
/// with its choreography for 2 s and an end card. Clips are decoded one at a time into frames on disk, as the collage
/// exporter does, so memory stays flat.
func exportRecapReel(items: [CollageItem], design: Recap.Design, year: Int, layout: CollageLayout, style: CollageStyle, overlays: [Overlay],
                     quality: ExportQuality, progress: @escaping (Double, String) -> Void = { _, _ in }) async throws -> URL {
    let canvas = quality.canvas(.story), rect = CGRect(origin: .zero, size: canvas), n = min(items.count, 12)
    let fm = FileManager.default, id = UUID().uuidString
    let dir = fm.temporaryDirectory.appendingPathComponent("\(id)-reel")
    runningExports.withLock { _ = $0.insert(dir.lastPathComponent) } // owned, so the collage export below doesn't sweep it
    defer { runningExports.withLock { _ = $0.remove(dir.lastPathComponent) } }
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }

    // Each month's picture, full screen: a still once, a clip's frames to disk.
    var stills: [CIImage?] = Array(repeating: nil, count: n)
    for k in 0..<n {
        progress(0.4 * Double(k) / Double(n), "Preparing \(Recap.months[k])")
        let item = items[k]
        if let url = item.still {
            let placed = fillFrame(media: item.turned(item.stillSize), cell: rect, zoom: item.zoom, offset: item.offset)
            guard let image = CollageItem.decode(url, maxPixel: min(max(placed.width, placed.height), max(item.stillSize.width, item.stillSize.height)))
            else { throw CollageError("Item \(k + 1) couldn't be decoded.") }
            stills[k] = cellLook(CIImage(cgImage: image), item, cell: rect)
        } else if let url = item.video {
            try await cellFrames(url, item: item, index: k, cell: rect, frames: 0..<Reel.month, to: dir) { _ in }
        }
    }
    // The collage's own first 2 s, choreography and all.
    progress(0.4, "Composing the collage")
    let live = try await exportLivePhoto(items: items, layout: layout, canvas: canvas, style: style, length: 3, overlays: overlays) { p, _ in
        progress(0.4 + 0.3 * p, "Composing the collage")
    }
    defer { try? fm.removeItem(at: live.photo); try? fm.removeItem(at: live.video) }
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: live.video))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero

    let backdrop = Backdrop(top: cgColor(hex: design.background[0]), bottom: design.background.count > 1 ? cgColor(hex: design.background[1]) : nil)
        .image(height: canvas.height).cropped(to: rect)
    func card(_ time: Double?) -> CIImage { // the year in the design's title style
        var title = design.titleOverlay(String(year), center: CGPoint(x: 0.5, y: 0.5), size: 0.3)
        title.animation = time == nil ? .none : .roll
        return overlayImage([title], size: canvas, time: time).map { CIImage(cgImage: $0).composited(over: backdrop) } ?? backdrop
    }
    let endCard = card(nil)
    func ui(_ cg: CGImage?) -> CIImage? { cg.map { CIImage(cgImage: $0) } }
    /// Month k at its frame j: the picture pushed in, its name coming on, the dots.
    func monthFrame(_ k: Int, _ j: Int) throws -> CIImage {
        guard var picture = stills[k] ?? CIImage(contentsOf: dir.appendingPathComponent("\(k)-\(min(j, Reel.month - 1)).jpg")) else {
            throw CollageError("Month \(k + 1) has no picture.")
        }
        let push = 1 + 0.08 * CGFloat(j) / CGFloat(Reel.month)
        picture = picture.transformed(by: about(CGPoint(x: rect.midX, y: rect.midY), CGAffineTransform(scaleX: push, y: push))).cropped(to: rect)
        let c = design.caption(k)
        let name = Overlay(kind: .text, text: Recap.months[k], font: c.font ?? .classic, color: c.hex, background: c.look,
                           center: CGPoint(x: 0.5, y: 0.82), size: 0.14, animation: .slideUp)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let chrome = UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            if let text = overlayImage([name], size: canvas, time: Double(j) / 30) { UIImage(cgImage: text).draw(in: rect) }
            let r = 0.011 * canvas.width, gap = 0.035 * canvas.width, x0 = canvas.width / 2 - gap * 5.5
            for d in 0..<12 {
                UIColor.white.withAlphaComponent(d <= k ? 0.95 : 0.35).setFill()
                UIBezierPath(ovalIn: CGRect(x: x0 + CGFloat(d) * gap - r, y: 0.93 * canvas.height - r, width: 2 * r, height: 2 * r)).fill()
            }
        }.cgImage
        return ui(chrome).map { $0.composited(over: picture) } ?? picture
    }
    let pageMask = maskImage(tornPage(rect.insetBy(dx: 0, dy: 0.004 * canvas.height).offsetBy(dx: 0, dy: 0.004 * canvas.height)), rect: rect).map { CIImage(cgImage: $0) }
    /// `page` tearing away at q (0...1): lifted at its torn top edge, curling, turning and flying off up and right,
    /// over a soft shadow, as the collage's calendar pages do.
    func torn(_ page: CIImage, _ q: CGFloat) -> CIImage {
        var page = page
        if let pageMask { page = page.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: pageMask]) }
        let top = CGPoint(x: rect.midX, y: rect.maxY) // Core Image is y-up: the top edge's middle
        let move = about(top, CGAffineTransform(scaleX: 1, y: 1 - 0.25 * bump(q)).concatenating(CGAffineTransform(rotationAngle: -0.45 * q)))
            .concatenating(CGAffineTransform(translationX: q * 0.9 * canvas.width, y: q * 0.2 * canvas.height))
        let shadow = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0.35 * (1 - q))).cropped(to: rect)
            .transformed(by: move.concatenating(CGAffineTransform(translationX: 0.02 * canvas.width, y: -0.02 * canvas.width)))
            .applyingGaussianBlur(sigma: 0.02 * canvas.width)
        return page.transformed(by: move).composited(over: shadow)
    }

    /// Output frame `i`.
    func frame(_ i: Int) throws -> CIImage {
        let collageStart = Reel.monthStart(n)
        if i < Reel.intro { // the card, tearing to January for its last frames
            let c = card(Double(i) / 30), q = CGFloat(i - (Reel.intro - Reel.tear)) / CGFloat(Reel.tear)
            return q < 0 ? c : torn(c, q).composited(over: try monthFrame(0, 0)).cropped(to: rect)
        }
        if i < collageStart {
            let k = (i - Reel.intro) / Reel.month, j = (i - Reel.intro) % Reel.month, q = CGFloat(j - (Reel.month - Reel.tear)) / CGFloat(Reel.tear)
            let current = try monthFrame(k, j)
            guard q >= 0 else { return current }
            let next = k + 1 < n ? try monthFrame(k + 1, 0) : ui(try generator.copyCGImage(at: .zero, actualTime: nil)) ?? backdrop
            return torn(current, q).composited(over: next).cropped(to: rect)
        }
        if i < collageStart + Reel.collage {
            return ui(try generator.copyCGImage(at: CMTime(value: CMTimeValue(i - collageStart), timescale: 30), actualTime: nil)) ?? backdrop
        }
        return endCard
    }

    let url = fm.temporaryDirectory.appendingPathComponent("\(id)-reel.mov")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: canvas.width > 1080 ? AVVideoCodecType.hevc : .h264, AVVideoWidthKey: Int(canvas.width), AVVideoHeightKey: Int(canvas.height),
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(canvas.width), kCVPixelBufferHeightKey as String: Int(canvas.height),
    ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? CollageError("Couldn't start writing the reel.") }
    let count = Reel.frameCount(months: n), sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    do {
        writer.startSession(atSourceTime: .zero)
        for i in 0..<count {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? CollageError("The video writer stopped.") }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            try autoreleasepool {
                var buffer: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
                else { throw writer.error ?? CollageError("Couldn't allocate a frame.") }
                ciContext.render(try frame(i), to: buffer, bounds: rect, colorSpace: sRGB)
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)) else {
                    throw writer.error ?? CollageError("Couldn't write a frame.")
                }
            }
            progress(0.7 + 0.3 * Double(i + 1) / Double(count), "Composing the reel")
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(count), timescale: 30))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CollageError("Couldn't finish the reel.") }
    } catch {
        if writer.status == .writing { writer.cancelWriting() }
        try? fm.removeItem(at: url)
        throw error
    }
    return url
}
