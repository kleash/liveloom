import AVFoundation
import XCTest
@testable import Liveloom

final class FreeTemplateTests: XCTestCase {
    /// The rotated frame's bounding box in canvas pixels.
    private func rotatedBounds(_ p: PlacedCell) -> CGRect {
        let c = CGPoint(x: p.frame.midX, y: p.frame.midY)
        return CGRect(x: -p.frame.width / 2, y: -p.frame.height / 2, width: p.frame.width, height: p.frame.height)
            .applying(CGAffineTransform(rotationAngle: p.rotation)).offsetBy(dx: c.x, dy: c.y)
    }

    func testEveryFamilyAndCountIsValidDeterministicAndCodable() throws {
        for family in FreeTemplate.Family.allCases {
            for aspect in CanvasAspect.allCases {
                for n in 2...12 {
                    let name = "\(family.rawValue) n=\(n) \(aspect.rawValue)"
                    let t = FreeTemplate(family, count: n, aspect: aspect)
                    XCTAssertEqual(t.cells.count, n, name)
                    XCTAssertEqual(t, FreeTemplate(family, count: n, aspect: aspect), "\(name) not deterministic")
                    XCTAssertEqual(try JSONDecoder().decode(FreeTemplate.self, from: JSONEncoder().encode(t)), t, "\(name) Codable")
                    let canvas = aspect.size, slack = 0.02 * canvas.width // the scrapbook's tilted prints may poke out a little
                    let placed = placedCells(.free(t), in: canvas, style: CollageStyle())
                    XCTAssertEqual(Set(placed.map(\.item)), Set(0..<n), name)
                    for p in placed {
                        XCTAssert(p.frame.width >= 0.05 * canvas.width && p.frame.height >= 0.05 * canvas.width, "\(name) cell \(p.item) too small: \(p.frame)")
                        XCTAssert(p.photo.width >= 0.04 * canvas.width && p.photo.height >= 0.04 * canvas.width, "\(name) photo \(p.item) too small: \(p.photo)")
                        let b = rotatedBounds(p)
                        XCTAssert(canvas.width > 0 && CGRect(origin: .zero, size: canvas).insetBy(dx: -slack, dy: -slack).contains(b), "\(name) cell \(p.item) off canvas: \(b)")
                        if let mask = p.mask { XCTAssertGreaterThan(mask.boundingBoxOfPath.width, 1, "\(name) empty mask") }
                    }
                }
            }
        }
    }

    func testCategoriesCoverEveryFamily() {
        XCTAssertEqual(TemplateCategory.grid.families, [])
        XCTAssertEqual(Set(TemplateCategory.allCases.flatMap(\.families)), Set(FreeTemplate.Family.allCases))
        XCTAssertEqual(FreeTemplate.Family.allCases.count, 12)
    }

    /// The split families tile the canvas: their unmasked polygons cover it with no overlap (area sums to 1, sample points
    /// fall in exactly one cell).
    func testSplitsTileTheCanvas() {
        for family in TemplateCategory.splits.families {
            for n in 2...12 {
                let t = FreeTemplate(family, count: n, aspect: .story)
                let polys = t.cells.map { c in
                    let p = CGMutablePath()
                    p.addLines(between: c.points!.map { CGPoint(x: c.frame.minX + $0.x * c.frame.width, y: c.frame.minY + $0.y * c.frame.height) })
                    p.closeSubpath()
                    return p
                }
                for k in 0..<400 {
                    let pt = CGPoint(x: (CGFloat(k % 20) + 0.37) / 20, y: (CGFloat(k / 20) + 0.61) / 20)
                    XCTAssertEqual(polys.filter { $0.contains(pt) }.count, 1, "\(family.rawValue) n=\(n): \(pt) is in \(polys.filter { $0.contains(pt) }.count) cells")
                }
            }
        }
    }

    /// The preview places cells in points, the export in pixels: the same description at two scales.
    func testPreviewAndExportUseTheSameMasks() {
        let preview = CGSize(width: 390, height: 390.0 * 16 / 9), export = ExportQuality.uhd.canvas(.story), k = export.width / preview.width
        for family in [FreeTemplate.Family.hearts, .honeycomb, .waveSplit, .polaroidScatter, .filmStrip] {
            let t = FreeTemplate(family, count: 5, aspect: .story)
            let a = placedCells(.free(t), in: preview, style: CollageStyle()), b = placedCells(.free(t), in: export, style: CollageStyle())
            XCTAssertEqual(a.map(\.item), b.map(\.item), "\(family) drawing order")
            for (p, q) in zip(a, b) {
                XCTAssertEqual(p.rotation, q.rotation, accuracy: 1e-9)
                XCTAssertEqual(p.decoration, q.decoration)
                for (r, s) in [(p.frame, q.frame), (p.photo, q.photo)] {
                    XCTAssertEqual(r.minX * k, s.minX, accuracy: 1e-6); XCTAssertEqual(r.width * k, s.width, accuracy: 1e-6)
                    XCTAssertEqual(r.minY * k, s.minY, accuracy: 1e-6); XCTAssertEqual(r.height * k, s.height, accuracy: 1e-6)
                }
                XCTAssertEqual(p.mask == nil, q.mask == nil)
                guard let pm = p.mask, let qm = q.mask else { continue }
                // Same outline: scaled bounds match (the split seam is a fixed width, so allow it), and the exporter's raster mask
                // agrees with the preview's path at sample points.
                let pb = pm.boundingBoxOfPath, qb = qm.boundingBoxOfPath
                XCTAssertEqual(pb.minX * k, qb.minX, accuracy: 1); XCTAssertEqual(pb.maxY * k, qb.maxY, accuracy: 1)
                let r = qm.boundingBoxOfPath.integral
                let raster = maskImage(qm, rect: r)!
                var data = [UInt8](repeating: 0, count: raster.width * raster.height)
                let ctx = CGContext(data: &data, width: raster.width, height: raster.height, bitsPerComponent: 8, bytesPerRow: raster.width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                ctx.draw(raster, in: CGRect(x: 0, y: 0, width: raster.width, height: raster.height))
                for j in 0..<64 {
                    let pt = CGPoint(x: pb.minX + pb.width * (CGFloat(j % 8) + 0.5) / 8, y: pb.minY + pb.height * (CGFloat(j / 8) + 0.5) / 8)
                    let x = Int(pt.x * k - r.minX), y = Int(pt.y * k - r.minY) // the bitmap's first row is the top
                    guard (0..<raster.width).contains(x), (0..<raster.height).contains(y) else { continue }
                    let inPreview = pm.contains(pt), value = data[y * raster.width + x]
                    if inPreview { XCTAssertGreaterThan(value, 200, "\(family) cell \(p.item) at \(pt)") }
                    else if !pm.contains(CGPoint(x: pt.x + 2, y: pt.y)) && !pm.contains(CGPoint(x: pt.x - 2, y: pt.y)) && !pm.contains(CGPoint(x: pt.x, y: pt.y + 2)) && !pm.contains(CGPoint(x: pt.x, y: pt.y - 2)) {
                        XCTAssertLessThan(value, 50, "\(family) cell \(p.item) at \(pt)")
                    }
                }
            }
        }
    }

    func testGridPlacementIsTheOldCellFrames() {
        let rects = Layout.templates(count: 5)[0].rects, canvas = CanvasAspect.portrait.size
        var style = CollageStyle()
        style.spacing = 10
        let placed = placedCells(.grid(rects), in: canvas, style: style)
        XCTAssertEqual(placed.map(\.frame), rects.map { cellFrame($0, in: canvas, gap: style.gap(canvas.width)) })
        XCTAssert(placed.allSatisfy { $0.mask == nil && $0.rotation == 0 && $0.photo == $0.frame })
        style.cornerRadius = 12
        XCTAssert(placedCells(.grid(rects), in: canvas, style: style).allSatisfy { $0.mask != nil })
    }

    func testAddingAndRemovingRegeneratesTheFamily() {
        var t = FreeTemplate(.honeycomb, count: 5, aspect: .square)
        t.background = ["#112233", "#445566"]
        t.cells[0].rotation = 30 // an Arrange edit
        let grown = t.regenerated(count: 6), shrunk = t.regenerated(count: 4)
        XCTAssertEqual(grown.family, .honeycomb); XCTAssertEqual(grown.cells.count, 6); XCTAssertEqual(grown.background, t.background)
        XCTAssertEqual(shrunk, FreeTemplate(.honeycomb, count: 4, aspect: .square, background: t.background))
        let story = t.regenerated(count: 5, aspect: .story)
        XCTAssertEqual(story.aspect, .story)
        XCTAssertEqual(story.cells, FreeTemplate(.honeycomb, count: 5, aspect: .story).cells)
    }
}
