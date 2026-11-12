import XCTest
@testable import Liveloom

final class RecapTests: XCTestCase {
    func testPresetHas12CellsMonthsInOrderAndTheYear() {
        for design in Recap.Design.allCases {
            XCTAssertEqual(design.layout.cellCount, 12, "\(design)")
            XCTAssertEqual(design.layout.rects.count, 12, "\(design)")
        }
        XCTAssertEqual(Recap.captions(count: 12).map(\.text), ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"])
        XCTAssertEqual(Recap.captions(count: 5).map(\.text), ["Jan", "Feb", "Mar", "Apr", "May"], "fewer picks: months in order")
        XCTAssertTrue(Recap.captions(count: 12).allSatisfy { $0.position == .bottom && $0.size == .small && $0.look == .lightBar })
        let title = Recap.title(year: 2026, titleSpaceSize: TitleSpace.defaultSize)
        XCTAssertEqual(title.text, "2026")
        XCTAssertEqual(title.kind, .text)
        XCTAssertLessThan(title.center.y, TitleSpace.defaultSize, "the title sits in the header band")
    }

    func testYearIsLastYearOnlyInJanuary() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let date = { (y: Int, m: Int) in cal.date(from: DateComponents(year: y, month: m, day: 15))! }
        XCTAssertEqual(Recap.year(on: date(2026, 12), calendar: cal), 2026)
        XCTAssertEqual(Recap.year(on: date(2027, 1), calendar: cal), 2026)
        XCTAssertEqual(Recap.year(on: date(2026, 6), calendar: cal), 2026)
    }
}
