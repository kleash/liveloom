import Foundation

/// The year-end recap preset: 12 picks in month order, a month caption on each cell and the year as a header title.
/// The captions and title are ordinary ones the user can edit or delete.
enum Recap {
    /// The recap designs on offer; add a case (and its layout) for another.
    enum Design: String, CaseIterable {
        case grid = "Grid"

        /// The layout for 12 picks.
        var layout: Layout {
            switch self {
            case .grid: Layout(bandsAreRows: true, bands: Array(repeating: .init(weight: 1, cells: [1, 1, 1]), count: 4))
            }
        }
    }

    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// The year being recapped: last year in January, otherwise this year.
    static func year(on date: Date = .now, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month], from: date)
        return c.month == 1 ? c.year! - 1 : c.year!
    }

    /// Month captions for the first `count` cells (at most 12): small, at the bottom, on a light bar.
    static func captions(count: Int) -> [Caption] {
        months.prefix(count).map { Caption(text: $0, position: .bottom, size: .small, look: .lightBar) }
    }

    /// The year, centred in the header band of a title space `size` tall.
    static func title(year: Int, titleSpaceSize: CGFloat) -> Overlay {
        Overlay(kind: .text, text: String(year), font: .rounded, center: CGPoint(x: 0.5, y: Overlay.centerY(.header, titleSpace: .header, size: titleSpaceSize)),
                size: 0.08)
    }
}
