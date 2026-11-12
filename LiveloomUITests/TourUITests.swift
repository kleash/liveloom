import XCTest

extension WalkthroughUITests {
    /// The redesign's tour: the intro (from About's Show intro), the empty-state hero, a 6-item collage with each tab
    /// open, the result screen while it celebrates, landscape, and the Style panel at XL text. Screenshots go to
    /// /tmp/liveloom-shots/redesign/.
    @objc func testTour() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        shotDir = URL(fileURLWithPath: "/tmp/liveloom-shots/redesign")
        try? FileManager.default.createDirectory(at: shotDir, withIntermediateDirectories: true)
        addUIInterruptionMonitor(withDescription: "Photos") { alert in
            for b in ["Allow", "Allow Full Access", "OK"] where alert.buttons[b].exists { alert.buttons[b].firstMatch.tap(); return true }
            return false
        }
        app.launchArguments = ["-UITesting"] // no rating prompt
        app.launch()
        if el("onboardingSkip").waitForExistence(timeout: 5) { // first run on this simulator
            shot("onboarding-first-run")
            el("onboardingSkip").tap()
        }
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        shot("empty-hero")
        XCTAssertTrue(el("recapButton").exists, "the Recap preset is missing from the hero")

        // About, then Show intro: three cards, swiped, then Start
        el("aboutButton").tap()
        XCTAssertTrue(el("aboutPrivacyLink").waitForExistence(timeout: 5), "About lacks the privacy policy")
        XCTAssertTrue(el("aboutSupportLink").exists && el("aboutGitHubLink").exists, "About lacks support or GitHub")
        shot("about")
        el("aboutShowIntro").tap()
        let next = el("onboardingNext")
        XCTAssertTrue(next.waitForExistence(timeout: 5), "Show intro didn't open the intro")
        sleep(1)
        shot("onboarding-1")
        el("onboardingPages").swipeLeft()
        sleep(2)
        shot("onboarding-2")
        el("onboardingPages").swipeLeft()
        sleep(1)
        shot("onboarding-3")
        XCTAssertEqual(next.label, "Start making")
        next.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 5), "Start making didn't close the intro")

        // A 6-item collage, each tab open
        el("pickButton").tap()
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        guard photos.firstMatch.waitForExistence(timeout: 60) else { return XCTFail("picker photos not found") }
        for i in 0..<6 { photos.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        let confirm = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Done", "Add"], ["Done", "Add"])).firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("picker confirm not found") }
        confirm.tap()
        XCTAssertTrue(el("cell-5").waitForExistence(timeout: 90), "6 cells did not appear")
        sleep(2)
        shot("main-6")
        XCTAssertFalse(el("tab-magic").exists, "Magic needs a Claude key")
        for tab in ["layout", "style", "text"] {
            openTab(tab)
            sleep(1)
            shot("tab-\(tab)")
        }
        openTab("layout")
        el("templateCategory-Shapes").tap()
        el("freeTemplate-hearts").tap()
        sleep(1)
        shot("hearts")
        openTab("style")
        let mark = el("markToggle")
        reveal(mark)
        XCTAssertEqual(mark.value as? String, "0", "the mark must be off by default")
        mark.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap() // the switch, at the row's right end
        XCTAssertEqual(mark.value as? String, "1", "the mark didn't turn on")
        shot("mark-on")

        // Create: the result springs in with confetti
        el("createButton").tap()
        let result = el("resultView")
        XCTAssertTrue(result.waitForExistence(timeout: 240), "result screen missing")
        usleep(600_000)
        shot("result-celebrating")
        XCTAssertTrue(el("resultShare").exists && el("resultAnother").exists, "Share or Make another missing")
        el("resultDone").tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 5))

        // Landscape
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        shot("landscape")
        openTab("style")
        sleep(1)
        shot("landscape-style")
        assertPrimaryControls()
        XCUIDevice.shared.orientation = .portrait
        sleep(2)

        // Make another goes back to the hero
        el("createButton").tap()
        XCTAssertTrue(result.waitForExistence(timeout: 240), "result screen missing")
        el("resultAnother").tap()
        XCTAssertTrue(el("cell-0").waitForNonExistence(timeout: 5), "Make another kept the collage")
        XCTAssertEqual(el("pickButton").label, "Choose Photos")

        // The Recap preset: 12 picks become a 3×4 grid with month captions and the year
        el("recapButton").tap()
        guard photos.firstMatch.waitForExistence(timeout: 60) else { return XCTFail("recap picker didn't open") }
        for i in 0..<12 { photos.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("picker confirm not found") }
        confirm.tap()
        XCTAssertTrue(el("cell-11").waitForExistence(timeout: 120), "12 cells did not appear")
        XCTAssertEqual(el("caption-0").label, "Caption: Jan")
        XCTAssertEqual(el("caption-11").label, "Caption: Dec")
        XCTAssertTrue(el("overlay-0").exists, "the year title is missing")
        sleep(1)
        shot("recap")

        // The four Recap designs, an export of one, and the highlight cover; shots in /tmp/liveloom-shots/recap
        let redesign = shotDir
        shotDir = URL(fileURLWithPath: "/tmp/liveloom-shots/recap")
        try? FileManager.default.createDirectory(at: shotDir, withIntermediateDirectories: true)
        XCTAssertTrue(el("recapDesignPicker").exists, "the Recap's design picker is missing")
        XCTAssertTrue(el("recapDesign-reveal").isSelected, "the reveal isn't the default")
        for design in ["photoDump", "filmReel", "tearOff", "reveal"] {
            el("recapDesign-\(design)").tap()
            XCTAssertTrue(el("recapDesign-\(design)").isSelected, "\(design) didn't take")
            XCTAssertEqual(el("caption-0").label.lowercased(), "caption: jan", "\(design): January's caption")
            XCTAssertEqual(el("caption-11").label.lowercased(), "caption: dec", "\(design): December's caption")
            sleep(2)
            shot("app-\(design)")
        }
        el("recapDesign-tearOff").tap()
        el("createButton").tap()
        XCTAssertTrue(result.waitForExistence(timeout: 300), "the Recap's result screen is missing")
        usleep(800_000)
        shot("app-tearOff-result")
        el("resultDone").tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 5))
        el("moreExportsButton").tap()
        let cover = el("highlightCoverButton")
        XCTAssertTrue(cover.waitForExistence(timeout: 5), "Save highlight cover is missing from the More menu")
        XCTAssertTrue(el("recapReelButton").exists, "Save Recap Reel is missing from the More menu")
        cover.tap()
        XCTAssertTrue(labeled("label BEGINSWITH %@", "Highlight cover saved").waitForExistence(timeout: 20), "the highlight cover wasn't saved")
        shot("app-cover-saved")
        shotDir = redesign

        // XL text: the toolbar and the Style panel still fit
        app.terminate()
        app.launchArguments = ["-UITesting", "-seenIntro", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        app.launch()
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        shot("xl-hero")
        el("pickButton").tap()
        guard photos.firstMatch.waitForExistence(timeout: 60) else { return XCTFail("picker photos not found") }
        for i in 0..<4 { photos.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("picker confirm not found") }
        confirm.tap()
        XCTAssertTrue(el("cell-3").waitForExistence(timeout: 60), "4 cells did not appear")
        openTab("style")
        sleep(1)
        shot("xl-style")
        assertPrimaryControls()
        for id in ["tab-layout", "tab-text", "moreExportsButton", "draftsButton"] { assertOnScreen(id) }

        // New collage (in More): unsaved picks ask first; Discard goes back to the hero
        el("moreExportsButton").tap()
        XCTAssertTrue(el("newCollageButton").waitForExistence(timeout: 5), "New collage missing from More")
        el("newCollageButton").tap()
        let discard = el("newCollageDiscard")
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "New collage didn't ask about the unsaved collage")
        shot("new-collage-confirm")
        discard.tap()
        XCTAssertTrue(el("recapButton").waitForExistence(timeout: 5), "New collage didn't go back to the hero")
        XCTAssertFalse(el("cell-0").exists, "New collage kept cells")
    }
}
