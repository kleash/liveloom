import SwiftUI

/// Outline drawing of a layout's cells.
struct LayoutOutline: View {
    let rects: [CGRect]

    var body: some View {
        Canvas { ctx, size in
            for r in rects {
                let f = CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
                ctx.stroke(Path(f.insetBy(dx: 1.5, dy: 1.5)), with: .color(.primary), lineWidth: 1.5)
            }
        }
    }
}

/// Drag handles on every band and cell boundary of `layout`, drawn over a view of `size`.
struct LayoutDividers: View {
    @Binding var layout: Layout
    let size: CGSize
    @State private var dragStart: Layout?

    var body: some View {
        // Derived from the rects, band by band. line: zero width = vertical divider, zero height = horizontal (unit coords).
        var handles: [(band: Int, cell: Int?, line: CGRect)] = []
        let rects = layout.rects, rows = layout.bandsAreRows
        var idx = 0
        for (b, band) in layout.bands.enumerated() {
            let r = rects[idx]
            for j in 0..<band.cells.count - 1 {
                let c = rects[idx + j]
                handles.append((b, j, rows ? CGRect(x: c.maxX, y: r.minY, width: 0, height: r.height) : CGRect(x: r.minX, y: c.maxY, width: r.width, height: 0)))
            }
            if b < layout.bands.count - 1 {
                handles.append((b, nil, rows ? CGRect(x: 0, y: r.maxY, width: 1, height: 0) : CGRect(x: r.maxX, y: 0, width: 0, height: 1)))
            }
            idx += band.cells.count
        }
        return ForEach(handles.indices, id: \.self) { h in
            let (band, cell, line) = handles[h]
            let vertical = line.width == 0
            let apply = { (delta: CGFloat) in
                var l = dragStart ?? layout
                if let cell { l.moveCellDivider(band: band, cell, by: delta) } else { l.moveBandDivider(band, by: delta) }
                layout = l
            }
            // Hit area: the handle plus padding at the line's midpoint, so cell edges keep their taps and long-presses.
            Capsule().fill(.white).frame(width: vertical ? 4 : 28, height: vertical ? 28 : 4).shadow(radius: 2)
                .frame(width: vertical ? 28 : 44, height: vertical ? 44 : 28)
                .contentShape(Rectangle())
                .offset(x: line.midX * size.width - (vertical ? 14 : 22), y: line.midY * size.height - (vertical ? 22 : 14))
                .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .global) // global: the handle itself moves while dragged
                    .onChanged { v in
                        if dragStart == nil { dragStart = layout }
                        apply(vertical ? v.translation.width / size.width : v.translation.height / size.height)
                    }
                    .onEnded { _ in dragStart = nil })
                .accessibilityElement()
                .accessibilityLabel("Divider")
                .accessibilityHint("Swipe up or down to resize the neighbouring cells.")
                .accessibilityAdjustableAction { direction in
                    dragStart = nil
                    apply(direction == .increment ? 0.05 : -0.05)
                }
        }
    }
}

/// Builds a layout band by band and hands it to `onSave`.
struct TemplateCreator: View {
    @State var draft: Layout
    let aspect: CGFloat
    let onSave: (Layout) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Bands run", selection: $draft.bandsAreRows) {
                    Text("Rows").tag(true)
                    Text("Columns").tag(false)
                }
                .pickerStyle(.segmented)
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        LayoutOutline(rects: draft.rects)
                        LayoutDividers(layout: $draft, size: geo.size)
                    }
                }
                .aspectRatio(aspect, contentMode: .fit)
                .frame(maxHeight: 360)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Template preview")
                List {
                    ForEach(Array(draft.bands.indices), id: \.self) { b in
                        HStack {
                            Text("\(draft.bandsAreRows ? "Row" : "Column") \(b + 1): \(draft.bands[b].cells.count) \(draft.bands[b].cells.count == 1 ? "cell" : "cells")")
                            Spacer()
                            Button { draft.removeCell(b) } label: { Image(systemName: "minus.circle") }
                                .accessibilityLabel("Remove a cell from band \(b + 1)")
                            Button { draft.addCell(b) } label: { Image(systemName: "plus.circle") }
                                .accessibilityLabel("Add a cell to band \(b + 1)")
                            Button(role: .destructive) { draft.removeBand(b) } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Remove band \(b + 1)")
                        }
                        .buttonStyle(.borderless)
                    }
                    Button("Add \(draft.bandsAreRows ? "Row" : "Column")") { draft.addBand() }
                }
                .listStyle(.plain)
                Text("\(draft.cellCount) cells (2–12, up to 4 per band)").font(.caption).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("New Template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(draft); dismiss() }.accessibilityIdentifier("saveTemplateButton")
                }
            }
        }
    }
}
