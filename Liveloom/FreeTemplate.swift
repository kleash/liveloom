import CoreImage
import UIKit

/// A non-grid template: cells placed freely on the canvas, each with its own frame, tilt, mask shape, stacking order and
/// frame decoration, over a solid or two-colour gradient background. Every field is a plain value or a small named set,
/// so it round-trips through JSON (drafts, and later Claude, which picks a family by name).
struct FreeTemplate: Codable, Equatable {
    enum Family: String, Codable, CaseIterable {
        case circles, hearts, arches, honeycomb, blobs
        case polaroidScatter, polaroidStack
        case diagonalBands, slantedGrid, waveSplit
        case filmStrip, photoBooth
    }

    enum Shape: String, Codable { case rect, circle, heart, arch, hexagon, blob, polygon }
    /// polaroid: white frame with a thick bottom and a shadow; tape: thin white border, shadow and a tape strip;
    /// film: black frame with sprocket holes; strip: white photo-booth border, no shadow (stacked cells join up).
    /// calendar: a page with a coloured header band, its number and binder rings (the Recap's tear-off calendar).
    enum Decoration: String, Codable { case none, polaroid, film, tape, strip, calendar }

    struct Cell: Codable, Equatable {
        var frame: CGRect // in the unit canvas, top-left origin
        var rotation: Double = 0 // degrees, clockwise about the frame's centre
        var shape = Shape.rect
        var points: [CGPoint]? // .polygon only: the outline in the frame's unit square
        var z = 0 // drawn in ascending order (ties: cell order)
        var decoration = Decoration.none
    }

    var family: Family
    var aspect: CanvasAspect // the canvas it was generated for
    var cells: [Cell]
    var background: [String] // one sRGB hex colour, or two for a top-to-bottom gradient
    var titleSpace: TitleSpace? // the bands it was generated to leave free; nil is none (and older drafts)
    var titleSpaceSize: CGFloat? // their height; nil without title space, or 14% in templates saved before it could be set
    var recap: Recap.Design? // the Recap design it was made for (the tear-off calendar has its own pages); nil otherwise

    /// `family` laid out for `n` cells on `aspect`, inside what `titleSpace` leaves; deterministic (a fixed seeded
    /// sequence stands in for randomness).
    init(_ family: Family, count n: Int, aspect: CanvasAspect, background: [String]? = nil, titleSpace: TitleSpace = .none,
         titleSpaceSize: CGFloat = TitleSpace.defaultSize, recap: Recap.Design? = nil) {
        self.family = family
        self.recap = recap
        self.aspect = aspect
        self.background = background ?? family.background
        self.titleSpace = titleSpace == .none ? nil : titleSpace
        self.titleSpaceSize = titleSpace == .none ? nil : titleSpaceSize
        let top = titleSpace.top(titleSpaceSize), k = 1 - top - titleSpace.bottom(titleSpaceSize)
        cells = family.cells(n, aspect.size.width / aspect.size.height / k, calendar: recap == .tearOff).map { c in
            var c = c
            c.frame = CGRect(x: c.frame.minX, y: top + c.frame.minY * k, width: c.frame.width, height: c.frame.height * k)
            return c
        }
    }

    init(family: Family, aspect: CanvasAspect, cells: [Cell], background: [String]) {
        (self.family, self.aspect, self.cells, self.background) = (family, aspect, cells, background)
    }

    var space: TitleSpace { titleSpace ?? .none }
    var spaceSize: CGFloat { titleSpaceSize ?? TitleSpace.oldSize }

    /// The same family for `n` cells (add/remove photos), another canvas or other title space, keeping the background.
    func regenerated(count n: Int, aspect: CanvasAspect? = nil, titleSpace: TitleSpace? = nil, titleSpaceSize: CGFloat? = nil) -> FreeTemplate {
        FreeTemplate(family, count: n, aspect: aspect ?? self.aspect, background: background, titleSpace: titleSpace ?? space,
                     titleSpaceSize: titleSpaceSize ?? spaceSize, recap: recap)
    }

    var backdrop: Backdrop {
        Backdrop(top: cgColor(hex: background.first ?? "#000000"), bottom: background.count > 1 ? cgColor(hex: background[1]) : nil)
    }
}

/// The template strip's chips; Grid is the band layouts.
enum TemplateCategory: String, CaseIterable {
    case grid = "Grid", shapes = "Shapes", scrapbook = "Scrapbook", splits = "Splits", film = "Film"

    var families: [FreeTemplate.Family] { FreeTemplate.Family.allCases.filter { $0.category == self } }
}

extension FreeTemplate.Family {
    var category: TemplateCategory {
        switch self {
        case .circles, .hearts, .arches, .honeycomb, .blobs: .shapes
        case .polaroidScatter, .polaroidStack: .scrapbook
        case .diagonalBands, .slantedGrid, .waveSplit: .splits
        case .filmStrip, .photoBooth: .film
        }
    }

    var title: String {
        switch self {
        case .circles: "Circles"
        case .hearts: "Hearts"
        case .arches: "Arches"
        case .honeycomb: "Honeycomb"
        case .blobs: "Blobs"
        case .polaroidScatter: "Polaroid scatter"
        case .polaroidStack: "Taped stack"
        case .diagonalBands: "Diagonal bands"
        case .slantedGrid: "Slanted grid"
        case .waveSplit: "Waves"
        case .filmStrip: "Film strip"
        case .photoBooth: "Photo booth"
        }
    }

    var background: [String] {
        switch self {
        case .circles: ["#FFD1DC", "#C9D7FF"]
        case .hearts: ["#FFC2D4", "#FF7AA2"]
        case .arches: ["#F4E3D3", "#E2B79A"]
        case .honeycomb: ["#FFD166", "#FF9F1C"]
        case .blobs: ["#C3F0E4", "#A9C9FF"]
        case .polaroidScatter: ["#EFE6D8", "#D8C8B0"]
        case .polaroidStack: ["#D9B99B", "#B88B62"]
        case .diagonalBands, .slantedGrid, .waveSplit: ["#FFFFFF"]
        case .filmStrip: ["#FBE7C6", "#F4C9A8"]
        case .photoBooth: ["#E63946", "#9D0208"]
        }
    }

    /// The largest item count at which every photo still covers at least 7% of the canvas (a 14-cell grid's share), on
    /// every canvas aspect; measured, and checked by FreeTemplateTests. Design with Claude is told to prefer a grid past it.
    var largePhotosUpTo: Int {
        switch self {
        case .hearts: 3
        case .circles, .honeycomb, .blobs: 5
        case .polaroidScatter, .photoBooth: 6
        case .filmStrip: 7
        case .arches, .polaroidStack: 9
        case .diagonalBands, .slantedGrid, .waveSplit: 12
        }
    }

    /// Cells for `n` items on a canvas of aspect `a` (width / height).
    fileprivate func cells(_ n: Int, _ a: CGFloat, calendar: Bool = false) -> [FreeTemplate.Cell] {
        let h = 1 / a // the canvas is 1 wide and h tall in "width units", so squares stay square
        typealias Cell = FreeTemplate.Cell
        // A box in width units to a cell, scaled by `s` about its centre and nudged by (dx, dy).
        func cell(_ b: CGRect, _ s: CGFloat = 1, dx: CGFloat = 0, dy: CGFloat = 0, _ shape: FreeTemplate.Shape = .rect,
                  rotation: Double = 0, z: Int = 0, _ d: FreeTemplate.Decoration = .none) -> Cell {
            let w = b.width * s, ht = b.height * s
            let r = CGRect(x: b.midX - w / 2 + dx, y: b.midY - ht / 2 + dy, width: w, height: ht)
            return Cell(frame: CGRect(x: r.minX, y: r.minY * a, width: r.width, height: r.height * a), rotation: rotation, shape: shape, z: z, decoration: d)
        }
        // Staggered rows where they give boxes as large as plain rows do, plain rows where those are larger.
        func larger(_ a: [CGRect], _ b: [CGRect]) -> [CGRect] { b[0].width * b[0].height > a[0].width * a[0].height * 1.0001 ? b : a }
        if calendar { return fitted(pack(n, height: h, boxAspect: 0.7...0.85, margin: 0.04).map { cell($0, 0.92, .rect, .calendar) }, aspect: a) }
        let out: [Cell]
        switch self {
        case .circles:
            out = larger(pack(n, height: h, boxAspect: 1...1, stagger: true, rowStep: 0.88), pack(n, height: h, boxAspect: 1...1)).enumerated().map { i, b in
                cell(b, 0.84 + 0.12 * seeded(i, 1), dx: (seeded(i, 2) - 0.5) * 0.06 * b.width, dy: (seeded(i, 3) - 0.5) * 0.06 * b.width, .circle)
            }
        case .hearts:
            out = pack(n, height: h, boxAspect: 1...1).enumerated().map { i, b in
                cell(b, 0.92, .heart, rotation: (i % 2 == 0 ? -1 : 1) * Double(4 + 6 * seeded(i, 4)))
            }
        case .arches:
            out = pack(n, height: h, boxAspect: 0.5...1.1).map { cell($0, 0.94, .arch) }
        case .honeycomb:
            out = pack(n, height: h, boxAspect: sqrt(3) / 2...sqrt(3) / 2, stagger: true, rowStep: 0.75).map { cell($0, 0.95, .hexagon) }
        case .blobs:
            out = larger(pack(n, height: h, boxAspect: 0.7...1.4, stagger: true, rowStep: 0.9), pack(n, height: h, boxAspect: 0.7...1.4)).enumerated().map { i, b in
                cell(b, 0.86 + 0.1 * seeded(i, 5), .blob, rotation: Double((seeded(i, 6) - 0.5) * 50))
            }
        case .polaroidScatter:
            out = pack(n, height: h, boxAspect: 0.7...1, margin: 0.07).enumerated().map { i, b in
                // From 10 on (a photo dump): bigger prints that overlap, each over the next so every bottom border shows.
                cell(b, n >= 10 ? 1.22 : 1.12, dx: (seeded(i, 7) - 0.5) * 0.12 * b.width, dy: (seeded(i, 8) - 0.5) * 0.12 * b.height,
                     rotation: Double((seeded(i, 9) - 0.5) * 20), z: n >= 10 ? -i : Int(seeded(i, 10) * 1000), .polaroid)
            }
        case .polaroidStack:
            out = pack(n, height: h, boxAspect: 0.85...1.2, margin: 0.08).enumerated().map { i, b in
                cell(b, n <= 4 ? 1.22 : 1.14, dx: (seeded(i, 11) - 0.5) * 0.08 * b.width, dy: (seeded(i, 12) - 0.5) * 0.08 * b.height,
                     rotation: (i % 2 == 0 ? -1 : 1) * Double(3 + 5 * seeded(i, 13)), z: i, .tape)
            }
        case .diagonalBands: out = diagonalCells(n, a)
        case .slantedGrid: out = slantedCells(n, a)
        case .waveSplit: out = waveCells(n, a)
        case .filmStrip, .photoBooth: out = strips(n, h, film: self == .filmStrip).map { cell($0.box, 1, .rect, $0.film ? .film : .strip) }
        }
        return fitted(out, aspect: a)
    }
}

// MARK: Generators

/// A value in 0..<1 from a fixed sequence (splitmix64 of `i` and `salt`): the "random" tilts and nudges.
func seeded(_ i: Int, _ salt: Int) -> CGFloat {
    var z = UInt64(truncatingIfNeeded: i &* 7919 &+ salt &* 104_729) &+ 0x9E37_79B9_7F4A_7C15
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return CGFloat(z >> 11) / CGFloat(1 << 53)
}

/// `n` boxes in rows on a canvas 1 wide and `height` tall (width units), inside `margin`: the column count and box
/// aspect (width / height, within `boxAspect`) that give the largest boxes. Space the aspect range leaves over goes into
/// even gaps between columns and between rows, not round the outside. With `stagger`, every other row holds one box
/// fewer and sits half a column across (a honeycomb), starting with whichever row fills the last one, and rows are
/// `rowStep` box heights apart (plus any leftover gap).
private func pack(_ n: Int, height: CGFloat, boxAspect: ClosedRange<CGFloat>, stagger: Bool = false, rowStep: CGFloat = 1,
                  margin: CGFloat = 0.03) -> [CGRect] {
    let w = 1 - 2 * margin, h = height - 2 * margin
    var best: (area: CGFloat, full: Bool, c: Int, phase: Int, counts: [Int], bw: CGFloat, bh: CGFloat)?
    for c in 1...n {
        let st = stagger && c > 1
        for phase in st ? [0, 1] : [0] {
            var counts: [Int] = [], left = n, cap = c
            while left > 0 {
                cap = st && (counts.count + phase) % 2 == 1 ? c - 1 : c
                counts.append(min(cap, left))
                left -= counts.last!
            }
            let full = counts.last == cap
            var bw = w / CGFloat(c), bh = h / (1 + CGFloat(counts.count - 1) * (st ? rowStep : 1))
            bw = min(bw, bh * boxAspect.upperBound)
            bh = min(bh, bw / boxAspect.lowerBound)
            let area = bw * bh
            if best == nil || area > best!.area * (1 + 1e-6) || (area > best!.area * (1 - 1e-6) && full && !best!.full) {
                best = (area, full, c, phase, counts, bw, bh)
            }
        }
    }
    let (_, _, c, phase, counts, bw, bh) = best!
    let st = stagger && c > 1, rows = counts.count
    let gapX = c > 1 ? (w - CGFloat(c) * bw) / CGFloat(c - 1) : 0, pitchX = bw + gapX
    let used = bh * (1 + CGFloat(rows - 1) * (st ? rowStep : 1))
    let pitchY = bh * (st ? rowStep : 1) + (rows > 1 ? (h - used) / CGFloat(rows - 1) : 0)
    let x0 = margin + (c > 1 ? 0 : (w - bw) / 2), y0 = margin + (rows > 1 ? 0 : (h - bh) / 2)
    var out: [CGRect] = []
    for (k, count) in counts.enumerated() {
        // Staggered rows keep their slot grid (so neighbouring rows interlock); a short last row is centred within it.
        let odd = st && (k + phase) % 2 == 1, slots = odd ? c - 1 : c
        let shift = st ? (odd ? 0.5 : 0) + CGFloat((slots - count) / 2) : CGFloat(slots - count) / 2
        for j in 0..<count {
            out.append(CGRect(x: x0 + (shift + CGFloat(j)) * pitchX, y: y0 + CGFloat(k) * pitchY, width: bw, height: bh))
        }
    }
    return out
}

/// Film or photo-booth strips side by side (up to 4): the strip count that gives the most picture area, each frame's
/// width / height kept where the picture inside its decoration stays between about 1:2 and 8:5 (film) or 2:3 and 7:5
/// (booth). Film runs the full height where the frames allow; booth strips keep a band of backdrop above and below.
/// Leftover width goes into the gaps between strips. Boxes in width units.
private func strips(_ n: Int, _ h: CGFloat, film: Bool) -> [(box: CGRect, film: Bool)] {
    let ratio: ClosedRange<CGFloat> = film ? 0.7...1.9 : 0.7...1.34, margin: CGFloat = 0.05, minGap: CGFloat = 0.04
    let ends: CGFloat = film ? 0 : 0.08
    let photo = { (w: CGFloat, fh: CGFloat) in film ? 0.68 * w * (fh - 0.1 * w) : 0.88 * w * (fh - 0.12 * w) } // see decorationInsets
    var best: (area: CGFloat, counts: [Int], widths: [CGFloat], heights: [CGFloat])?
    for columns in 1...min(4, n) {
        let counts = (0..<columns).map { n / columns + ($0 < n % columns ? 1 : 0) }
        let maxWidth = (1 - 2 * margin - CGFloat(columns - 1) * minGap) / CGFloat(columns)
        let tall = film ? counts.map { h / CGFloat($0) } : Array(repeating: (h - 2 * ends) / CGFloat(counts.max()!), count: columns)
        let widths = tall.map { min($0 * ratio.upperBound, maxWidth) }
        let heights = zip(tall, widths).map { min($0, $1 / ratio.lowerBound) }
        let area = zip(counts, zip(widths, heights)).reduce(0) { $0 + CGFloat($1.0) * photo($1.1.0, $1.1.1) }
        if best == nil || area > best!.area * (1 + 1e-6) { best = (area, counts, widths, heights) }
    }
    let (_, counts, widths, heights) = best!
    let total = widths.reduce(0, +), gap = counts.count > 1 ? (1 - 2 * margin - total) / CGFloat(counts.count - 1) : 0
    var x = counts.count > 1 ? margin : (1 - total) / 2
    var out: [(CGRect, Bool)] = []
    for (col, count) in counts.enumerated() {
        let fh = heights[col], stack = fh * CGFloat(count)
        // Strips are centred; booth strips every other one a little lower.
        let y0 = (h - stack) / 2 + (film ? 0 : (col % 2 == 0 ? -1 : 1) * min(0.03, max(0, (h - stack) / 2 - 0.02)))
        for k in 0..<count { out.append((CGRect(x: x, y: y0 + CGFloat(k) * fh, width: widths[col], height: fh), film)) }
        x += widths[col] + gap
    }
    return out
}

/// A straight line across the unit canvas: horizontal-ish (y = a at x = 0, b at x = 1) or vertical-ish (x = a at y = 0, b at y = 1).
private struct Line { var a, b: CGFloat }

private func crossing(_ hl: Line, _ vl: Line) -> CGPoint {
    let dy = hl.b - hl.a, dx = vl.b - vl.a
    let x = (vl.a + dx * hl.a) / (1 - dx * dy)
    return CGPoint(x: x, y: hl.a + dy * x)
}

/// The vertical-ish line through two points.
private func vLine(_ p: CGPoint, _ q: CGPoint) -> Line { let m = (q.x - p.x) / (q.y - p.y); return Line(a: p.x - m * p.y, b: p.x + m * (1 - p.y)) }

/// A polygon cell from its outline in the unit canvas: framed by its bounding box.
private func polygon(_ pts: [CGPoint]) -> FreeTemplate.Cell {
    let xs = pts.map(\.x), ys = pts.map(\.y)
    let f = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    return FreeTemplate.Cell(frame: f, shape: .polygon, points: pts.map { CGPoint(x: ($0.x - f.minX) / f.width, y: ($0.y - f.minY) / f.height) })
}

private func quad(top: Line, bottom: Line, left: Line, right: Line) -> FreeTemplate.Cell {
    polygon([crossing(top, left), crossing(top, right), crossing(bottom, right), crossing(bottom, left)])
}

private let leftEdge = Line(a: 0, b: 0), rightEdge = Line(a: 1, b: 1), topEdge = Line(a: 0, b: 0), bottomEdge = Line(a: 1, b: 1)

/// Bands cut by parallel lines about 10° off horizontal; past 6, two columns slanting opposite ways (a chevron).
private func diagonalCells(_ n: Int, _ a: CGFloat) -> [FreeTemplate.Cell] {
    let tilt = 0.5 * tan(10 * CGFloat.pi / 180) * a // y offset at each side for a 10° line
    func column(_ count: Int, left: Line, right: Line, sign: CGFloat) -> [FreeTemplate.Cell] {
        let t = min(tilt, 0.4 / CGFloat(count)) * sign
        let lines = [topEdge] + (1..<count).map { k in Line(a: CGFloat(k) / CGFloat(count) + t, b: CGFloat(k) / CGFloat(count) - t) } + [bottomEdge]
        return (0..<count).map { quad(top: lines[$0], bottom: lines[$0 + 1], left: left, right: right) }
    }
    if n <= 6 { return column(n, left: leftEdge, right: rightEdge, sign: 1) }
    let divider = Line(a: 0.56, b: 0.44)
    return column((n + 1) / 2, left: leftEdge, right: divider, sign: -1) + column(n / 2, left: divider, right: rightEdge, sign: 1)
}

/// Rows (each of at least 2 cells) split by lines that zig-zag about 14° off vertical; row lines tilt gently.
private func slantedCells(_ n: Int, _ a: CGFloat) -> [FreeTemplate.Cell] {
    let rows = rowCount(n, a, maxRows: max(1, n / 2))
    let counts = (0..<rows).map { n / rows + ($0 >= rows - n % rows ? 1 : 0) }
    let rowTilt = min(0.25 * tan(6 * CGFloat.pi / 180) * a, 0.2 / CGFloat(rows))
    let hLines = [topEdge] + (1..<rows).map { k in
        let base = CGFloat(k) / CGFloat(rows), s: CGFloat = k % 2 == 0 ? 1 : -1
        return Line(a: base + s * rowTilt, b: base - s * rowTilt)
    } + [bottomEdge]
    var out: [FreeTemplate.Cell] = []
    for (r, count) in counts.enumerated() {
        let top = hLines[r], bottom = hLines[r + 1]
        let y0 = CGFloat(r) / CGFloat(rows), y1 = CGFloat(r + 1) / CGFloat(rows)
        let lean = min(0.125 / (a * CGFloat(rows)), 0.35 / CGFloat(count)) // about 14° in pixels, capped so cells stay wide
        let vLines = [leftEdge] + (1..<count).map { j in
            let base = CGFloat(j) / CGFloat(count), s: CGFloat = (r + j) % 2 == 0 ? 1 : -1
            return vLine(CGPoint(x: base + s * lean, y: y0), CGPoint(x: base - s * lean, y: y1))
        } + [rightEdge]
        for j in 0..<count { out.append(quad(top: top, bottom: bottom, left: vLines[j], right: vLines[j + 1])) }
    }
    return out
}

/// The row count (up to `maxRows`) whose cells are least elongated on a canvas of aspect `a`.
private func rowCount(_ n: Int, _ a: CGFloat, maxRows: Int) -> Int {
    (1...maxRows).min { r1, r2 in
        func worst(_ r: Int) -> CGFloat {
            let perRow = CGFloat((n + r - 1) / r), cellAspect = (a / perRow) / (1 / CGFloat(r)) // width / height in pixels
            return max(cellAspect, 1 / cellAspect)
        }
        return worst(r1) < worst(r2)
    }!
}

/// Rows divided by sine waves (1.25 periods across), split into 2 columns past 5 items.
private func waveCells(_ n: Int, _ a: CGFloat) -> [FreeTemplate.Cell] {
    let rows = n <= 5 ? n : (n + 1) / 2
    let counts = (0..<rows).map { n / rows + ($0 < n % rows ? 1 : 0) }
    let amplitude = min(0.03 * a, 0.2 / CGFloat(rows))
    func y(_ k: Int, _ x: CGFloat) -> CGFloat { // line k of rows + 1; the outer two are the canvas edges
        k == 0 ? 0 : k == rows ? 1 : CGFloat(k) / CGFloat(rows) + amplitude * sin(2 * .pi * 1.25 * x + CGFloat(k) * 1.3)
    }
    let samples = 24
    func edge(_ k: Int, from x0: CGFloat, to x1: CGFloat) -> [CGPoint] { // x0 → x1, through every sample point between
        let inner = (1..<samples).map { CGFloat($0) / CGFloat(samples) }.filter { $0 > min(x0, x1) + 1e-6 && $0 < max(x0, x1) - 1e-6 }
        return ([x0] + (x0 < x1 ? inner : inner.reversed()) + [x1]).map { CGPoint(x: $0, y: y(k, $0)) }
    }
    var out: [FreeTemplate.Cell] = []
    for (r, count) in counts.enumerated() {
        for j in 0..<count {
            let x0 = CGFloat(j) / CGFloat(count), x1 = CGFloat(j + 1) / CGFloat(count)
            out.append(polygon(edge(r, from: x0, to: x1) + edge(r + 1, from: x1, to: x0)))
        }
    }
    return out
}

/// Moves (and if need be shrinks) each cell so its tilted outline stays on the canvas.
private func fitted(_ cells: [FreeTemplate.Cell], aspect a: CGFloat) -> [FreeTemplate.Cell] {
    cells.map { c in
        guard c.shape != .polygon else { return c } // the splits tile the canvas exactly
        var c = c
        let h = 1 / a, f = CGRect(x: c.frame.minX, y: c.frame.minY * h, width: c.frame.width, height: c.frame.height * h) // width units
        let t = c.rotation * .pi / 180, cosT = abs(cos(t)), sinT = abs(sin(t))
        var bw = f.width * cosT + f.height * sinT, bh = f.width * sinT + f.height * cosT
        let s = min(1, 1 / bw, h / bh)
        bw *= s; bh *= s
        let cx = min(max(f.midX, bw / 2), 1 - bw / 2), cy = min(max(f.midY, bh / 2), h - bh / 2)
        let w = f.width * s, ht = f.height * s
        c.frame = CGRect(x: cx - w / 2, y: (cy - ht / 2) * a, width: w, height: ht * a)
        return c
    }
}

// MARK: Placement and drawing, shared by the preview and the exporter

/// What the preview and the exporter draw: a band grid (styled by CollageStyle) or a free template.
enum CollageLayout: Equatable {
    case grid([CGRect]) // unit-square cells, as Layout.rects
    case free(FreeTemplate)
}

/// A solid background, or a top-to-bottom gradient.
struct Backdrop {
    var top: CGColor
    var bottom: CGColor?

    /// The backdrop as an infinite Core Image (y up) for a canvas `height` pixels tall; the preview renders a 1-pixel
    /// column of it and stretches that, so both draw the same gradient.
    func image(height: CGFloat) -> CIImage {
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        // CIColor needs RGB components; the default black is a greyscale CGColor.
        let ci = { (c: CGColor) in CIColor(cgColor: c.converted(to: sRGB, intent: .defaultIntent, options: nil) ?? c) }
        guard let bottom else { return CIImage(color: ci(top)) }
        return CIFilter(name: "CILinearGradient", parameters: ["inputPoint0": CIVector(x: 0, y: height), "inputColor0": ci(top),
                                                              "inputPoint1": CIVector(x: 0, y: 0), "inputColor1": ci(bottom)])!.outputImage!
    }
}

/// One cell ready to draw on a canvas, in that canvas's pixels (top-left origin), before its rotation.
struct PlacedCell: Equatable {
    var item: Int // index into the collage's items
    var frame: CGRect // the outer frame, decoration included
    var photo: CGRect // where the picture is filled and cropped (and the caption drawn)
    var mask: CGPath? // the picture's outline; nil is the photo rect itself
    var rotation: CGFloat // radians, clockwise about the frame's centre
    var decoration: FreeTemplate.Decoration

    /// Where `caption` is drawn: the whole frame for a caption on it, else the picture.
    func captionArea(_ caption: Caption) -> CGRect { caption.onFrame == true ? frame : photo }
}

/// The cells of `layout` on a canvas of `size`, in drawing order. The preview (in points) and every export (in pixels)
/// call this, so they draw the same frames, masks, tilts and decorations; everything scales with the canvas width.
func placedCells(_ layout: CollageLayout, in size: CGSize, style: CollageStyle) -> [PlacedCell] {
    switch layout {
    case .grid(let rects):
        let gap = style.gap(size.width), radius = style.radius(size.width), ts = style.titleSpace
        let top = ts.top(style.titleSpaceSize), band = CGSize(width: size.width, height: size.height * (1 - top - ts.bottom(style.titleSpaceSize))) // what the title space leaves
        return rects.enumerated().map { k, r in
            let f = cellFrame(r, in: band, gap: gap).offsetBy(dx: 0, dy: size.height * top), rad = min(radius, f.width / 2, f.height / 2)
            return PlacedCell(item: k, frame: f, photo: f, mask: rad > 0 ? CGPath(roundedRect: f, cornerWidth: rad, cornerHeight: rad, transform: nil) : nil,
                              rotation: 0, decoration: .none)
        }
    case .free(let t):
        let order = t.cells.indices.sorted { (t.cells[$0].z, $0) < (t.cells[$1].z, $1) }
        let gap = 3 * size.width / 390 // the split families' seams; spacing doesn't apply to free templates
        return order.map { k in
            let c = t.cells[k]
            let f = CGRect(x: c.frame.minX * size.width, y: c.frame.minY * size.height, width: c.frame.width * size.width, height: c.frame.height * size.height)
            var photo = f.inset(by: decorationInsets(c.decoration, f.size))
            if let shapeAspect = c.shape.aspect { // circles stay round, whatever the frame
                let s = min(photo.width / shapeAspect, photo.height)
                photo = CGRect(x: photo.midX - s * shapeAspect / 2, y: photo.midY - s / 2, width: s * shapeAspect, height: s)
            }
            var mask: CGPath?
            if c.shape == .polygon, let pts = c.points, pts.count >= 3 {
                let p = CGMutablePath()
                p.addLines(between: pts.map { CGPoint(x: f.minX + $0.x * f.width, y: f.minY + $0.y * f.height) })
                p.closeSubpath()
                mask = p.subtracting(p.copy(strokingWithWidth: gap, lineCap: .butt, lineJoin: .miter, miterLimit: 10))
            } else {
                mask = shapePath(c.shape, in: photo)
            }
            return PlacedCell(item: k, frame: f, photo: photo, mask: mask, rotation: c.rotation * .pi / 180, decoration: c.decoration)
        }
    }
}

extension FreeTemplate.Shape {
    /// Width / height the shape keeps inside its frame; nil stretches with the frame.
    var aspect: CGFloat? {
        switch self {
        case .circle, .heart: 1
        case .hexagon: sqrt(3) / 2
        case .rect, .polygon, .arch, .blob: nil // arches and blobs take their frame's proportions
        }
    }
}

/// The shape's outline filling `r` (top-left origin); nil for a plain rectangle.
private func shapePath(_ shape: FreeTemplate.Shape, in r: CGRect) -> CGPath? {
    let p = CGMutablePath()
    let at = { (x: CGFloat, y: CGFloat) in CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
    switch shape {
    case .rect, .polygon: return nil
    case .circle: p.addEllipse(in: r)
    case .heart:
        p.move(to: at(0.5, 0.98))
        p.addCurve(to: at(0.02, 0.32), control1: at(0.3, 0.8), control2: at(0.02, 0.6))
        p.addCurve(to: at(0.5, 0.2), control1: at(0.02, 0.02), control2: at(0.42, 0))
        p.addCurve(to: at(0.98, 0.32), control1: at(0.58, 0), control2: at(0.98, 0.02))
        p.addCurve(to: at(0.5, 0.98), control1: at(0.98, 0.6), control2: at(0.7, 0.8))
    case .arch:
        let radius = r.width / 2
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + radius), radius: radius, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    case .hexagon: // pointy top
        p.addLines(between: (0..<6).map { k in
            let t = CGFloat(k) * .pi / 3 - .pi / 2
            return at(0.5 + cos(t) / sqrt(3), 0.5 + 0.5 * sin(t)) // the box is sqrt(3)/2 as wide as tall
        })
    case .blob: // a smooth closed curve through 8 points at uneven radii (Catmull-Rom as cubic Béziers)
        let radii: [CGFloat] = [1, 0.84, 0.95, 0.8, 0.97, 0.86, 0.99, 0.82]
        let pts = radii.enumerated().map { k, rad in
            let t = CGFloat(k) * .pi / 4
            return at(0.5 + 0.5 * rad * cos(t), 0.5 + 0.5 * rad * sin(t))
        }
        p.move(to: pts[0])
        for k in 0..<8 {
            let p0 = pts[(k + 7) % 8], p1 = pts[k], p2 = pts[(k + 1) % 8], p3 = pts[(k + 2) % 8]
            p.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                       control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
    }
    p.closeSubpath()
    return p
}

/// Where the picture sits inside a decorated frame of `size`.
func decorationInsets(_ d: FreeTemplate.Decoration, _ size: CGSize) -> UIEdgeInsets {
    let w = size.width
    switch d {
    case .none: return .zero
    case .polaroid: return UIEdgeInsets(top: 0.06 * w, left: 0.06 * w, bottom: 0.25 * w, right: 0.06 * w)
    case .tape: return UIEdgeInsets(top: 0.04 * w, left: 0.04 * w, bottom: 0.04 * w, right: 0.04 * w)
    case .film: return UIEdgeInsets(top: 0.05 * w, left: 0.16 * w, bottom: 0.05 * w, right: 0.16 * w)
    case .strip: return UIEdgeInsets(top: 0.06 * w, left: 0.06 * w, bottom: 0.06 * w, right: 0.06 * w)
    case .calendar: return UIEdgeInsets(top: 0.36 * w, left: 0.05 * w, bottom: 0.05 * w, right: 0.05 * w)
    }
}

/// How far a decoration (its shadow and tape) reaches outside a frame of `size`.
func decorationMargin(_ size: CGSize) -> CGFloat { (0.1 * min(size.width, size.height)).rounded(.up) }

/// Film sprocket holes in a frame of `size` (frame coordinates): a column down each side margin.
func sprocketHoles(_ size: CGSize) -> [CGRect] {
    let w = size.width, side = 0.06 * w, count = max(1, Int(size.height / (0.11 * w)))
    let step = size.height / CGFloat(count)
    return (0..<count).flatMap { k in
        [0.05 * w, w - 0.05 * w - side].map { x in CGRect(x: x, y: step * (CGFloat(k) + 0.5) - side * 0.35, width: side, height: side * 0.7) }
    }
}

/// The tear-off calendar's header bands, January to December.
let calendarColors = ["#E8505B", "#F08A4B", "#E9A825", "#7CB342", "#2EB67D", "#1FA6A6", "#2D9CDB", "#4C6EF5", "#7B5CD6", "#B05CC8", "#E05297", "#C94040"]

/// The month (0 is January) a calendar page in cell `cell` shows: its caption's month, so a page keeps its number and colour
/// when swapped; the cell's place when the caption names no month.
func calendarMonth(cell: Int, caption: Caption?) -> Int {
    let text = caption?.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return Recap.months.firstIndex { $0.lowercased() == text } ?? cell
}

/// The decoration of a frame of `size` drawn under the picture (shadow and frame) or over it (tape), `scale` pixels per
/// unit, covering the frame plus decorationMargin on every side; nil when there is nothing to draw. `index` is the
/// page's month (see calendarMonth): a calendar page shows it as its number and colour.
func decorationImage(_ d: FreeTemplate.Decoration, size: CGSize, over: Bool, scale: CGFloat, index: Int = 0) -> CGImage? {
    guard d != .none, !over || d == .tape, size.width >= 1, size.height >= 1 else { return nil }
    let m = decorationMargin(size), s = min(size.width, size.height)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let px = CGSize(width: ((size.width + 2 * m) * scale).rounded(.up), height: ((size.height + 2 * m) * scale).rounded(.up))
    return UIGraphicsImageRenderer(size: px, format: format).image { context in
        let cg = context.cgContext
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: m, y: m)
        let frame = CGRect(origin: .zero, size: size)
        if over { // tape across the top edge, slightly askew
            cg.translateBy(x: size.width / 2, y: 0)
            cg.rotate(by: -4 * .pi / 180)
            UIColor(red: 1, green: 0.98, blue: 0.9, alpha: 0.75).setFill()
            UIBezierPath(rect: CGRect(x: -0.2 * size.width, y: -0.045 * s, width: 0.4 * size.width, height: 0.09 * s)).fill()
            return
        }
        if d == .polaroid || d == .tape || d == .calendar {
            cg.setShadow(offset: CGSize(width: 0, height: 0.02 * s * scale), blur: 0.05 * s * scale, color: UIColor.black.withAlphaComponent(0.35).cgColor)
        }
        (d == .film ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.98, alpha: 1)).setFill()
        // Film and booth frames stack edge to edge: a sliver of overlap hides the anti-aliased seam between them.
        if d == .calendar { cg.addPath(tornPage(frame)); cg.fillPath() } else { // torn off along its perforation
            UIBezierPath(rect: d == .film || d == .strip ? frame.insetBy(dx: 0, dy: -0.01 * s) : frame).fill()
        }
        if d == .film {
            cg.setShadow(offset: .zero, blur: 0)
            UIColor(white: 0.95, alpha: 1).setFill()
            for hole in sprocketHoles(size) { UIBezierPath(roundedRect: hole, cornerRadius: hole.height * 0.25).fill() }
        }
        if d == .calendar { // the header band and its number, then two binder rings through the top edge
            let w = size.width
            cg.setShadow(offset: .zero, blur: 0)
            UIColor(cgColor: cgColor(hex: calendarColors[index % 12])).setFill()
            cg.saveGState()
            cg.addPath(tornPage(frame))
            cg.clip()
            UIBezierPath(rect: CGRect(x: 0, y: 0, width: w, height: 0.33 * w)).fill()
            cg.restoreGState()
            let number = NSAttributedString(string: String(format: "%02d", index % 12 + 1), attributes: [
                .font: textFont(.strong, size: 0.2 * w), .foregroundColor: UIColor.white])
            let n = number.size()
            number.draw(at: CGPoint(x: w * 0.95 - n.width, y: 0.165 * w - n.height / 2))
            for x in [0.28 * w, 0.72 * w] {
                UIColor(white: 0, alpha: 0.35).setFill()
                UIBezierPath(ovalIn: CGRect(x: x - 0.025 * w, y: 0.03 * w, width: 0.05 * w, height: 0.05 * w)).fill()
                UIColor(white: 0.3, alpha: 1).setStroke()
                let ring = UIBezierPath(roundedRect: CGRect(x: x - 0.02 * w, y: -0.07 * w, width: 0.04 * w, height: 0.13 * w), cornerRadius: 0.02 * w)
                ring.lineWidth = 0.012 * w
                ring.stroke()
            }
        }
    }.cgImage
}

/// `path` (canvas pixels, top-left origin) rasterised once as a greyscale mask covering `rect` (integral canvas pixels).
func maskImage(_ path: CGPath, rect: CGRect) -> CGImage? {
    guard rect.width >= 1, rect.height >= 1,
          let ctx = CGContext(data: nil, width: Int(rect.width), height: Int(rect.height), bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    ctx.translateBy(x: 0, y: rect.height) // Core Graphics is y-up
    ctx.scaleBy(x: 1, y: -1)
    ctx.translateBy(x: -rect.minX, y: -rect.minY)
    ctx.addPath(path)
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fillPath()
    return ctx.makeImage()
}

func cgColor(hex: String) -> CGColor {
    let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
    return CGColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}
