import ImageIO
import XCTest
@testable import Liveloom

/// The text panel's fonts, styles, colours and alignment: real fonts, older names still decode, each style draws what it
/// says, and the preview and export share one drawing.
final class TextStyleTests: XCTestCase {
    /// RGBA8 pixels, top-left origin.
    private func pixels(_ image: CGImage) -> (data: [UInt8], width: Int, height: Int) {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (data, w, h)
    }

    private let size = CGSize(width: 600, height: 300)

    private func text(_ style: Overlay.Background, color: String = "#FF0000", text: String = "HOLA", align: Overlay.Align? = nil) -> Overlay {
        Overlay(kind: .text, text: text, font: .strong, color: color, background: style, size: 0.15, align: align)
    }

    /// Opaque-ish mask (alpha over `threshold`) of the overlay drawn on the 600 x 300 canvas.
    private func mask(_ o: Overlay, threshold: UInt8 = 128) throws -> [Bool] {
        let p = pixels(try XCTUnwrap(overlayImage([o], size: size)))
        return stride(from: 3, to: p.data.count, by: 4).map { p.data[$0] > threshold }
    }

    func testEveryFontIsARealDistinctFont() {
        var names: [String] = []
        for f in Overlay.Font.allCases {
            if let ps = f.postScript { XCTAssertEqual(UIFont(name: ps, size: 20)?.fontName, ps, "\(f) falls back") }
            names.append(textFont(f, size: 20).fontName)
            print("LL font \(f.rawValue): \(textFont(f, size: 20).fontName)")
        }
        XCTAssertEqual(Set(names).count, Overlay.Font.allCases.count, "two fonts draw the same: \(names)")
    }

    /// Overlays, captions and drafts saved with the older font and background names open with the closest new ones.
    func testOlderNamesDecodeToTheirNewValues() async throws {
        let decoder = JSONDecoder()
        for (font, background, f, b) in [("Rounded", "None", Overlay.Font.modern, Overlay.Background.shadow), ("Condensed", "Dark bar", .strong, .dark),
                                         ("Marker", "Light bar", .marker, .light), ("Serif", "Neon", .serif, .neon), ("Handwritten", "Outline", .marker, .outline)] {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(Overlay(kind: .text, text: "Hi"))) as? [String: Any])
            json["font"] = font
            json["background"] = background
            json["align"] = nil
            let o = try decoder.decode(Overlay.self, from: try JSONSerialization.data(withJSONObject: json))
            XCTAssertEqual([o.font.rawValue, o.background.rawValue], [f.rawValue, b.rawValue], "\(font), \(background)")
            XCTAssertNil(o.align)
        }
        XCTAssertThrowsError(try decoder.decode(Overlay.Font.self, from: Data(#""Comic""#.utf8)))
        for (look, l) in [("Shadow", Overlay.Background.shadow), ("Dark bar", .dark), ("Light bar", .light), ("Solid box", .solid)] {
            let c = try decoder.decode(Caption.self, from: Data(#"{"text":"Hi","position":"Top","size":"M","look":"\#(look)","font":"Condensed"}"#.utf8))
            XCTAssertEqual(c.look, l)
            XCTAssertEqual(c.font, .strong)
        }
        XCTAssertEqual(Caption(look: .light).hex, "#000000")

        // A draft written with the older names.
        var item = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64)))
        item.caption = Caption(text: "Hi", look: .dark, font: .strong)
        let id = try saveDraft(items: [item, item], layout: Layout.templates(count: 2)[0], aspect: .square, style: CollageStyle(), quality: .hd,
                               length: 3, overlays: [Overlay(kind: .text, text: "Day one", font: .modern, background: .shadow)])
        defer { deleteDraft(id) }
        let saved = try JSONEncoder().encode(try XCTUnwrap(loadDrafts().first { $0.id == id }))
        let old = String(decoding: saved, as: UTF8.self).replacingOccurrences(of: #""Modern""#, with: #""Rounded""#)
            .replacingOccurrences(of: #""Shadow""#, with: #""None""#).replacingOccurrences(of: #""Dark box""#, with: #""Dark bar""#)
            .replacingOccurrences(of: #""Strong""#, with: #""Condensed""#)
        XCTAssertFalse(old.contains("Modern") || old.contains("Dark box") || old.contains("Strong"))
        let draft = try decoder.decode(Draft.self, from: Data(old.utf8))
        XCTAssertEqual(draft.overlays?.first?.font, .modern)
        XCTAssertEqual(draft.overlays?.first?.background, .shadow)
        let opened = try await openDraft(draft)
        defer { removeFiles(opened) }
        XCTAssertEqual(opened[0].caption, item.caption)
    }

    func testSolidBoxFillsItsRectWithTheBoxColour() throws {
        let o = text(.solid)
        let box = overlaySize(o, width: size.width)
        let p = pixels(try XCTUnwrap(overlayImage([o], size: size)))
        let rect = CGRect(x: 300 - box.width / 2, y: 150 - box.height / 2, width: box.width, height: box.height)
        // Along the box's top margin, clear of the rounded corners, every pixel is the opaque box colour.
        for x in stride(from: Int(rect.minX + box.height * 0.4), to: Int(rect.maxX - box.height * 0.4), by: 3) {
            let i = (Int(rect.minY + 2) * p.width + x) * 4
            XCTAssert(p.data[i] > 240 && p.data[i + 1] < 15 && p.data[i + 3] > 250, "box pixel at \(x): \(p.data[i...(i + 3)])")
        }
        // The letters read on red: white.
        let white = stride(from: 0, to: p.data.count, by: 4).filter { p.data[$0] > 240 && p.data[$0 + 1] > 240 && p.data[$0 + 3] > 250 }.count
        XCTAssertGreaterThan(white, 500, "no white letters on the red box")
        // A translucent box is see-through.
        let dark = pixels(try XCTUnwrap(overlayImage([text(.dark)], size: size)))
        let i = (Int(rect.minY + 2) * dark.width + 300) * 4
        XCTAssertEqual(Double(dark.data[i + 3]), 0.6 * 255, accuracy: 4)
    }

    func testOutlineDrawsOnlyTheGlyphEdges() throws {
        let filled = try mask(text(.plain)), outline = try mask(text(.outline), threshold: 64)
        let w = Int(size.width), h = Int(size.height), r = 5
        // Deep inside a letter (every pixel within r of it filled), the outline leaves it empty.
        var interior = 0, empty = 0
        for y in r..<(h - r) { for x in r..<(w - r) where filled[y * w + x] {
            guard (-r...r).allSatisfy({ dy in (-r...r).allSatisfy { dx in filled[(y + dy) * w + x + dx] } }) else { continue }
            interior += 1
            if !outline[y * w + x] { empty += 1 }
        } }
        let drawn = outline.filter { $0 }.count, letters = filled.filter { $0 }.count
        print("LL outline: \(drawn) px vs \(letters) filled; \(empty) of \(interior) interior px empty")
        XCTAssertGreaterThan(interior, 300)
        XCTAssertGreaterThan(Double(empty), 0.97 * Double(interior), "the outline fills the letters")
        XCTAssertGreaterThan(drawn, 500, "the outline drew nothing")
        let p = pixels(try XCTUnwrap(overlayImage([text(.outline)], size: size)))
        let red = stride(from: 0, to: p.data.count, by: 4).filter { p.data[$0 + 3] > 200 }.allSatisfy { p.data[$0] > 200 && p.data[$0 + 1] < 60 }
        XCTAssertTrue(red, "outline pixels are the text colour")
    }

    func testNeonGlowsBeyondTheLetters() throws {
        let plain = try XCTUnwrap(overlayImage([text(.plain)], size: size)), neon = try XCTUnwrap(overlayImage([text(.neon)], size: size))
        let b = overlaySize(text(.plain), width: size.width)
        let glyphs = CGRect(x: 300 - b.width / 2, y: 150 - b.height / 2, width: b.width, height: b.height).insetBy(dx: -2, dy: -2)
        func outside(_ image: CGImage) -> Int {
            let p = pixels(image)
            var n = 0
            for y in 0..<p.height { for x in 0..<p.width where !glyphs.contains(CGPoint(x: x, y: y)) {
                let i = (y * p.width + x) * 4
                if p.data[i + 3] > 20 { n += 1; XCTAssertGreaterThan(p.data[i], p.data[i + 1], "glow isn't the text colour") }
            } }
            return n
        }
        XCTAssertEqual(outside(plain), 0)
        XCTAssertGreaterThan(outside(neon), 1000, "no glow past the letters")
    }

    func testAlignmentMovesTheShortLine() throws {
        func shortLineMinX(_ align: Overlay.Align?) throws -> Int {
            let p = pixels(try XCTUnwrap(overlayImage([text(.plain, text: "HOLA AMIGOS\nHI", align: align)], size: size)))
            var minX = p.width
            for y in 150..<p.height { for x in 0..<p.width where p.data[(y * p.width + x) * 4 + 3] > 128 { minX = min(minX, x) } } // the lower line
            return minX
        }
        let left = try shortLineMinX(.left), center = try shortLineMinX(nil), right = try shortLineMinX(.right)
        print("LL alignment: left \(left) centre \(center) right \(right)")
        XCTAssertLessThan(left + 40, center)
        XCTAssertLessThan(center + 40, right)
        XCTAssertEqual(try shortLineMinX(.center), center)
        // Captions align through the same drawing.
        let cell = CGSize(width: 600, height: 400)
        XCTAssertNotEqual(captionImage(Caption(text: "Golden hour\nhi", position: .middle, align: .left), size: cell)?.dataProvider?.data,
                          captionImage(Caption(text: "Golden hour\nhi", position: .middle, align: .right), size: cell)?.dataProvider?.data)
    }

    /// Every style draws differently, for overlays and captions alike.
    func testEveryStyleDrawsDifferently() throws {
        var overlays: Set<Data> = [], captions: Set<Data> = []
        for style in Overlay.Background.allCases {
            overlays.insert(try XCTUnwrap(overlayImage([text(style)], size: size)?.dataProvider?.data as Data?, "\(style)"))
            captions.insert(try XCTUnwrap(captionImage(Caption(text: "Golden hour", look: style, color: "#FF2D55"), size: CGSize(width: 600, height: 400))?
                .dataProvider?.data as Data?, "caption \(style)"))
        }
        XCTAssertEqual(overlays.count, Overlay.Background.allCases.count)
        XCTAssertEqual(captions.count, Overlay.Background.allCases.count)
    }

    /// The exported photo is the preview's overlay drawing (overlayImage) over the collage, pixel for pixel up to JPEG.
    func testPreviewAndExportDrawTheSameStyledText() async throws {
        let canvas = CanvasAspect.square.size
        let o = Overlay(kind: .text, text: "Neon\nnights", font: .script, color: "#FF2D55", background: .neon, size: 0.12, rotation: -6, align: .left)
        let black = try stillItem(CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400)))
        let url = try await exportPhoto(items: [black], rects: [CGRect(x: 0, y: 0, width: 1, height: 1)], canvas: canvas, overlays: [o])
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        let export = pixels(try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, decoded) }))
        // Premultiplied, so over transparent black each pixel is the colour the export shows over the black photo.
        func difference(_ drawn: Overlay) throws -> (mean: Double, lit: Int) {
            let preview = pixels(try XCTUnwrap(overlayImage([drawn], size: canvas)))
            XCTAssertEqual(export.data.count, preview.data.count)
            var diff = 0.0, lit = 0
            for i in stride(from: 0, to: preview.data.count, by: 4) {
                for c in 0..<3 { diff += abs(Double(export.data[i + c]) - Double(preview.data[i + c])) }
                if preview.data[i + 3] > 20 { lit += 1 }
            }
            return (diff / Double(preview.data.count / 4 * 3), lit)
        }
        var plain = o
        plain.background = .plain
        let same = try difference(o), other = try difference(plain)
        print("LL parity: mean channel difference \(same.mean) to the preview drawing, \(other.mean) to the same text unstyled; \(same.lit) lit px")
        XCTAssertGreaterThan(same.lit, 5000)
        XCTAssertLessThan(same.mean, 3, "the export doesn't match the preview drawing") // JPEG and its chroma subsampling
        XCTAssertLessThan(same.mean * 2, other.mean, "the export matches the unstyled text as well as the styled one")
    }

    /// Add Text makes a blank text; closing the panel with nothing typed removes it.
    func testBlankTextIsRemovedOnCommit() {
        let blank = Overlay(kind: .text, size: 0.08), typed = Overlay(kind: .text, text: "Hi"), spaces = Overlay(kind: .text, text: " \n ")
        XCTAssertTrue(blank.isBlank)
        XCTAssertTrue(spaces.isBlank)
        XCTAssertFalse(typed.isBlank)
        XCTAssertFalse(Overlay(kind: .shape).isBlank, "stickers have no text")
        XCTAssertNil(overlayImage([blank], size: size), "a blank text draws nothing")
        var overlays = [typed, blank, spaces]
        overlays.removeAll { $0.id == blank.id && $0.isBlank } // what Done does for the overlay being edited
        XCTAssertEqual(overlays, [typed, spaces])
    }

    /// A story collage with every style, rendered by the photo export, for a look by eye.
    func testRenderEveryStyleForReview() async throws {
        let canvas = CanvasAspect.story.size
        let colors: [CIColor] = [CIColor(red: 0.95, green: 0.6, blue: 0.4), CIColor(red: 0.2, green: 0.45, blue: 0.7)]
        let items = try colors.map { try stillItem(CIImage(color: $0).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 300))) }
        let styles = Overlay.Background.allCases
        let palette = ["#FFFFFF", "#FFD60A", "#0A84FF", "#000000", "#FF2D55", "#64D2FF", "#FFFFFF"]
        let overlays = styles.enumerated().map { k, s in
            Overlay(kind: .text, text: s.rawValue, font: Overlay.Font.allCases[k % Overlay.Font.allCases.count], color: palette[k],
                    background: s, center: CGPoint(x: 0.5, y: 0.08 + Double(k) * 0.14), size: 0.09)
        }
        let url = try await exportPhoto(items: items, rects: [CGRect(x: 0, y: 0, width: 1, height: 0.5), CGRect(x: 0, y: 0.5, width: 1, height: 0.5)],
                                        canvas: canvas, overlays: overlays)
        defer { try? FileManager.default.removeItem(at: url) }
        let dir = URL(fileURLWithPath: "/tmp/liveloom-shots/text")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("styles-export.jpg"))
        try? FileManager.default.copyItem(at: url, to: dir.appendingPathComponent("styles-export.jpg"))
    }
}
