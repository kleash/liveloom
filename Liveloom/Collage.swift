import AVFoundation
import CoreImage
import ImageIO
import os
import Photos
import UIKit
import UniformTypeIdentifiers

struct CollageError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

let ciContext = CIContext()

/// Spacing and corner radius are in points at a 390-pt-wide canvas and scale with the canvas width.
struct CollageStyle {
    var spacing: CGFloat = 2
    var cornerRadius: CGFloat = 0
    var background: CGColor = UIColor.black.cgColor
    var titleSpace = TitleSpace.none // a free template carries its own (it is generated inside it)
    var titleSpaceSize = TitleSpace.defaultSize // each band's height, a fraction of the canvas height
    var mark = false // the optional "liveloom" wordmark in the bottom-right corner; off unless the user turns it on
    var start = Start.together // the exports only: the preview always plays every cell together
    var motion: Motion? // the whole collage's choreography (picked in Style, or a Recap design's); nil is still
    var motionDuration = settleTime // seconds the entrance takes, 0.5...4
    var motionSpeed = MotionSpeed.normal // of the idle loop after it
    var motionDelay = 0.0 // seconds before the first cell moves, 0...1
    /// Together: every clip plays from the first frame. One by one: each holds its first frame until its turn (startDelay).
    enum Start: String, CaseIterable, Codable { case together = "Together", oneByOne = "One by one" }
    func gap(_ canvasWidth: CGFloat) -> CGFloat { spacing * canvasWidth / 390 }
    func radius(_ canvasWidth: CGFloat) -> CGFloat { cornerRadius * canvasWidth / 390 }
}

/// Built-in looks offered in the editor (Core Image names).
let photoEffects = ["CIPhotoEffectMono", "CIPhotoEffectNoir", "CIPhotoEffectChrome", "CIPhotoEffectFade", "CIPhotoEffectInstant", "CIPhotoEffectTransfer"]

/// One picked item: a still image or a video file (a Live Photo is its paired video), plus its crop and trim.
struct CollageItem {
    let id = UUID() // follows the item through swaps and Auto-arrange, so the preview can animate it
    var still: URL? // image file; decoded through ImageIO only at the size a view or the export needs
    var stillSize: CGSize = .zero // oriented pixel size
    var video: URL?
    var isLivePhoto = false
    var duration: Double = 0
    var thumb: UIImage
    var zoom: CGFloat = 1
    var offset: CGPoint = .zero // -1...1 per axis, see fillFrame
    var trimStart: Double = 0
    var trimEnd: Double = 0
    var filter: String? // one of photoEffects
    var brightness: Double = 0, contrast: Double = 1, saturation: Double = 1
    var quarterTurns = 0 // clockwise
    var flipped = false
    var preview: UIImage? // thumb through cellLook when edited, for the preview and editor
    var caption = Caption()

    var shown: UIImage { preview ?? thumb }
    var isEdited: Bool { quarterTurns % 4 != 0 || flipped || filter != nil || brightness != 0 || contrast != 1 || saturation != 1 }

    /// `size` after the rotate step.
    func turned(_ size: CGSize) -> CGSize { quarterTurns % 2 == 0 ? size : CGSize(width: size.height, height: size.width) }

    mutating func refreshPreview() { preview = lookPreview() }

    /// `thumb` through cellLook when edited, else nil. Waits for the GPU, so keep it off the main thread where it repeats.
    func lookPreview() -> UIImage? {
        guard isEdited, let cg = thumb.cgImage else { return nil }
        let image = cellLook(CIImage(cgImage: cg), self)
        return ciContext.createCGImage(image, from: image.extent).map { UIImage(cgImage: $0) }
    }

    init(still url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
              let thumb = Self.decode(url, maxPixel: 1000)
        else { throw CollageError("That image couldn't be read.") }
        let rotated = ((props[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5 // EXIF 5...8 swap width and height
        still = url
        stillSize = rotated ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
        self.thumb = UIImage(cgImage: thumb)
    }

    /// Oriented image no larger than `maxPixel` on its long side, decoded without the full-size bitmap.
    static func decode(_ url: URL, maxPixel: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixel.rounded(.up))), kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    /// `length` is the collage length; the default span is the first `length` seconds.
    init(video url: URL, length: Double = 3) async throws {
        let asset = AVURLAsset(url: url)
        duration = try await asset.load(.duration).seconds
        guard duration > 0 else { throw CollageError("The video is empty.") }
        video = url
        thumb = try await Self.frame(of: url, at: 0)
        trimEnd = min(length, duration)
    }

    static func frame(of url: URL, at seconds: Double) async throws -> UIImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1000, height: 1000)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        return UIImage(cgImage: try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

    /// Keeps the trimmed span within 0.5 s...`maxSpan` (the collage length) by moving the end if needed.
    mutating func setTrimStart(_ s: Double, maxSpan: Double = 3) {
        trimStart = min(max(s, 0), max(duration - 0.5, 0))
        trimEnd = min(max(trimEnd, trimStart + 0.5), trimStart + maxSpan, duration)
    }

    mutating func setTrimEnd(_ e: Double, maxSpan: Double = 3) {
        trimEnd = min(max(e, min(0.5, duration)), duration)
        trimStart = max(min(trimStart, trimEnd - 0.5), trimEnd - maxSpan, 0)
    }
}

/// A cell's look, shared by the preview, the editor and the export so they can't drift apart: (already oriented)
/// media → rotate/flip → aspect-fill + crop into `cell` (Core Image coordinates; nil keeps the whole image and the
/// preview crops it with the same fillFrame) → filter → colour controls.
func cellLook(_ media: CIImage, _ item: CollageItem, cell: CGRect? = nil) -> CIImage {
    var t = CGAffineTransform(rotationAngle: -CGFloat(item.quarterTurns % 4) * .pi / 2)
    if item.flipped { t = t.concatenating(CGAffineTransform(scaleX: -1, y: 1)) }
    var image = media.transformed(by: t)
    image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
    if let cell {
        // fillFrame is top-left origin; flip it inside the cell.
        let placed = fillFrame(media: image.extent.size, cell: CGRect(origin: .zero, size: cell.size), zoom: item.zoom, offset: item.offset)
        let s = placed.width / image.extent.width
        image = image.transformed(by: CGAffineTransform(scaleX: s, y: s)
            .concatenating(CGAffineTransform(translationX: cell.minX + placed.minX, y: cell.minY + cell.height - placed.maxY))).cropped(to: cell)
    }
    if let filter = item.filter { image = image.applyingFilter(filter) }
    if item.brightness != 0 || item.contrast != 1 || item.saturation != 1 {
        image = image.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: item.brightness, kCIInputContrastKey: item.contrast, kCIInputSaturationKey: item.saturation])
    }
    return image
}

/// Text on one cell, drawn by captionImage for the preview and every export alike.
struct Caption: Codable, Equatable {
    enum Position: String, Codable, CaseIterable {
        case top = "Top", middle = "Middle", bottom = "Bottom"
        var point: CGPoint { CGPoint(x: 0.5, y: self == .top ? 0 : self == .middle ? 0.5 : 1) }
    }
    enum Size: String, Codable, CaseIterable { case small = "S", medium = "M", large = "L" }
    var text = ""
    var position = Position.bottom
    var size = Size.medium
    var look = Overlay.Background.shadow // the overlay text styles; older drafts' "Shadow", "Dark bar" and "Light bar" decode too
    var font: Overlay.Font? // nil (and older drafts): semibold system text
    var color: String? // sRGB hex (the solid box's colour); nil (and older drafts): white, or black on the light box
    var center: CGPoint? // where it was dragged: its centre in the unit cell (top-left origin); nil is `position`'s preset
    var align: Overlay.Align? // nil (and older drafts) is centred
    var onFrame: Bool? // drawn on the cell's whole frame (a print's border, a page's header) rather than its picture; nil is the picture

    /// The centre asked for; the bar is then kept inside the cell's padding, so y 0 hugs the top and 1 the bottom.
    var point: CGPoint { center ?? position.point }

    /// The text colour as drawn (the box's, for a solid box).
    var hex: String { color ?? (look == .light ? "#000000" : "#FFFFFF") }
}

/// Where `caption` lands in a cell of `size` (any unit; everything scales with the cell): its bar (`box`, the text alone
/// without one) and the draw call (styledText, as overlay text). Nil without text or room.
private func captionLayout(_ caption: Caption, size: CGSize) -> (box: CGRect, draw: (CGPoint) -> Void)? {
    let text = caption.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, size.width >= 8, size.height >= 8 else { return nil }
    let base = min(size.width, size.height), points = base * [Caption.Size.small: 0.08, .medium: 0.11, .large: 0.15][caption.size]!
    let font = caption.font.map { textFont($0, size: points) } ?? UIFont.systemFont(ofSize: points, weight: .semibold)
    let pad = base * 0.06, width = size.width - 2 * pad
    guard width - (caption.look.isBox ? 0.7 * points : 0) > points, // room for a word, inside the box's inset
          let t = styledText(text, font: font, hex: caption.hex, style: caption.look, align: caption.align ?? .center, width: width, lines: 2)
    else { return nil }
    let p = caption.point
    let x = min(max(p.x * size.width - t.size.width / 2, pad), size.width - pad - t.size.width)
    let y = max(min(p.y * size.height - t.size.height / 2, size.height - pad - t.size.height), pad)
    return (CGRect(origin: CGPoint(x: x, y: y), size: t.size), t.draw)
}

/// The caption's centre after a drag of `t` points in a cell of `size` that began with its bar at `box`: in the unit
/// cell, clamped to it (the drawing then keeps the bar inside the padding).
func draggedCaption(from box: CGRect, by t: CGSize, in size: CGSize) -> CGPoint {
    CGPoint(x: min(max((box.midX + t.width) / size.width, 0), 1), y: min(max((box.midY + t.height) / size.height, 0), 1))
}

/// The caption's bar in a cell of `size` (top-left origin): where a tap or drag picks it up in the preview.
func captionBox(_ caption: Caption, size: CGSize) -> CGRect? { captionLayout(caption, size: size)?.box }

/// `caption` of a cell whose caption sits in `area` (canvas coordinates, top-left origin) on a `canvas`, raised just
/// clear of the corner mark when `mark` is on and the two would touch; the preview and the exports both draw this.
func clearOfMark(_ caption: Caption, area: CGRect, canvas: CGSize, mark: Bool) -> Caption {
    guard mark, area.height > 0, let box = captionBox(caption, size: area.size) else { return caption }
    let m = liveloomMark(canvas: canvas), s = overlaySize(m, width: canvas.width)
    let markRect = CGRect(x: m.center.x * canvas.width - s.width / 2, y: m.center.y * canvas.height - s.height / 2, width: s.width, height: s.height)
    let gap = s.height * 0.4
    guard box.offsetBy(dx: area.minX, dy: area.minY).intersects(markRect.insetBy(dx: -gap, dy: -gap)) else { return caption }
    var c = caption
    c.center = CGPoint(x: caption.point.x, y: (markRect.minY - gap - box.height / 2 - area.minY) / area.height)
    return c
}

/// `caption` drawn for a cell of `size` pixels, transparent around it; nil without text. Font, padding and bar all scale
/// with the cell, so the preview (screen pixels) and the export (output pixels) match. At most 2 lines, then "…".
func captionImage(_ caption: Caption, size: CGSize) -> CGImage? {
    guard let (box, draw) = captionLayout(caption, size: size) else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(box.origin) }.cgImage
}

/// Renders the collage into a Live Photo pair: a 30 fps .mov (H.264, or HEVC above 1080 px wide) and a JPEG key photo
/// of its middle frame, linked by a shared content identifier. `rects` are unit-square cells (see Layout.rects), one per item.
/// The collage lasts min(`length`, longest clip span); shorter clips loop from their trim start, stills hold (2 s if all stills).
/// `progress` gets the fraction done and the stage running ("Preparing clip 2 of 6", "Composing frames").
func exportLivePhoto(items: [CollageItem], rects: [CGRect], canvas: CGSize, style: CollageStyle = CollageStyle(), length: Double = 3,
                     overlays: [Overlay] = [], progress: @escaping (Double, String) -> Void = { _, _ in }) async throws -> (photo: URL, video: URL) {
    try await exportLivePhoto(items: items, layout: .grid(rects), canvas: canvas, style: style, length: length, overlays: overlays, progress: progress)
}

/// As above, for a grid or a free template (see placedCells).
func exportLivePhoto(items: [CollageItem], layout: CollageLayout, canvas: CGSize, style: CollageStyle = CollageStyle(), length: Double = 3,
                     overlays: [Overlay] = [], progress: @escaping (Double, String) -> Void = { _, _ in }) async throws -> (photo: URL, video: URL) {
    let out = try await renderCollage(items: items, layout: layout, canvas: canvas, style: style, length: length, overlays: overlays, keyOnly: false, progress: progress)
    return (out.photo, out.video!)
}

/// The Live Photo's key photo alone (the frame it shows when not playing) as a plain JPEG still, decoding only that frame of each clip.
func exportPhoto(items: [CollageItem], rects: [CGRect], canvas: CGSize, style: CollageStyle = CollageStyle(), length: Double = 3,
                 overlays: [Overlay] = [], progress: @escaping (Double, String) -> Void = { _, _ in }) async throws -> URL {
    try await exportPhoto(items: items, layout: .grid(rects), canvas: canvas, style: style, length: length, overlays: overlays, progress: progress)
}

func exportPhoto(items: [CollageItem], layout: CollageLayout, canvas: CGSize, style: CollageStyle = CollageStyle(), length: Double = 3,
                 overlays: [Overlay] = [], progress: @escaping (Double, String) -> Void = { _, _ in }) async throws -> URL {
    try await renderCollage(items: items, layout: layout, canvas: canvas, style: style, length: length, overlays: overlays, keyOnly: true, progress: progress).photo
}

/// The intermediates folders of the exports (and Recap Reels) running in this process.
let runningExports = OSAllocatedUnfairLock(initialState: Set<String>())

/// Deletes `<id>-frames` and `<id>-reel` folders in the temporary directory that no running export owns: left by an export
/// or a Recap Reel that was killed (app quit or crashed) before its own cleanup ran. Called at launch and at the start of every export.
func removeStaleExportFrames() {
    let fm = FileManager.default, running = runningExports.withLock { $0 }
    for url in (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
    where (url.lastPathComponent.hasSuffix("-frames") || url.lastPathComponent.hasSuffix("-reel")) && !running.contains(url.lastPathComponent) {
        try? fm.removeItem(at: url)
    }
}

private func renderCollage(items: [CollageItem], layout: CollageLayout, canvas: CGSize, style: CollageStyle, length: Double, overlays: [Overlay], keyOnly: Bool,
                           progress: @escaping (Double, String) -> Void) async throws -> (photo: URL, video: URL?) {
    let placed = placedCells(layout, in: canvas, style: style) // the same description the preview draws
    precondition(items.count == placed.count)
    let overlays = overlays + (style.mark ? [liveloomMark(canvas: canvas)] : []) // over everything, drawn like any text
    let id = UUID().uuidString
    let videoURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).mov")
    let photoURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).jpg")
    let canvasRect = CGRect(origin: .zero, size: canvas)
    let ci = { (r: CGRect) in CGRect(x: r.minX, y: canvas.height - r.maxY, width: r.width, height: r.height) } // Core Image is bottom-left
    var cells = [CGRect](repeating: .zero, count: items.count) // each item's picture area
    var areas = cells // where each item's caption is drawn, top-left origin
    var placedFrames = cells // each item's whole frame, top-left origin
    for p in placed { cells[p.item] = ci(p.photo); areas[p.item] = p.captionArea(items[p.item].caption); placedFrames[p.item] = p.frame }

    let duration = collageDuration(items, length: length, style: style)
    let frameCount = max(1, Int((duration * 30).rounded()))
    let keyIndex = Int((coverTime(duration, style: style) * 30).rounded())
    let delays = items.indices.map { style.start == .oneByOne ? startDelay($0, count: items.count, keyIndex: keyIndex) : 0 }
    /// The frame of item `k`'s clip (of `count` on disk) at output frame `i`: its first until its turn, then looping.
    func clipFrame(_ k: Int, _ i: Int, _ count: Int) -> Int { i < delays[k] ? 0 : (i - delays[k]) % count }

    // Every cell is rendered through cellLook up front: stills once, clips one at a time into cell-sized JPEG files on
    // disk, so only one decoder (and its 4K buffers) is ever alive and memory doesn't grow with the collage length.
    // shortcut: intermediates are per-frame JPEGs (measured 660 MB for 12 clips x 10 s x 4K, so about 2 GB at 30 s); write one small movie per clip if disk use matters.
    let framesDir = FileManager.default.temporaryDirectory.appendingPathComponent("\(id)-frames")
    runningExports.withLock { _ = $0.insert(framesDir.lastPathComponent) } // owned before the sweep, so it is never swept
    defer { runningExports.withLock { _ = $0.remove(framesDir.lastPathComponent) } }
    removeStaleExportFrames()
    try FileManager.default.createDirectory(at: framesDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: framesDir) } // also on failure and cancel
    // Frames on disk per clip; output frame i uses frame i % count, so a shorter clip loops.
    let clipFrames: [Int?] = items.map { item in
        item.video == nil ? nil : min(frameCount, max(1, Int(((item.trimEnd - item.trimStart) * 30).rounded())))
    }
    // Progress is split by estimated work: a decoded clip frame costs about a tenth of an HD output frame, and an output
    // frame scales with the canvas pixels.
    // shortcut: weights measured on the simulator (software HEVC); recalibrate from device timings if the bar visibly jumps.
    // keyOnly decodes just the key index's frame of each clip and composes one frame.
    let decodeWork = Double(keyOnly ? clipFrames.compactMap { $0 }.count : clipFrames.compactMap { $0 }.reduce(0, +))
    let composeWork = Double(keyOnly ? 1 : frameCount) * 10 * canvas.width * canvas.height / (1080 * 1920)
    let clipShare = decodeWork / (decodeWork + composeWork)
    var done = 0.0, clip = 0
    let clipCount = clipFrames.compactMap { $0 }.count
    var stills: [CIImage?] = Array(repeating: nil, count: items.count)
    for (k, item) in items.enumerated() {
        let doneSoFar = clipShare * done / max(decodeWork, 1) // decodeWork is 0 (and clipShare 0) only without clips
        if let url = item.still {
            progress(doneSoFar, "Preparing photos")
            let placed = fillFrame(media: item.turned(item.stillSize), cell: cells[k], zoom: item.zoom, offset: item.offset)
            guard let image = CollageItem.decode(url, maxPixel: min(max(placed.width, placed.height), max(item.stillSize.width, item.stillSize.height)))
            else { throw CollageError("Item \(k + 1) couldn't be decoded.") }
            stills[k] = cellLook(CIImage(cgImage: image), item, cell: cells[k])
        } else if let url = item.video, let count = clipFrames[k] {
            clip += 1
            let stage = "Preparing clip \(clip) of \(clipCount)"
            progress(doneSoFar, stage)
            let from = keyOnly ? clipFrame(k, keyIndex, count) : 0, work = Double(keyOnly ? 1 : count)
            try await cellFrames(url, item: item, index: k, cell: cells[k], frames: from..<(keyOnly ? from + 1 : count), to: framesDir) { f in
                progress(clipShare * (done + f * work) / decodeWork, stage)
            }
            done += work
        }
    }
    let frameFile = { (k: Int, i: Int) in framesDir.appendingPathComponent("\(k)-\(i).jpg") }
    let shown = items.indices.map { clearOfMark(items[$0].caption, area: areas[$0], canvas: canvas, mark: style.mark) }
    let captionBoxes = items.indices.map { captionBox(shown[$0], size: areas[$0].size) } // in its area, top-left origin
    let captions: [CIImage?] = items.indices.map { k in // drawn at its area's size, placed on it
        let area = ci(areas[k])
        return captionImage(shown[k],
                            size: CGSize(width: area.width.rounded(), height: area.height.rounded())).map {
            CIImage(cgImage: $0).transformed(by: CGAffineTransform(translationX: area.minX, y: area.minY))
        }
    }
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let backdrop: Backdrop = if case .free(let t) = layout { t.backdrop } else { Backdrop(top: style.background) }
    let background = backdrop.image(height: canvas.height).cropped(to: canvasRect)
    let overlayLayer = overlayImage(overlays, size: canvas).map { CIImage(cgImage: $0) } // the same drawing the preview shows
    // Masks and decorations are drawn once, at the cell's size, and reused by every frame.
    let looks = placed.map { p in
        let m = decorationMargin(p.frame.size), at = ci(p.frame).insetBy(dx: -m, dy: -m).origin
        let decoration = { (over: Bool) in
            decorationImage(p.decoration, size: p.frame.size, over: over, scale: 1, index: calendarMonth(cell: p.item, caption: items[p.item].caption)).map { CIImage(cgImage: $0).transformed(by: CGAffineTransform(translationX: at.x, y: at.y)) }
        }
        let mask = p.mask.flatMap { path in
            let r = path.boundingBoxOfPath.integral
            return maskImage(path, rect: r).map { CIImage(cgImage: $0).transformed(by: CGAffineTransform(translationX: r.minX, y: canvas.height - r.maxY)) }
        }
        let c = CGPoint(x: p.frame.midX, y: canvas.height - p.frame.midY) // clockwise on screen is negative in y-up space
        let turn = p.rotation == 0 ? nil : CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(rotationAngle: -p.rotation))
            .concatenating(CGAffineTransform(translationX: c.x, y: c.y))
        return (k: p.item, mask: mask, under: decoration(false), over: decoration(true), turn: turn, onFrame: items[p.item].caption.onFrame == true)
    }
    let animatedUntil = overlays.map(\.animationLength).max() ?? 0
    let unitFrames = motionFrames(placed, count: items.count, canvas: canvas), cover = style.motionTime(Double(keyIndex) / 30)
    /// Frame `i` on the choreography's clock (with no motion, just seconds), so overlay entrances fit its Duration too.
    func clock(_ i: Int) -> Double { style.motion == nil ? Double(i) / 30 : style.motionTime(Double(i) / 30) }
    /// Overlays for frame `i` in their poses; the key photo (and so the photo export) always shows them finished.
    func overlaysAt(_ i: Int, _ poses: [Pose]) -> CIImage? {
        guard clock(i) < animatedUntil || !poses.allSatisfy(\.isRest), i != keyIndex else { return overlayLayer }
        return overlayImage(overlays, size: canvas, time: clock(i), poses: poses).map { CIImage(cgImage: $0) }
    }
    /// The choreography's own layer at frame `i`, under or over the cells; nil when it draws nothing.
    func motionLayer(_ i: Int, over: Bool) -> CIImage? {
        let t = clock(i)
        guard hasMotionLayer(style.motion, over: over, t: t, cover: cover) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image {
            drawMotionLayer(style.motion, over: over, cells: unitFrames, t: t, cover: cover, size: canvas, in: $0.cgContext)
        }
            .cgImage.map { CIImage(cgImage: $0) }
    }
    /// `image` with its alpha scaled by `a`.
    func faded(_ image: CIImage, _ a: CGFloat) -> CIImage {
        a >= 1 ? image : image.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)])
    }
    /// Output frame `i`: every cell, in its pose, over the background, then the overlays.
    func compose(_ i: Int) throws -> CIImage {
        let pose = poses(style.motion, cells: unitFrames, overlays: overlays, t: clock(i), cover: cover)
        var image = background
        if let under = motionLayer(i, over: false) { image = under.composited(over: image) }
        for look in looks.enumerated().sorted(by: { (pose.cells[$0.element.k].z, $0.offset) < (pose.cells[$1.element.k].z, $1.offset) }).map(\.element) {
            let k = look.k, clip = cells[k], p = pose.cells[k]
            // A clip frame was encoded from clip.integral's origin (see cellFrames).
            guard var content = stills[k] ?? clipFrames[k].flatMap({ CIImage(contentsOf: frameFile(k, clipFrame(k, i, $0))) })?
                .transformed(by: CGAffineTransform(translationX: clip.integral.minX, y: clip.integral.minY)).cropped(to: clip)
            else { throw CollageError("Item \(k + 1) has no picture.") }
            if p.zoom != 1 { content = content.transformed(by: about(CGPoint(x: clip.midX, y: clip.midY), CGAffineTransform(scaleX: p.zoom, y: p.zoom))).cropped(to: clip) }
            content = faded(content, p.contentOpacity)
            var caption = captions[k]
            if p.reveal < 1, let c = caption, let box = captionBoxes[k] { // typed on: the box shown up to `reveal` of its width
                let area = ci(areas[k])
                caption = c.cropped(to: CGRect(x: area.minX, y: area.minY, width: box.minX + p.reveal * box.width, height: area.height))
            }
            // shortcut: captions are clipped by the cell's shape, so a bottom caption in a heart loses its ends; inset them per shape if that's seen.
            if let caption, !look.onFrame { content = caption.composited(over: content).cropped(to: clip) }
            if let mask = look.mask {
                content = content.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: mask])
            }
            if let under = look.under { content = content.composited(over: under) }
            if let over = look.over { content = over.composited(over: content) }
            if let caption, look.onFrame { content = caption.composited(over: content) }
            if let turn = look.turn { content = content.transformed(by: turn) }
            if !p.isRest { // as PlacedCellView: scaled, then turned about the frame's centre, then moved (Core Image is y-up)
                let f = ci(placedFrames[k])
                content = faded(content.transformed(by: about(CGPoint(x: f.midX, y: f.midY), CGAffineTransform(scaleX: p.scaleX, y: p.scaleY)
                    .concatenating(CGAffineTransform(rotationAngle: -p.rotation)))
                    .concatenating(CGAffineTransform(translationX: p.dx * canvas.width, y: -p.dy * canvas.height))), p.opacity)
            }
            image = content.composited(over: image)
        }
        if let over = motionLayer(i, over: true) { image = over.composited(over: image) }
        return overlaysAt(i, pose.overlays).map { $0.composited(over: image).cropped(to: canvasRect) } ?? image.cropped(to: canvasRect)
    }
    /// The key photo JPEG; for a Live Photo, MakerApple tag 17 carries the content identifier, which pairs it with the video.
    func writePhoto(_ image: CGImage?, live: Bool) throws {
        guard let image, let dest = CGImageDestinationCreateWithURL(photoURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw CollageError("Couldn't create the key photo.") }
        var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.92]
        if live { props[kCGImagePropertyMakerAppleDictionary] = ["17": id] }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CollageError("Couldn't write the key photo.") }
    }

    if keyOnly {
        do {
            try writePhoto(ciContext.createCGImage(try compose(keyIndex), from: canvasRect, format: .RGBA8, colorSpace: colorSpace), live: false)
        } catch {
            try? FileManager.default.removeItem(at: photoURL)
            throw error
        }
        progress(1, "Composing the photo")
        return (photoURL, nil)
    }

    let keyTime = CMTime(value: CMTimeValue(keyIndex), timescale: 30)

    let writer = try AVAssetWriter(outputURL: videoURL, fileType: .mov)
    let contentID = AVMutableMetadataItem()
    contentID.keySpace = .quickTimeMetadata
    contentID.key = "com.apple.quicktime.content.identifier" as NSString
    contentID.dataType = "com.apple.metadata.datatype.UTF-8"
    contentID.value = id as NSString
    writer.metadata = [contentID]

    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: canvas.width > 1080 ? AVVideoCodecType.hevc : .h264, AVVideoWidthKey: Int(canvas.width), AVVideoHeightKey: Int(canvas.height),
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
    ])
    videoInput.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(canvas.width), kCVPixelBufferHeightKey as String: Int(canvas.height),
    ])

    // Timed metadata track marking the key photo's time, as the Camera app writes it.
    let stillKey = "mdta/com.apple.quicktime.still-image-time", int8 = "com.apple.metadata.datatype.int8"
    var hint: CMFormatDescription?
    CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
        allocator: kCFAllocatorDefault, metadataType: kCMMetadataFormatType_Boxed,
        metadataSpecifications: [[kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: stillKey,
                                  kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: int8]] as CFArray,
        formatDescriptionOut: &hint)
    let metaInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: hint)
    let metaAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
    let still = AVMutableMetadataItem()
    still.identifier = AVMetadataIdentifier(rawValue: stillKey)
    still.dataType = int8
    still.value = -1 as NSNumber // the Camera app's own files carry -1 here

    writer.add(videoInput)
    writer.add(metaInput)
    guard writer.startWriting() else { throw writer.error ?? CollageError("Couldn't start writing.") }
    do { // any failure from here cancels the writer and removes the partial files
        writer.startSession(atSourceTime: .zero)
        metaAdaptor.append(AVTimedMetadataGroup(items: [still], timeRange: CMTimeRange(start: keyTime, duration: CMTime(value: 1, timescale: 30))))
        metaInput.markAsFinished()

        var keyImage: CGImage?
        for i in 0..<frameCount {
            try Task.checkCancellation()
            while !videoInput.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? CollageError("The video writer stopped.") }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            try autoreleasepool {
                let image = try compose(i)
                var buffer: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
                else { throw writer.error ?? CollageError("Couldn't allocate a frame.") }
                ciContext.render(image, to: buffer, bounds: canvasRect, colorSpace: colorSpace)
                if i == keyIndex { keyImage = ciContext.createCGImage(image, from: canvasRect, format: .RGBA8, colorSpace: colorSpace) }
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)) else {
                    throw writer.error ?? CollageError("Couldn't write a frame.")
                }
            }
            progress(clipShare + (1 - clipShare) * Double(i + 1) / Double(frameCount), "Composing frames")
        }
        videoInput.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frameCount), timescale: 30))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CollageError("Couldn't finish the video.") }

        try writePhoto(keyImage, live: true)
    } catch {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: videoURL)
        try? FileManager.default.removeItem(at: photoURL)
        throw error
    }
    return (photoURL, videoURL)
}

/// `t` applied about `c`.
func about(_ c: CGPoint, _ t: CGAffineTransform) -> CGAffineTransform {
    CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(t).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
}

/// Each item's frame on the unit canvas (top-left origin), what the choreography moves; the preview and the exporter
/// both make them this way.
func motionFrames(_ placed: [PlacedCell], count: Int, canvas: CGSize) -> [CGRect] {
    var out = [CGRect](repeating: .zero, count: count)
    for p in placed where p.item < count {
        out[p.item] = CGRect(x: p.frame.minX / canvas.width, y: p.frame.minY / canvas.height, width: p.frame.width / canvas.width, height: p.frame.height / canvas.height)
    }
    return out
}

/// One by one: item `k` of `n` starts this many frames in, in pick order about 0.2 s apart, closer for many items so the
/// wave is done within 1.2 s, and always by the cover frame `keyIndex` (so the cover shows every cell alive).
func startDelay(_ k: Int, count n: Int, keyIndex: Int) -> Int {
    guard n > 1 else { return 0 }
    return Int(Double(k) * min(6, Double(min(36, keyIndex)) / Double(n - 1)))
}

/// Writes JPEGs `<k>-<i>.jpg` into `dir` for each `i` in `frames`, one per output frame (30 fps from the trim start) of clip `url`: the finished
/// cell (cellLook into `cell`, Core Image canvas coordinates) covering `cell.integral` moved to the origin. Decoded at no more
/// than the size the cell shows it, in 8-bit SDR BT.709 so HDR (HLG / Dolby Vision) clips are tone-mapped rather than washed out.
func cellFrames(_ url: URL, item: CollageItem, index k: Int, cell: CGRect, frames: Range<Int>, to dir: URL,
                        progress: (Double) -> Void) async throws {
    let asset = AVURLAsset(url: url)
    let reader: AVAssetReader, output: AVAssetReaderTrackOutput, transform: CGAffineTransform
    do {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CollageError("it has no picture track") }
        let natural: CGSize
        let topLeft: CGAffineTransform
        (natural, topLeft) = try await track.load(.naturalSize, .preferredTransform)
        // preferredTransform is in top-left (y-down) coordinates; conjugate by a y-flip for Core Image (y-up).
        transform = CGAffineTransform(a: topLeft.a, b: -topLeft.b, c: -topLeft.c, d: topLeft.d, tx: 0, ty: 0)
        let shown = natural.applying(transform)
        let upright = item.turned(CGSize(width: abs(shown.width), height: abs(shown.height)))
        let placed = fillFrame(media: upright, cell: cell, zoom: item.zoom, offset: item.offset)
        let scale = placed.width / upright.width
        var settings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ]
        if scale < 1 { // the decoder scales for us (supported for 8-bit formats)
            settings[kCVPixelBufferWidthKey as String] = Int((natural.width * scale / 2).rounded(.up)) * 2
            settings[kCVPixelBufferHeightKey as String] = Int((natural.height * scale / 2).rounded(.up)) * 2
        }
        reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: item.trimStart + Double(frames.lowerBound) / 30, preferredTimescale: 600),
                                       end: CMTime(seconds: item.trimEnd, preferredTimescale: 600))
        output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CollageError("the decoder didn't start") }
    } catch {
        throw CollageError("Item \(k + 1) couldn't be opened: \(error.localizedDescription)")
    }
    defer { reader.cancelReading() }

    let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    var pts = -Double.infinity
    for i in frames {
        try Task.checkCancellation()
        let file = dir.appendingPathComponent("\(k)-\(i).jpg")
        try autoreleasepool {
            // Pull to the first frame at or after this output time. Frames passed on the way (high frame-rate sources)
            // are released undrawn; once the clip runs out the last frame is held.
            var latest: CMSampleBuffer?
            while pts < item.trimStart + Double(i) / 30 {
                guard let sample = output.copyNextSampleBuffer() else {
                    if reader.status == .failed { throw CollageError("Item \(k + 1) stopped decoding: \(reader.error?.localizedDescription ?? "unknown error")") }
                    break
                }
                guard CMSampleBufferGetImageBuffer(sample) != nil else { continue }
                pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                latest = sample
            }
            if let latest, let buffer = CMSampleBufferGetImageBuffer(latest) {
                let oriented = CIImage(cvPixelBuffer: buffer).transformed(by: transform)
                let frame = oriented.transformed(by: CGAffineTransform(translationX: -oriented.extent.minX, y: -oriented.extent.minY))
                let image = cellLook(frame, item, cell: cell)
                    .transformed(by: CGAffineTransform(translationX: -cell.integral.minX, y: -cell.integral.minY))
                try ciContext.writeJPEGRepresentation(of: image, to: file, colorSpace: sRGB,
                                                      options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.9])
            } else if i > frames.lowerBound {
                try FileManager.default.copyItem(at: dir.appendingPathComponent("\(k)-\(i - 1).jpg"), to: file) // hold the last frame
            } else {
                throw CollageError("Item \(k + 1) has no frames in the selected range.")
            }
        }
        progress(Double(i + 1 - frames.lowerBound) / Double(frames.count))
    }
}

/// A small upright copy of clip `url` for the moving preview: H.264, longest side at most `maxSide` px, SDR BT.709, every
/// source frame at its own time. The orientation is baked in (as cellFrames applies it), so playback needs no transform.
func makeProxy(_ url: URL, maxSide: CGFloat = 480) async throws -> URL {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CollageError("The clip has no picture track.") }
    let (natural, topLeft) = try await track.load(.naturalSize, .preferredTransform)
    let transform = CGAffineTransform(a: topLeft.a, b: -topLeft.b, c: -topLeft.c, d: topLeft.d, tx: 0, ty: 0) // see cellFrames
    let shown = natural.applying(transform)
    let scale = min(1, maxSide / max(abs(shown.width), abs(shown.height)))
    let even = { (v: CGFloat) in Int((v * scale / 2).rounded()) * 2 }
    let out = CGSize(width: even(abs(shown.width)), height: even(abs(shown.height)))
    let color = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                 AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, AVVideoColorPropertiesKey: color,
        kCVPixelBufferWidthKey as String: even(natural.width), kCVPixelBufferHeightKey as String: even(natural.height),
    ])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    let proxy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-proxy.mov")
    let writer = try AVAssetWriter(outputURL: proxy, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(out.width), AVVideoHeightKey: Int(out.height), AVVideoColorPropertiesKey: color,
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(out.width), kCVPixelBufferHeightKey as String: Int(out.height),
    ])
    writer.add(input)
    guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? CollageError("Couldn't start the preview clip.") }
    defer { reader.cancelReading() }
    do {
        writer.startSession(atSourceTime: .zero)
        let rect = CGRect(origin: .zero, size: out), sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let frame = CMSampleBufferGetImageBuffer(sample) else { continue }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? CollageError("The preview writer stopped.") }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            try autoreleasepool {
                let oriented = CIImage(cvPixelBuffer: frame).transformed(by: transform)
                let image = oriented.transformed(by: CGAffineTransform(translationX: -oriented.extent.minX, y: -oriented.extent.minY)
                    .concatenating(CGAffineTransform(scaleX: out.width / oriented.extent.width, y: out.height / oriented.extent.height)))
                var buffer: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
                else { throw writer.error ?? CollageError("Couldn't allocate a preview frame.") }
                ciContext.render(image, to: buffer, bounds: rect, colorSpace: sRGB)
                guard adaptor.append(buffer, withPresentationTime: CMSampleBufferGetPresentationTimeStamp(sample))
                else { throw writer.error ?? CollageError("Couldn't write the preview clip.") }
            }
        }
        guard reader.status == .completed else { throw reader.error ?? CollageError("The clip stopped decoding.") }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CollageError("Couldn't finish the preview clip.") }
    } catch {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: proxy)
        throw error
    }
    return proxy
}

/// Saves the pair as one Live Photo asset and returns its local identifier.
func saveLivePhoto(photo: URL, video: URL) async throws -> String {
    try await saveToPhotos([(.photo, photo), (.pairedVideo, video)])
}

/// Saves the rendered still as a plain photo and returns its local identifier.
func savePhoto(_ photo: URL) async throws -> String {
    try await saveToPhotos([(.photo, photo)])
}

/// Saves the rendered clip as a plain video and returns its local identifier.
func saveVideo(_ video: URL) async throws -> String {
    try await saveToPhotos([(.video, video)])
}

private func saveToPhotos(_ resources: [(PHAssetResourceType, URL)]) async throws -> String {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else { throw CollageError("Allow Liveloom to add photos in Settings to save.") }
    nonisolated(unsafe) var localID: String?
    try await PHPhotoLibrary.shared().performChanges {
        let request = PHAssetCreationRequest.forAsset()
        for (type, url) in resources { request.addResource(with: type, fileURL: url, options: nil) }
        localID = request.placeholderForCreatedAsset?.localIdentifier
    }
    guard let localID else { throw CollageError("Photos didn't create the asset.") }
    return localID
}

/// The optional "made with" mark: "liveloom" in the rounded font, light grey with the bare-text halo, about 2.5% of the
/// canvas height, inset from the bottom-right corner. Drawn as a text overlay so the preview and every export match.
func liveloomMark(canvas: CGSize) -> Overlay {
    let h = 0.025, size = h * canvas.height / canvas.width, width = size * 4.4 // font size and text width, in canvas widths
    return Overlay(kind: .text, text: "liveloom", font: .modern, color: "#D9D9D9",
                   center: CGPoint(x: 1 - 0.035 - width / 2, y: 1 - 0.025 - h / 2), size: size)
}
