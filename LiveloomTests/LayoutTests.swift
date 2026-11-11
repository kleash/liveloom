import XCTest
@testable import Liveloom

final class LayoutTests: XCTestCase {
    /// Inside the unit square, no overlaps, and the areas add up to the whole square (gaps are applied at draw time).
    private func assertTiling(_ rects: [CGRect], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let e: CGFloat = 1e-6
        var area: CGFloat = 0
        for (i, r) in rects.enumerated() {
            XCTAssert(r.minX >= -e && r.minY >= -e && r.maxX <= 1 + e && r.maxY <= 1 + e && r.width > 0 && r.height > 0, "\(message): rect \(i) \(r) outside", file: file, line: line)
            area += r.width * r.height
            for s in rects[(i + 1)...] {
                let o = r.intersection(s)
                XCTAssert(o.isNull || o.width * o.height < e, "\(message): \(r) overlaps \(s)", file: file, line: line)
            }
        }
        XCTAssertEqual(area, 1, accuracy: 1e-6, "\(message): doesn't cover", file: file, line: line)
    }

    func testTemplatesAreDistinctValidTilings() {
        var counts: [String] = []
        for n in 2...12 {
            let templates = Layout.templates(count: n)
            counts.append("n=\(n): \(templates.count)")
            XCTAssertGreaterThanOrEqual(templates.count, 10, "n=\(n)")
            let keys = templates.map { $0.rects.map { "\(Int(($0.minX * 1e4).rounded())),\(Int(($0.minY * 1e4).rounded())),\(Int(($0.width * 1e4).rounded())),\(Int(($0.height * 1e4).rounded()))" }.sorted() }
            XCTAssertEqual(Set(keys).count, templates.count, "n=\(n) has duplicates")
            for (t, layout) in templates.enumerated() {
                XCTAssertEqual(layout.rects.count, n)
                assertTiling(layout.rects, "n=\(n) template \(t)")
            }
        }
        print("TEMPLATE COUNTS " + counts.joined(separator: ", "))
    }

    func testDividerDragsKeepTilingAndClamp() {
        for n in [2, 3, 5, 12] {
            for template in Layout.templates(count: n) {
                for delta: CGFloat in [-2, -0.3, 0.07, 0.4, 2] {
                    for b in 0..<(template.bands.count - 1) {
                        var l = template
                        l.moveBandDivider(b, by: delta)
                        check(l, "n=\(n) band \(b) by \(delta)")
                    }
                    for (b, band) in template.bands.enumerated() {
                        for j in 0..<(band.cells.count - 1) {
                            var l = template
                            l.moveCellDivider(band: b, j, by: delta)
                            check(l, "n=\(n) band \(b) cell \(j) by \(delta)")
                        }
                    }
                }
            }
        }
        // A drag moves the divider by the requested amount when unclamped.
        var l = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1]), .init(weight: 1, cells: [1, 1])])
        l.moveBandDivider(0, by: 0.2)
        XCTAssertEqual(l.rects[0].height, 0.7, accuracy: 1e-9)
        l.moveCellDivider(band: 1, 0, by: -0.25)
        XCTAssertEqual(l.rects[1].width, 0.25, accuracy: 1e-9)
    }

    private func check(_ l: Layout, _ message: String) {
        assertTiling(l.rects, message)
        for r in l.rects {
            XCTAssertGreaterThanOrEqual(min(r.width, r.height), Layout.minFraction - 1e-9, "\(message): \(r) below min size")
        }
    }

    func testCreatorEditsKeepLimitsAndTiling() {
        var l = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1, 1])])
        func check(_ step: String) {
            assertTiling(l.rects, step)
            XCTAssert((2...12).contains(l.cellCount) && (1...4).contains(l.bands.count) && l.bands.allSatisfy { (1...4).contains($0.cells.count) }, "\(step): \(l)")
        }
        for _ in 0..<6 { l.addCell(0); check("addCell") }
        XCTAssertEqual(l.bands[0].cells.count, 4)
        for _ in 0..<6 { l.addBand(); check("addBand") }
        XCTAssertEqual(l.bands.count, 4)
        for b in 0..<4 { for _ in 0..<5 { l.addCell(b); check("addCell \(b)") } }
        XCTAssertEqual(l.cellCount, 12)
        l.moveBandDivider(0, by: 0.1)
        check("drag")
        for _ in 0..<20 { l.removeCell(l.bands.count - 1); l.removeBand(l.bands.count - 1); check("remove") }
        XCTAssertEqual(l.cellCount, 2)
        l.removeCell(0)
        l.removeBand(0)
        check("at minimum")
        l.bandsAreRows.toggle()
        check("axis")
    }

    func testRemovingCellReflowsOnlyItsBand() {
        let l = Layout(bandsAreRows: true, bands: [.init(weight: 2, cells: [1, 3]), .init(weight: 1, cells: [1, 2, 1]), .init(weight: 1, cells: [1])])
        let r = l.rects
        // Cell 3 (middle of band 1): its neighbours keep their 1:1 ratio and fill the band; bands 0 and 2 are unchanged.
        let a = l.removing(cell: 3)
        XCTAssertEqual(a.bands.map(\.cells), [[1, 3], [1, 1], [1]])
        XCTAssertEqual(a.bands.map(\.weight), [2, 1, 1])
        assertTiling(a.rects, "removing 3")
        XCTAssertEqual(Array(a.rects[0..<2]), Array(r[0..<2]))
        XCTAssertEqual(a.rects[2].width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(a.rects[2].minY, r[2].minY, accuracy: 1e-9)
        XCTAssertEqual(a.rects[4], r[5]) // later cells shift down by one index
        // The only cell of a band: the band goes and the others share its space in their 2:1 ratio.
        let b = l.removing(cell: 5)
        XCTAssertEqual(b.bands.map(\.cells), [[1, 3], [1, 2, 1]])
        assertTiling(b.rects, "removing 5")
        XCTAssertEqual(b.rects[0].height / b.rects[2].height, 2, accuracy: 1e-9)
        XCTAssertEqual(b.rects.map(\.width), Array(r[0..<5]).map(\.width))
        // Every cell of every template, axis either way.
        for n in [3, 7, 12] {
            for t in Layout.templates(count: n) {
                for i in 0..<n {
                    let m = t.removing(cell: i)
                    XCTAssertEqual(m.cellCount, n - 1)
                    XCTAssertEqual(m.bandsAreRows, t.bandsAreRows)
                    assertTiling(m.rects, "n=\(n) removing \(i)")
                }
            }
        }
    }

    func testSavedTemplatesRoundTripAndMatchCount() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "LayoutTests"))
        defaults.removePersistentDomain(forName: "LayoutTests")
        let three = Layout(bandsAreRows: false, bands: [.init(weight: 2, cells: [1]), .init(weight: 1, cells: [1, 3])])
        let five = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1, 1, 1]), .init(weight: 1.5, cells: [1, 2])])
        Layout.setSaved([three, five], defaults)
        let loaded = Layout.saved(defaults)
        XCTAssertEqual(loaded, [three, five])
        XCTAssertEqual(Layout.templates(count: 3, saved: loaded), [three] + Layout.templates(count: 3)) // what ContentView shows
        XCTAssertEqual(Layout.templates(count: 3, saved: loaded).first, three)
        XCTAssertEqual(Layout.templates(count: 5, saved: loaded).first, five)
        XCTAssertFalse(Layout.templates(count: 4, saved: loaded).contains(three) || Layout.templates(count: 4, saved: loaded).contains(five))
    }

    func testFillFrameAlwaysCoversCell() {
        let cell = CGRect(x: 10, y: 20, width: 300, height: 500)
        for zoom: CGFloat in [1, 2.5, 4] {
            for x: CGFloat in [-1, 0, 1] {
                for y: CGFloat in [-1, 0.3, 1] {
                    let f = fillFrame(media: CGSize(width: 1600, height: 900), cell: cell, zoom: zoom, offset: CGPoint(x: x, y: y))
                    XCTAssert(f.insetBy(dx: -1e-6, dy: -1e-6).contains(cell), "\(zoom) \(x) \(y)")
                }
            }
        }
    }

    func testTrimSpanLimits() throws {
        var item = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8)))
        item.duration = 5
        item.trimEnd = 3
        item.setTrimStart(4.8)
        XCTAssertEqual(item.trimStart, 4.5, accuracy: 1e-9)
        XCTAssertEqual(item.trimEnd, 5, accuracy: 1e-9)
        item.setTrimEnd(0.1)
        XCTAssertEqual(item.trimStart, 0, accuracy: 1e-9)
        XCTAssertEqual(item.trimEnd, 0.5, accuracy: 1e-9)
        item.setTrimEnd(4.9)
        XCTAssertEqual(item.trimStart, 1.9, accuracy: 1e-9) // span capped at 3 s
    }

    func testTrimSpanFollowsLength() throws {
        var item = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8)))
        item.duration = 40
        for length in collageLengths {
            item.trimStart = 0; item.trimEnd = 1
            item.setTrimEnd(35, maxSpan: length)
            XCTAssertEqual(item.trimEnd - item.trimStart, length, accuracy: 1e-9, "end drag caps the span at \(length) s")
            item.setTrimStart(2, maxSpan: length)
            XCTAssertEqual(item.trimEnd, 2 + length, accuracy: 1e-9, "start drag caps the span at \(length) s")
            item.setTrimEnd(2.1, maxSpan: length)
            XCTAssertEqual(item.trimEnd - item.trimStart, 0.5, accuracy: 1e-9, "minimum span stays 0.5 s")
        }
    }
}
