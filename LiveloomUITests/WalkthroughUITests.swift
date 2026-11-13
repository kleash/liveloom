import XCTest

/// One end-to-end walkthrough; screenshots go to the test report and to /tmp/liveloom-shots/<device>[-<LL_SUFFIX>]/.
final class WalkthroughUITests: XCTestCase {
    let app = XCUIApplication()
    lazy var shotDir: URL = {
        let env = ProcessInfo.processInfo.environment
        var name = env["SIMULATOR_DEVICE_NAME"] ?? "device"
        if let suffix = env["LL_SUFFIX"], !suffix.isEmpty { name += "-" + suffix }
        let url = URL(fileURLWithPath: "/tmp/liveloom-shots").appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    var step = 0

    func shot(_ name: String) {
        step += 1
        let label = String(format: "%02d-%@", step, name)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: shotDir.appendingPathComponent(label + ".png"))
        let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        a.name = label
        a.lifetime = .keepAlways
        add(a)
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func labeled(_ format: String, _ args: CVarArg...) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: format, argumentArray: args)).firstMatch
    }
    var window: CGRect { app.windows.firstMatch.frame }

    /// Scrolls the open panel until `e` lies inside it; everything else on the main screen is always in view.
    func reveal(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let panel = el("panelScroll")
        for _ in 0..<10 {
            // A hittable control can still be cut off at the panel's edge (iPhone Duo's 160 pt panel), so its frame decides.
            guard e.exists, panel.exists else { break }
            // Only the panel's content can be out of view (a cell under a sticker isn't hittable either, but is in view).
            let id = e.identifier
            if !id.isEmpty, panel.descendants(matching: .any).matching(identifier: id).count == 0 { break }
            let f = e.frame, p = panel.frame
            let dy: CGFloat = f.maxY > p.maxY - 4 ? -min(f.maxY - p.maxY + 20, p.height * 0.7) : f.minY < p.minY + 4 ? min(p.minY - f.minY + 20, p.height * 0.7) : 0
            if dy == 0 || p.height < 40 { break }
            let start = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5 + dy / p.height)),
                        withVelocity: .slow, thenHoldForDuration: 0.3)
            if e.frame == f { break } // at the panel's end
        }
        XCTAssertTrue(e.exists && (e.isHittable || window.contains(e.frame)), "\(e) not reachable", file: file, line: line)
    }

    /// Opens the toolbar tab `name` (layout, style, text, magic) unless it's open already.
    func openTab(_ name: String) {
        let t = el("tab-\(name)")
        XCTAssertTrue(t.waitForExistence(timeout: 5), "tab \(name) missing")
        // A tap right after a menu closes can be eaten by the dismissal, so retry until the tab is selected.
        for _ in 0..<3 where !t.isSelected {
            t.tap()
            _ = XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "selected == true"), evaluatedWith: t)], timeout: 2)
        }
        XCTAssertTrue(t.isSelected, "tab \(name) didn't open")
    }

    /// A control must be non-empty and lie inside the window once scrolled to.
    func assertOnScreen(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 5), "\(id) missing", file: file, line: line)
        reveal(e, file: file, line: line)
        let f = e.frame
        XCTAssertTrue(f.width > 10 && f.height > 10, "\(id) too small: \(f)", file: file, line: line)
        XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(f), "\(id) \(f) outside window \(window)", file: file, line: line)
    }

    func assertPrimaryControls() {
        assertOnScreen("pickButton")
        // The whole preview must fit the visible height, not just be scrollable into view.
        let preview = el("cell-0")
        XCTAssertTrue(preview.exists)
        let cells = (0..<4).map { el("cell-\($0)").frame }
        let union = cells.reduce(cells[0]) { $0.union($1) }
        XCTAssertLessThanOrEqual(union.height, window.height, "preview \(union) taller than window \(window)")
        assertOnScreen("cell-0")
        assertOnScreen("cell-3")
        assertOnScreen("createButton")
        reveal(el("pickButton"))
    }

    /// Taps Create (or `menuItem` from the More menu), records the export stages, then checks the result screen fits the
    /// window and Done closes it.
    func createAndCheckResult(_ name: String, menuItem: String? = nil, saved: String = "Saved to Photos",
                              file: StaticString = #filePath, line: UInt = #line) {
        let create = el("createButton")
        reveal(create)
        if let menuItem {
            el("moreExportsButton").tap()
            XCTAssertTrue(app.buttons[menuItem].waitForExistence(timeout: 5), "\(menuItem) missing from More", file: file, line: line)
            app.buttons[menuItem].tap()
        } else {
            create.tap()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let exportStage = el("exportStage"), result = el("resultView")
        XCTAssertTrue(exportStage.waitForExistence(timeout: 10) || result.exists, "export stage missing", file: file, line: line)
        var stages: [String] = []
        let deadline = Date().addingTimeInterval(240)
        while Date() < deadline && !result.exists && !el("statusLabel").label.hasPrefix("Error") {
            // snapshot() throws rather than failing when a fast export removes the stage between query and read.
            if let label = try? exportStage.snapshot().label, !label.isEmpty, stages.last != label {
                stages.append(label)
                if stages.count == 1 { reveal(exportStage); shot("export-stage-\(name)") }
            }
            for b in ["Allow", "Allow Full Access"] {
                if springboard.buttons[b].exists { springboard.buttons[b].firstMatch.tap() }
                if app.alerts.buttons[b].exists { app.alerts.buttons[b].firstMatch.tap() }
            }
            if !result.exists { app.swipeUp(velocity: .slow) } // also lets the interruption monitor fire
            sleep(2)
        }
        print("LL export stages \(name): \(stages)")
        if menuItem == nil { // a one-frame photo can finish between polls
            XCTAssertTrue(stages.contains { ["Preparing", "Composing", "Saving"].contains(where: $0.hasPrefix) }, "no export stage shown: \(stages)", file: file, line: line)
        }
        guard result.waitForExistence(timeout: 5) else { return XCTFail("result screen missing: \(el("statusLabel").label)", file: file, line: line) }
        XCTAssertEqual(el("resultStatus").label, saved, file: file, line: line)
        sleep(2) // let the Live Photo load and start playing
        let f = result.frame
        print("LL result \(name): \(f) in window \(window)")
        XCTAssertTrue(f.width > 100 && f.height > 100, "result too small: \(f)", file: file, line: line)
        XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(f), "result \(f) outside window \(window)", file: file, line: line)
        XCTAssertTrue(el("resultShare").exists, "Share missing", file: file, line: line)
        shot("result-\(name)")
        el("resultDone").tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: 5), "Done didn't close the result", file: file, line: line)
        XCTAssertTrue(el("createButton").exists, file: file, line: line)
    }

    /// Where little room is left above the keyboard (iPhone Duo's cover screen), the text panel's style rows wait behind a button.
    func showTextStyles() {
        if el("textPanelMore").exists { el("textPanelMore").tap(); _ = el("textPanelStyleCycle").waitForExistence(timeout: 5) }
    }

    func frames() -> [CGRect] { (0..<4).map { el("cell-\($0)").frame } }

    /// With the text panel open the whole collage lies in the window, above the panel (and the keyboard, if shown).
    func assertPreviewAbovePanel(file: StaticString = #filePath, line: UInt = #line) {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'cell-'")).allElementsBoundByIndex
        // iPad also lists the main screen's cells behind the panel; the panel's own preview comes last, so the last per id wins.
        // Elements off screen (frame .null, seen on iPhone Duo) don't count.
        let cells = Array(Dictionary(all.map { ($0.identifier, $0.frame) }.filter { !$0.1.isEmpty }, uniquingKeysWith: { $1 }).values)
        guard let first = cells.first else { return XCTFail("no cells over the text panel", file: file, line: line) }
        let union = cells.reduce(first) { $0.union($1) }, panel = el("textPanel").frame
        let keyboard = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY : window.maxY
        print("LL text panel: preview \(union) panel \(panel) keyboard top \(keyboard)")
        XCTAssertGreaterThanOrEqual(union.minY, window.minY - 1, "preview above the window", file: file, line: line)
        XCTAssertLessThanOrEqual(union.maxY, min(panel.minY, keyboard) + 1, "preview \(union) under the panel \(panel) or keyboard", file: file, line: line)
    }

    func testWalkthrough() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        addUIInterruptionMonitor(withDescription: "Photos") { alert in
            for b in ["Allow", "Allow Full Access", "OK"] where alert.buttons[b].exists { alert.buttons[b].firstMatch.tap(); return true }
            return false
        }
        app.launchArguments += ["-seenIntro", "YES", "-UITesting"] // the first-run intro has its own test (TourUITests)
        app.launch()

        // 1. Empty state
        XCTAssertTrue(el("pickButton").waitForExistence(timeout: 10))
        XCTAssertTrue(el("pickButton").isHittable)
        XCTAssertFalse(el("createButton").exists)
        let sizeNote = "window \(window) orientation portrait"
        print("LL screen: \(sizeNote)")
        try? sizeNote.write(to: shotDir.appendingPathComponent("screen-size.txt"), atomically: true, encoding: .utf8)
        shot("empty")

        // 2. Pick the first 4 items in the system picker
        el("pickButton").tap()
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        guard photos.firstMatch.waitForExistence(timeout: 60) else {
            shot("picker-missing")
            return XCTFail("picker photos not found\n\(app.debugDescription)")
        }
        shot("picker")
        // Picker cells report not-hittable (out-of-process view), so tap their centres.
        // Again lower left for any missed (the status strip covers the right column's centres on iPhone Duo).
        for (dx, dy) in [(0.5, 0.5), (0.25, 0.8)] { for i in 0..<4 where !photos.element(boundBy: i).isSelected { photos.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap() } }
        // The confirm button moves between iOS versions (nav bar "Done", or a floating checkmark), so match it anywhere.
        let confirm = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", ["Done", "Add"], ["Done", "Add"])).firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return XCTFail("picker confirm not found\n\(app.debugDescription)") }
        XCTAssertTrue(confirm.isEnabled, "picker confirm not enabled")
        confirm.tap()
        // A burst first, before any query: the picker takes a moment to slide away and loading may take under a second here.
        for name in ["loading-a", "loading-b", "loading-c"] { shot(name) }
        // The loading view may already be gone; if it's still there it announces the count as one element.
        let loadingCount = el("loadingCount")
        // snapshot() returns nil rather than failing when the view goes between the check and the read.
        if el("loadingView").exists, let label = try? loadingCount.snapshot().label {
            XCTAssertTrue(label.hasPrefix("Loading, ") && label.hasSuffix(" of 4 ready"), label)
            print("LL loading seen: \(label)")
        } else {
            print("LL loading view already gone")
        }
        XCTAssertTrue(el("cell-3").waitForExistence(timeout: 60), "4 cells did not appear")
        XCTAssertTrue(el("loadingView").waitForNonExistence(timeout: 5), "loading view stayed after the cells appeared")
        XCTAssertFalse(el("cell-4").exists)
        XCTAssertTrue(el("createButton").exists)
        shot("preview-4-cells")
        // Clips play in place once their small preview copies are made; logged, not asserted (test clips may be one colour).
        sleep(3)
        let still = (0..<4).map { el("cell-\($0)").screenshot().pngRepresentation }
        usleep(700_000)
        let moving = (0..<4).filter { el("cell-\($0)").screenshot().pngRepresentation != still[$0] }
        print("LL moving cells: \(moving)")

        // 3. Third template
        openTab("layout")
        let before3 = frames()
        let third = labeled("label BEGINSWITH %@", "Layout 3 of")
        XCTAssertTrue(third.exists, "template 3 missing")
        third.tap()
        XCTAssertTrue(third.isSelected)
        XCTAssertNotEqual(frames(), before3, "template tap didn't change the layout")
        shot("template-3")

        // 4. Divider drag
        let divider = labeled("label == %@", "Divider")
        XCTAssertTrue(divider.exists, "no divider handle")
        let before4 = frames()
        let c = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        c.press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: 60, dy: 60)))
        XCTAssertNotEqual(frames(), before4, "divider drag didn't change a cell frame")
        shot("divider-dragged")

        // 5. Long-press swap cell-0 onto cell-1
        let cell0 = el("cell-0"), cell1 = el("cell-1")
        reveal(cell1) // the drop target must be on screen (small screens)
        let img0 = cell0.screenshot().pngRepresentation, img1 = cell1.screenshot().pngRepresentation
        let labels = (cell0.label, cell1.label)
        shot("swap-before")
        cell0.press(forDuration: 1.2, thenDragTo: cell1, withVelocity: .slow, thenHoldForDuration: 0.8)
        sleep(1)
        let swapped = cell0.screenshot().pngRepresentation != img0 || cell1.screenshot().pngRepresentation != img1
            || (cell0.label, cell1.label) != labels
        XCTAssertTrue(swapped, "long-press drag didn't swap cell-0 and cell-1")
        shot("swap-after")

        // 5b. Swap 1 and 3 from the editor's Swap button, then Undo; Replace is there too
        // Cell 1 gets a zoom first (its value reads it), so the swap is seen in the values, not in moving pictures.
        let cell2 = el("cell-2")
        let pics = { [cell0, cell2].map { ($0.value as? String) ?? "" } }
        cell0.tap()
        XCTAssertTrue(el("swapButton").waitForExistence(timeout: 5), "Swap missing from the editor")
        labeled("label BEGINSWITH %@", "Crop.").pinch(withScale: 2, velocity: 2)
        let before5b = pics()
        XCTAssertNotEqual(before5b[0], before5b[1], "the zoom didn't mark cell 1")
        XCTAssertTrue(el("replaceButton").exists, "Replace missing from the editor")
        el("swapButton").tap()
        XCTAssertTrue(el("swapBanner").waitForExistence(timeout: 5), "Swap didn't ask for the other cell")
        shot("swap-pick")
        reveal(cell2)
        cell2.tap()
        XCTAssertTrue(el("swapBanner").waitForNonExistence(timeout: 5), "the swap banner stayed")
        sleep(1)
        XCTAssertNotEqual(pics(), before5b, "Swap didn't exchange cells 1 and 3")
        let undo5b = el("autoArrangeUndo")
        reveal(undo5b)
        undo5b.tap()
        reveal(cell2)
        sleep(1)
        XCTAssertEqual(pics(), before5b, "Undo didn't swap cells 1 and 3 back")

        // 6. Editor
        cell0.tap()
        let done = el("editorDone")
        XCTAssertTrue(done.waitForExistence(timeout: 5), "editor didn't open")
        let crop = labeled("label BEGINSWITH %@", "Crop.")
        XCTAssertTrue(crop.exists, "crop area missing")
        crop.pinch(withScale: 2.5, velocity: 2)
        XCTAssertFalse(crop.label.hasSuffix("Zoom 1.0x"), "pinch didn't zoom: \(crop.label)")
        let bright = el("brightnessSlider")
        if bright.exists {
            let v = bright.value as? String
            bright.adjust(toNormalizedSliderPosition: 0.85)
            XCTAssertNotEqual(bright.value as? String, v, "brightness slider didn't move")
        } else { XCTFail("brightness slider missing") }
        let mono = app.buttons["Mono"]
        if mono.exists { mono.tap(); XCTAssertTrue(mono.isSelected, "filter not selected") } else { XCTFail("filter Mono missing") }
        let trim = el("trimStart")
        if trim.exists {
            for _ in 0..<3 where !trim.isHittable || trim.frame.maxY > window.maxY - 60 { app.swipeUp() }
            let v = trim.value as? String
            // The handles sit on a filmstrip; drag the start handle toward the middle as a user would.
            let handle = trim.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: window.width * 0.4, dy: 0)))
            // A clip of 0.5 s or less is already at the minimum trim, so its start can't move.
            let end = Double((el("trimEnd").value as? String ?? "").split(separator: " ").first ?? "") ?? 0
            if end > 0.6 { XCTAssertNotEqual(trim.value as? String, v, "trimStart didn't move") }
            print("LL trim: start \(v ?? "-") -> \(trim.value as? String ?? "-"), end \(end)")
            XCTAssertTrue(labeled("label == %@", "Cover frame").exists, "cover frame marker missing")
            XCTAssertTrue(labeled("label ENDSWITH %@", "s selected").exists, "selection length missing")
        }
        // Caption: typed on the cell; ideas need a Claude key. Text style opens the text panel under the whole collage.
        let captionField = el("captionField")
        if captionField.waitForExistence(timeout: 2) {
            for _ in 0..<3 where !captionField.isHittable { app.swipeUp() }
            captionField.tap()
            captionField.typeText("Beach day")
            XCTAssertEqual(captionField.value as? String, "Beach day")
            XCTAssertFalse(el("suggestCaptionButton").exists, "Suggest with Claude shows without a saved key")
            shot("editor")
            el("captionStyleButton").tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 5), "Text style didn't close the editor")
            XCTAssertTrue(el("textPanel").waitForExistence(timeout: 5), "Text style didn't open the text panel")
            app.buttons["Top"].firstMatch.tap()
            XCTAssertTrue(app.buttons["Top"].firstMatch.isSelected, "caption position not set")
            assertPreviewAbovePanel()
            el("textPanelDone").tap()
            XCTAssertTrue(el("textPanel").waitForNonExistence(timeout: 5))
        } else { XCTFail("caption field missing"); done.tap() }

        // 6b. Adjust: pinch and drag a photo on the preview change its crop; the page doesn't scroll meanwhile
        let adjust = el("adjustToggle")
        reveal(adjust)
        adjust.tap()
        // Cell 3, not the wide cell 2: iPhone Duo makes that one ~50 pt tall, too short for a pinch between its dividers.
        let cropBefore = cell2.value as? String ?? ""
        cell2.pinch(withScale: 2, velocity: 1)
        let zoomed = cell2.value as? String ?? ""
        XCTAssertNotEqual(zoomed, cropBefore, "pinch in Adjust didn't zoom: \(zoomed)")
        let grab1 = cell2.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        grab1.press(forDuration: 0.1, thenDragTo: grab1.withOffset(CGVector(dx: 40, dy: 30)))
        let panned = cell2.value as? String ?? ""
        print("LL adjust crop: \(cropBefore) -> \(zoomed) -> \(panned)")
        XCTAssertNotEqual(panned, zoomed, "drag in Adjust didn't move the crop")
        shot("adjusted")
        XCTAssertTrue(el("adjustBanner").exists, "Adjust doesn't say what to do")
        el("adjustDone").tap()
        XCTAssertTrue(adjust.waitForExistence(timeout: 5) && adjust.isHittable, "Done didn't bring the top row back")

        // 7. Style sliders and aspect
        openTab("style")
        for id in ["spacingSlider", "cornerSlider"] {
            let s = el(id)
            reveal(s)
            let v = s.value as? String
            s.adjust(toNormalizedSliderPosition: 0.8)
            XCTAssertNotEqual(s.value as? String, v, "\(id) didn't move")
        }
        // Title space with an adjustable height: the grid follows the slider
        let titleSpace = el("titleSpacePicker")
        reveal(titleSpace)
        titleSpace.tap()
        XCTAssertTrue(app.buttons["Header"].firstMatch.waitForExistence(timeout: 5), "title space choices missing")
        app.buttons["Header"].firstMatch.tap()
        let spaceSize = el("titleSpaceSize")
        XCTAssertTrue(spaceSize.waitForExistence(timeout: 5), "title space size missing")
        reveal(cell0)
        let headerFrames = frames()
        reveal(spaceSize)
        spaceSize.adjust(toNormalizedSliderPosition: 0.9)
        reveal(cell0)
        XCTAssertNotEqual(frames(), headerFrames, "title space size didn't move the cells")
        shot("title-space-size")
        reveal(titleSpace)
        titleSpace.tap()
        app.buttons["None"].firstMatch.tap()
        XCTAssertTrue(spaceSize.waitForNonExistence(timeout: 5), "size stays without title space")
        // Animation: Pop in, with its timing controls and Replay; a long entrance lengthens the collage. Off again for the
        // 4K export (slow to compose on the simulator); the HD Live Photo below is animated.
        let animation = el("animationPicker")
        reveal(animation)
        XCTAssertFalse(el("replayMotion").exists, "Replay shows on a still collage")
        animation.tap()
        XCTAssertTrue(app.buttons["Pop in"].firstMatch.waitForExistence(timeout: 5), "animation choices missing")
        app.buttons["Pop in"].firstMatch.tap()
        print("LL animation picker: label \(animation.label) value \(String(describing: animation.value))")
        XCTAssertTrue("\(animation.label) \(animation.value ?? "")".contains("Pop in"), "the picker doesn't show Pop in")
        XCTAssertTrue(el("replayMotion").waitForExistence(timeout: 5), "Replay missing")
        el("replayMotion").tap()
        let animationDuration = el("animationDuration")
        reveal(animationDuration)
        XCTAssertTrue(el("animationSpeed").exists && el("animationDelay").exists, "animation timing controls missing")
        XCTAssertFalse(el("lengthExtendedNote").exists)
        animationDuration.adjust(toNormalizedSliderPosition: 1)
        XCTAssertTrue(el("lengthExtendedNote").waitForExistence(timeout: 2), "no note that the length grew")
        animationDuration.adjust(toNormalizedSliderPosition: 0.2)
        XCTAssertTrue(el("lengthExtendedNote").waitForNonExistence(timeout: 2), "the note stays at a short duration")
        shot("animation-pop-in")
        reveal(animation)
        animation.tap()
        app.buttons["None"].firstMatch.tap()
        XCTAssertTrue(el("replayMotion").waitForNonExistence(timeout: 5), "Replay stays on a still collage")
        openTab("layout")
        let aspect = el("aspectPicker")
        reveal(aspect)
        let previewBefore = cell0.frame.union(el("cell-3").frame)
        app.buttons["1:1"].tap()
        XCTAssertTrue(app.buttons["1:1"].isSelected)
        shot("aspect-1x1")
        XCTAssertNotEqual(cell0.frame.union(el("cell-3").frame), previewBefore, "aspect change didn't resize preview")
        app.buttons["9:16"].tap()
        XCTAssertTrue(app.buttons["9:16"].isSelected)
        shot("styled-9x16")

        // 7b. Quality and length (the Create below then exercises a 4K, 5 s export)
        openTab("style")
        reveal(el("qualityPicker"))
        app.buttons["4K"].tap()
        XCTAssertTrue(app.buttons["4K"].isSelected)
        reveal(el("lengthPicker"))
        XCTAssertFalse(labeled("label BEGINSWITH %@", "Longer than 3 s").exists)
        app.buttons["5 s"].tap()
        XCTAssertTrue(app.buttons["5 s"].isSelected)
        XCTAssertTrue(labeled("label BEGINSWITH %@", "Longer than 3 s").waitForExistence(timeout: 2), "length caption missing")
        shot("quality-length")

        // 8. Sheets
        openTab("layout")
        reveal(el("newTemplateButton"))
        el("newTemplateButton").tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5), "template sheet didn't open")
        shot("new-template-sheet")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForNonExistence(timeout: 5))
        // Without a key Claude stays out of sight: no Magic tab, no Claude button; About's row opens the key sheet.
        XCTAssertFalse(el("tab-magic").exists, "the Magic tab shows without a key")
        XCTAssertFalse(el("claudeSettingsButton").exists, "the Claude button shows without a key")
        el("aboutButton").tap()
        let claudeRow = el("aboutClaudeRow")
        XCTAssertTrue(claudeRow.waitForExistence(timeout: 5), "About lacks the Claude row")
        claudeRow.tap()
        XCTAssertTrue(el("apiKeyField").waitForExistence(timeout: 5), "the Claude row didn't open the key sheet")
        shot("claude-sheet")
        app.navigationBars["Claude"].buttons["Done"].tap()
        XCTAssertTrue(el("apiKeyField").waitForNonExistence(timeout: 5))
        el("aboutDone").tap()
        XCTAssertTrue(claudeRow.waitForNonExistence(timeout: 5))

        // 8b. Remove a cell from its editor (the layout closes the gap), then Undo brings it back
        reveal(cell1)
        cell1.tap()
        let remove = el("removeItemButton")
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Remove missing from the editor")
        XCTAssertTrue(remove.isEnabled, "Remove disabled with 4 items")
        shot("editor-remove")
        remove.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "Remove didn't close the editor")
        XCTAssertTrue(el("cell-3").waitForNonExistence(timeout: 5), "still 4 cells after Remove")
        for i in 0..<3 { XCTAssertTrue(el("cell-\(i)").exists, "cell-\(i) missing after Remove") }
        XCTAssertTrue(el("claudeNote").label.hasPrefix("Removed 1 "), "removal note: \(el("claudeNote").label)")
        shot("removed-one")
        let undo = el("autoArrangeUndo")
        reveal(undo)
        sleep(1) // iPad's page sheet is still sliding away and would eat the tap
        undo.tap()
        XCTAssertTrue(el("cell-3").waitForExistence(timeout: 5), "Undo didn't bring the cell back")
        XCTAssertFalse(el("cell-4").exists)
        XCTAssertFalse(undo.exists, "Undo stayed after use")
        shot("remove-undone")

        // 8c. Add one more photo from the picker: the collage grows by a cell and keeps its edits (cell-0's caption)
        reveal(el("pickButton"))
        XCTAssertEqual(el("pickButton").label, "Add or Change Photos")
        el("pickButton").tap()
        guard photos.firstMatch.waitForExistence(timeout: 30) else { return XCTFail("picker didn't reopen") }
        photos.element(boundBy: 4).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("picker-add")
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "picker confirm not found")
        confirm.tap()
        XCTAssertTrue(el("cell-4").waitForExistence(timeout: 60), "the added photo didn't get a cell")
        XCTAssertFalse(el("cell-5").exists)
        XCTAssertTrue(el("claudeNote").label.hasPrefix("1 added, 0 removed"), "add note: \(el("claudeNote").label)")
        shot("added-one")
        reveal(cell0)
        cell0.tap()
        XCTAssertTrue(captionField.waitForExistence(timeout: 5), "editor didn't open")
        XCTAssertEqual(captionField.value as? String, "Beach day", "adding a photo lost an existing cell's caption")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))

        // 8d. Overlays: a text placed with Footer, an emoji and a star; drag the star; tap the text to reopen it
        func addOverlay(_ kind: String) {
            openTab("text")
            let add = el("addOverlay-\(kind)")
            reveal(add)
            add.tap()
            XCTAssertTrue(el(kind == "Text" ? "textPanelDone" : "overlayDone").waitForExistence(timeout: 5), "\(kind) editor didn't open")
        }
        addOverlay("Text")
        let overlayText = el("textPanelText")
        XCTAssertTrue(overlayText.exists)
        overlayText.tap() // Add Text starts empty, with a placeholder
        overlayText.typeText("Hello there")
        XCTAssertEqual(overlayText.value as? String, "Hello there")
        assertPreviewAbovePanel()
        shot("text-panel-typing")
        showTextStyles()
        for id in ["textPanelFont", "textPanelSize", "textPanelColor", "textPanelDelete", "textPanelHeader", "textPanelMiddle", "textPanelStyleCycle"] {
            XCTAssertTrue(el(id).exists, "\(id) missing")
        }
        el("textPanelFont-Elegant").tap()
        XCTAssertTrue(el("textPanelFont-Elegant").isSelected, "font chip not chosen")
        el("textPanelSwatch-Yellow").tap()
        XCTAssertTrue(el("textPanelSwatch-Yellow").isSelected, "swatch not chosen")
        el("textPanelStyle").tap()
        XCTAssertTrue(app.buttons["Neon"].waitForExistence(timeout: 5), "style choices missing")
        app.buttons["Neon"].tap()
        XCTAssertEqual(el("textPanelStyleCycle").value as? String, "Neon")
        el("textPanelAlign").tap()
        XCTAssertEqual(el("textPanelAlign").value as? String, "Right")
        shot("text-panel-neon")
        el("textPanelFooter").tap()
        XCTAssertFalse(el("overlayPlay").isEnabled, "Play needs an animation")
        el("overlayAnimation").tap()
        let typewriter = app.buttons.matching(NSPredicate(format: "label == 'Typewriter' AND identifier != 'textPanelFont-Typewriter'")).firstMatch // not the font chip
        XCTAssertTrue(typewriter.waitForExistence(timeout: 5), "animation choices missing")
        typewriter.tap()
        XCTAssertTrue(el("overlayPlay").isEnabled, "Play stays disabled with an animation")
        el("overlayPlay").tap()
        shot("overlay-text-editor")
        el("textPanelDone").tap()
        XCTAssertTrue(el("textPanel").waitForNonExistence(timeout: 5))
        addOverlay("Text") // Done with nothing typed leaves no text behind
        el("textPanelDone").tap()
        XCTAssertTrue(el("textPanel").waitForNonExistence(timeout: 5))
        XCTAssertTrue(el("overlay-0").exists)
        XCTAssertFalse(el("overlay-1").exists, "an empty text was left on the collage")
        addOverlay("Emoji")
        el("overlayDone").tap()
        addOverlay("Shape")
        el("shape-star").tap()
        XCTAssertTrue(el("shape-star").isSelected, "star not chosen")
        el("overlayDone").tap()
        XCTAssertTrue(el("overlayDone").waitForNonExistence(timeout: 5))
        let text = el("overlay-0"), star = el("overlay-2")
        XCTAssertTrue(text.exists && el("overlay-1").exists && star.exists, "overlays missing")
        let previewFrame = cell0.frame.union(el("cell-4").frame).union(el("cell-2").frame)
        XCTAssertGreaterThan(text.frame.midY, previewFrame.minY + previewFrame.height * 0.75, "Footer text not near the bottom: \(text.frame) in \(previewFrame)")
        reveal(star)
        let starBefore = star.frame
        let grab = star.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grab.press(forDuration: 0.1, thenDragTo: grab.withOffset(CGVector(dx: 70, dy: 50)))
        XCTAssertNotEqual(star.frame, starBefore, "dragging the star didn't move it")
        shot("overlays")
        reveal(text)
        text.tap() // text opens the panel at once
        XCTAssertTrue(el("textPanelText").waitForExistence(timeout: 5), "tapping the text didn't open the text panel")
        XCTAssertEqual(el("textPanelText").value as? String, "Hello there")
        el("textPanelDone").tap()
        XCTAssertTrue(el("textPanel").waitForNonExistence(timeout: 5))
        // A caption opens the panel with a tap too; change its font there.
        let caption = el("caption-0")
        XCTAssertTrue(caption.waitForExistence(timeout: 5), "cell-0's caption isn't tappable")
        reveal(caption)
        caption.tap()
        XCTAssertTrue(el("textPanelText").waitForExistence(timeout: 5), "tapping the caption didn't open the text panel")
        XCTAssertEqual(el("textPanelText").value as? String, "Beach day")
        el("textPanelFont-Serif").tap()
        XCTAssertTrue(el("textPanelFont-Serif").isSelected, "font not set")
        shot("caption-text-panel")
        el("textPanelDone").tap()
        XCTAssertTrue(el("textPanel").waitForNonExistence(timeout: 5))
        // A sticker is selected first (Edit and Delete); a tap on a cell then deselects it.
        reveal(star)
        star.tap()
        XCTAssertTrue(el("overlayEdit").waitForExistence(timeout: 5), "selecting a sticker shows no Edit")
        reveal(cell0)
        cell0.tap() // deselects rather than opening the cell editor
        XCTAssertFalse(el("overlayEdit").exists, "tapping a cell didn't deselect the overlay")
        XCTAssertFalse(done.exists, "the first tap after selecting an overlay opened the cell editor")

        // 9. Create (4K, 5 s): export stages, then the result screen
        assertPrimaryControls()
        createAndCheckResult("4K")
        let status = el("statusLabel")

        // 9b. Drafts: save, reopen from the sheet (cells, quality and length come back), then swipe-delete it
        el("moreExportsButton").tap()
        XCTAssertTrue(el("saveDraftButton").waitForExistence(timeout: 5), "Save Draft missing from More")
        el("saveDraftButton").tap()
        XCTAssertEqual(status.label, "Draft saved.")
        el("draftsButton").tap()
        let draft0 = el("draft-0")
        XCTAssertTrue(draft0.waitForExistence(timeout: 5), "drafts sheet didn't list the draft")
        shot("drafts-sheet")
        draft0.tap()
        XCTAssertTrue(draft0.waitForNonExistence(timeout: 5))
        let opened = NSPredicate(format: "label == %@", "Draft opened.")
        wait(for: [expectation(for: opened, evaluatedWith: status)], timeout: 30)
        XCTAssertTrue(el("cell-4").waitForExistence(timeout: 5), "cells didn't come back")
        XCTAssertFalse(el("cell-5").exists)
        XCTAssertTrue(el("overlay-2").exists && !el("overlay-3").exists, "overlays didn't come back with the draft")
        openTab("style")
        XCTAssertTrue(app.buttons["4K"].isSelected && app.buttons["5 s"].isSelected, "quality/length not restored")
        shot("draft-reopened")
        el("draftsButton").tap()
        XCTAssertTrue(draft0.waitForExistence(timeout: 5))
        let listed = { self.app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'draft-'")).count }
        let draftsBefore = listed() // other tests may have left drafts of their own
        draft0.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        wait(for: [expectation(for: NSPredicate { _, _ in listed() == draftsBefore - 1 }, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(listed(), draftsBefore - 1, "swipe didn't delete the draft")
        app.navigationBars["Drafts"].buttons["Done"].tap()

        // 9c. The result screen at HD too (the over-stretched result appeared at the Live Photo's pixel size)
        reveal(el("qualityPicker"))
        app.buttons["HD"].tap()
        XCTAssertTrue(app.buttons["HD"].isSelected)
        reveal(animation) // an animated Live Photo
        animation.tap()
        app.buttons["Pop in"].firstMatch.tap()
        XCTAssertTrue(el("replayMotion").waitForExistence(timeout: 5), "Replay missing")
        createAndCheckResult("HD")
        // 9d. Save as Photo, from the More menu beside Create; the buttons stay on one row
        XCTAssertEqual(el("createButton").frame.midY, el("moreExportsButton").frame.midY, accuracy: 2, "export buttons wrapped")
        createAndCheckResult("photo", menuItem: "Save as Photo", saved: "Photo saved to Photos")
        // The preview loops its entrance (cells pop in from nothing), so the size checks below need a still collage.
        reveal(animation)
        animation.tap()
        app.buttons["None"].firstMatch.tap()
        XCTAssertTrue(el("replayMotion").waitForNonExistence(timeout: 5), "Replay stays on a still collage")

        // 10. Landscape
        reveal(el("pickButton"))
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        print("LL screen landscape: window \(window)")
        try? "\(sizeNote)\nwindow \(window) orientation landscape".write(to: shotDir.appendingPathComponent("screen-size.txt"), atomically: true, encoding: .utf8)
        shot("landscape-main")
        assertPrimaryControls()
        shot("landscape-scrolled")
        reveal(cell0)
        cell0.tap()
        if done.waitForExistence(timeout: 5) {
            XCTAssertTrue(crop.exists && crop.frame.height >= 100, "landscape crop area too small or missing")
            XCTAssertTrue(done.isHittable)
            shot("landscape-editor")
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        } else {
            XCTFail("editor didn't open in landscape")
            shot("landscape-editor-missing")
        }
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        assertPrimaryControls()
        shot("portrait-again")
    }
}
