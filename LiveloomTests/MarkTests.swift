import ImageIO
import XCTest
@testable import Liveloom

final class MarkTests: XCTestCase {
    /// Light pixels in the bottom-right corner (the right 40%, bottom 8%) of a black square collage's exported photo.
    private func cornerLight(mark: Bool) async throws -> Int {
        let black = try stillItem(CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400)))
        var style = CollageStyle()
        style.mark = mark
        let url = try await exportPhoto(items: [black], rects: [CGRect(x: 0, y: 0, width: 1, height: 1)], canvas: CanvasAspect.square.size, style: style)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = 0
        for y in (h * 92 / 100)..<h { for x in (w * 6 / 10)..<w where data[(y * w + x) * 4] > 150 { n += 1 } }
        return n
    }

    func testMarkIsInTheCornerOnlyWhenOn() async throws {
        let on = try await cornerLight(mark: true), off = try await cornerLight(mark: false)
        XCTAssertGreaterThan(on, 200, "no mark in the corner")
        XCTAssertEqual(off, 0, "a mark without asking")
    }

    func testMarkKeepsClearOfTheLastCellsCaption() {
        let canvas = CanvasAspect.story.size, rects = Layout(bandsAreRows: true, bands: Array(repeating: .init(weight: 1, cells: [1, 1, 1]), count: 4)).rects
        let last = placedCells(.grid(rects), in: canvas, style: CollageStyle())[11].photo
        let m = liveloomMark(canvas: canvas), s = overlaySize(m, width: canvas.width)
        let mark = CGRect(x: m.center.x * canvas.width - s.width / 2, y: m.center.y * canvas.height - s.height / 2, width: s.width, height: s.height)
        for look in [Overlay.Background.light, .shadow] {
            let dec = Caption(text: "Dec", position: .bottom, size: .large, look: look)
            let before = try! XCTUnwrap(captionBox(dec, size: last.size)).offsetBy(dx: last.minX, dy: last.minY)
            XCTAssertTrue(before.intersects(mark), "the test caption should start under the mark")
            let moved = clearOfMark(dec, area: last, canvas: canvas, mark: true)
            let after = try! XCTUnwrap(captionBox(moved, size: last.size)).offsetBy(dx: last.minX, dy: last.minY)
            XCTAssertFalse(after.intersects(mark), "the caption still touches the mark")
            XCTAssertEqual(after.midX, before.midX, accuracy: 0.5, "only raised, not moved sideways")
            XCTAssertEqual(clearOfMark(dec, area: last, canvas: canvas, mark: false), dec, "moved without the mark")
        }
        let top = Caption(text: "Dec", position: .top, size: .large)
        XCTAssertEqual(clearOfMark(top, area: last, canvas: canvas, mark: true), top, "a caption away from the mark moved")
    }

    func testDraftKeepsTheMarkAndOldDraftsHaveNone() async throws {
        let items = [try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))),
                     try stillItem(CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64)))]
        defer { removeFiles(items) }
        var style = CollageStyle()
        style.mark = true
        let layout = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1, 1])])
        let id = try saveDraft(items: items, layout: layout, aspect: .square, style: style, quality: .hd, length: 3)
        defer { deleteDraft(id) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        XCTAssertTrue(draft.style.mark)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(draft)) as? [String: Any])
        json["mark"] = nil // a draft saved before the mark
        let old = try JSONDecoder().decode(Draft.self, from: try JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(old.style.mark)
    }
}
