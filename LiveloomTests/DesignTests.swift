import XCTest
@testable import Liveloom

/// Design with Claude: the request, the schema, applying a design (and describing the collage back), validation and Undo.
final class DesignTests: XCTestCase {
    private let key = "sk-ant-test-0123456789"
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }()

    private func items(_ n: Int) throws -> [CollageItem] {
        let colors: [CIColor] = [.red, .green, .blue, .yellow, .cyan, .magenta]
        return try (0..<n).map { i in
            try stillItem(CIImage(color: colors[i % colors.count]).cropped(to: CGRect(x: 0, y: 0, width: i % 2 == 0 ? 40 : 30, height: i % 2 == 0 ? 30 : 40)))
        }
    }

    private func state(_ n: Int) throws -> DesignState {
        DesignState(items: try items(n), layout: Layout.templates(count: n).first, free: nil, style: CollageStyle(), overlays: [])
    }

    private func reply(_ json: String, stopReason: String = "end_turn") -> Data {
        try! JSONSerialization.data(withJSONObject: [
            "type": "message", "role": "assistant", "model": "claude-opus-5-5", "stop_reason": stopReason,
            "content": [["type": "text", "text": json]],
        ])
    }

    private func decode(_ json: String) throws -> Design { try JSONDecoder().decode(Design.self, from: Data(json.utf8)) }

    private func body(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    private func content(_ request: URLRequest) throws -> [[String: Any]] {
        try XCTUnwrap((try body(request)["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
    }

    private func item(_ i: Int, filter: String = "", caption: String = "") -> String {
        #"{"item":\#(i),"zoom":1,"offsetX":0,"offsetY":0,"filter":"\#(filter)","brightness":0,"contrast":1,"saturation":1,"quarterTurns":0,"flipped":false,"captionText":"\#(caption)","captionPosition":"Bottom","captionSize":"M","captionLook":"Shadow","captionFont":"","captionColorHex":"","captionX":0.5,"captionY":1}"#
    }

    private func layer(_ kind: String, _ text: String, place: String = "", shape: String = "", animation: String = "Pop") -> String {
        ##"{"kind":"\##(kind)","text":"\##(text)","font":"Serif","colorHex":"#FFD60A","background":"None","place":"\##(place)","x":0.3,"y":0.4,"size":0.1,"rotation":-6,"animation":"\##(animation)","shape":"\##(shape)"}"##
    }

    /// Three items as a grid (rows: one wide band over two cells), item order 2, 0, 1, with a title, an emoji and a star.
    private var gridDesign: String {
        #"{"layoutKind":"grid","grid":{"axis":"rows","bands":[{"weight":2,"cells":[{"weight":1}]},{"weight":1,"cells":[{"weight":1},{"weight":3}]}]},"family":"","items":["#
            + #"{"item":2,"zoom":1.5,"offsetX":-0.5,"offsetY":0.25,"filter":"Noir","brightness":0.1,"contrast":1.2,"saturation":0.8,"quarterTurns":1,"flipped":true,"captionText":"Golden hour","captionPosition":"Top","captionSize":"L","captionLook":"Dark bar","captionFont":"Marker","captionColorHex":"ffd60a","captionX":0.3,"captionY":0.2},"#
            + item(0) + "," + item(1, filter: "Instant") + "],"
            + #""overlays":["# + layer("text", "Summer days", place: "Footer", animation: "Typewriter") + "," + layer("emoji", "🌞") + "," + layer("shape", "", shape: "star") + "],"
            + ##""backgroundHex":"#fdf0e0","gradientHex":"","spacing":6,"corners":12,"explanation":"The beach leads.","titleSpace":"none","titleSpaceSize":0.09}"##
    }

    private var freeDesign: String {
        #"{"layoutKind":"free","grid":{"axis":"rows","bands":[]},"family":"polaroidScatter","items":["# + item(1) + "," + item(2) + "," + item(0, caption: "Us") + "],"
            + #""overlays":["# + layer("text", "Party time", place: "Header") + ##"],"backgroundHex":"#FFE4EC","gradientHex":"#C9D7FF","spacing":0,"corners":0,"explanation":"Pastel scrapbook."}"##
    }

    /// Overlays with their ids blanked, for comparing states.
    private func plain(_ overlays: [Overlay]) -> [Overlay] {
        overlays.map { var o = $0; o.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)); return o }
    }

    private func assertSame(_ a: DesignState, _ b: DesignState, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.items.map(\.id), b.items.map(\.id), "items", file: file, line: line)
        XCTAssertEqual(design(of: a), design(of: b), file: file, line: line) // crops, looks, captions, grid or family, colours, spacing
        XCTAssertEqual(a.layout, b.layout, file: file, line: line)
        XCTAssertEqual(a.free, b.free, file: file, line: line)
        XCTAssertEqual(Overlay.hex(a.style.background), Overlay.hex(b.style.background), file: file, line: line)
        XCTAssertEqual(plain(a.overlays), plain(b.overlays), file: file, line: line)
    }

    // MARK: Request

    func testGenerateRequest() throws {
        let request = try designRequest(try state(4), aspect: .story, brief: "  birthday, pastel  ", apiKey: key)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "content-type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), key)
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        XCTAssertEqual(request.timeoutInterval, 180)
        let body = try body(request)
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["max_tokens"] as? Int, 16000)
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        for banned in ["thinking", "temperature", "top_p", "top_k", "tool_choice", "stream"] { XCTAssertNil(body[banned], banned) }
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1, "single turn")
        XCTAssertEqual(messages[0]["role"] as? String, "user")

        // The capability catalogue names everything the app defines.
        let system = try XCTUnwrap(body["system"] as? String)
        var names = FreeTemplate.Family.allCases.map(\.rawValue) + Overlay.Font.allCases.map(\.rawValue) + Overlay.Animation.allCases.map(\.rawValue)
        names += Overlay.Shape.allCases.map(\.rawValue) + photoEffects.map { String($0.dropFirst("CIPhotoEffect".count)) }
        names += Caption.Position.allCases.map(\.rawValue) + Overlay.Background.allCases.map(\.rawValue)
        names += Overlay.Place.allCases.map(\.rawValue)
        for name in names { XCTAssertTrue(system.contains(name), "system prompt lacks \(name)") }
        for family in FreeTemplate.Family.allCases { XCTAssertTrue(system.contains(family.background[0]), "\(family) backdrop") }
        for phrase in ["at most 8 overlays", "at most 6 words", "at most 8 words", "no hashtags", "faces", "contrast", "explanation", "-0.5 to 0.5", "0.02 to 0.6"] {
            XCTAssertTrue(system.contains(phrase), phrase)
        }
        print("DESIGN SYSTEM PROMPT: \(system.count) characters")

        // The schema follows the structured-output rules and matches Design field for field.
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        let sample = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(try decode(gridDesign))))
        var objects = 0
        func walk(_ s: [String: Any], _ value: Any, _ path: String) {
            for k in ["minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "minLength", "maxLength", "minItems", "maxItems",
                      "multipleOf", "pattern", "$ref", "$defs", "definitions", "anyOf", "oneOf", "allOf"] {
                XCTAssertNil(s[k], "\(path) has \(k)")
            }
            switch s["type"] as? String {
            case "object":
                objects += 1
                let properties = s["properties"] as? [String: [String: Any]] ?? [:]
                XCTAssertEqual(s["additionalProperties"] as? Bool, false, path)
                XCTAssertEqual(Set(s["required"] as? [String] ?? []), Set(properties.keys), path)
                let object = value as? [String: Any] ?? [:]
                XCTAssertEqual(Set(object.keys), Set(properties.keys), "\(path) doesn't match Design")
                for (k, p) in properties { walk(p, object[k] as Any, path + "." + k) }
            case "array":
                guard let items = s["items"] as? [String: Any], let first = (value as? [Any])?.first else { return XCTFail("\(path) items") }
                walk(items, first, path + "[]")
            default:
                if let names = s["enum"] as? [String] { XCTAssertTrue(value as? String == nil || names.contains(value as! String), "\(path) \(value)") }
            }
        }
        walk(schema, sample, "$")
        XCTAssertEqual(objects, 6) // design, grid, band, cell, item, overlay; nothing recursive

        // One label and one preview per item, then the canvas and the brief.
        let content = try content(request)
        XCTAssertEqual(content.filter { $0["type"] as? String == "image" }.count, 4)
        XCTAssertEqual(content.first?["text"] as? String, "Item 0 (photo, 1.33:1):")
        let texts = content.suffix(2).compactMap { $0["text"] as? String }
        XCTAssertEqual(texts, ["Canvas 9:16.", "Brief: birthday, pastel"])
        XCTAssertFalse(String(decoding: request.httpBody!, as: UTF8.self).contains("Current design"))

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("design-generate-request-4-items.json")
        try request.httpBody!.write(to: url)
        print("DESIGN GENERATE REQUEST BODY: \(url.path) (\(request.httpBody!.count) bytes)")
    }

    func testRefineRequestCarriesTheCurrentDesign() throws {
        var s = try state(4)
        let four = gridDesign.replacingOccurrences(of: #"{"weight":1},{"weight":3}]}]}"#, with: #"{"weight":1},{"weight":3},{"weight":1}]}]}"#)
            .replacingOccurrences(of: item(1, filter: "Instant") + "]", with: item(1, filter: "Instant") + "," + item(3) + "]")
        s = try applying(try decode(four), to: s, aspect: .story)
        s.items[0].zoom = 2 // a tweak by hand since the design
        s.overlays.append(Overlay(kind: .text, text: "Mine", center: CGPoint(x: 0.5, y: 0.3))) // the user's own text
        let request = try designRequest(s, aspect: .story, brief: "beach", change: "more pastel, fewer stickers, bigger title", apiKey: key)
        let texts = try content(request).compactMap { $0["text"] as? String }
        XCTAssertEqual(try content(request).filter { $0["type"] as? String == "image" }.count, 4)
        XCTAssertEqual(texts.last, "Change request: more pastel, fewer stickers, bigger title")
        XCTAssertEqual((try body(request)["messages"] as? [Any])?.count, 1, "never replays earlier answers")
        let current = try XCTUnwrap(texts.first { $0.hasPrefix("Current design (JSON): ") })
        let sent = try decode(String(current.dropFirst("Current design (JSON): ".count)))
        XCTAssertEqual(sent, design(of: s))
        XCTAssertEqual(sent.items[0].zoom, 2)
        XCTAssertEqual(sent.overlays.count, 3, "Claude's own overlays only")
        let mine = try XCTUnwrap(texts.first { $0.hasPrefix("Overlays the user placed by hand") })
        XCTAssertTrue(mine.contains(#""text":"Mine""#), mine)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("design-refine-request-4-items.json")
        try request.httpBody!.write(to: url)
        print("DESIGN REFINE REQUEST BODY: \(url.path) (\(request.httpBody!.count) bytes)")
    }

    func testKeepBestAsksForKAndChecksIt() throws {
        let s = try state(5)
        let request = try designRequest(s, aspect: .square, brief: "", keep: 3, apiKey: key)
        let texts = try content(request).compactMap { $0["text"] as? String }
        XCTAssertTrue(texts.contains("Canvas 1:1. Choose the best 3 of these 5 items and design with only those."))
        XCTAssertTrue(texts.contains("Brief: none given; choose what suits the photos."))
        let three = try applying(try decode(gridDesign), to: s, aspect: .square, keep: 3)
        XCTAssertEqual(three.items.map(\.id), [s.items[2].id, s.items[0].id, s.items[1].id])
        XCTAssertThrowsError(try applying(try decode(gridDesign), to: s, aspect: .square, keep: 4)) {
            XCTAssertEqual($0.localizedDescription, "Claude didn't choose exactly 4 different photos")
        }
    }

    // MARK: Apply

    func testGridDesignIsApplied() throws {
        let s = try state(3)
        let out = try applying(try decode(gridDesign), to: s, aspect: .story)
        XCTAssertNil(out.free)
        let layout = try XCTUnwrap(out.layout)
        XCTAssertTrue(layout.bandsAreRows)
        XCTAssertEqual(layout.bands.map { $0.cells.count }, [1, 2])
        XCTAssertEqual(layout.rects[0].height, 2.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(layout.rects[2].width, 0.75, accuracy: 1e-9)
        XCTAssertEqual(out.items.map(\.id), [s.items[2].id, s.items[0].id, s.items[1].id])
        let first = out.items[0]
        XCTAssertEqual(first.zoom, 1.5)
        XCTAssertEqual(first.offset, CGPoint(x: -0.5, y: 0.25))
        XCTAssertEqual(first.filter, "CIPhotoEffectNoir")
        XCTAssertEqual([first.brightness, first.contrast, first.saturation], [0.1, 1.2, 0.8])
        XCTAssertEqual(first.quarterTurns, 1)
        XCTAssertTrue(first.flipped)
        XCTAssertNotNil(first.preview, "the cell shows the new look")
        XCTAssertEqual(first.caption, Caption(text: "Golden hour", position: .top, size: .large, look: .dark, font: .marker, color: "#FFD60A",
                                              center: CGPoint(x: 0.3, y: 0.2)))
        XCTAssertNil(out.items[1].caption.center, "the preset's point is the preset")
        XCTAssertEqual(out.items[2].filter, "CIPhotoEffectInstant")
        XCTAssertNil(out.items[1].filter)
        XCTAssertEqual(out.style.spacing, 6)
        XCTAssertEqual(out.style.cornerRadius, 12)
        XCTAssertEqual(Overlay.hex(out.style.background), "#FDF0E0")
        XCTAssertEqual(out.overlays.map(\.kind), [.text, .emoji, .shape])
        let title = out.overlays[0]
        XCTAssertEqual(title.text, "Summer days")
        XCTAssertEqual(title.font, .serif)
        XCTAssertEqual(title.color, "#FFD60A")
        XCTAssertEqual(title.center, CGPoint(x: 0.5, y: Overlay.centerY(.footer)))
        XCTAssertEqual(title.animation, .typewriter)
        XCTAssertEqual(title.rotation, -6)
        XCTAssertEqual(out.overlays[1].text, "🌞")
        XCTAssertEqual(out.overlays[1].center, CGPoint(x: 0.3, y: 0.4))
        XCTAssertEqual(out.overlays[2].shape, .star)
        XCTAssertTrue(out.overlays.allSatisfy { $0.byClaude == true })
        XCTAssertEqual(s.items[2].zoom, 1, "the input is untouched")
    }

    func testFreeDesignIsApplied() throws {
        let s = try state(3)
        let out = try applying(try decode(freeDesign), to: s, aspect: .portrait)
        let free = try XCTUnwrap(out.free)
        XCTAssertEqual(free.family, .polaroidScatter)
        XCTAssertEqual(free.aspect, .portrait)
        XCTAssertEqual(free.cells, FreeTemplate(.polaroidScatter, count: 3, aspect: .portrait).cells)
        XCTAssertEqual(free.background, ["#FFE4EC", "#C9D7FF"])
        XCTAssertEqual(out.layout, s.layout, "the grid stays for the item count")
        XCTAssertEqual(out.style.spacing, s.style.spacing, "spacing is the grid's")
        XCTAssertEqual(out.items.map(\.id), [s.items[1].id, s.items[2].id, s.items[0].id])
        XCTAssertEqual(out.items[2].caption.text, "Us")
        XCTAssertEqual(out.overlays.first?.center, CGPoint(x: 0.5, y: Overlay.centerY(.header)))
        // A solid backdrop with "" for the gradient.
        let solid = try applying(try decode(freeDesign.replacingOccurrences(of: ##""gradientHex":"#C9D7FF""##, with: #""gradientHex":"""#)), to: s, aspect: .portrait)
        XCTAssertEqual(solid.free?.background, ["#FFE4EC"])
    }

    func testClaudesOverlaysAreReplacedAndTheUsersKept() throws {
        var s = try applying(try decode(gridDesign), to: try state(3), aspect: .story)
        s.overlays[1].byClaude = nil // the user edited Claude's emoji, so it is theirs now
        s.overlays.append(Overlay(kind: .shape, shape: .heart, color: "#FF375F")) // and added a heart
        let second = try applying(try decode(freeDesign), to: s, aspect: .story)
        XCTAssertEqual(second.overlays.map(\.text), ["Party time", "🌞", ""])
        XCTAssertEqual(second.overlays.map(\.byClaude), [true, nil, nil])
        XCTAssertEqual(second.overlays[2].shape, .heart)
    }

    func testRoundTripGrid() throws {
        var s = try state(3)
        s.layout = Layout(bandsAreRows: false, bands: [.init(weight: 2, cells: [1]), .init(weight: 1, cells: [1, 3])])
        s.items[0].zoom = 1.5; s.items[0].offset = CGPoint(x: 0.25, y: -0.5); s.items[0].filter = "CIPhotoEffectChrome"
        s.items[1].brightness = -0.2; s.items[1].contrast = 1.3; s.items[1].saturation = 0.4; s.items[1].quarterTurns = 3; s.items[1].flipped = true
        s.items[2].caption = Caption(text: "Hello you", position: .middle, size: .small, look: .light)
        s.style = CollageStyle(spacing: 7, cornerRadius: 20, background: cgColor(hex: "#336699"))
        s.overlays = [Overlay(kind: .text, text: "Day one\nat the beach", font: .marker, color: "#FFD60A", background: .dark,
                              center: CGPoint(x: 0.4, y: 0.2), size: 0.1, rotation: 8, animation: .slideUp, byClaude: true),
                      Overlay(kind: .emoji, text: "🎉", center: CGPoint(x: 0.8, y: 0.7), size: 0.15, animation: .pop, byClaude: true),
                      Overlay(kind: .shape, shape: .tape, color: "#EEDDCC", center: CGPoint(x: 0.1, y: 0.9), size: 0.3, rotation: -12)]
        let again = try applying(design(of: s), to: s, aspect: .story)
        assertSame(again, s)
        XCTAssertEqual(again.overlays.map(\.byClaude), [true, true, nil])
    }

    func testRoundTripFree() throws {
        var s = try state(4)
        var t = FreeTemplate(.hearts, count: 4, aspect: .square, background: ["#112233", "#445566"])
        t.cells[1].frame = t.cells[1].frame.offsetBy(dx: 0.05, dy: 0.02) // moved with Arrange
        t.cells[1].rotation = 17
        s.free = t
        s.items[3].filter = "CIPhotoEffectFade"
        s.overlays = [Overlay(kind: .shape, shape: .sparkle, color: "#FFFFFF", center: CGPoint(x: 0.9, y: 0.1), size: 0.12, animation: .fade, byClaude: true)]
        let d = design(of: s)
        XCTAssertEqual(d.layoutKind, "free")
        XCTAssertEqual(d.family, "hearts")
        XCTAssertEqual(d.grid.bands, [])
        XCTAssertEqual([d.backgroundHex, d.gradientHex], ["#112233", "#445566"])
        assertSame(try applying(d, to: s, aspect: .square), s)
    }

    // MARK: Validation

    func testStructuralProblemsAreRejected() throws {
        let s = try state(3)
        let cases: [(String, String)] = [
            (gridDesign.replacingOccurrences(of: #"{"item":2,"#, with: #"{"item":0,"#), "Claude's layout didn't use each photo exactly once"),
            (gridDesign.replacingOccurrences(of: #"{"item":2,"#, with: #"{"item":7,"#), "Claude's layout didn't use each photo exactly once"),
            (gridDesign.replacingOccurrences(of: #""layoutKind":"grid""#, with: #""layoutKind":"collage""#), "Claude's design had no usable layout"),
            (freeDesign.replacingOccurrences(of: #""family":"polaroidScatter""#, with: #""family":"stars""#), "Claude chose a template the app doesn't have"),
            (freeDesign.replacingOccurrences(of: #""layoutKind":"free""#, with: #""layoutKind":"grid""#), "Claude's grid had no cells or an empty band"),
            (gridDesign.replacingOccurrences(of: #"{"weight":2,"cells":[{"weight":1}]}"#, with: #"{"weight":2,"cells":[{"weight":1}]},{"weight":1,"cells":[]}"#),
             "Claude's grid had no cells or an empty band"),
            (gridDesign.replacingOccurrences(of: #"{"weight":2,"cells":[{"weight":1}]}"#, with: Array(repeating: #"{"weight":1,"cells":[{"weight":1}]}"#, count: 4).joined(separator: ",")),
             "Claude's layout had more than 4 bands or 4 cells in a band"),
            (gridDesign.replacingOccurrences(of: #"[{"weight":1},{"weight":3}]"#, with: #"[{"weight":1},{"weight":1},{"weight":1},{"weight":1},{"weight":1}]"#),
             "Claude's layout had more than 4 bands or 4 cells in a band"),
            (gridDesign.replacingOccurrences(of: #"[{"weight":1},{"weight":3}]"#, with: #"[{"weight":1}]"#), "Claude's grid didn't have one cell per photo"),
        ]
        for (json, message) in cases {
            XCTAssertNotEqual(json, gridDesign)
            XCTAssertNotEqual(json, freeDesign)
            XCTAssertThrowsError(try applying(try decode(json), to: s, aspect: .story), message) { XCTAssertEqual($0.localizedDescription, message) }
        }
        XCTAssertEqual(s.items.map(\.zoom), [1, 1, 1])
    }

    func testEverythingElseIsMadeSafe() throws {
        var d = try decode(gridDesign)
        d.grid.axis = "diagonal"
        d.grid.bands[0].weight = -3
        d.items[0] = Design.Item(item: 2, zoom: 9, offsetX: 4, offsetY: -7, filter: "Sepia", brightness: 3, contrast: 0, saturation: -1, quarterTurns: 7,
                                 flipped: false, captionText: "  one two three four five six seven eight  ", captionPosition: "Left",
                                 captionSize: "XL", captionLook: "Glow", captionFont: "Comic", captionColorHex: "red", captionX: 7, captionY: -2)
        d.items[1].zoom = 0.2
        d.overlays[0] = Design.Layer(kind: "gif", text: "one two three four five six seven eight nine ten", font: "Comic", colorHex: "red",
                                     background: "Glass", place: "Corner", x: 2, y: -1, size: 5, rotation: 400, animation: "Spin", shape: "moon")
        d.overlays[1].text = "no emoji here"
        d.overlays[2].animation = "Typewriter" // text only
        d.overlays[2].colorHex = "00ff7f"
        d.overlays += (0..<9).map { _ in d.overlays[2] }
        d.backgroundHex = "nope"
        d.spacing = 99
        d.corners = -5
        let out = try applying(d, to: try state(3), aspect: .story)
        XCTAssertTrue(out.layout!.bandsAreRows)
        XCTAssertEqual(out.layout!.bands[0].weight, out.layout!.bands[1].weight, "a non-positive weight counts as 1")
        let first = out.items[0]
        XCTAssertEqual(first.zoom, 4)
        XCTAssertEqual(first.offset, CGPoint(x: 1, y: -1))
        XCTAssertNil(first.filter)
        XCTAssertEqual([first.brightness, first.contrast, first.saturation], [0.5, 0.5, 0])
        XCTAssertEqual(first.quarterTurns, 3)
        XCTAssertEqual(first.caption, Caption(text: "one two three four five six", position: .bottom, size: .medium, look: .shadow, center: CGPoint(x: 1, y: 0)), "a point off the cell is clamped to it")
        XCTAssertEqual(out.items[1].zoom, 1)
        XCTAssertEqual(out.overlays.count, 8, "past 8 dropped; the emoji without an emoji is dropped too")
        let text = out.overlays[0]
        XCTAssertEqual(text.kind, .text)
        XCTAssertEqual(text.text, "one two three four five six seven eight")
        XCTAssertEqual(text.font, .classic)
        XCTAssertEqual(text.color, "#FFFFFF")
        XCTAssertEqual(text.background, .shadow)
        XCTAssertEqual(text.center, CGPoint(x: 1, y: 0))
        XCTAssertEqual(text.size, 0.6)
        XCTAssertEqual(text.rotation, 40)
        XCTAssertEqual(text.animation, .none)
        XCTAssertEqual(text.shape, .heart)
        XCTAssertEqual(out.overlays[1].kind, .shape)
        XCTAssertEqual(out.overlays[1].animation, .none)
        XCTAssertEqual(out.overlays[1].color, "#00FF7F")
        XCTAssertEqual(Overlay.hex(out.style.background), "#000000")
        XCTAssertEqual(out.style.spacing, 24)
        XCTAssertEqual(out.style.cornerRadius, 0)
        // A free design with bad colours gets the family's backdrop and no gradient.
        var f = try decode(freeDesign)
        f.backgroundHex = "#12"
        f.gradientHex = "#GGGGGG"
        XCTAssertEqual(try applying(f, to: try state(3), aspect: .story).free?.background, [FreeTemplate.Family.polaroidScatter.background[0]])
    }

    /// Title space: in the catalogue and schema, applied to free and grid layouts, and a header title then sits on backdrop.
    func testTitleSpaceIsDescribedAndApplied() throws {
        let body = try body(try designRequest(try state(8), aspect: .story, brief: "", apiKey: key))
        let system = try XCTUnwrap(body["system"] as? String)
        for phrase in ["\"titleSpace\"", "reserve title space", "text over photos must have a background bar", "never place text across two photos",
                       "keep text off faces"] {
            XCTAssertTrue(system.contains(phrase), phrase)
        }
        // Each family's line names the counts at which its photos stay large (measured, see FreeTemplateTests).
        for f in FreeTemplate.Family.allCases {
            let line = try XCTUnwrap(system.split(separator: "\n").first { $0.hasPrefix("- \(f.rawValue): ") }, f.rawValue)
            XCTAssertTrue(line.contains(f.largePhotosUpTo >= 12 ? "2 to 12 items" : "Best for 2 to \(f.largePhotosUpTo) items"), String(line))
        }
        XCTAssertTrue(system.contains("- arches: ") && system.contains("prefer grid or slantedGrid"))
        let schema = try XCTUnwrap(((body["output_config"] as? [String: Any])?["format"] as? [String: Any])?["schema"] as? [String: Any])
        let property = try XCTUnwrap((schema["properties"] as? [String: [String: Any]])?["titleSpace"])
        XCTAssertEqual(property["enum"] as? [String], ["none", "header", "footer", "both"])
        XCTAssertTrue((schema["required"] as? [String] ?? []).contains("titleSpace"))

        // Free: the template is generated below the header and the title is centred in the band, clear of every cell.
        let s = try state(3)
        let header = freeDesign.replacingOccurrences(of: #""explanation":"Pastel scrapbook."}"#, with: #""explanation":"Pastel scrapbook.","titleSpace":"header"}"#)
        let out = try applying(try decode(header), to: s, aspect: .portrait)
        XCTAssertEqual(out.style.titleSpace, .header)
        XCTAssertEqual(out.free?.space, .header)
        XCTAssertEqual(out.free?.cells, FreeTemplate(.polaroidScatter, count: 3, aspect: .portrait, titleSpace: .header).cells)
        let title = try XCTUnwrap(out.overlays.first)
        XCTAssertEqual(title.center.y, TitleSpace.defaultSize / 2, accuracy: 1e-9, "no size given: the default band")
        XCTAssertEqual(title.background, .shadow, "text in title space needs no bar")
        let canvas = CanvasAspect.portrait.size, box = overlaySize(title, width: canvas.width)
        let text = CGRect(x: title.center.x * canvas.width - box.width / 2, y: title.center.y * canvas.height - box.height / 2, width: box.width, height: box.height)
        for p in placedCells(.free(try XCTUnwrap(out.free)), in: canvas, style: out.style) {
            XCTAssertFalse(p.frame.intersects(text), "cell \(p.item) \(p.frame) under the title \(text)")
        }
        XCTAssertEqual(design(of: out).titleSpace, "header")
        assertSame(try applying(design(of: out), to: out, aspect: .portrait), out)
        // Grid: the cells move below the header too; an unknown name is no title space.
        let grid = try applying(try decode(gridDesign.replacingOccurrences(of: #""titleSpace":"none""#, with: #""titleSpace":"both""#)), to: s, aspect: .story)
        XCTAssertEqual(grid.style.titleSpace, .both)
        let cells = placedCells(.grid(grid.layout!.rects), in: CanvasAspect.story.size, style: grid.style)
        XCTAssertTrue(cells.allSatisfy { $0.frame.minY >= 0.09 * 1920 - 1e-6 && $0.frame.maxY <= 0.91 * 1920 + 1e-6 })
        XCTAssertEqual(grid.overlays[0].center.y, 1 - 0.045, accuracy: 1e-9, "Footer centres in the footer band")
        let odd = try applying(try decode(gridDesign.replacingOccurrences(of: #""titleSpace":"none""#, with: #""titleSpace":"sidebar""#)), to: s, aspect: .story)
        XCTAssertEqual(odd.style.titleSpace, .none)
    }

    /// Title space size: described with its range, applied (clamped) to the style, the free template and the title.
    func testTitleSpaceSizeIsDescribedClampedAndApplied() throws {
        let body = try body(try designRequest(try state(3), aspect: .story, brief: "", apiKey: key))
        let system = try XCTUnwrap(body["system"] as? String)
        for phrase in ["\"titleSpaceSize\"", "from 0.05 to 0.25", "Size it to the title you write"] { XCTAssertTrue(system.contains(phrase), phrase) }
        let schema = try XCTUnwrap(((body["output_config"] as? [String: Any])?["format"] as? [String: Any])?["schema"] as? [String: Any])
        XCTAssertEqual((schema["properties"] as? [String: [String: Any]])?["titleSpaceSize"]?["type"] as? String, "number")
        XCTAssertTrue((schema["required"] as? [String] ?? []).contains("titleSpaceSize"))

        let s = try state(3)
        func applied(_ size: Double) throws -> DesignState {
            try applying(try decode(freeDesign.replacingOccurrences(of: #""explanation":"Pastel scrapbook."}"#,
                                                                    with: #""explanation":"Pastel scrapbook.","titleSpace":"header","titleSpaceSize":\#(size)}"#)), to: s, aspect: .story)
        }
        let out = try applied(0.12)
        XCTAssertEqual(out.style.titleSpaceSize, 0.12, accuracy: 1e-9)
        XCTAssertEqual(out.free?.spaceSize ?? 0, 0.12, accuracy: 1e-9)
        XCTAssertEqual(out.overlays[0].center.y, 0.06, accuracy: 1e-9, "Header centres in the band")
        XCTAssertEqual(design(of: out).titleSpaceSize ?? 0, 0.12, accuracy: 1e-9)
        assertSame(try applying(design(of: out), to: out, aspect: .story), out)
        XCTAssertEqual(try applied(0.9).style.titleSpaceSize, 0.25, accuracy: 1e-9)
        XCTAssertEqual(try applied(-1).style.titleSpaceSize, 0.05, accuracy: 1e-9)
    }

    /// Bare text centred on a photo gets a bar (dark for light text, light for dark text); on backdrop it stays bare.
    /// A design using the older font and background names (an earlier answer, or a Refine of one) applies the new ones.
    func testOlderFontAndStyleNamesStillApply() throws {
        var d = try decode(gridDesign)
        d.overlays[0].font = "Rounded"
        d.overlays[0].background = "Light bar"
        d.items[0].captionLook = "Dark bar"
        d.items[0].captionFont = "Condensed"
        d.items[1].captionLook = "Neon"
        let out = try applying(d, to: try state(3), aspect: .story)
        XCTAssertEqual(out.overlays[0].font, .modern)
        XCTAssertEqual(out.overlays[0].background, .light)
        XCTAssertEqual(out.items[0].caption.look, .dark)
        XCTAssertEqual(out.items[0].caption.font, .strong)
        XCTAssertEqual(out.items[1].caption.look, .neon)
    }

    func testBareTextOnAPhotoGetsABar() throws {
        var d = try decode(gridDesign)
        let bare = { (hex: String, y: Double) in
            Design.Layer(kind: "text", text: "sun, sea & us", font: "Marker", colorHex: hex, background: "None", place: "", x: 0.5, y: y, size: 0.08,
                         rotation: 0, animation: "None", shape: "")
        }
        d.overlays = [bare("#FFFFFF", 0.5), bare("#7A4A21", 0.5), bare("#7A4A21", 0.05), bare("#FFFFFF", 0.4)]
        d.overlays[3].background = "Light bar" // a bar Claude chose is kept
        d.titleSpace = "header"
        let out = try applying(d, to: try state(3), aspect: .story)
        XCTAssertEqual(out.overlays.map(\.background), [.dark, .light, .shadow, .light])
    }

    func testFailuresMapToMessagesWithoutTheKey() async throws {
        let request = try designRequest(try state(2), aspect: .story, brief: "", apiKey: key)
        StubProtocol.status = 200
        StubProtocol.body = reply(freeDesign)
        let d = try await requestDesign(request, session: session)
        XCTAssertEqual(d.family, "polaroidScatter")
        for (status, body, expected) in [
            (200, reply(freeDesign, stopReason: "refusal"), "Claude declined this request"),
            (200, reply(#"{"layoutKind":"gr"#, stopReason: "max_tokens"), "Response was cut off"),
            (200, reply(#"{"layoutKind":"grid"}"#), "Claude's answer couldn't be read"),
            (401, Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key \#(key)"}}"#.utf8), "That API key was rejected"),
            (429, Data(), "Rate limited, try again shortly"),
            (400, Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"bad thing with \#(key)"}}"#.utf8), "bad thing with •••"),
        ] {
            StubProtocol.status = status
            StubProtocol.body = body
            do {
                _ = try await requestDesign(request, session: session)
                XCTFail("HTTP \(status) should fail")
            } catch {
                XCTAssertEqual(error.localizedDescription, expected)
                XCTAssertFalse(error.localizedDescription.contains(key))
            }
        }
    }

    // MARK: History

    func testUndoStepsBackThroughDesigns() throws {
        let original = try state(3)
        var history = DesignHistory<DesignState>(), s = original
        for json in [gridDesign, freeDesign, gridDesign.replacingOccurrences(of: "Summer days", with: "Again")] {
            XCTAssertNil(history.push(s))
            s = try applying(try decode(json), to: s, aspect: .story)
        }
        XCTAssertEqual(s.overlays.first?.text, "Again")
        let afterTwo = history.entries[2]
        s = try XCTUnwrap(history.pop())
        assertSame(s, afterTwo)
        _ = history.pop()
        s = try XCTUnwrap(history.pop())
        assertSame(s, original)
        XCTAssertTrue(history.isEmpty)
        XCTAssertNil(history.pop())

        var capped = DesignHistory<Int>()
        let dropped = (0..<12).compactMap { capped.push($0) }
        XCTAssertEqual(dropped, [0, 1], "the oldest go first")
        XCTAssertEqual(capped.entries, Array(2..<12))
    }
}
