import SwiftUI

/// One placed cell in the preview: its decoration under and over `content` (the picture, sized to cell.photo), tilted
/// about the frame's centre, at the frame's position in a top-leading ZStack. Touches land on the picture's outline
/// (or the whole frame when decorated), so overlapping split cells each get their own taps.
struct PlacedCellView<Content: View>: View {
    let cell: PlacedCell
    @ViewBuilder var content: Content

    var body: some View {
        let f = cell.frame, m = decorationMargin(f.size)
        Color.clear
            .frame(width: f.width, height: f.height)
            .background(alignment: .topLeading) { DecorationView(decoration: cell.decoration, size: f.size, over: false).offset(x: -m, y: -m) }
            .overlay(alignment: .topLeading) { content.offset(x: cell.photo.minX - f.minX, y: cell.photo.minY - f.minY) }
            .overlay(alignment: .topLeading) { DecorationView(decoration: cell.decoration, size: f.size, over: true).offset(x: -m, y: -m) }
            .contentShape(CellMask(path: cell.decoration == .none ? cell.mask : nil, origin: f.origin))
            .rotationEffect(.radians(cell.rotation))
            .offset(x: f.minX, y: f.minY)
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
    @Environment(\.displayScale) private var scale

    var body: some View {
        let m = decorationMargin(size)
        if let image = decorationImage(decoration, size: size, over: over, scale: scale) {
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
                        .tint(category == c ? .accentColor : .secondary)
                        .accessibilityAddTraits(category == c ? .isSelected : [])
                        .accessibilityIdentifier("templateCategory-\(c.rawValue)")
                }
            }
        }
    }
}

/// Arrange mode on a free template's cell: drag to move, pinch to resize, twist to rotate. Off, it adds nothing.
struct ArrangeGestures: ViewModifier {
    let enabled: Bool
    @Binding var cell: FreeTemplate.Cell
    let canvas: CGSize
    @GestureState private var start: FreeTemplate.Cell? // the cell as it was when the current gesture began

    func body(content: Content) -> some View {
        let begin = { (s: inout FreeTemplate.Cell?) in if s == nil { s = cell } }
        let gesture = DragGesture(coordinateSpace: .global)
            .updating($start) { _, s, _ in begin(&s) }
            .onChanged { v in
                let s = start ?? cell
                cell.frame.origin = CGPoint(x: min(max(s.frame.minX + v.translation.width / canvas.width, -s.frame.width / 2), 1 - s.frame.width / 2),
                                            y: min(max(s.frame.minY + v.translation.height / canvas.height, -s.frame.height / 2), 1 - s.frame.height / 2))
            }
            .simultaneously(with: MagnifyGesture()
                .updating($start) { _, s, _ in begin(&s) }
                .onChanged { v in
                    let s = start ?? cell, k = min(max(v.magnification, 0.08 / s.frame.width), 1.5 / s.frame.width)
                    let center = CGPoint(x: cell.frame.midX, y: cell.frame.midY)
                    cell.frame = CGRect(x: center.x - s.frame.width * k / 2, y: center.y - s.frame.height * k / 2, width: s.frame.width * k, height: s.frame.height * k)
                })
            .simultaneously(with: RotateGesture()
                .updating($start) { _, s, _ in begin(&s) }
                .onChanged { v in cell.rotation = (start ?? cell).rotation + v.rotation.degrees })
        if enabled {
            content.highPriorityGesture(gesture)
                .accessibilityHint("Arrange is on: drag to move, pinch to resize, twist to rotate.")
        } else {
            content
        }
    }
}

/// Long-press and drag onto another cell to swap (off while arranging, where a drag moves the cell).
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
