import AVFoundation
import ImageIO
import XCTest
@testable import Liveloom

final class OverlayTests: XCTestCase {
    private let canvas = CanvasAspect.square.size
    private let whole = [CGRect(x: 0, y: 0, width: 1, height: 1)]

    /// RGBA8 pixels, top-left origin.
    private func pixels(_ image: CGImage) -> (data: [UInt8], width: Int, height: Int) {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (data, w, h)
    }

    /// Bounding box of pixels with alpha above a quarter, in pixels.
    private func drawnBounds(_ image: CGImage) -> CGRect {
        let p = pixels(image)
        var minX = p.width, minY = p.height, maxX = -1, maxY = -1
        for y in 0..<p.height { for x in 0..<p.width where p.data[(y * p.width + x) * 4 + 3] > 64 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        return maxX < 0 ? .null : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// Exported photo of a black canvas under `overlays`.
    private func exported(_ overlays: [Overlay]) async throws -> CGImage {
        let black = try stillItem(CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400)))
        let url = try await exportPhoto(items: [black], rects: whole, canvas: canvas, overlays: overlays)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary // before the file goes
        return try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, decoded) })
    }

    /// Light pixels in the top, middle and bottom thirds.
    private func lightThirds(_ image: CGImage) -> [Int] {
        let p = pixels(image)
        return (0..<3).map { t in
            var n = 0
            for y in stride(from: p.height * t / 3, to: p.height * (t + 1) / 3, by: 2) {
                for x in stride(from: 0, to: p.width, by: 2) where p.data[(y * p.width + x) * 4] > 216 { n += 1 }
            }
            return n
        }
    }

    func testTextLandsAtItsPlacementInTheExport() async throws {
        var counts: [[Int]] = []
        for place in Overlay.Place.allCases {
            let text = Overlay(kind: .text, text: "Hello", center: CGPoint(x: 0.5, y: Overlay.centerY(place)), size: 0.08)
            counts.append(lightThirds(try await exported([text])))
        }
        let none = lightThirds(try await exported([]))
        XCTAssertEqual(none, [0, 0, 0])
        for (k, c) in counts.enumerated() {
            XCTAssert(c[k] > 100 && c.indices.allSatisfy { $0 == k || c[$0] == 0 }, "\(Overlay.Place.allCases[k]): \(c)")
        }
    }

    func testOverlaysAlsoReachTheLivePhotoVideo() async throws {
        let black = try stillItem(CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400)))
        let text = Overlay(kind: .text, text: "Hello", center: CGPoint(x: 0.5, y: Overlay.centerY(.footer)), size: 0.08)
        let live = try await exportLivePhoto(items: [black], rects: whole, canvas: canvas, overlays: [text])
        defer { for url in [live.photo, live.video] { try? FileManager.default.removeItem(at: url) } }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: live.video))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = try await generator.image(at: CMTime(value: 45, timescale: 30)).image
        let c = lightThirds(frame)
        XCTAssert(c[2] > 100 && c[0] == 0 && c[1] == 0, "video frame: \(c)")
    }

    func testSizeAndRotationChangeTheDrawnBounds() throws {
        let size = CGSize(width: 1000, height: 1000)
        let base = Overlay(kind: .text, text: "Wide text", size: 0.06)
        let b = drawnBounds(try XCTUnwrap(overlayImage([base], size: size)))
        XCTAssertGreaterThan(b.width, b.height * 2, "text is wider than tall: \(b)")
        XCTAssertEqual(b.midX, 500, accuracy: 12)
        XCTAssertEqual(b.midY, 500, accuracy: 12)
        var big = base
        big.size = 0.12
        let bb = drawnBounds(try XCTUnwrap(overlayImage([big], size: size)))
        XCTAssertEqual(bb.width / b.width, 2, accuracy: 0.25, "double size, double width: \(b) → \(bb)")
        var turned = base
        turned.rotation = 90
        let tb = drawnBounds(try XCTUnwrap(overlayImage([turned], size: size)))
        XCTAssertEqual(tb.width, b.height, accuracy: 8, "a quarter turn swaps width and height: \(b) → \(tb)")
        XCTAssertEqual(tb.height, b.width, accuracy: 8)
        XCTAssertEqual(overlaySize(base, width: 1000).width / overlaySize(base, width: 500).width, 2, accuracy: 0.05, "scales with the canvas")
    }

    func testEmojiAndEveryShapeDrawInTheirColour() throws {
        let size = CGSize(width: 400, height: 400)
        let emoji = Overlay(kind: .emoji, text: "😍", size: 0.3)
        XCTAssertFalse(drawnBounds(try XCTUnwrap(overlayImage([emoji], size: size))).isNull, "emoji drew nothing")
        for shape in Overlay.Shape.allCases {
            let o = Overlay(kind: .shape, shape: shape, color: "#FF0000", size: 0.5)
            let p = pixels(try XCTUnwrap(overlayImage([o], size: size), "\(shape)"))
            let opaque = stride(from: 0, to: p.data.count, by: 4).filter { p.data[$0 + 3] > 200 }
            XCTAssertGreaterThan(opaque.count, 400, "\(shape) drew too little")
            for i in opaque.prefix(500) {
                XCTAssert(p.data[i] > 200 && p.data[i + 1] < 40 && p.data[i + 2] < 40, "\(shape) pixel isn't red: \(p.data[i...(i + 3)])")
            }
        }
        XCTAssertEqual(lastEmoji("ab😍c🎉"), "🎉")
        XCTAssertEqual(lastEmoji("👍🏽"), "👍🏽")
        XCTAssertNil(lastEmoji("abc 123 #"))
        XCTAssertEqual(Overlay.hex(UIColor(red: 1, green: 0.5, blue: 0, alpha: 1).cgColor), "#FF8000")
        XCTAssertEqual(Overlay(color: "#FF8000").uiColor, UIColor(red: 1, green: 128 / 255, blue: 0, alpha: 1))
    }

    /// Bare text has a dense halo that holds over a busy photo: a dark shadow round light text, a light glow round dark
    /// text. Over a black-and-white checkerboard the ring round the letters keeps the halo's tone on both colours of square.
    func testBareTextGetsAShadowOrGlow() throws {
        let size = CGSize(width: 600, height: 300), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        for (color, light) in [("#FFFFFF", true), ("#7A4A21", false)] {
            let o = Overlay(kind: .text, text: "sun, sea & us", color: color, center: CGPoint(x: 0.5, y: 0.5), size: 0.1)
            XCTAssertEqual(o.isLight, light)
            let layer = try XCTUnwrap(overlayImage([o], size: size))
            let composed = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                for y in 0..<30 { for x in 0..<60 where (x + y) % 2 == 0 { ctx.fill(CGRect(x: x * 10, y: y * 10, width: 10, height: 10)) } } // black on white
                ctx.cgContext.translateBy(x: 0, y: size.height) // CGContext.draw is y-up
                ctx.cgContext.scaleBy(x: 1, y: -1)
                ctx.cgContext.draw(layer, in: CGRect(origin: .zero, size: size))
            }.cgImage!
            let p = pixels(layer), q = pixels(composed)
            var halo = 0, holds = 0
            for i in stride(from: 0, to: p.data.count, by: 4) where p.data[i + 3] > 180 { // at least 70% opaque
                let a = Double(p.data[i + 3]), tone = (Double(p.data[i]) + Double(p.data[i + 1]) + Double(p.data[i + 2])) / 3 / a // un-premultiplied
                guard light ? tone < 0.25 : tone > 0.9 else { continue } // the halo, not the letters
                halo += 1
                let over = (Double(q.data[i]) + Double(q.data[i + 1]) + Double(q.data[i + 2])) / 765
                if light ? over < 0.35 : over > 0.65 { holds += 1 }
            }
            print("halo for \(color): \(halo) px, \(holds) keep their tone over the checkerboard")
            XCTAssertGreaterThan(halo, 250, "\(color): no dense \(light ? "shadow" : "glow")")
            XCTAssertGreaterThan(Double(holds), 0.95 * Double(halo), "\(color): the halo washes out over the busy image")
        }
        XCTAssertTrue(Overlay(color: "#FFD60A").isLight)
    }

    func testOverlaysSurviveDraftsAndOldDraftsStillOpen() async throws {
        let items = [try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))),
                     try stillItem(CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64)))]
        let overlays = [Overlay(kind: .text, text: "Day one\nat the beach", font: .marker, color: "#FFD60A", background: .dark,
                                center: CGPoint(x: 0.3, y: 0.88), size: 0.07, rotation: -8),
                        Overlay(kind: .shape, shape: .star, color: "#FF2D55", size: 0.2)]
        let id = try saveDraft(items: items, layout: Layout.templates(count: 2)[0], aspect: .square, style: CollageStyle(),
                               quality: .hd, length: 3, overlays: overlays)
        defer { deleteDraft(id) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        XCTAssertEqual(draft.overlays, overlays)
        // A draft saved before overlays existed has no "overlays" key.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(draft)) as? [String: Any])
        json["overlays"] = nil
        let old = try JSONDecoder().decode(Draft.self, from: try JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.overlays)
        let opened = try await openDraft(old)
        defer { removeFiles(opened) }
        XCTAssertEqual(opened.count, 2)
    }

    /// Captions take the overlay fonts and a colour, drawn by captionImage (so preview and export match), saved in drafts;
    /// captions from older drafts (no font or colour) draw as before.
    func testCaptionFontAndColourDrawAndRoundTrip() async throws {
        let size = CGSize(width: 600, height: 400)
        let plain = Caption(text: "Still dancing", position: .middle)
        let red = Caption(text: "Still dancing", position: .middle, color: "#FF0000")
        let p = pixels(try XCTUnwrap(captionImage(red, size: size)))
        let reddish = stride(from: 0, to: p.data.count, by: 4).filter { p.data[$0 + 3] > 200 && p.data[$0] > 200 && p.data[$0 + 1] < 60 }.count
        XCTAssertGreaterThan(reddish, 300, "red caption isn't red")
        XCTAssertEqual(plain.hex, "#FFFFFF")
        XCTAssertEqual(Caption(look: .light).hex, "#000000")
        for font in Overlay.Font.allCases {
            XCTAssertNotEqual(pixels(try XCTUnwrap(captionImage(Caption(text: "Still dancing", position: .middle, font: font), size: size))).data,
                              pixels(try XCTUnwrap(captionImage(plain, size: size))).data, "\(font) draws like the default")
        }
        XCTAssertEqual(try XCTUnwrap(captionBox(plain, size: size)).midY, 200, accuracy: 1, "middle caption is centred")

        // Drafts keep the font and colour; a caption saved before them decodes with neither.
        let styled = Caption(text: "Love you both", position: .top, size: .large, look: .dark, font: .serif, color: "#FFD60A")
        XCTAssertEqual(try JSONDecoder().decode(Caption.self, from: try JSONEncoder().encode(styled)), styled)
        let old = try JSONDecoder().decode(Caption.self, from: Data(#"{"text":"Hi","position":"Top","size":"M","look":"Shadow"}"#.utf8))
        XCTAssertEqual(old, Caption(text: "Hi", position: .top))
        XCTAssertNil(old.font)
        XCTAssertNil(old.color)
        var items = [try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))),
                     try stillItem(CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64)))]
        items[0].caption = styled
        let id = try saveDraft(items: items, layout: Layout.templates(count: 2)[0], aspect: .square, style: CollageStyle(), quality: .hd, length: 3)
        defer { deleteDraft(id) }
        let opened = try await openDraft(try XCTUnwrap(loadDrafts().first { $0.id == id }))
        defer { removeFiles(opened) }
        XCTAssertEqual(opened[0].caption, styled)
    }

    /// A caption dragged in Adjust mode: its centre is clamped to the cell and its bar to the padding; the presets are
    /// fixed points that draw exactly where the old top, middle and bottom did; the free position survives drafts.
    func testCaptionFreePositionIsClampedAndPresetsAreFixedPoints() throws {
        let size = CGSize(width: 600, height: 400), pad = 0.06 * 400.0
        var c = Caption(text: "Still dancing", position: .bottom)
        let bottom = try XCTUnwrap(captionBox(c, size: size))
        XCTAssertEqual(bottom.maxY, 400 - pad, accuracy: 1e-6)
        XCTAssertEqual(bottom.midX, 300, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(captionBox(Caption(text: "Still dancing", position: .top), size: size)).minY, pad, accuracy: 1e-6)
        XCTAssertEqual(Caption.Position.allCases.map(\.point), [CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5, y: 1)])
        // A drag up and left from the bottom bar: the centre follows, in the unit cell.
        let moved = draggedCaption(from: bottom, by: CGSize(width: -60, height: -100), in: size)
        XCTAssertEqual(moved.x, (bottom.midX - 60) / 600, accuracy: 1e-9)
        XCTAssertEqual(moved.y, (bottom.midY - 100) / 400, accuracy: 1e-9)
        c.center = moved
        XCTAssertEqual(try XCTUnwrap(captionBox(c, size: size)).midY, bottom.midY - 100, accuracy: 1e-6)
        // Far past the corner: the centre stops at the cell's edge and the bar stays inside the padding.
        c.center = draggedCaption(from: bottom, by: CGSize(width: -5000, height: -5000), in: size)
        XCTAssertEqual(c.center, .zero)
        let corner = try XCTUnwrap(captionBox(c, size: size))
        XCTAssertEqual(corner.minX, pad, accuracy: 1e-6)
        XCTAssertEqual(corner.minY, pad, accuracy: 1e-6)
        c.center = draggedCaption(from: bottom, by: CGSize(width: 5000, height: 5000), in: size)
        XCTAssertEqual(c.center, CGPoint(x: 1, y: 1))
        XCTAssertEqual(try XCTUnwrap(captionBox(c, size: size)).maxX, 600 - pad, accuracy: 1e-6)
        c.center = CGPoint(x: 0.3, y: 0.4)
        XCTAssertEqual(try JSONDecoder().decode(Caption.self, from: try JSONEncoder().encode(c)), c)
    }

    /// Sum of alpha over the image.
    private func ink(_ image: CGImage?) -> Int {
        guard let image else { return 0 }
        let p = pixels(image)
        return stride(from: 3, to: p.data.count, by: 4).reduce(0) { $0 + Int(p.data[$1]) }
    }

    func testEntranceAnimationsStartHiddenAndEndAtTheStaticDrawing() throws {
        let size = CGSize(width: 600, height: 600)
        for animation in Overlay.Animation.allCases where animation != .none {
            let o = Overlay(kind: .text, text: "Hello there", size: 0.08, animation: animation)
            var still = o
            still.animation = .none
            let finished = try XCTUnwrap(overlayImage([still], size: size)).dataProvider?.data as Data?
            XCTAssertEqual(overlayImage([o], size: size, time: 1.5)?.dataProvider?.data as Data?, finished, "\(animation) at 1.5 s")
            XCTAssertEqual(overlayImage([o], size: size)?.dataProvider?.data as Data?, finished, "\(animation) with no time is finished")
            guard animation != .countdown else { continue } // a film leader shows its 3 at once
            // A quarter in, not half: pop overshoots past full size around the middle.
            let start = ink(overlayImage([o], size: size, time: 0)), early = ink(overlayImage([o], size: size, time: o.animationLength / 4))
            let end = ink(overlayImage([still], size: size))
            XCTAssertLessThan(start, end / 10, "\(animation) at 0 s should be absent or nearly so")
            XCTAssert(early > start && early < end, "\(animation) early on should be partial: \(start) < \(early) < \(end)")
        }
        let typed = Overlay(kind: .text, text: "Hello there", size: 0.08, animation: .typewriter)
        XCTAssertLessThan(ink(overlayImage([typed], size: size, time: typed.animationLength / 2)), ink(overlayImage([typed], size: size)) * 3 / 4,
                          "typewriter mid-way shows fewer glyphs")
        XCTAssertEqual(Overlay(kind: .text, text: String(repeating: "a", count: 50), animation: .typewriter).animationLength, 1.2)
        XCTAssertEqual(Overlay(kind: .shape, animation: .typewriter).animationLength, 0, "stickers don't type")
    }

    func testAnimatedOverlayInVideoButFinishedInPhotoExport() async throws {
        let typed = Overlay(kind: .text, text: "Hello", center: CGPoint(x: 0.5, y: Overlay.centerY(.footer)), size: 0.08, animation: .typewriter)
        var still = typed
        still.animation = .none
        // The photo export (the key frame) shows the finished state.
        let photoTyped = lightThirds(try await exported([typed])), photoStill = lightThirds(try await exported([still]))
        XCTAssertEqual(photoTyped, photoStill)
        XCTAssertGreaterThan(photoTyped[2], 100)
        let black = try stillItem(CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400)))
        let live = try await exportLivePhoto(items: [black], rects: whole, canvas: canvas, overlays: [typed])
        defer { for url in [live.photo, live.video] { try? FileManager.default.removeItem(at: url) } }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: live.video))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let first = lightThirds(try await generator.image(at: .zero).image)
        let later = lightThirds(try await generator.image(at: CMTime(value: 45, timescale: 30)).image)
        XCTAssertEqual(first[2], 0, "frame 0 is before the first letter")
        XCTAssertGreaterThan(later[2], 100, "the text is complete by 1.5 s")
    }
}
