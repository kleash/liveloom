import XCTest
@testable import Liveloom

final class ReviewTests: XCTestCase {
    func testAsksAfterTwoSavesOncePerVersion() {
        XCTAssertFalse(shouldAskForReview(saves: 0, lastVersionAsked: "", version: "1.0.0"))
        XCTAssertFalse(shouldAskForReview(saves: 1, lastVersionAsked: "", version: "1.0.0"))
        XCTAssertTrue(shouldAskForReview(saves: 2, lastVersionAsked: "", version: "1.0.0"))
        XCTAssertTrue(shouldAskForReview(saves: 9, lastVersionAsked: "", version: "1.0.0"))
        XCTAssertFalse(shouldAskForReview(saves: 9, lastVersionAsked: "1.0.0", version: "1.0.0"), "asked already in this version")
        XCTAssertTrue(shouldAskForReview(saves: 9, lastVersionAsked: "1.0.0", version: "1.1.0"), "a new version may ask again")
    }
}
