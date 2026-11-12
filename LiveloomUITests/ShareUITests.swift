import XCTest

extension WalkthroughUITests {
    /// Creates a Live Photo, opens Share and taps Save Live Photo: the share sheet must get ONE Live Photo. (The host can
    /// confirm the saved asset is a Live Photo in the simulator's Photos.sqlite: ZASSET.ZKINDSUBTYPE = 2.)
    @objc func testShareLivePhoto() throws {
        shotDir = URL(fileURLWithPath: "/tmp/liveloom-shots/share")
        try? FileManager.default.createDirectory(at: shotDir, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .portrait
        addUIInterruptionMonitor(withDescription: "Photos") { alert in
            for b in ["Allow", "Allow Full Access", "OK"] where alert.buttons[b].exists { alert.buttons[b].firstMatch.tap(); return true }
            return false
        }
        app.launchArguments = ["-UITesting"]
        app.launch()
        if el("onboardingSkip").waitForExistence(timeout: 5) { el("onboardingSkip").tap() }
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        el("pickButton").tap()
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        guard photos.firstMatch.waitForExistence(timeout: 60) else { return XCTFail("picker photos not found") }
        for i in 0..<2 { photos.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let confirm = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Done", "Add"], ["Done", "Add"])).firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("picker confirm not found") }
        confirm.tap()
        XCTAssertTrue(el("cell-1").waitForExistence(timeout: 90), "cells did not appear")
        el("createButton").tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let result = el("resultView")
        let deadline = Date().addingTimeInterval(240)
        while !result.exists && Date() < deadline { // grant Photos access when asked
            for b in ["Allow", "Allow Full Access"] where springboard.buttons[b].exists { springboard.buttons[b].firstMatch.tap() }
            sleep(2)
        }
        XCTAssertTrue(result.waitForExistence(timeout: 5), "result screen missing")
        XCTAssertEqual(el("resultStatus").label, "Saved to Photos")
        sleep(2)
        el("resultShare").tap()
        // The system names its save action after what it was given: "Save Live Photo" only for one Live Photo.
        let save = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Save ' AND label != 'Save to Files'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 90), "share sheet has no Save action") // a cold simulator's first share sheet is slow
        sleep(1)
        shot("share-sheet")
        print("LL save action: \(save.label)")
        XCTAssertEqual(save.label, "Save Live Photo", "the share sheet didn't get one Live Photo")
        save.tap()
        sleep(5)
        for b in ["Allow", "Allow Full Access", "OK"] where springboard.buttons[b].exists { springboard.buttons[b].firstMatch.tap(); sleep(3) }
        shot("after-save")
        XCTAssertTrue(result.exists, "the result screen closed")
    }
}
