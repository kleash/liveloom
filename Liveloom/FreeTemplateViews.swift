import SwiftUI

/// One placed cell in the preview: its decoration under and over `content` (the picture, sized to cell.photo), tilted
/// about the frame's centre, at the frame's position in a top-leading ZStack. Touches land on the picture's outline
/// (or the whole frame when decorated), so overlapping split cells each get their own taps. `caption` is one drawn on the
/// frame (Caption.onFrame), over the decoration.
struct PlacedCellView<Content: View>: View {
    let cell: PlacedCell
    var caption: Caption?
    var pose = Pose.rest // the choreography's, on a canvas of `canvas` (see Motion)
    var canvas = CGSize.zero
    @ViewBuilder var content: Content

    var body: some View {
        let f = cell.frame, m = decorationMargin(f.size), month = calendarMonth(cell: cell.item, caption: caption)
        Color.clear
            .frame(width: f.width, height: f.height)
            .background(alignment: .topLeading) { DecorationView(decoration: cell.decoration, size: f.size, over: false, index: month).offset(x: -m, y: -m) }
            .overlay(alignment: .topLeading) { content.offset(x: cell.photo.minX - f.minX, y: cell.photo.minY - f.minY) }
            .overlay(alignment: .topLeading) { DecorationView(decoration: cell.decoration, size: f.size, over: true, index: month).offset(x: -m, y: -m) }
            .overlay { if let caption { CaptionOverlay(caption: caption, size: f.size, reveal: pose.reveal) } }
            .contentShape(CellMask(path: cell.decoration == .none ? cell.mask : nil, origin: f.origin))
            .rotationEffect(.radians(cell.rotation))
            .scaleEffect(x: pose.scaleX, y: pose.scaleY) // as the exporter: scaled, turned, then moved
            .rotationEffect(.radians(pose.rotation))
            .opacity(pose.opacity)
            .offset(x: f.minX + pose.dx * canvas.width, y: f.minY + pose.dy * canvas.height)
    }
}

/// A placed cell's mask (canvas coordinates) moved to a view whose top-left is `origin`; the whole rect when nil.
struct CellMask: Shape {
    nonisolated(unsafe) let path: CGPath? // immutable once made
    let origin: CGPoint

    func path(in rect: CGRect) -> Path {
        path.map { Path($0).offsetBy(dx: -origin.x, dy: -origin.y) } ?? Path(rect)
    }
}

/// decorationImage at screen pixels; redrawn only when the decoration or the frame size changes (not when it moves).
struct DecorationView: View {
    let decoration: FreeTemplate.Decoration
    let size: CGSize
    let over: Bool
    var index = 0
    @Environment(\.displayScale) private var scale

    var body: some View {
        let m = decorationMargin(size)
        if let image = decorationImage(decoration, size: size, over: over, scale: scale, index: index) {
            Image(decorative: image, scale: scale).resizable()
                .frame(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
                .frame(width: size.width + 2 * m, height: size.height + 2 * m, alignment: .topLeading)
                .allowsHitTesting(false)
        }
    }
}

/// The backdrop over a view of `size`: a 1-pixel column of Backdrop.image (as the export draws it), stretched.
struct BackdropView: View {
    let top: CGColor
    let bottom: CGColor?
    let size: CGSize
    @Environment(\.displayScale) private var scale

    var body: some View {
        let h = max(1, (size.height * scale).rounded())
        if let image = ciContext.createCGImage(Backdrop(top: top, bottom: bottom).image(height: h), from: CGRect(x: 0, y: 0, width: 1, height: h)) {
            Image(decorative: image, scale: scale).resizable().frame(width: size.width, height: size.height)
        }
    }
}

/// Outline drawing of a free template's real shapes, for the template strip.
struct FreeOutline: View {
    let template: FreeTemplate

    var body: some View {
        Canvas { ctx, size in
            for p in placedCells(.free(template), in: size, style: CollageStyle()) {
                var c = ctx
                c.translateBy(x: p.frame.midX, y: p.frame.midY)
                c.rotate(by: .radians(p.rotation))
                c.translateBy(x: -p.frame.midX, y: -p.frame.midY)
                if p.decoration != .none { c.stroke(Path(p.frame), with: .color(.primary.opacity(0.5)), lineWidth: 1) }
                c.stroke(p.mask.map { Path($0) } ?? Path(p.photo), with: .color(.primary), lineWidth: 1.5)
            }
        }
    }
}

/// Category chips above the template thumbnails.
struct TemplateChips: View {
    @Binding var category: TemplateCategory

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TemplateCategory.allCases, id: \.self) { c in
                    Button(c.rawValue) { category = c }
                        .font(.callout)
                        .buttonStyle(.bordered)
                        .tint(category == c ? .loomMagenta : .secondary)
                        .accessibilityAddTraits(category == c ? .isSelected : [])
                        .accessibilityIdentifier("templateCategory-\(c.rawValue)")
                }
            }
        }
    }
}

extension FreeTemplate.Cell {
    /// Moved by a drag of `t` points on a canvas of `canvas` points; at least half of it stays on the canvas.
    func moved(by t: CGSize, canvas: CGSize) -> Self {
        var c = self
        c.frame.origin = CGPoint(x: min(max(frame.minX + t.width / canvas.width, -frame.width / 2), 1 - frame.width / 2),
                                 y: min(max(frame.minY + t.height / canvas.height, -frame.height / 2), 1 - frame.height / 2))
        return c
    }

    /// Scaled about its centre and turned so that its bottom-right corner, as drawn (tilted), follows a drag of `t`
    /// points; its width stays within 8% to 150% of the canvas.
    func resized(cornerBy t: CGSize, canvas: CGSize) -> Self {
        let r = rotation * .pi / 180, hx = frame.width * canvas.width / 2, hy = frame.height * canvas.height / 2
        let v0 = CGPoint(x: hx * cos(r) - hy * sin(r), y: hx * sin(r) + hy * cos(r)), v = CGPoint(x: v0.x + t.width, y: v0.y + t.height)
        let k = min(max(hypot(v.x, v.y) / max(hypot(v0.x, v0.y), 1e-6), 0.08 / frame.width), 1.5 / frame.width)
        var c = self
        c.frame = CGRect(x: frame.midX - frame.width * k / 2, y: frame.midY - frame.height * k / 2, width: frame.width * k, height: frame.height * k)
        c.rotation = rotation + Double(atan2(v.y, v.x) - atan2(v0.y, v0.x)) * 180 / .pi
        return c
    }
}

/// Adjust mode's handles on the selected free-template cell: one at its top-left corner moves it, one at its bottom-right
/// corner resizes and turns it (both corners as drawn, tilted with the cell).
struct FrameHandles: View {
    @Binding var cell: FreeTemplate.Cell
    let placed: PlacedCell // the cell on the preview canvas, in points
    let canvas: CGSize
    @GestureState private var start: FreeTemplate.Cell?

    var body: some View {
        let f = placed.frame, r = placed.rotation
        let corner = { (sx: CGFloat, sy: CGFloat) -> CGPoint in
            let dx: CGFloat = sx * f.width / 2, dy: CGFloat = sy * f.height / 2
            return CGPoint(x: f.midX + dx * cos(r) - dy * sin(r), y: f.midY + dx * sin(r) + dy * cos(r))
        }
        ZStack(alignment: .topLeading) {
            Rectangle().strokeBorder(.yellow, lineWidth: 2).frame(width: f.width, height: f.height)
                .rotationEffect(.radians(r)).position(x: f.midX, y: f.midY).allowsHitTesting(false)
            handle("arrow.up.and.down.and.arrow.left.and.right", at: corner(-1, -1), id: "frameMove") { $0.moved(by: $1, canvas: canvas) }
            handle("arrow.up.left.and.arrow.down.right", at: corner(1, 1), id: "frameResize") { $0.resized(cornerBy: $1, canvas: canvas) }
        }
    }

    private func handle(_ icon: String, at p: CGPoint, id: String, change: @escaping (FreeTemplate.Cell, CGSize) -> FreeTemplate.Cell) -> some View {
        Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(.black)
            .frame(width: 30, height: 30).background(.yellow, in: Circle()).shadow(radius: 2)
            .frame(width: 44, height: 44).contentShape(Circle())
            .position(p)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global) // global: the handle itself moves while dragged
                .updating($start) { _, s, _ in if s == nil { s = cell } }
                .onChanged { v in cell = change(start ?? cell, v.translation) })
            .accessibilityLabel(id == "frameMove" ? "Move cell" : "Resize and turn cell")
            .accessibilityIdentifier(id)
    }
}

/// Long-press and drag onto another cell to swap (off in Adjust mode, where a drag pans the photo).
struct SwapDrag<Preview: View>: ViewModifier {
    let enabled: Bool
    let index: Int
    let preview: Preview
    let swap: (Int) -> Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable(String(index)) { preview }
                .dropDestination(for: String.self) { values, _ in values.first.flatMap(Int.init).map(swap) ?? false }
        } else {
            content
        }
    }
}
