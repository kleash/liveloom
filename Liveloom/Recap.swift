import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The year-end recap preset: up to 12 picks in month order, a month caption on each cell and the year as a header title,
/// in one of four designs. The captions and title are ordinary ones the user can edit or delete.
enum Recap {
    enum Design: String, CaseIterable, Codable {
        case reveal, photoDump, filmReel, tearOff

        var title: String {
            switch self {
            case .reveal: "Month-by-month reveal"
            case .photoDump: "Photo dump"
            case .filmReel: "Film reel"
            case .tearOff: "Tear-off calendar"
            }
        }

        /// One or two sRGB hex colours, top to bottom: the collage's backdrop and the highlight cover's.
        var background: [String] {
            switch self {
            case .reveal: ["#101014"]
            case .photoDump: ["#FBEBDD", "#F1CDB4"]
            case .filmReel: ["#2A2522", "#0B0A09"]
            case .tearOff: ["#F4EFE8", "#E2D8CB"]
            }
        }

        /// The reveal plays its months in one by one; the others start together.
        var start: CollageStyle.Start { self == .reveal ? .oneByOne : .together }

        /// How the whole collage moves.
        var motion: Motion {
            switch self {
            case .reveal: .reveal
            case .photoDump: .toss
            case .filmReel: .filmAdvance
            case .tearOff: .tearOff
            }
        }

        /// The free template for `n` picks on `aspect`, under a header band; nil for the reveal, a grid.
        func template(count n: Int, aspect: CanvasAspect) -> FreeTemplate? {
            let family: FreeTemplate.Family
            switch self {
            case .reveal: return nil
            case .photoDump: family = .polaroidScatter
            case .filmReel: family = .filmStrip
            case .tearOff: family = .polaroidStack // its own pages (see FreeTemplate.recap); the family is what Claude sees
            }
            return FreeTemplate(family, count: n, aspect: aspect, background: background, titleSpace: .header, titleSpaceSize: Recap.titleSpaceSize,
                                recap: self)
        }

        /// The caption of month `k` (0 is January).
        func caption(_ k: Int) -> Caption {
            let month = Recap.months[k]
            return switch self {
            case .reveal: Caption(text: month, size: .medium, look: .shadow, font: .strong, center: CGPoint(x: 0, y: 1)) // bottom-left
            case .photoDump: Caption(text: month, size: .medium, look: .plain, font: .marker, color: "#3A302A", onFrame: true) // the print's border
            case .filmReel: Caption(text: month.uppercased(), size: .large, look: .neon, font: .mono, color: "#FF9F0A", center: CGPoint(x: 1, y: 1)) // a date stamp
            case .tearOff: Caption(text: month.uppercased(), size: .small, look: .plain, font: .strong, color: "#FFFFFF", center: CGPoint(x: 0, y: 0.12),
                                   onFrame: true) // in the page's header band, beside its number
            }
        }

        /// The title `text` in this design's style, centred at `center`, `size` canvas widths.
        func titleOverlay(_ text: String, center: CGPoint, size: CGFloat) -> Overlay {
            switch self {
            case .reveal: Overlay(kind: .text, text: text, font: .strong, color: "#FFFFFF", background: .plain, center: center, size: size, animation: .roll)
            case .photoDump: Overlay(kind: .text, text: text, font: .marker, color: "#3A302A", background: .plain, center: center, size: size * 0.62,
                                     rotation: -3, animation: .pop)
            case .filmReel: Overlay(kind: .text, text: text, font: .mono, color: "#F3E9D2", background: .solid, center: center, size: size * 0.7,
                                    animation: .countdown) // a film leader's title card
            case .tearOff: Overlay(kind: .text, text: text, font: .strong, color: "#1F1D1A", background: .plain, center: center, size: size) // drops in (Motion)
            }
        }

        /// The photo dump's doodles on `template` (the prints on `aspect`): each inside a print's picture, right of its middle,
        /// where neither the print before it (drawn over its left and top) nor any caption strip or the title reaches.
        func doodles(on template: FreeTemplate?, aspect: CanvasAspect) -> [Overlay] {
            guard self == .photoDump, let template else { return [] }
            let size = aspect.size, photos = placedCells(.free(template), in: size, style: CollageStyle()).sorted { $0.item < $1.item }.map(\.photo)
            let d: [(Overlay.Shape, String, Int, CGFloat, Double)] = [
                (.heart, "#FF4F79", 0, 0.08, -14), (.star, "#FFC23C", 2, 0.07, 12), (.arrow, "#4C7DF0", 4, 0.09, -28),
                (.heart, "#FF4F79", 7, 0.065, 10), (.star, "#FFC23C", 10, 0.065, -8),
            ]
            var used = Set<Int>()
            return d.compactMap { shape, color, print, width, tilt in
                let k = print % photos.count
                guard used.insert(k).inserted else { return nil }
                let p = photos[k]
                return Overlay(kind: .shape, shape: shape, color: color, center: CGPoint(x: (p.minX + 0.78 * p.width) / size.width, y: p.midY / size.height),
                               size: min(width, 0.3 * p.width / size.width), rotation: tilt)
            }
        }
    }

    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static let titleSpaceSize: CGFloat = 0.12
    /// The reveal's grid for 12 picks; fewer get the usual template.
    static let grid = Layout(bandsAreRows: true, bands: Array(repeating: .init(weight: 1, cells: [1, 1, 1]), count: 4))

    /// The year being recapped: last year in January, otherwise this year.
    static func year(on date: Date = .now, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month], from: date)
        return c.month == 1 ? c.year! - 1 : c.year!
    }

    /// The title for `year`: "2026", or "2026 photo dump".
    static func titleText(_ design: Design, year: Int) -> String { design == .photoDump ? "\(year) photo dump" : String(year) }

    /// `state` in `design` on `aspect`: its grid or free template, month captions on the first 12 items, the title (and the
    /// photo dump's doodles) in the header band, its backdrop and start. `placed` are the overlays the previous design put
    /// down (empty on a fresh recap): they are replaced, and switching keeps the caption and title text already there.
    /// Returns the new state and the overlays this design put down (the title first).
    static func apply(_ design: Design, to state: DesignState, aspect: CanvasAspect, year: Int, placed: [UUID] = []) -> (state: DesignState, placed: [UUID]) {
        var out = state
        let n = state.items.count, switching = !placed.isEmpty
        if design == .reveal, n == 12 { out.layout = grid }
        out.free = (2...12).contains(n) ? design.template(count: n, aspect: aspect) : nil
        for k in 0..<min(n, 12) {
            var c = design.caption(k)
            if switching { c.text = state.items[k].caption.text }
            out.items[k].caption = c
        }
        out.style.titleSpace = .header
        out.style.titleSpaceSize = titleSpaceSize
        out.style.start = design.start
        out.style.motion = design.motion
        out.style.background = cgColor(hex: design.background[0])
        if design == .reveal { out.style.spacing = 4; out.style.cornerRadius = 10 }
        // The title fits its band on every aspect: at most 13% of the width, or 55% of the band's height.
        let band = titleSpaceSize * aspect.size.height / aspect.size.width
        let center = CGPoint(x: 0.5, y: Overlay.centerY(.header, titleSpace: .header, size: titleSpaceSize))
        let oldTitle = switching ? state.overlays.first { $0.id == placed[0] }?.text : nil
        let new = [design.titleOverlay(oldTitle ?? titleText(design, year: year), center: center, size: min(0.13, band * 0.55))] + design.doodles(on: out.free, aspect: aspect)
        out.overlays = new + state.overlays.filter { !placed.contains($0.id) }
        return (out, new.map(\.id))
    }

    /// The highlight cover: the year in `design`'s title style, centred on its backdrop, as a 1080×1080 JPEG in the
    /// temporary folder (a plain still, no Live Photo identifier).
    static func cover(_ design: Design, year: Int) throws -> URL {
        let size = CGSize(width: 1080, height: 1080), rect = CGRect(origin: .zero, size: size)
        let backdrop = Backdrop(top: cgColor(hex: design.background[0]), bottom: design.background.count > 1 ? cgColor(hex: design.background[1]) : nil)
        var title = design.titleOverlay(String(year), center: CGPoint(x: 0.5, y: 0.5), size: 0.3)
        title.animation = .none
        var image = backdrop.image(height: size.height).cropped(to: rect)
        if let text = overlayImage([title], size: size) { image = CIImage(cgImage: text).composited(over: image) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        guard let cg = ciContext.createCGImage(image, from: rect, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw CollageError("Couldn't draw the cover.") }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CollageError("Couldn't write the cover.") }
        return url
    }
}

/// The Recap's designs as small drawn previews (gradient tiles in each design's cells, decorations and title); tap one to switch.
struct RecapDesignPicker: View {
    let selected: Recap.Design
    let choose: (Recap.Design) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Recap.Design.allCases, id: \.self) { d in
                Button { choose(d) } label: {
                    RecapThumb(design: d)
                        .frame(height: 58)
                        .padding(3)
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(d == selected ? Color.loomMagenta : .clear, lineWidth: 2.5) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.title)
                .accessibilityAddTraits(d == selected ? .isSelected : [])
                .accessibilityIdentifier("recapDesign-\(d.rawValue)")
            }
            Text(selected.title).font(.caption.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recapDesignPicker")
    }
}

/// One design drawn at 9:16 with gradient tiles for photos.
private struct RecapThumb: View {
    let design: Recap.Design
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let state = Recap.apply(design, to: DesignState(items: [], layout: nil, free: nil, style: CollageStyle(), overlays: []), aspect: .story, year: Recap.year()).state
            let layout: CollageLayout = design.template(count: 12, aspect: .story).map { .free($0) } ?? .grid(Recap.grid.rects)
            let backdrop: Backdrop = if case .free(let t) = layout { t.backdrop } else { Backdrop(top: state.style.background) }
            ZStack(alignment: .topLeading) {
                BackdropView(top: backdrop.top, bottom: backdrop.bottom, size: size)
                ForEach(placedCells(layout, in: size, style: state.style), id: \.item) { p in
                    PlacedCellView(cell: p) {
                        LinearGradient(colors: [Color(hue: Double(p.item) / 12, saturation: 0.55, brightness: 0.95), Color(hue: Double(p.item) / 12 + 0.08, saturation: 0.7, brightness: 0.7)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .frame(width: p.photo.width, height: p.photo.height)
                            .clipShape(CellMask(path: p.mask, origin: p.photo.origin))
                    }
                }
                if let title = overlayImage(state.overlays, size: CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())) {
                    Image(decorative: title, scale: scale).resizable().frame(width: size.width, height: size.height)
                }
            }
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
    }
}
