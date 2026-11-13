import XCTest

/// A first-time user's walk through every screen, a screenshot at each step, into $LL_UX_DIR (default
/// /tmp/liveloom-shots/ux/run): a fresh install with no key, then the Claude extras with the DEBUG fake key (nothing is
/// sent), then the main screens at XXL text. Tap-to-response times are logged as "LL time"; scrolling hitches by
/// testScrollSmoothness. Picks are the newest items in the library (add test media first; see the commit notes).
extension WalkthroughUITests {
    var uxDir: URL {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LL_UX_DIR"] ?? "/tmp/liveloom-shots/ux/run")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The picker grid's bottom: iPad's popover ends well above the window's, with Sort and Filter over its last row.
    var pickerBottom: CGFloat { min(window.maxY, el("photosView_content_scroll_view").frame.maxY) }

    /// Picks the newest `n` library items in date order (the last `n` in the picker), then confirms.
    func pickNewest(_ n: Int, file: StaticString = #filePath, line: UInt = #line) {
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        guard photos.firstMatch.waitForExistence(timeout: 60) else { return XCTFail("picker photos not found", file: file, line: line) }
        sleep(3) // a fresh install's picker slides its grid down under a privacy note after it appears
        // A short screen (iPhone Duo) holds fewer than `n`: the rest come from further down the grid, scrolled into view.
        var need = n
        for _ in 0..<4 where need > 0 {
            if need < n {
                let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.55)) // vertical drags scroll, they don't select
                c.press(forDuration: 0.01, thenDragTo: c.withOffset(CGVector(dx: 0, dy: -250)), withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            let count = photos.count
            // snapshot() gives .zero rather than failing for a cell the grid counts but hasn't made yet (iPad's large picker).
            let frames = (0..<count).map { (try? photos.element(boundBy: $0).snapshot().frame) ?? .zero }
            print("LL picker \(count) items: " + frames.map { "\(Int($0.minY))" }.joined(separator: ","))
            // Near each thumbnail's top (the bottom row sits partly under the picker's toolbar); again lower down if missed.
            // Only thumbnails on screen: the grid can extend under the privacy note above and the toolbar below.
            // Left of centre last: on iPhone Duo the status strip covers the right column's centres.
            // iPad's picker can drop a cell from the query between taps: it counts as selected, so no second tap undoes the first.
            func selected(_ i: Int) -> Bool { (try? photos.element(boundBy: i).snapshot().isSelected) ?? true }
            let visible = (0..<count).filter { frames[$0].minY > 150 && frames[$0].midY < pickerBottom - 60 && !selected($0) }
            let wanted = Array(visible.suffix(need))
            for (dx, dy) in [(0.5, 0.15), (0.5, 0.5), (0.5, 0.3), (0.25, 0.3)] {
                for i in wanted where !selected(i) {
                    photos.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
                }
            }
            print("LL picker selected \(wanted.filter(selected).count) of \(need)")
            need -= wanted.count
        }
        let confirm = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Done", "Add"], ["Done", "Add"])).firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("picker confirm not found", file: file, line: line) }
        confirm.tap()
    }

    /// Seconds from `action` until `until` holds, polled every 10 ms; logged as "LL time <name>".
    @discardableResult
    func timed(_ name: String, _ action: () -> Void, until: () -> Bool, timeout: Double = 120) -> Double {
        let start = Date()
        action()
        while !until() && Date().timeIntervalSince(start) < timeout { usleep(10_000) }
        let t = Date().timeIntervalSince(start)
        print("LL time \(name): \(String(format: "%.3f", t)) s")
        return t
    }

    /// New collage: from the top row where it is, else from More.
    func tapNewCollage() {
        let b = el("newCollageButton")
        if !(b.exists && b.isHittable) { el("moreExportsButton").tap(); _ = b.waitForExistence(timeout: 5) }
        b.tap()
    }

    func allowPhotos() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for b in ["Allow", "Allow Full Access", "OK"] where springboard.buttons[b].exists { springboard.buttons[b].firstMatch.tap() }
    }

    func waitForResult(_ timeout: Double = 300) -> Bool {
        let result = el("resultView"), deadline = Date().addingTimeInterval(timeout)
        while !result.exists && Date() < deadline { allowPhotos(); sleep(1) }
        return result.exists
    }

    @objc func testUXWalk() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        shotDir = uxDir
        addUIInterruptionMonitor(withDescription: "Photos") { alert in
            for b in ["Allow", "Allow Full Access", "OK"] where alert.buttons[b].exists { alert.buttons[b].firstMatch.tap(); return true }
            return false
        }
        app.launchArguments = ["-UITesting"] // run on a fresh install (uninstall first): the intro shows
        app.launch()

        // Intro
        let next = el("onboardingNext")
        if next.waitForExistence(timeout: 10) { // a fresh install; in a full suite run the intro may be seen already
            sleep(1); shot("intro-1")
            next.tap(); sleep(1); shot("intro-2")
            next.tap(); sleep(1); shot("intro-3")
            next.tap()
        }
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        sleep(1); shot("hero")

        // Choose 6
        el("pickButton").tap()
        var cellsShown = 0.0
        pickNewest(6)
        cellsShown = timed("pick-confirm-to-6-cells", {}, until: { el("cell-5").exists })
        XCTAssertTrue(el("cell-5").exists, "6 cells did not appear")
        shot("main-6")
        _ = cellsShown

        // Layout: category and template
        timed("tab-layout", { el("tab-layout").tap() }, until: { el("templateStrip").exists })
        sleep(1); shot("tab-layout")
        if el("templateCategory-Shapes").exists {
            el("templateCategory-Shapes").tap(); sleep(1); shot("layout-shapes")
            if el("freeTemplate-hearts").exists { el("freeTemplate-hearts").tap(); sleep(1); shot("layout-hearts") }
            el("templateCategory-Grid").tap()
        }
        let third = labeled("label BEGINSWITH %@", "Layout 3 of")
        if third.exists { third.tap(); sleep(1); shot("layout-template-3") }
        for tab in ["style", "text"] {
            timed("tab-\(tab)", { el("tab-\(tab)").tap() }, until: { el("tab-\(tab)").isSelected })
            sleep(1); shot("tab-\(tab)")
        }
        el("tab-text").tap() // closes it
        sleep(1)

        // Edit a photo: crop, filter, caption; then a clip's trim
        let cell0 = el("cell-0")
        timed("cell-tap-to-editor", { cell0.tap() }, until: { el("editorDone").exists })
        sleep(1); shot("editor-photo")
        labeled("label BEGINSWITH %@", "Crop.").pinch(withScale: 2, velocity: 2)
        if app.buttons["Mono"].exists { app.buttons["Mono"].tap() }
        shot("editor-cropped-filter")
        let caption = el("captionField")
        for _ in 0..<3 where caption.exists && !caption.isHittable { app.swipeUp() }
        caption.tap(); caption.typeText("Beach day")
        shot("editor-caption")
        el("editorDone").tap()
        XCTAssertTrue(el("editorDone").waitForNonExistence(timeout: 5))
        let video = labeled("label ENDSWITH %@ AND identifier BEGINSWITH 'cell-'", ", video")
        if video.exists {
            video.tap()
            XCTAssertTrue(el("editorDone").waitForExistence(timeout: 5))
            for _ in 0..<3 where el("trimStart").exists && !el("trimStart").isHittable { app.swipeUp() }
            sleep(1); shot("editor-clip-trim")
            el("editorDone").tap()
            XCTAssertTrue(el("editorDone").waitForNonExistence(timeout: 5))
        }
        shot("caption-on-collage")

        // Text: add, type, font, style, colour
        openTab("text")
        timed("add-text-to-panel", { el("addOverlay-Text").tap() }, until: { el("textPanel").exists })
        el("textPanelText").typeText("Summer 2026")
        shot("text-typing")
        showTextStyles()
        el("textPanelFont-Marker").tap()
        el("textPanelStyleCycle").tap()
        el("textPanelSwatch-Yellow").tap()
        shot("text-styled")
        el("textPanelDone").tap()
        XCTAssertTrue(el("textPanel").waitForNonExistence(timeout: 5))
        // A sticker
        openTab("text")
        el("addOverlay-Shape").tap()
        XCTAssertTrue(el("overlayDone").waitForExistence(timeout: 5))
        sleep(1); shot("sticker-editor")
        el("overlayDone").tap()
        XCTAssertTrue(el("overlayDone").waitForNonExistence(timeout: 5))
        shot("sticker-on-collage")
        if el("tab-text").isSelected { el("tab-text").tap() }

        // Adjust
        el("adjustToggle").tap()
        sleep(1); shot("adjust-on")
        el("cell-1").pinch(withScale: 1.8, velocity: 1)
        shot("adjust-pinched")
        if el("adjustDone").exists { el("adjustDone").tap() } else { el("adjustToggle").tap() }

        // Swap by long-press drag, then by the editor's Swap
        let cell1 = el("cell-1")
        cell0.press(forDuration: 1.2, thenDragTo: cell1, withVelocity: .slow, thenHoldForDuration: 0.8)
        sleep(1); shot("swapped-drag")
        el("cell-2").tap()
        if !el("swapButton").waitForExistence(timeout: 3) { print("LL first tap on a photo didn't open it"); shot("tap-swallowed"); el("cell-2").tap() }
        XCTAssertTrue(el("swapButton").waitForExistence(timeout: 5))
        el("swapButton").tap()
        XCTAssertTrue(el("swapBanner").waitForExistence(timeout: 5))
        sleep(1); shot("swap-banner")
        el("cell-3").tap()
        sleep(1); shot("swapped-editor")

        // Remove, then Undo
        el("cell-4").tap()
        if !el("removeItemButton").waitForExistence(timeout: 3) { el("cell-4").tap() }
        XCTAssertTrue(el("removeItemButton").waitForExistence(timeout: 5))
        shot("editor-remove")
        el("removeItemButton").tap()
        sleep(1); shot("removed")
        if el("autoArrangeUndo").exists { el("autoArrangeUndo").tap(); sleep(1); shot("undone") }

        // Add photos
        el("pickButton").tap()
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        if photos.firstMatch.waitForExistence(timeout: 30) {
            sleep(1)
            let free = (0..<photos.count).last { let p = photos.element(boundBy: $0); return !p.isSelected && p.frame.minY > 150 && p.frame.midY < pickerBottom - 60 }
            photos.element(boundBy: free ?? 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
            let confirm = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Done", "Add"], ["Done", "Add"])).firstMatch
            if confirm.waitForExistence(timeout: 5) { confirm.tap() }
            XCTAssertTrue(el("cell-6").waitForExistence(timeout: 60), "the added photo didn't get a cell")
            sleep(1); shot("added-one")
            if el("autoArrangeUndo").exists { el("autoArrangeUndo").tap(); sleep(1); shot("add-undone") }
        }

        // Create, result, Share
        timed("create-to-result", { el("createButton").tap(); sleep(1); shot("creating") }, until: { waitForResult(1) }, timeout: 300)
        XCTAssertTrue(el("resultView").exists, "no result screen")
        sleep(2); shot("result")
        el("resultShare").tap()
        let save = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Save ' AND label != 'Save to Files'")).firstMatch
        if save.waitForExistence(timeout: 90) { sleep(1); shot("share-sheet") } else { XCTFail("share sheet missing") }
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Close", "Cancel"])).firstMatch
        if close.exists { close.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap() }
        sleep(2)
        el("resultAnother").tap()
        XCTAssertTrue(el("recapButton").waitForExistence(timeout: 10), "Make another didn't go back to the start")
        sleep(1); shot("make-another-hero")

        // Drafts: pick 4, save, start new, reopen
        el("pickButton").tap()
        pickNewest(4)
        XCTAssertTrue(el("cell-3").waitForExistence(timeout: 60))
        el("moreExportsButton").tap()
        sleep(1); shot("more-menu")
        el("saveDraftButton").tap()
        sleep(1); shot("draft-saved")
        tapNewCollage()
        if el("newCollageDiscard").waitForExistence(timeout: 2) { shot("new-confirm"); el("newCollageDiscard").tap() }
        XCTAssertTrue(el("recapButton").waitForExistence(timeout: 10))
        shot("new-collage-hero")
        if el("draftsButton").exists { // reachable from the start screen?
            el("draftsButton").tap()
        } else {
            el("pickButton").tap(); pickNewest(2)
            XCTAssertTrue(el("cell-1").waitForExistence(timeout: 60))
            el("draftsButton").tap()
        }
        XCTAssertTrue(el("draft-0").waitForExistence(timeout: 5), "no draft listed")
        sleep(1); shot("drafts-sheet")
        el("draft-0").tap()
        if el("draftOpenDiscard").waitForExistence(timeout: 2) { el("draftOpenDiscard").tap() }
        XCTAssertTrue(el("cell-3").waitForExistence(timeout: 30), "draft didn't reopen")
        sleep(1); shot("draft-reopened")
        tapNewCollage()
        if el("newCollageDiscard").waitForExistence(timeout: 2) { el("newCollageDiscard").tap() }
        XCTAssertTrue(el("recapButton").waitForExistence(timeout: 10))

        // 2026 Recap: each design, highlight cover, Recap Reel
        el("recapButton").tap()
        pickNewest(12)
        XCTAssertTrue(el("cell-11").waitForExistence(timeout: 120), "12 cells did not appear")
        sleep(2); shot("recap-reveal")
        for design in ["photoDump", "filmReel", "tearOff"] {
            el("recapDesign-\(design)").tap()
            sleep(2); shot("recap-\(design)")
        }
        el("moreExportsButton").tap()
        sleep(1); shot("recap-more-menu")
        el("highlightCoverButton").tap()
        _ = labeled("label BEGINSWITH %@", "Highlight cover saved").waitForExistence(timeout: 20)
        allowPhotos()
        sleep(1); shot("recap-cover-saved")
        el("moreExportsButton").tap()
        XCTAssertTrue(el("recapReelButton").waitForExistence(timeout: 5))
        el("recapReelButton").tap()
        sleep(2); shot("recap-reel-progress")
        XCTAssertTrue(waitForResult(400), "Recap Reel didn't finish")
        sleep(2); shot("recap-reel-result")
        el("resultDone").tap()
        XCTAssertTrue(el("resultView").waitForNonExistence(timeout: 5))

        // About
        el("aboutButton").tap()
        XCTAssertTrue(el("aboutDone").waitForExistence(timeout: 5))
        sleep(1); shot("about")
        app.swipeUp(); sleep(1); shot("about-scrolled")
        el("aboutClaudeRow").tap()
        if el("apiKeyField").waitForExistence(timeout: 5) { shot("about-claude-key"); app.navigationBars["Claude"].buttons["Done"].tap() }
        _ = el("apiKeyField").waitForNonExistence(timeout: 5)
        if !el("aboutDone").exists { app.swipeDown() } // iPhone Duo's short screen hides the bar with Done while About is scrolled
        XCTAssertTrue(el("aboutDone").waitForExistence(timeout: 5), "About's Done missing after the Claude sheet")
        el("aboutDone").tap()
    }

    /// The Claude extras with the DEBUG fake key (nothing is ever sent).
    @objc func testUXWalkFakeKey() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        shotDir = uxDir.appendingPathComponent("fake-key")
        try? FileManager.default.createDirectory(at: shotDir, withIntermediateDirectories: true)
        app.launchArguments = ["-UITesting", "-seenIntro", "YES", "-FakeClaudeKey"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        shot("hero-key")
        el("pickButton").tap()
        pickNewest(6)
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 90))
        sleep(1); shot("main-key")
        XCTAssertTrue(el("tab-magic").exists, "Magic missing with a key")
        openTab("magic")
        sleep(1); shot("tab-magic")
        el("autoArrangeButton").tap()
        _ = el("claudeNote").waitForExistence(timeout: 10)
        sleep(1); shot("auto-arrange-fake")
        el("designButton").tap()
        if el("designDone").waitForExistence(timeout: 5) { shot("design-sheet"); el("designDone").tap() }
        el("tab-magic").tap()
        el("cell-0").tap()
        if el("editorDone").waitForExistence(timeout: 5) {
            sleep(1); shot("editor-suggest")
            el("editorDone").tap()
        }
        if el("claudeSettingsButton").exists {
            el("claudeSettingsButton").tap()
            sleep(1); shot("claude-settings")
            app.navigationBars["Claude"].buttons["Done"].tap()
        }
    }

    /// The main screens at XXL text.
    @objc func testUXWalkLargeText() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        shotDir = uxDir.appendingPathComponent("xxl")
        try? FileManager.default.createDirectory(at: shotDir, withIntermediateDirectories: true)
        app.launchArguments = ["-UITesting", "-seenIntro", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        shot("hero")
        el("pickButton").tap()
        pickNewest(6)
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 90))
        sleep(1); shot("main")
        for tab in ["layout", "style", "text"] { openTab(tab); sleep(1); shot("tab-\(tab)") }
        el("tab-text").tap()
        el("cell-0").tap()
        if el("editorDone").waitForExistence(timeout: 5) { sleep(1); shot("editor"); el("editorDone").tap() }
        openTab("text")
        el("addOverlay-Text").tap()
        if el("textPanel").waitForExistence(timeout: 5) { el("textPanelText").typeText("Hi"); shot("text-panel"); el("textPanelDone").tap() }
        el("aboutButton").tap()
        if el("aboutDone").waitForExistence(timeout: 5) { sleep(1); shot("about"); el("aboutDone").tap() }
    }

    /// Tap-to-response times, each three times, next to the query's own cost (a check of something already on screen).
    @objc func testTapTimings() throws {
        app.launchArguments = ["-UITesting", "-seenIntro", "YES"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        el("pickButton").tap()
        pickNewest(6)
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 90))
        sleep(3)
        for k in 0..<3 {
            timed("baseline-query-\(k)", {}, until: { el("createButton").exists })
            timed("baseline-tap-\(k)", { el("statusLabel").tap() }, until: { el("createButton").exists }) // a tap that changes nothing
            for tab in ["layout", "style", "text"] {
                timed("tab-\(tab)-\(k)", { el("tab-\(tab)").tap() }, until: { el("tab-\(tab)").isSelected })
            }
            el("tab-text").tap()
            timed("cell-to-editor-\(k)", { el("cell-0").tap() }, until: { el("editorDone").exists })
            timed("editor-done-\(k)", { el("editorDone").tap() }, until: { !el("editorDone").exists })
            timed("adjust-on-\(k)", { el("adjustToggle").tap() }, until: { el("adjustToggle").value as? String == "1" || el("adjustBanner").exists })
            if el("adjustDone").exists { el("adjustDone").tap() } else { el("adjustToggle").tap() }
            sleep(1)
        }
    }

    /// Scrolling hitches (XCTOSSignpostMetric) in the template strip, the Style panel and the editor's controls.
    @objc func testScrollSmoothness() throws {
        app.launchArguments = ["-UITesting", "-seenIntro", "YES"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        el("pickButton").tap()
        pickNewest(6)
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 90))
        sleep(3) // proxies made, clips playing
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStop]
        options.iterationCount = 3
        openTab("layout")
        let strip = el("templateStrip")
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            strip.swipeLeft(velocity: .fast)
            stopMeasuring()
            strip.swipeRight(velocity: .fast)
        }
    }

    @objc func testPanelScrollSmoothness() throws {
        app.launchArguments = ["-UITesting", "-seenIntro", "YES"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        el("pickButton").tap()
        pickNewest(6)
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 90))
        sleep(3)
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStop]
        options.iterationCount = 3
        openTab("style")
        let panel = el("panelScroll")
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            panel.swipeUp(velocity: .fast)
            stopMeasuring()
            panel.swipeDown(velocity: .fast)
        }
    }

    @objc func testEditorScrollSmoothness() throws {
        app.launchArguments = ["-UITesting", "-seenIntro", "YES"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        el("pickButton").tap()
        pickNewest(6)
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 90))
        sleep(3)
        let video = labeled("label ENDSWITH %@ AND identifier BEGINSWITH 'cell-'", ", video")
        (video.exists ? video : el("cell-0")).tap()
        XCTAssertTrue(el("editorDone").waitForExistence(timeout: 5))
        sleep(2)
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStop]
        options.iterationCount = 3
        let filters = el("filterStrip")
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            filters.swipeLeft(velocity: .fast)
            stopMeasuring()
            filters.swipeRight(velocity: .fast)
        }
    }
}
