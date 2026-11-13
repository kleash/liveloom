import AVFoundation
import ImageIO
import Photos
import XCTest
@testable import Liveloom

final class RecapTests: XCTestCase {
    /// `n` small solid stills, each its own hue.
    private func stills(_ n: Int) throws -> [CollageItem] {
        try (0..<n).map { k in
            let a = UIColor(hue: CGFloat(k) / 12, saturation: 0.6, brightness: 0.95, alpha: 1), b = UIColor(hue: CGFloat(k) / 12 + 0.1, saturation: 0.8, brightness: 0.55, alpha: 1)
            let gradient = CIFilter(name: "CILinearGradient", parameters: ["inputPoint0": CIVector(x: 0, y: 200), "inputColor0": CIColor(color: a),
                                                                          "inputPoint1": CIVector(x: 160, y: 0), "inputColor1": CIColor(color: b)])!.outputImage!
            return try stillItem(gradient.cropped(to: CGRect(x: 0, y: 0, width: 160, height: 200)))
        }
    }

    private func recap(_ design: Recap.Design, _ items: [CollageItem], aspect: CanvasAspect = .story) -> (state: DesignState, placed: [UUID]) {
        let state = DesignState(items: items, layout: Layout.templates(count: items.count).first, free: nil, style: CollageStyle(), overlays: [])
        return Recap.apply(design, to: state, aspect: aspect, year: 2026)
    }

    /// A copy of `url` in /tmp/liveloom-shots/recap, for looking at.
    private func keep(_ url: URL, as name: String) {
        let dir = URL(fileURLWithPath: "/tmp/liveloom-shots/recap")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        try? FileManager.default.copyItem(at: url, to: dir.appendingPathComponent(name))
    }

    private func layout(_ s: DesignState) -> CollageLayout { s.free.map { .free($0) } ?? .grid(s.layout!.rects) }

    func testEveryDesignHas12CellsMonthsInOrderAndTheYear() throws {
        let items = try stills(12)
        defer { removeFiles(items) }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        for design in Recap.Design.allCases {
            for aspect in CanvasAspect.allCases {
                let (s, placed) = recap(design, items, aspect: aspect)
                let cells = placedCells(layout(s), in: aspect.size, style: s.style)
                XCTAssertEqual(cells.count, 12, "\(design) \(aspect)")
                XCTAssertEqual(s.items.map { $0.caption.text.lowercased() }, months.map { $0.lowercased() }, "\(design)")
                let title = try XCTUnwrap(s.overlays.first)
                XCTAssertEqual(placed.first, title.id)
                XCTAssertEqual(title.text, design == .photoDump ? "2026 photo dump" : "2026")
                XCTAssertEqual(s.style.titleSpace, .header)
                XCTAssertLessThan(title.center.y, Recap.titleSpaceSize, "\(design): the title sits in the header band")
                let band = Recap.titleSpaceSize * aspect.size.height / aspect.size.width // in canvas widths
                XCTAssertLessThan(overlaySize(title, width: aspect.size.width).height / aspect.size.width, band, "\(design) \(aspect): the title overflows its band")
                // Every cell lies below the band.
                XCTAssertTrue(cells.allSatisfy { $0.frame.minY >= aspect.size.height * Recap.titleSpaceSize - 1 }, "\(design) \(aspect): a cell in the title band")
            }
        }
        XCTAssertEqual(recap(.reveal, items).state.layout, Recap.grid)
        XCTAssertEqual(recap(.reveal, items).state.style.start, .oneByOne, "the reveal starts one by one")
        for d in [Recap.Design.photoDump, .filmReel, .tearOff] { XCTAssertEqual(recap(d, items).state.style.start, .together) }
    }

    func testDesignsAreDeterministicAndDecorated() throws {
        let items = try stills(12)
        defer { removeFiles(items) }
        let strip = { (o: [Overlay]) in o.map { o -> Overlay in var o = o; o.id = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!; return o } }
        for design in Recap.Design.allCases {
            let a = recap(design, items).state, b = recap(design, items).state
            XCTAssertEqual(a.free, b.free, "\(design)")
            XCTAssertEqual(a.items.map(\.caption), b.items.map(\.caption), "\(design)")
            XCTAssertEqual(strip(a.overlays), strip(b.overlays), "\(design)")
        }
        let decorations = { (d: Recap.Design) in Set(self.recap(d, items).state.free?.cells.map(\.decoration) ?? []) }
        XCTAssertNil(recap(.reveal, items).state.free, "the reveal is a grid")
        XCTAssertEqual(decorations(.photoDump), [.polaroid])
        XCTAssertEqual(decorations(.filmReel), [.film])
        XCTAssertEqual(decorations(.tearOff), [.calendar])
        let dump = recap(.photoDump, items).state
        XCTAssertTrue(dump.items.allSatisfy { $0.caption.onFrame == true && $0.caption.font == .marker }, "month labels on the prints' borders, handwritten")
        XCTAssertTrue(dump.free!.cells.contains { abs($0.rotation) > 3 }, "the prints are tilted")
        XCTAssertGreaterThanOrEqual(dump.overlays.filter { $0.kind == .shape }.count, 3, "doodles")
        XCTAssertEqual(Set(dump.overlays.filter { $0.kind == .shape }.map(\.shape)), [.heart, .star, .arrow])
        // Never over a caption strip (a print's frame below its picture) or the title band, on any canvas.
        for aspect in CanvasAspect.allCases {
            let s = recap(.photoDump, items, aspect: aspect).state, size = aspect.size
            let strips = placedCells(layout(s), in: size, style: s.style).map { CGRect(x: $0.frame.minX, y: $0.photo.maxY, width: $0.frame.width, height: $0.frame.maxY - $0.photo.maxY) }
            for o in s.overlays where o.kind == .shape {
                let b = overlaySize(o, width: size.width), c = CGPoint(x: o.center.x * size.width, y: o.center.y * size.height)
                let box = CGRect(x: c.x - b.width / 2, y: c.y - b.height / 2, width: b.width, height: b.height)
                XCTAssertFalse(strips.contains { $0.intersects(box) }, "\(aspect): a \(o.shape) doodle on a month label")
                XCTAssertGreaterThan(box.minY, size.height * Recap.titleSpaceSize, "\(aspect): a doodle on the title")
            }
        }
        XCTAssertTrue(recap(.filmReel, items).state.items.allSatisfy { [.mono, .typewriter].contains($0.caption.font) })
        XCTAssertEqual(recap(.reveal, items).state.overlays[0].animation, .roll, "the year rolls in")
        // The tear-off pages survive a new aspect and title space (regenerated as pages, not as the family).
        let pages = try XCTUnwrap(recap(.tearOff, items).state.free)
        XCTAssertEqual(Set(pages.regenerated(count: 12, aspect: .square).cells.map(\.decoration)), [.calendar])
        XCTAssertEqual(pages.regenerated(count: 7).cells.count, 7)
    }

    func testSwitchingDesignsKeepsTheTextAndOtherOverlays() throws {
        let items = try stills(12)
        defer { removeFiles(items) }
        var (s, placed) = recap(.photoDump, items)
        s.items[4].caption.text = "Paris"
        s.overlays[0].text = "my 2026"
        let mine = Overlay(kind: .text, text: "mine")
        s.overlays.append(mine)
        let (t, placed2) = Recap.apply(.tearOff, to: s, aspect: .story, year: 2026, placed: placed)
        XCTAssertEqual(t.items[4].caption.text, "Paris")
        XCTAssertEqual(t.items[4].caption.font, .strong, "restyled for the new design")
        XCTAssertEqual(t.overlays[0].text, "my 2026")
        XCTAssertEqual(t.overlays.filter { $0.kind == .shape }.count, 0, "the photo dump's doodles stay behind")
        XCTAssertEqual(t.overlays.last, mine)
        XCTAssertEqual(placed2.count, 1)
    }

    func testFewerPicksGetMonthsInOrder() throws {
        let items = try stills(5)
        defer { removeFiles(items) }
        for design in Recap.Design.allCases {
            let s = recap(design, items).state
            XCTAssertEqual(s.items.map { $0.caption.text.lowercased() }, ["jan", "feb", "mar", "apr", "may"], "\(design)")
            XCTAssertEqual(placedCells(layout(s), in: CanvasAspect.story.size, style: s.style).count, 5)
        }
    }

    private func rgb(_ p: (data: [UInt8], width: Int, height: Int), _ pt: CGPoint) -> [Double] {
        let i = (Int(pt.y) * p.width + Int(pt.x)) * 4
        return (0..<3).map { Double(p.data[i + $0]) / 255 }
    }

    private func hex(_ s: String) -> [Double] { let c = cgColor(hex: s).components!; return c.prefix(3).map { Double($0) } }

    /// Each design exported at 9:16: the photo dump's print borders are white, the film frames black with light
    /// sprocket holes, the calendar pages carry their coloured header bands, the reveal's grid has rounded corners.
    func testDesignsExportWithTheirDecorations() async throws {
        let items = try stills(12)
        defer { removeFiles(items) }
        let canvas = CanvasAspect.story.size
        for design in Recap.Design.allCases {
            let s = recap(design, items).state
            let url = try await exportPhoto(items: s.items, layout: layout(s), canvas: canvas, style: s.style, overlays: s.overlays)
            defer { try? FileManager.default.removeItem(at: url) }
            keep(url, as: "design-\(design.rawValue).jpg")
            let p = try pixels(url)
            XCTAssertEqual(p.width, 1080)
            XCTAssertEqual(p.height, 1920)
            let cells = placedCells(layout(s), in: canvas, style: s.style)
            let near = { (a: [Double], b: [Double]) in zip(a, b).allSatisfy { abs($0 - $1) < 0.08 } }
            switch design {
            case .reveal: // a rounded corner shows the backdrop, the cell's middle the photo
                let c = cells[4].frame
                XCTAssertTrue(near(rgb(p, CGPoint(x: c.minX + 1, y: c.minY + 1)), hex(design.background[0])), "corner not rounded")
                XCTAssertFalse(near(rgb(p, CGPoint(x: c.midX, y: c.midY)), hex(design.background[0])), "no photo in the cell")
            case .photoDump: // the top print's bottom border, left of its label, as drawn (tilted)
                XCTAssertEqual(cells.last?.item, 0, "January is on top")
                let top = try XCTUnwrap(cells.last), f = top.frame
                let local = CGPoint(x: -f.width * 0.4, y: f.height / 2 - f.width * 0.05)
                let pt = CGPoint(x: f.midX + local.x * cos(top.rotation) - local.y * sin(top.rotation), y: f.midY + local.x * sin(top.rotation) + local.y * cos(top.rotation))
                XCTAssertTrue(rgb(p, pt).allSatisfy { $0 > 0.9 }, "print border not white: \(rgb(p, pt))")
            case .filmReel:
                let f = cells[0].frame, hole = sprocketHoles(f.size)[0]
                XCTAssertTrue(rgb(p, CGPoint(x: f.minX + hole.midX, y: f.minY + hole.midY)).allSatisfy { $0 > 0.85 }, "no sprocket hole")
                XCTAssertTrue(rgb(p, CGPoint(x: f.minX + f.width * 0.03, y: f.minY + hole.maxY + 2)).allSatisfy { $0 < 0.15 }, "film not black")
            case .tearOff: // each page's band, right of its month label and below its number
                for (k, c) in cells.enumerated() {
                    let f = c.frame, pt = CGPoint(x: f.minX + f.width * 0.08, y: f.minY + f.width * 0.31)
                    XCTAssertTrue(near(rgb(p, pt), hex(calendarColors[c.item])), "page \(k): band \(rgb(p, pt)) not \(calendarColors[c.item])")
                }
            }
        }
    }

    /// Each moving design as a Live Photo: 3 s, and its cover is the settled collage (the same collage exported still);
    /// leaves a strip of frames at 0, 0.3, 0.6, 0.9, 1.2, 1.5 and 2.5 s in /tmp/liveloom-shots/recap.
    func testMovingDesignsSettleOnTheirCover() async throws {
        let items = try stills(12)
        defer { removeFiles(items) }
        let canvas = CanvasAspect.story.size
        for design in movingDesigns {
            let s = recap(design, items).state
            XCTAssertEqual(s.style.motion, design.motion)
            let live = try await exportLivePhoto(items: s.items, layout: layout(s), canvas: canvas, style: s.style, overlays: s.overlays)
            var still = s.style
            still.motion = nil
            let photo = try await exportPhoto(items: s.items, layout: layout(s), canvas: canvas, style: still, overlays: s.overlays)
            defer { for url in [live.photo, live.video, photo] { try? FileManager.default.removeItem(at: url) } }
            let duration = try await AVURLAsset(url: live.video).load(.duration).seconds
            XCTAssertEqual(duration, 3, accuracy: 0.05)
            let a = try pixels(live.photo), b = try pixels(photo)
            var diff = 0.0, count = 0
            for i in stride(from: 0, to: a.data.count, by: 4 * 7) { diff += abs(Double(a.data[i]) - Double(b.data[i])) / 255; count += 1 }
            XCTAssertLessThan(diff / Double(count), 0.015, "\(design): the cover isn't the settled collage")
            try await frameStrip(live.video, times: [0, 0.3, 0.6, 0.9, 1.2, 1.5, 2.5], name: "motion-\(design.rawValue)-0-0.3-0.6-0.9-1.2-1.5-2.5s.jpg")
        }
    }

    /// The Recap Reel: 9:16 1080×1920, 13.4 s for 12 months, each month's picture full screen in order. Leaves 6 frames
    /// across it in /tmp/liveloom-shots/recap.
    func testRecapReel() async throws {
        let colors = (0..<12).map { UIColor(hue: CGFloat($0) / 12, saturation: 0.8, brightness: 0.9, alpha: 1) }
        let items = try colors.map { try stillItem(CIImage(color: CIColor(color: $0)).cropped(to: CGRect(x: 0, y: 0, width: 90, height: 160))) }
        defer { removeFiles(items) }
        let s = recap(.tearOff, items).state
        let url = try await exportRecapReel(items: s.items, design: .tearOff, year: 2026, layout: layout(s), style: s.style, overlays: s.overlays, quality: .hd)
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, Double(Reel.frameCount(months: 12)) / 30, accuracy: 0.1)
        XCTAssertEqual(duration, 13.4, accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for k in 0..<12 {
            let image = try await generator.image(at: CMTime(value: CMTimeValue(Reel.monthStart(k) + 8), timescale: 30)).image
            let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(try XCTUnwrap(image.cropping(to: CGRect(x: 520, y: 940, width: 40, height: 40))), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            colors[k].getRed(&r, green: &g, blue: &b, alpha: nil)
            let got = [Double(px[0]), Double(px[1]), Double(px[2])].map { $0 / 255 }
            XCTAssertTrue(zip(got, [r, g, b].map(Double.init)).allSatisfy { abs($0 - $1) < 0.1 }, "month \(k + 1) shows \(got), not its picture")
        }
        try await frameStrip(url, times: [0.3, 0.68, 2.0, 6.0, 11.0, 12.9], name: "reel-0.3-0.68-2-6-11-12.9s.jpg")
    }

    func testHighlightCoverIsASquarePlainStill() async throws {
        for design in Recap.Design.allCases {
            let url = try Recap.cover(design, year: 2026)
            defer { try? FileManager.default.removeItem(at: url) }
            keep(url, as: "cover-\(design.rawValue).jpg")
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 1080)
            XCTAssertEqual(props[kCGImagePropertyPixelHeight] as? Int, 1080)
            XCTAssertNil(props[kCGImagePropertyMakerAppleDictionary], "a plain still must not carry a Live Photo identifier")
            let p = try pixels(url)
            let corner = rgb(p, CGPoint(x: 4, y: 4))
            XCTAssertTrue(zip(corner, hex(design.background[0])).allSatisfy { abs($0 - $1) < 0.06 }, "\(design): backdrop \(corner)")
            var ink = 0 // the year: pixels in the middle band unlike the backdrop
            for y in stride(from: 400, to: 680, by: 4) { for x in stride(from: 200, to: 880, by: 4) where zip(rgb(p, CGPoint(x: x, y: y)), corner).contains(where: { abs($0 - $1) > 0.3 }) { ink += 1 } }
            XCTAssertGreaterThan(ink, 500, "\(design): no year on the cover")
        }
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            return XCTFail("Photos access not granted. Run: xcrun simctl privacy <udid> grant photos com.kleash.liveloom")
        }
        let url = try Recap.cover(.reveal, year: 2026)
        defer { try? FileManager.default.removeItem(at: url) }
        let id = try await savePhoto(url)
        let asset = try XCTUnwrap(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        XCTAssertEqual(asset.mediaType, .image)
        XCTAssertFalse(asset.mediaSubtypes.contains(.photoLive))
        XCTAssertEqual(asset.pixelWidth, 1080)
        XCTAssertEqual(asset.pixelHeight, 1080)
    }

    /// A swapped calendar page keeps its month's number: it follows the month caption, not the cell.
    func testCalendarNumberFollowsTheMonthCaption() {
        let march = Recap.Design.tearOff.caption(2)
        XCTAssertEqual(calendarMonth(cell: 0, caption: march), 2)
        XCTAssertEqual(calendarMonth(cell: 5, caption: Caption(text: "jan")), 0)
        XCTAssertEqual(calendarMonth(cell: 4, caption: Caption(text: "Beach day")), 4) // no month named: its place
        XCTAssertEqual(calendarMonth(cell: 7, caption: nil), 7)
        let size = CGSize(width: 200, height: 260)
        let swapped = decorationImage(.calendar, size: size, over: false, scale: 1, index: calendarMonth(cell: 0, caption: march))
        let inPlace = decorationImage(.calendar, size: size, over: false, scale: 1, index: 2)
        XCTAssertEqual(swapped.flatMap { $0.dataProvider?.data as Data? }, inPlace.flatMap { $0.dataProvider?.data as Data? })
    }

    func testYearIsLastYearOnlyInJanuary() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date = { (y: Int, m: Int) in cal.date(from: DateComponents(year: y, month: m, day: 15))! }
        XCTAssertEqual(Recap.year(on: date(2026, 12), calendar: cal), 2026)
        XCTAssertEqual(Recap.year(on: date(2027, 1), calendar: cal), 2026)
        XCTAssertEqual(Recap.year(on: date(2026, 6), calendar: cal), 2026)
    }
}

/// Frames of `video` at `times` side by side, a quarter size, as /tmp/liveloom-shots/`folder`/`name`.
func frameStrip(_ video: URL, times: [Double], name: String, folder: String = "recap") async throws {
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    var frames: [CGImage] = []
    for t in times { frames.append(try await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image) }
    let w = frames[0].width / 4, h = frames[0].height / 4, pad = 8
    let ctx = CGContext(data: nil, width: frames.count * (w + pad) - pad, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: h))
    for (n, f) in frames.enumerated() { ctx.draw(f, in: CGRect(x: n * (w + pad), y: 0, width: w, height: h)) }
    let dir = URL(fileURLWithPath: "/tmp/liveloom-shots").appendingPathComponent(folder)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(dir.appendingPathComponent(name) as CFURL, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), nil)
    XCTAssertTrue(CGImageDestinationFinalize(dest))
}

/// RGBA8 pixels of a JPEG, top-left origin.
func pixels(_ url: URL) throws -> (data: [UInt8], width: Int, height: Int) {
    let image = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
    let w = image.width, h = image.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (data, w, h)
}
