import Foundation

enum CanvasAspect: String, CaseIterable, Codable {
    case story = "9:16", square = "1:1", portrait = "4:5"

    /// HD output pixel size, always 1080 px wide (see ExportQuality.canvas).
    var size: CGSize {
        switch self {
        case .story: CGSize(width: 1080, height: 1920)
        case .square: CGSize(width: 1080, height: 1080)
        case .portrait: CGSize(width: 1080, height: 1350)
        }
    }
}

/// Bands of plain backdrop kept free of photos for a title, each `size` (a fraction of the canvas height) tall: the
/// layout (grid or free template) is laid out in what is left.
enum TitleSpace: String, CaseIterable, Codable {
    case none, header, footer, both

    static let sizes: ClosedRange<CGFloat> = 0.05...0.25
    static let defaultSize: CGFloat = 0.09
    static let oldSize: CGFloat = 0.14 // drafts and templates saved before the size could be set

    func top(_ size: CGFloat) -> CGFloat { self == .header || self == .both ? size : 0 }
    func bottom(_ size: CGFloat) -> CGFloat { self == .footer || self == .both ? size : 0 }
}

/// Export resolution: HD is 1080 px wide (H.264), 4K is 2160 px wide (HEVC).
enum ExportQuality: String, CaseIterable, Codable {
    case hd = "HD", uhd = "4K"

    func canvas(_ aspect: CanvasAspect) -> CGSize {
        let s: CGFloat = self == .hd ? 1 : 2
        return CGSize(width: aspect.size.width * s, height: aspect.size.height * s)
    }
}

/// Collage lengths offered, in seconds; 3 s is the classic Live Photo length.
let collageLengths: [Double] = [3, 5, 10, 15, 30]

/// A collage layout: bands stacked along one axis, each band split into cells across the other. Sizes are weights.
struct Layout: Equatable, Codable {
    struct Band: Equatable, Codable { var weight: CGFloat; var cells: [CGFloat] }
    var bandsAreRows: Bool
    var bands: [Band]

    /// Smallest cell side, as a fraction of the canvas side, that dragging a divider may produce.
    static let minFraction: CGFloat = 0.1

    /// Cell rects in the unit square (origin top-left), band by band; they tile it exactly, the gap is applied when drawing.
    var rects: [CGRect] {
        var out: [CGRect] = []
        var b0: CGFloat = 0
        let bandTotal = bands.reduce(0) { $0 + $1.weight }
        for band in bands {
            let bs = band.weight / bandTotal
            var c0: CGFloat = 0
            let cellTotal = band.cells.reduce(0, +)
            for w in band.cells {
                let cs = w / cellTotal
                out.append(bandsAreRows ? CGRect(x: c0, y: b0, width: cs, height: bs) : CGRect(x: b0, y: c0, width: bs, height: cs))
                c0 += cs
            }
            b0 += bs
        }
        return out
    }

    var cellCount: Int { bands.reduce(0) { $0 + $1.cells.count } }

    // Template creator edits; each is a no-op outside 1–4 bands, 1–4 cells per band and 2–12 cells in total.
    mutating func addBand() {
        guard bands.count < 4, cellCount < 12 else { return }
        bands.append(Band(weight: bands.map(\.weight).reduce(0, +) / CGFloat(bands.count), cells: [1]))
    }

    mutating func removeBand(_ b: Int) {
        guard bands.count > 1, cellCount - bands[b].cells.count >= 2 else { return }
        bands.remove(at: b)
    }

    mutating func addCell(_ b: Int) {
        guard bands[b].cells.count < 4, cellCount < 12 else { return }
        bands[b].cells.append(bands[b].cells.reduce(0, +) / CGFloat(bands[b].cells.count))
    }

    mutating func removeCell(_ b: Int) {
        guard bands[b].cells.count > 1, cellCount > 2 else { return }
        bands[b].cells.removeLast()
    }

    /// Without cell `i` (counted band by band, as in `rects`): its band neighbours share its space in their weight ratio,
    /// and a band left empty is dropped so the other bands share its space. Everything else is unchanged.
    func removing(cell i: Int) -> Layout {
        var l = self, j = i
        for b in bands.indices {
            guard j >= bands[b].cells.count else {
                l.bands[b].cells.remove(at: j)
                if l.bands[b].cells.isEmpty { l.bands.remove(at: b) }
                return l
            }
            j -= bands[b].cells.count
        }
        return l
    }

    /// With `n` more cells, each added to the band with the fewest cells (ties: the last band) or, when every band has 4,
    /// as a new band; at most 12 cells in all. New cells and bands get their siblings' mean weight, so existing cells keep
    /// their ratios within their bands. Also returns where each new cell lands in `rects` order, in the order added.
    func adding(cells n: Int) -> (layout: Layout, at: [Int]) {
        var l = self, at: [Int] = []
        for _ in 0..<n where l.cellCount < 12 {
            let open = l.bands.indices.filter { l.bands[$0].cells.count < 4 }
            let index: Int
            if let fewest = open.map({ l.bands[$0].cells.count }).min(), let b = open.last(where: { l.bands[$0].cells.count == fewest }) {
                l.addCell(b)
                index = l.bands[...b].reduce(0) { $0 + $1.cells.count } - 1
            } else {
                l.addBand()
                index = l.cellCount - 1
            }
            at = at.map { $0 >= index ? $0 + 1 : $0 } + [index]
        }
        return (l, at)
    }

    /// The user's saved templates (JSON in UserDefaults).
    static func saved(_ defaults: UserDefaults = .standard) -> [Layout] {
        defaults.data(forKey: "savedTemplates").flatMap { try? JSONDecoder().decode([Layout].self, from: $0) } ?? []
    }

    static func setSaved(_ layouts: [Layout], _ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(layouts), forKey: "savedTemplates")
    }

    /// Moves the divider after band `i` by `delta` (fraction of the canvas side).
    mutating func moveBandDivider(_ i: Int, by delta: CGFloat) {
        var w = bands.map(\.weight)
        Self.shift(&w, i, by: delta)
        for k in bands.indices { bands[k].weight = w[k] }
    }

    /// Moves the divider after cell `j` of band `band` by `delta` (fraction of the canvas side).
    mutating func moveCellDivider(band: Int, _ j: Int, by delta: CGFloat) {
        Self.shift(&bands[band].cells, j, by: delta)
    }

    /// `w` blended toward equal shares just enough that none is below minFraction (all equal if that's impossible).
    static func clamped(_ w: [CGFloat]) -> [CGFloat] {
        let total = w.reduce(0, +), f = w.map { $0 / total }, m = CGFloat(w.count)
        guard let low = f.min(), low < minFraction - 1e-9 else { return w }
        let a = minFraction * m >= 1 ? 1 : (minFraction - low) / (1 / m - low)
        return f.map { (1 - a) * $0 + a / m }
    }

    private static func shift(_ w: inout [CGFloat], _ i: Int, by delta: CGFloat) {
        let total = w.reduce(0, +), pair = w[i] + w[i + 1], lo = minFraction * total
        guard pair >= 2 * lo else { return }
        let a = min(max(w[i] + delta * total, lo), pair - lo)
        w[i] = a
        w[i + 1] = pair - a
    }

    /// Generated templates for `n` cells, most balanced first: both axes, every split of n into
    /// at most 4 bands of at most 4 cells, with equal weights plus one band or one cell at 2x / 3x.
    /// Saved templates with `n` cells, then the generated ones.
    static func templates(count n: Int, saved: [Layout]) -> [Layout] {
        saved.filter { $0.cellCount == n } + templates(count: n)
    }

    static func templates(count n: Int, limit: Int = 16) -> [Layout] {
        func splits(_ n: Int, parts: Int) -> [[Int]] {
            if n == 0 { return [[]] }
            guard parts > 0 else { return [] }
            return (1...min(4, n)).flatMap { k in splits(n - k, parts: parts - 1).map { [k] + $0 } }
        }
        var candidates: [Layout] = []
        for rowsAxis in [true, false] {
            for split in splits(n, parts: 4) {
                let base = Layout(bandsAreRows: rowsAxis, bands: split.map { Band(weight: 1, cells: Array(repeating: 1, count: $0)) })
                candidates.append(base)
                for factor: CGFloat in [2, 3] {
                    for b in base.bands.indices {
                        if base.bands.count > 1 {
                            var l = base
                            l.bands[b].weight = factor
                            candidates.append(l)
                        }
                        for c in base.bands[b].cells.indices where base.bands[b].cells.count > 1 {
                            var m = base
                            m.bands[b].cells[c] = factor
                            candidates.append(m)
                        }
                    }
                }
            }
        }
        // Score: area spread first, then the most elongated cell.
        func score(_ l: Layout) -> (CGFloat, CGFloat) {
            let r = l.rects, areas = r.map { $0.width * $0.height }
            return (areas.max()! / areas.min()!, r.map { max($0.width / $0.height, $0.height / $0.width) }.max()!)
        }
        var seen = Set<[Int]>()
        let unique = candidates.filter { l in
            seen.insert(l.rects.map { r in [r.minX, r.minY, r.width, r.height].reduce(0) { $0 * 100_000 + Int(($1 * 10_000).rounded()) } }.sorted()).inserted
        }
        return Array(unique.map { ($0, score($0)) }.sorted { $0.1 < $1.1 }.map(\.0).prefix(limit))
    }
}

/// How a new picker selection changes the collage, matched by asset identifier: the current items still picked (indices
/// into `current`) and the picks not yet in the collage (indices into `picks`). Nil when an identifier is missing.
func selectionChange(current: [String?], picks: [String?]) -> (kept: [Int], added: [Int])? {
    guard !current.contains(nil), !picks.contains(nil) else { return nil }
    let picked = Set(picks), have = Set(current)
    return (current.indices.filter { picked.contains(current[$0]) }, picks.indices.filter { !have.contains(picks[$0]) })
}

/// `items` with `i` and `j` exchanged (each keeps its edits); nil when that isn't a swap.
func swapped<T>(_ items: [T], _ i: Int, _ j: Int) -> [T]? {
    guard i != j, items.indices.contains(i), items.indices.contains(j) else { return nil }
    var out = items
    out.swapAt(i, j)
    return out
}

/// `items` with `new` in place of item `i`: same cell, so same place and size, and it keeps the old item's caption;
/// crop, trim, filter and colour are the new media's own defaults.
func replacing(_ items: [CollageItem], at i: Int, with new: CollageItem) -> [CollageItem] {
    var out = items, new = new
    new.caption = items[i].caption
    out[i] = new
    return out
}

/// Pixel rect for a unit cell in a top-left-origin canvas, inset by half the gap on interior edges only.
func cellFrame(_ r: CGRect, in canvas: CGSize, gap: CGFloat) -> CGRect {
    let f = CGRect(x: r.minX * canvas.width, y: r.minY * canvas.height, width: r.width * canvas.width, height: r.height * canvas.height)
    let e: CGFloat = 0.0001
    let left = r.minX > e ? gap / 2 : 0, right = r.maxX < 1 - e ? gap / 2 : 0
    let top = r.minY > e ? gap / 2 : 0, bottom = r.maxY < 1 - e ? gap / 2 : 0
    return CGRect(x: f.minX + left, y: f.minY + top, width: f.width - left - right, height: f.height - top - bottom)
}

/// Where media of size `media` lands (top-left coords) when it aspect-fills `cell`, zoomed by `zoom` (≥ 1)
/// and panned by `offset` in -1...1 per axis (-1 = show the left/top edge). The cell is always fully covered.
func fillFrame(media: CGSize, cell: CGRect, zoom: CGFloat, offset: CGPoint) -> CGRect {
    let s = max(cell.width / media.width, cell.height / media.height) * max(zoom, 1)
    let w = media.width * s, h = media.height * s
    let ox = (w - cell.width) / 2, oy = (h - cell.height) / 2
    let cx = cell.midX - min(max(offset.x, -1), 1) * ox, cy = cell.midY - min(max(offset.y, -1), 1) * oy
    return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
}

/// The crop offset after a drag of `t` points across a cell of `cell` points showing `media` at `zoom`, from `start`:
/// the picture follows the finger, each axis clamped to -1...1, and 0 on an axis with nothing to pan (see fillFrame).
func pannedOffset(_ start: CGPoint, by t: CGSize, media: CGSize, cell: CGSize, zoom: CGFloat) -> CGPoint {
    let f = fillFrame(media: media, cell: CGRect(origin: .zero, size: cell), zoom: zoom, offset: .zero)
    let ox = (f.width - cell.width) / 2, oy = (f.height - cell.height) / 2 // the offset's unit: the overflow per side
    return CGPoint(x: ox > 0 ? min(max(start.x - t.width / ox, -1), 1) : 0, y: oy > 0 ? min(max(start.y - t.height / oy, -1), 1) : 0)
}

/// The crop zoom after a pinch by `scale` from `start`, within 1...4.
func pinchedZoom(_ start: CGFloat, by scale: CGFloat) -> CGFloat { min(max(start * scale, 1), 4) }
