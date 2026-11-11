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

    /// The fraction of the canvas the photos cover (masked shapes, sampled on a grid) and the cells' bounding box as
    /// fractions of the canvas width and height.
    private func coverage(_ t: FreeTemplate) -> (photo: Double, width: Double, height: Double) {
        let size = CGSize(width: 120, height: 120 * t.aspect.size.height / t.aspect.size.width)
        let placed = placedCells(.free(t), in: size, style: CollageStyle())
        var hit = 0, total = 0
        for y in stride(from: 0.5, to: size.height, by: 1) {
            for x in stride(from: 0.5, to: size.width, by: 1) {
                let p = CGPoint(x: x, y: y)
                total += 1
                if placed.contains(where: { $0.photo.contains(p) && ($0.mask?.contains(p) ?? true) }) { hit += 1 }
            }
        }
        let box = placed.map(\.frame).reduce(CGRect.null) { $0.union($1) }.intersection(CGRect(origin: .zero, size: size))
        return (Double(hit) / Double(total), box.width / size.width, box.height / size.height)
    }

    /// Every family uses the canvas: photos as large as the motif allows and the leftover spread as gaps, not margins.
    /// Thresholds are the measured worst cases less a little. Deliberately sparse: the fixed shapes (circles, hearts,
    /// honeycomb) and the other scrapbook/shape families with 2 or 3 items, which can't span both directions; film and
    /// photo-booth strips, which stay strips with backdrop round them.
    func testFamiliesFillTheCanvas() {
        let minimum: [FreeTemplate.Family: Double] = [.circles: 0.24, .hearts: 0.2, .arches: 0.48, .honeycomb: 0.3, .blobs: 0.28,
                                                      .polaroidScatter: 0.34, .polaroidStack: 0.45, .diagonalBands: 0.9, .slantedGrid: 0.9,
                                                      .waveSplit: 0.9, .filmStrip: 0.4, .photoBooth: 0.37]
        for family in FreeTemplate.Family.allCases {
            var perPhoto: [Int: Double] = [:] // the smallest photo share over the aspects
            for aspect in CanvasAspect.allCases {
                for n in 2...12 {
                    let c = coverage(FreeTemplate(family, count: n, aspect: aspect)), name = "\(family.rawValue) n=\(n) \(aspect.rawValue): \(c)"
                    perPhoto[n] = min(perPhoto[n] ?? 1, c.photo / Double(n))
                    XCTAssertGreaterThanOrEqual(c.photo, minimum[family]!, name)
                    XCTAssertGreaterThanOrEqual(max(c.width, c.height), 0.85, name)
                    if n >= 4 { XCTAssertGreaterThanOrEqual(min(c.width, c.height), family.category == .film ? 0.7 : 0.85, name) }
                    if n == 8 && aspect == .story { XCTAssertGreaterThanOrEqual(min(c.width, c.height), 0.88, name) }
                }
            }
            // The catalogue's counts: up to largePhotosUpTo every photo keeps about 7% of the canvas, one more and it doesn't.
            let k = family.largePhotosUpTo
            for n in 2...k { XCTAssertGreaterThanOrEqual(perPhoto[n]!, 0.065, "\(family) n=\(n) photos too small for largePhotosUpTo \(k)") }
            if k < 12 { XCTAssertLessThan(perPhoto[k + 1]!, 0.075, "\(family): largePhotosUpTo \(k) could be higher") }
        }
        // The reported case: 8 arches on 9:16 now span the canvas.
        let arches = coverage(FreeTemplate(.arches, count: 8, aspect: .story))
        XCTAssertGreaterThan(arches.photo, 0.65, "\(arches)")
        XCTAssertGreaterThan(arches.width, 0.88, "\(arches)")
    }

    /// Title space: grid and free layouts are generated in what the bands leave, so they shrink and a header text sits
    /// on backdrop.
    func testTitleSpaceShrinksTheLayoutBelowTheHeader() {
        let canvas = CanvasAspect.story.size
        var style = CollageStyle()
        let rects = Layout.templates(count: 6)[0].rects
        let area = { (cells: [PlacedCell]) in cells.reduce(0) { $0 + $1.photo.width * $1.photo.height } }
        let full = placedCells(.grid(rects), in: canvas, style: style)
        style.titleSpace = .header
        let grid = placedCells(.grid(rects), in: canvas, style: style)
        XCTAssertLessThan(area(grid), area(full) * 0.95)
        let title = Overlay(kind: .text, text: "Phu Quoc with family", background: .light, center: CGPoint(x: 0.5, y: Overlay.centerY(.header, titleSpace: .header)),
                            size: 0.1, rotation: -4)
        let box = overlaySize(title, width: canvas.width)
        let text = CGRect(x: canvas.width / 2 - box.width / 2, y: title.center.y * canvas.height - box.height / 2, width: box.width, height: box.height)
        XCTAssertTrue(grid.allSatisfy { !$0.frame.intersects(text) }, "grid under the title")
        for family in FreeTemplate.Family.allCases {
            for space in [TitleSpace.header, .footer, .both] {
                let t = FreeTemplate(family, count: 8, aspect: .story, titleSpace: space)
                XCTAssertEqual(t.space, space)
                let placed = placedCells(.free(t), in: canvas, style: CollageStyle())
                XCTAssertLessThan(area(placed), area(placedCells(.free(FreeTemplate(family, count: 8, aspect: .story)), in: canvas, style: CollageStyle())))
                for p in placed {
                    let b = rotatedBounds(p)
                    XCTAssertGreaterThanOrEqual(b.minY, space.top(TitleSpace.defaultSize) * canvas.height - 1, "\(family) \(space) cell \(p.item) in the header")
                    XCTAssertLessThanOrEqual(b.maxY, (1 - space.bottom(TitleSpace.defaultSize)) * canvas.height + 1, "\(family) \(space) cell \(p.item) in the footer")
                    if space != .footer { XCTAssertFalse(b.intersects(text), "\(family) cell \(p.item) under the title") }
                }
            }
        }
        // Regenerating keeps the title space unless told otherwise; none stores nothing, so older templates compare equal.
        let t = FreeTemplate(.arches, count: 5, aspect: .square, titleSpace: .footer)
        XCTAssertEqual(t.regenerated(count: 6).space, .footer)
        XCTAssertEqual(t.regenerated(count: 5, titleSpace: TitleSpace.none), FreeTemplate(.arches, count: 5, aspect: .square, background: t.background))
        XCTAssertNil(FreeTemplate(.arches, count: 5, aspect: .square).titleSpace)
    }

    /// The band height: grids and free templates leave exactly `size` of the canvas per band, and a template keeps its size.
    func testTitleSpaceSizeSetsTheBandHeight() {
        let canvas = CanvasAspect.story.size, rects = Layout.templates(count: 4)[0].rects
        for size in [TitleSpace.sizes.lowerBound, TitleSpace.defaultSize, TitleSpace.sizes.upperBound] {
            var style = CollageStyle()
            style.titleSpace = .both
            style.titleSpaceSize = size
            let grid = placedCells(.grid(rects), in: canvas, style: style)
            XCTAssertEqual(grid.map(\.frame.minY).min()!, size * canvas.height, accuracy: 1e-6)
            XCTAssertEqual(grid.map(\.frame.maxY).max()!, (1 - size) * canvas.height, accuracy: 1e-6)
            let t = FreeTemplate(.diagonalBands, count: 4, aspect: .story, titleSpace: .header, titleSpaceSize: size)
            XCTAssertEqual(t.cells.map(\.frame.minY).min()!, size, accuracy: 1e-9)
            XCTAssertEqual(t.regenerated(count: 5).spaceSize, size)
            XCTAssertEqual(Overlay.centerY(.header, titleSpace: .header, size: size), size / 2)
        }
        XCTAssertEqual(CollageStyle().titleSpaceSize, 0.09)
        XCTAssertNil(FreeTemplate(.arches, count: 5, aspect: .square, titleSpaceSize: 0.2).titleSpaceSize, "no title space stores no size")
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

    /// Adjust mode's frame handles: the move handle keeps half the cell on the canvas; the corner handle scales the cell
    /// about its centre by the corner's distance and turns it by the corner's angle.
    func testFrameHandlesMoveResizeAndTurn() {
        let canvas = CGSize(width: 400, height: 400)
        let cell = FreeTemplate.Cell(frame: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        XCTAssertEqual(cell.moved(by: CGSize(width: 40, height: -20), canvas: canvas).frame.origin, CGPoint(x: 0.35, y: 0.2))
        XCTAssertEqual(cell.moved(by: CGSize(width: 4000, height: -4000), canvas: canvas).frame.origin, CGPoint(x: 0.75, y: -0.25))
        // The corner is 100, 100 from the centre: out to 150, 150 is 1.5x; to -100, 100 is a quarter turn clockwise.
        let bigger = cell.resized(cornerBy: CGSize(width: 50, height: 50), canvas: canvas)
        XCTAssertEqual(bigger.frame.width, 0.75, accuracy: 1e-9)
        XCTAssertEqual(bigger.frame.midX, 0.5, accuracy: 1e-9)
        XCTAssertEqual(bigger.rotation, 0, accuracy: 1e-9)
        let turned = cell.resized(cornerBy: CGSize(width: -200, height: 0), canvas: canvas)
        XCTAssertEqual(turned.rotation, 90, accuracy: 1e-9)
        XCTAssertEqual(turned.frame.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(cell.resized(cornerBy: CGSize(width: -99, height: -99), canvas: canvas).frame.width, 0.08, accuracy: 1e-9, "smallest")
        XCTAssertEqual(cell.resized(cornerBy: CGSize(width: 900, height: 900), canvas: canvas).frame.width, 1.5, accuracy: 1e-9, "largest")
    }
}
