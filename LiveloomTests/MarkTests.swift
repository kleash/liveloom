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
