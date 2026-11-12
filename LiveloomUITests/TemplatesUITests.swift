import XCTest

extension WalkthroughUITests {
    /// The free templates: each category's chip and a template in it, the editor from a shaped cell, Arrange moving a
    /// cell, and a Live Photo exported from a scrapbook template. Screenshots go where the walkthrough's go.
    @objc func testTemplates() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        addUIInterruptionMonitor(withDescription: "Photos") { alert in
            for b in ["Allow", "Allow Full Access", "OK"] where alert.buttons[b].exists { alert.buttons[b].firstMatch.tap(); return true }
            return false
        }
        app.launchArguments += ["-seenIntro", "YES", "-UITesting"] // the first-run intro has its own test (TourUITests)
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        el("pickButton").tap()
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        guard photos.firstMatch.waitForExistence(timeout: 60) else { return XCTFail("picker photos not found") }
        for i in 0..<4 { photos.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let confirm = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Done", "Add"], ["Done", "Add"])).firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("picker confirm not found") }
        confirm.tap()
        XCTAssertTrue(el("cell-3").waitForExistence(timeout: 60), "4 cells did not appear")

        // Each category, then a template in it; Grid still lists the band layouts.
        let picks = [("Shapes", "hearts"), ("Splits", "waveSplit"), ("Film", "filmStrip"), ("Scrapbook", "polaroidScatter")]
        for (category, family) in picks {
            openTab("layout")
            let chip = el("templateCategory-\(category)")
            reveal(chip)
            chip.tap()
            XCTAssertTrue(chip.isSelected, "\(category) chip not selected")
            let thumb = el("freeTemplate-\(family)")
            XCTAssertTrue(thumb.waitForExistence(timeout: 5), "\(family) thumbnail missing")
            let before = frames()
            thumb.tap()
            XCTAssertTrue(thumb.isSelected, "\(family) not selected")
            XCTAssertNotEqual(frames(), before, "\(family) didn't change the cells")
            openTab("style")
            XCTAssertFalse(el("spacingSlider").exists, "spacing applies only to grids")
            XCTAssertFalse(el("saveCurrentTemplateButton").exists, "Save as Template is for grids")
            XCTAssertTrue(el("gradientPicker").exists, "gradient colour missing")
            reveal(el("cell-0"))
            shot("template-\(category.lowercased())-\(family)")
        }
        // Title space keeps a band free of photos, so the layout gets shorter.
        openTab("style")
        let titleSpace = el("titleSpacePicker")
        reveal(titleSpace)
        let full = frames()
        titleSpace.tap()
        let header = app.buttons["Header"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5), "title space choices missing")
        header.tap()
        reveal(el("cell-0"))
        let span = { (f: [CGRect]) in f.reduce(f[0]) { $0.union($1) }.height } // scroll-independent
        XCTAssertLessThan(span(frames()), span(full) * 0.95, "header title space didn't shrink the layout")
        shot("template-title-space-header")
        reveal(titleSpace)
        titleSpace.tap()
        app.buttons["None"].firstMatch.tap()
        openTab("layout")
        el("templateCategory-Grid").tap()
        XCTAssertTrue(labeled("label BEGINSWITH %@", "Layout 1 of").waitForExistence(timeout: 5), "grid templates missing")
        shot("template-grid-chips")

        // A shaped cell opens the editor as before.
        el("templateCategory-Shapes").tap()
        el("freeTemplate-honeycomb").tap()
        let cell0 = el("cell-0"), cell1 = el("cell-1")
        reveal(cell0)
        cell0.tap()
        let done = el("editorDone")
        XCTAssertTrue(done.waitForExistence(timeout: 5), "editor didn't open from a hexagon")
        shot("template-editor")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))

        // Adjust: tap a cell for its handles, drag the move handle to move it and the corner one to resize it.
        let adjust = el("adjustToggle")
        reveal(adjust)
        adjust.tap()
        cell1.tap()
        let move = el("frameMove"), resize = el("frameResize")
        XCTAssertTrue(move.waitForExistence(timeout: 5) && resize.exists, "no frame handles on the tapped cell")
        let before = cell1.frame
        let grab = move.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grab.press(forDuration: 0.1, thenDragTo: grab.withOffset(CGVector(dx: 30, dy: 20)))
        XCTAssertNotEqual(cell1.frame, before, "the move handle didn't move the cell")
        let moved = cell1.frame
        let corner = resize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        corner.press(forDuration: 0.1, thenDragTo: corner.withOffset(CGVector(dx: 30, dy: 30)))
        XCTAssertGreaterThan(cell1.frame.width, moved.width, "the corner handle didn't enlarge the cell")
        shot("template-arranged")
        XCTAssertTrue(el("adjustBanner").exists, "Adjust doesn't say what to do")
        el("adjustDone").tap()
        XCTAssertFalse(move.exists, "handles stayed after Adjust")

        // A Live Photo from a scrapbook template.
        el("templateCategory-Scrapbook").tap()
        el("freeTemplate-polaroidStack").tap()
        createAndCheckResult("scrapbook")
    }
}
