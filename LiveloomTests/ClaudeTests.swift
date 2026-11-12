import XCTest
@testable import Liveloom

/// Answers every request with the canned status and body; records the last request.
final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class ClaudeTests: XCTestCase {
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

    /// A Messages API response whose first text block is `arrangement` (JSON).
    private func reply(_ arrangement: String, stopReason: String = "end_turn") -> Data {
        try! JSONSerialization.data(withJSONObject: [
            "type": "message", "role": "assistant", "model": "claude-opus-5-5", "stop_reason": stopReason,
            "content": [["type": "text", "text": arrangement]],
        ])
    }

    private let valid = """
    {"axis":"columns","bands":[{"weight":2,"cells":[{"item":2,"weight":1,"zoom":1.5,"offsetX":-0.5,"offsetY":0.25}]},
     {"weight":1,"cells":[{"item":0,"weight":1,"zoom":1,"offsetX":0,"offsetY":0},{"item":1,"weight":3,"zoom":9,"offsetX":4,"offsetY":-1}]}],
     "reason":"Biggest first."}
    """

    func testRequestShape() throws {
        let request = try arrangeRequest(items: try items(3), aspect: .story, instruction: "make the blue one big", apiKey: key)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "content-type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), key)
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        XCTAssertEqual(request.timeoutInterval, 180)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["max_tokens"] as? Int, 16000)
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        for banned in ["thinking", "temperature", "top_p", "top_k", "tool_choice", "stream"] { XCTAssertNil(body[banned], banned) }
        XCTAssertFalse((body["system"] as? String ?? "").isEmpty)
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(Set(schema["required"] as? [String] ?? []), ["axis", "bands", "reason"])
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        let cell = try XCTUnwrap(((((schema["properties"] as? [String: Any])?["bands"] as? [String: Any])?["items"] as? [String: Any])?["properties"] as? [String: Any])?["cells"] as? [String: Any])?["items"] as? [String: Any]
        XCTAssertEqual(Set(cell?["required"] as? [String] ?? []), ["item", "weight", "zoom", "offsetX", "offsetY"])
        XCTAssertEqual(cell?["additionalProperties"] as? Bool, false)

        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0]["role"] as? String, "user")
        let content = try XCTUnwrap(messages[0]["content"] as? [[String: Any]])
        let images = content.filter { $0["type"] as? String == "image" }
        XCTAssertEqual(images.count, 3)
        for image in images {
            let source = try XCTUnwrap(image["source"] as? [String: Any])
            XCTAssertEqual(source["type"] as? String, "base64")
            XCTAssertEqual(source["media_type"] as? String, "image/jpeg")
            let data = try XCTUnwrap(source["data"] as? String)
            XCTAssertFalse(data.contains("\n"))
            XCTAssertNotNil(UIImage(data: try XCTUnwrap(Data(base64Encoded: data))))
        }
        XCTAssertEqual(content.first?["text"] as? String, "Item 0 (photo, 1.33:1):")
        XCTAssertEqual(content.last?["text"] as? String, "Canvas 9:16. make the blue one big")

        // The exact body, for a manual replay against the real API.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("auto-arrange-request-3-items.json")
        try request.httpBody!.write(to: url)
        print("AUTO-ARRANGE REQUEST BODY: \(url.path)")
    }

    func testValidResponseIsApplied() async throws {
        let original = try items(3)
        StubProtocol.status = 200
        StubProtocol.body = reply(valid)
        let arrangement = try await requestArrangement(try arrangeRequest(items: original, aspect: .story, instruction: "", apiKey: key), session: session)
        XCTAssertEqual(arrangement.reason, "Biggest first.")
        let (arranged, layout) = try applying(arrangement, to: original)

        XCTAssertEqual(arranged.map(\.thumb), [original[2].thumb, original[0].thumb, original[1].thumb])
        XCTAssertFalse(layout.bandsAreRows)
        let rects = layout.rects
        XCTAssertEqual(rects[0].width, 2.0 / 3, accuracy: 1e-9) // band weights 2:1
        XCTAssertEqual(rects[1].height, 0.25, accuracy: 1e-9) // cell weights 1:3
        XCTAssertEqual(arranged[0].zoom, 1.5)
        XCTAssertEqual(arranged[0].offset, CGPoint(x: -0.5, y: 0.25))
        XCTAssertEqual(arranged[2].zoom, 4) // clamped from 9
        XCTAssertEqual(arranged[2].offset, CGPoint(x: 1, y: -1)) // clamped from 4
    }

    func testTinyWeightsAreClampedToMinimumCellSize() throws {
        let tiny = valid.replacingOccurrences(of: "\"weight\":3", with: "\"weight\":1000")
        let (_, layout) = try applying(try JSONDecoder().decode(Arrangement.self, from: Data(tiny.utf8)), to: try items(3))
        XCTAssert(layout.rects.allSatisfy { min($0.width, $0.height) >= Layout.minFraction - 1e-9 }, "\(layout.rects)")
    }

    func testMoreThanFourBandsOrCellsPerBandAreRejected() throws {
        func cell(_ i: Int) -> String { #"{"item":\#(i),"weight":1,"zoom":1,"offsetX":0,"offsetY":0}"# }
        let fiveCells = #"{"axis":"rows","bands":[{"weight":1,"cells":["# + (0..<5).map(cell).joined(separator: ",") + #"]}],"reason":""}"#
        let fiveBands = #"{"axis":"rows","bands":["# + (0..<5).map { #"{"weight":1,"cells":["# + cell($0) + "]}" }.joined(separator: ",") + #"],"reason":""}"#
        for bad in [fiveCells, fiveBands] {
            let arrangement = try JSONDecoder().decode(Arrangement.self, from: Data(bad.utf8))
            XCTAssertThrowsError(try applying(arrangement, to: try items(5)), bad)
        }
        let four = #"{"axis":"rows","bands":[{"weight":1,"cells":["# + (0..<4).map(cell).joined(separator: ",") + #"]},{"weight":1,"cells":["# + cell(4) + #"]}],"reason":""}"#
        XCTAssertNoThrow(try applying(try JSONDecoder().decode(Arrangement.self, from: Data(four.utf8)), to: try items(5)))
    }

    func testCaptionRequestShape() throws {
        let request = try captionRequest(item: try items(1)[0], instruction: "funny, with emoji", apiKey: key)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), key)
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertTrue((body["system"] as? String ?? "").contains("no hashtags and no emoji unless"))
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["required"] as? [String], ["captions"])
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        let captions = try XCTUnwrap((schema["properties"] as? [String: Any])?["captions"] as? [String: Any])
        XCTAssertEqual(captions["type"] as? String, "array")
        XCTAssertEqual((captions["items"] as? [String: Any])?["type"] as? String, "string")
        let content = try XCTUnwrap((body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        XCTAssertEqual(content.count, 2)
        let source = try XCTUnwrap(content[0]["source"] as? [String: Any])
        XCTAssertEqual(source["media_type"] as? String, "image/jpeg")
        let jpeg = try XCTUnwrap(UIImage(data: try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(source["data"] as? String)))))
        XCTAssertLessThanOrEqual(max(jpeg.size.width, jpeg.size.height), 512)
        XCTAssertEqual(content[1]["text"] as? String, "Three short captions for this photo. funny, with emoji")
    }

    func testCaptionResponsesAreValidated() async throws {
        let request = try captionRequest(item: try items(1)[0], instruction: "", apiKey: key)
        StubProtocol.status = 200
        StubProtocol.body = reply(#"{"captions":["  Golden hour  ","","This one has far too many words in it","Sunny","Extra fourth"]}"#)
        let ideas = try await requestCaptions(request, session: session)
        XCTAssertEqual(ideas, ["Golden hour", "Sunny", "Extra fourth"])

        for (status, body, expected) in [
            (200, reply(#"{"captions":["", "one two three four five six seven"]}"#), "Claude's captions couldn't be used"),
            (200, reply(#"{"ideas":["Sunny"]}"#), "Claude's answer couldn't be read"),
            (200, reply(#"{"captions":["Sunny"]}"#, stopReason: "refusal"), "Claude declined this request"),
            (200, reply(#"{"captions":["Sunny"]}"#, stopReason: "max_tokens"), "Response was cut off"),
            (401, Data(), "That API key was rejected"),
            (429, Data(), "Rate limited, try again shortly"),
            (400, Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"bad thing with \#(key)"}}"#.utf8), "bad thing with •••"),
        ] {
            StubProtocol.status = status
            StubProtocol.body = body
            do {
                _ = try await requestCaptions(request, session: session)
                XCTFail("\(status) \(String(decoding: body, as: UTF8.self)) should fail")
            } catch {
                XCTAssertEqual(error.localizedDescription, expected)
            }
        }
    }

    func testInvalidResponsesAreRejected() async throws {
        let original = try items(3)
        let request = try arrangeRequest(items: original, aspect: .story, instruction: "", apiKey: key)
        let duplicate = valid.replacingOccurrences(of: "\"item\":1", with: "\"item\":0")
        let missing = valid.replacingOccurrences(of: ",{\"item\":1,\"weight\":3,\"zoom\":9,\"offsetX\":4,\"offsetY\":-1}", with: "")
        XCTAssertNotEqual(missing, valid)
        let zeroWeight = valid.replacingOccurrences(of: "\"weight\":2", with: "\"weight\":0")
        for bad in [duplicate, missing, zeroWeight] {
            StubProtocol.status = 200
            StubProtocol.body = reply(bad)
            let arrangement = try await requestArrangement(request, session: session)
            XCTAssertThrowsError(try applying(arrangement, to: original))
        }

        for (status, body, expected) in [
            (200, reply(valid, stopReason: "refusal"), "Claude declined this request"),
            (200, reply(valid, stopReason: "max_tokens"), "Response was cut off"),
            (401, Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#.utf8), "That API key was rejected"),
            (429, Data(), "Rate limited, try again shortly"),
            (400, Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"bad thing with \#(key)"}}"#.utf8), "bad thing with •••"),
        ] {
            StubProtocol.status = status
            StubProtocol.body = body
            do {
                _ = try await requestArrangement(request, session: session)
                XCTFail("HTTP \(status) should fail")
            } catch {
                XCTAssertEqual(error.localizedDescription, expected)
                XCTAssertFalse(error.localizedDescription.contains(key))
            }
        }
    }

    func testKeepBestChoosesK() async throws {
        let original = try items(5)
        let request = try arrangeRequest(items: original, aspect: .square, instruction: "", keep: 3, apiKey: key)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody!) as? [String: Any])
        let content = try XCTUnwrap((body["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        XCTAssertEqual(content.last?["text"] as? String, "Canvas 1:1. Choose the best 3 of these 5 items and arrange only those.")
        XCTAssertEqual(content.filter { $0["type"] as? String == "image" }.count, 5)

        let three = """
        {"axis":"rows","bands":[{"weight":1,"cells":[{"item":4,"weight":1,"zoom":1,"offsetX":0,"offsetY":0}]},
         {"weight":1,"cells":[{"item":1,"weight":1,"zoom":1,"offsetX":0,"offsetY":0},{"item":2,"weight":1,"zoom":1,"offsetX":0,"offsetY":0}]}],"reason":"r"}
        """
        StubProtocol.status = 200
        StubProtocol.body = reply(three)
        let (chosen, layout) = try applying(try await requestArrangement(request, session: session), to: original, keep: 3)
        XCTAssertEqual(chosen.map(\.thumb), [original[4].thumb, original[1].thumb, original[2].thumb])
        XCTAssertEqual(layout.cellCount, 3)
        XCTAssertEqual(original.count, 5) // what Undo restores is untouched

        let two = three.replacingOccurrences(of: ",{\"item\":2,\"weight\":1,\"zoom\":1,\"offsetX\":0,\"offsetY\":0}", with: "")
        let duplicate = three.replacingOccurrences(of: "\"item\":2", with: "\"item\":4")
        let outOfRange = three.replacingOccurrences(of: "\"item\":2", with: "\"item\":7")
        for bad in [two, duplicate, outOfRange] {
            XCTAssertNotEqual(bad, three)
            XCTAssertThrowsError(try applying(try JSONDecoder().decode(Arrangement.self, from: Data(bad.utf8)), to: original, keep: 3))
        }
    }

    func testFakeKeyNeverSends() async throws {
        let request = try captionRequest(item: try items(1)[0], instruction: "", apiKey: APIKeyStore.fakeKey)
        StubProtocol.lastRequest = nil
        StubProtocol.status = 200
        StubProtocol.body = reply(#"{"captions":["Sunny"]}"#)
        do {
            _ = try await requestCaptions(request, session: session)
            XCTFail("the UI tests' fake key must not get an answer")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Test key: nothing was sent to Claude.")
        }
        XCTAssertNil(StubProtocol.lastRequest, "a request with the fake key reached the network layer")
    }

    func testKeychainRoundTrip() throws {
        let previous = APIKeyStore.load()
        defer { if let previous { try? APIKeyStore.save(previous) } else { APIKeyStore.delete() } }
        try APIKeyStore.save(key)
        XCTAssertEqual(APIKeyStore.load(), key)
        try APIKeyStore.save(key + "2")
        XCTAssertEqual(APIKeyStore.load(), key + "2")
        APIKeyStore.delete()
        XCTAssertNil(APIKeyStore.load())
    }
}
