import XCTest
@testable import Liveloom

final class HeroTests: XCTestCase {
    func testThreeDrawnBandsWithLowercaseCaptions() {
        XCTAssertEqual(DayBands.bands.count, 3)
        XCTAssertTrue(DayBands.bands.allSatisfy { $0.clip == nil && $0.clipURL() == nil }, "nothing to ship yet: every band is drawn")
        XCTAssertTrue(DayBands.bands.allSatisfy { !$0.caption.text.isEmpty && $0.caption.text == $0.caption.text.lowercased() })
        XCTAssertEqual(Set(DayBands.bands.map(\.caption.background)).count, 3, "three different text styles")
    }

    /// A band swaps its drawing for a clip by naming one: a file URL that exists, or a file in the app bundle.
    func testABandPlaysAClipOnceOneIsNamed() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        try Data([0]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var band = DayBands.bands[0]
        band.clip = url.absoluteString
        XCTAssertEqual(band.clipURL(), url)
        band.clip = url.deletingLastPathComponent().appendingPathComponent("missing.mov").absoluteString
        XCTAssertNil(band.clipURL(), "a missing clip falls back to the drawing")
        band.clip = "Info.plist" // any file the bundle has stands in for a bundled clip
        XCTAssertEqual(band.clipURL(in: Bundle(for: Self.self)), Bundle(for: Self.self).url(forResource: "Info.plist", withExtension: nil))
        XCTAssertNotNil(band.clipURL(in: Bundle(for: Self.self)))
    }
}
