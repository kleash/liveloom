import XCTest

#if DEBUG
extension WalkthroughUITests {
    /// Picks the newest `n` of the screenshot media, oldest first, by their picker labels ("Live Photo, 01 December, ...":
    /// redate-media.swift dates them 1 December this year, so no year shows), so no other library item can be picked.
    func pickScreenshotMedia(_ n: Int) {
        let all = app.images.matching(identifier: "PXGGridLayout-Info")
        guard all.firstMatch.waitForExistence(timeout: 60) else { return XCTFail("picker photos not found") }
        sleep(3)
        func ours() -> [String] {
            (0..<all.count).compactMap { try? all.element(boundBy: $0).snapshot().label }
                .filter { $0.hasPrefix("Live Photo") && $0.contains("December")
                    && $0.range(of: #"\b(19|20)\d\d\b"#, options: .regularExpression) == nil }
        }
        func onScreen(_ e: XCUIElement) -> Bool { e.exists && e.frame.minY > 150 && e.frame.midY < window.maxY - 60 }
        // Scrolls the grid by `dy` points (negative: on to older items); vertical drags scroll, they don't select.
        func scroll(_ dy: CGFloat) {
            let c = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.55))
            c.press(forDuration: 0.01, thenDragTo: c.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        // The grid lists newest first, the media a minute apart. A short screen (iPhone Duo) holds fewer than 12, so scroll on
        // to older ones until `n` are known; each new find is older than the ones before it.
        var labels: [String] = []
        for _ in 0..<4 {
            for l in ours() where !labels.contains(l) { labels.append(l) }
            if labels.count >= n { break }
            scroll(-250)
        }
        guard labels.count >= n else { return XCTFail("found \(labels.count) screenshot media, need \(n)") }
        // Oldest first: the pick order is the cell order. Picker thumbnails aren't hittable to XCUITest, so each is brought on
        // screen and tapped by coordinate, as pickNewest does.
        for label in labels.prefix(n).reversed() {
            let p = all.matching(NSPredicate(format: "label == %@", label)).firstMatch
            for _ in 0..<4 where !onScreen(p) { scroll(p.exists && p.frame.midY > window.midY ? -150 : 150) }
            guard onScreen(p) else { return XCTFail("\(label) is off screen") }
            for (dx, dy) in [(0.5, 0.5), (0.5, 0.15), (0.25, 0.5)] where !p.isSelected { // left of centre last: the Duo's status strip
                p.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
            }
            guard p.isSelected else { return XCTFail("\(label) not selected") }
        }
        app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Done", "Add"], ["Done", "Add"])).firstMatch.tap()
    }

    /// Raw App Store / README screenshots into $LL_SHOTS_DIR (default /tmp/liveloom-shots/appstore/<device>). Skipped
    /// unless LL_SCREENSHOTS=1 (pass TEST_RUNNER_LL_SCREENSHOTS=1 to xcodebuild). Picks only the screenshot media, added
    /// with redate-media.swift first (see appstore/screenshots.md). Never shoots the picker.
    @objc func testScreenshots() throws {
        continueAfterFailure = false // a failed pick must not go on to shoot other library photos
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["LL_SCREENSHOTS"] == "1", "set LL_SCREENSHOTS=1 to take the App Store screenshots")
        let dir = URL(fileURLWithPath: env["LL_SHOTS_DIR"] ?? "/tmp/liveloom-shots/appstore/" + (env["SIMULATOR_DEVICE_NAME"] ?? "device"))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func raw(_ name: String) {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name + ".png"))
        }
        XCUIDevice.shared.orientation = .portrait
        addUIInterruptionMonitor(withDescription: "Photos") { alert in
            for b in ["Allow", "Allow Full Access", "OK"] where alert.buttons[b].exists { alert.buttons[b].firstMatch.tap(); return true }
            return false
        }
        app.launchArguments = ["-UITesting", "-seenIntro", "YES"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        sleep(2); raw("hero")

        // Six photos in Arches, with a title
        el("pickButton").tap()
        pickScreenshotMedia(6)
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 120), "6 cells did not appear")
        sleep(3)
        openTab("layout")
        el("templateCategory-Shapes").tap()
        el("freeTemplate-arches").tap()
        sleep(2); raw("layout")
        openTab("text")
        el("addOverlay-Text").tap()
        XCTAssertTrue(el("textPanel").waitForExistence(timeout: 5))
        el("textPanelText").typeText("Island days")
        el("textPanelFont-Marker").tap()
        showTextStyles()
        el("textPanelSwatch-Yellow").tap()
        sleep(1); raw("text")
        el("textPanelDone").tap()
        XCTAssertTrue(el("textPanel").waitForNonExistence(timeout: 5))
        if el("tab-text").isSelected { el("tab-text").tap() }
        sleep(3); raw("collage")

        // The editor's filmstrip trimmer
        el("cell-0").tap()
        XCTAssertTrue(el("editorDone").waitForExistence(timeout: 5))
        for _ in 0..<3 where el("trimStart").exists && !el("trimStart").isHittable { app.swipeUp() }
        sleep(3); raw("trim")
        el("editorDone").tap()
        XCTAssertTrue(el("editorDone").waitForNonExistence(timeout: 5))

        // Create: progress, then the result
        el("createButton").tap()
        sleep(1); raw("creating")
        XCTAssertTrue(waitForResult(), "no result screen")
        sleep(2); raw("result")
        el("resultAnother").tap()
        XCTAssertTrue(el("recapButton").waitForExistence(timeout: 10))

        // 2026 Recap: the design picker, the tear-off calendar mid-tear and settled, then its export
        el("recapButton").tap()
        pickScreenshotMedia(12)
        XCTAssertTrue(el("cell-11").waitForExistence(timeout: 180), "12 cells did not appear")
        sleep(3)
        el("recapDesign-photoDump").tap()
        sleep(8); raw("recap-designs") // the photos fly in for a few seconds; slower on a busy simulator
        el("recapDesign-tearOff").tap()
        for (i, ms) in [300, 300, 300, 300, 300, 400, 400].enumerated() { usleep(useconds_t(ms * 1000)); raw("recap-tearing-\(i)") }
        sleep(5); raw("recap-tearoff")
        el("createButton").tap()
        XCTAssertTrue(waitForResult(400), "the Recap didn't finish")
        sleep(2); raw("recap-result")
        el("resultDone").tap()
    }
}
#endif
