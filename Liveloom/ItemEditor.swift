import SwiftUI

/// `image` aspect-filled into `size`, then zoomed and panned (see fillFrame), clipped to the cell.
struct CroppedImage<Moving: View>: View {
    let image: UIImage
    let zoom: CGFloat
    let offset: CGPoint
    let size: CGSize
    @ViewBuilder var moving: Moving // drawn over the image in the image's own frame (a playing clip), so the crop is the same

    var body: some View {
        let f = fillFrame(media: image.size, cell: CGRect(origin: .zero, size: size), zoom: zoom, offset: offset)
        Image(uiImage: image).resizable()
            .frame(width: f.width, height: f.height)
            .overlay { moving }
            .offset(x: f.minX, y: f.minY)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
    }
}

extension CroppedImage where Moving == EmptyView {
    init(image: UIImage, zoom: CGFloat, offset: CGPoint, size: CGSize) {
        self.init(image: image, zoom: zoom, offset: offset, size: size) { EmptyView() }
    }
}

/// Crop (pinch/drag inside a frame of the cell's aspect) for every item, plus trim for videos and Live Photos.
struct ItemEditor: View {
    @Binding var item: CollageItem
    let cellAspect: CGFloat
    var maxSpan: Double = 3 // the collage length
    @Environment(\.dismiss) private var dismiss
    @GestureState private var zoomStart: CGFloat? // reset by SwiftUI when a gesture ends or is cancelled
    @GestureState private var offsetStart: CGPoint?
    @State private var handleFrame: UIImage? // frame at the trim handle being dragged
    @State private var frameTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { geo in
                    let size = geo.size.width / geo.size.height > cellAspect
                        ? CGSize(width: geo.size.height * cellAspect, height: geo.size.height)
                        : CGSize(width: geo.size.width, height: geo.size.width / cellAspect)
                    CroppedImage(image: handleFrame ?? item.shown, zoom: item.zoom, offset: item.offset, size: size)
                        .gesture(cropGesture(size: size))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement()
                        .accessibilityLabel("Crop. Pinch to zoom, drag to move. Zoom \(String(format: "%.1f", item.zoom))x")
                        .accessibilityAdjustableAction { direction in
                            item.zoom = min(max(item.zoom + (direction == .increment ? 0.5 : -0.5), 1), 4)
                        }
                }
                .frame(minHeight: 160) // stays usable in landscape; the controls below scroll
                ScrollView {
                    VStack(spacing: 16) {
                        adjustments

                        if let url = item.video {
                            VStack(alignment: .leading) {
                                Text(String(format: "Trim: %.1f s – %.1f s (%.1f s)", item.trimStart, item.trimEnd, item.trimEnd - item.trimStart))
                                    .font(.callout.monospacedDigit())
                                // shortcut: two sliders rather than a two-handle bar over a filmstrip; upgrade if precise trimming matters.
                                Slider(value: Binding(get: { item.trimStart }, set: { item.setTrimStart($0, maxSpan: maxSpan); showFrame(url, at: item.trimStart) }),
                                       in: 0...max(item.duration, 0.01)) { Text("Start") } onEditingChanged: { if !$0 { finishTrim(url) } }
                                    .accessibilityLabel("Trim start")
                                    .accessibilityValue(String(format: "%.1f seconds", item.trimStart))
                                    .accessibilityIdentifier("trimStart")
                                Slider(value: Binding(get: { item.trimEnd }, set: { item.setTrimEnd($0, maxSpan: maxSpan); showFrame(url, at: item.trimEnd) }),
                                       in: 0...max(item.duration, 0.01)) { Text("End") } onEditingChanged: { if !$0 { finishTrim(url) } }
                                    .accessibilityLabel("Trim end")
                                    .accessibilityValue(String(format: "%.1f seconds", item.trimEnd))
                                    .accessibilityIdentifier("trimEnd")
                                Text("Between 0.5 and \(Int(maxSpan)) seconds.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding()
            .onDisappear { frameTask?.cancel() } // its binding's index may no longer exist
            .onChange(of: [item.brightness, item.contrast, item.saturation, Double(item.quarterTurns), item.flipped ? 1 : 0]) { item.refreshPreview() }
            .onChange(of: item.filter) { item.refreshPreview() }
            .navigationTitle(item.video == nil ? "Edit Photo" : "Edit Clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }.accessibilityIdentifier("editorDone")
            }
        }
    }

    /// Filter strip, colour sliders, rotate / flip and reset; all stored on the item and drawn through cellLook.
    private var adjustments: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach([nil] + photoEffects.map(Optional.some), id: \.self) { name in
                        let title = name.map { String($0.dropFirst("CIPhotoEffect".count)) } ?? "None"
                        Button(title) { item.filter = name }
                            .buttonStyle(.bordered)
                            .tint(item.filter == name ? .accentColor : .secondary)
                            .accessibilityAddTraits(item.filter == name ? .isSelected : [])
                    }
                }
            }
            .accessibilityIdentifier("filterStrip")
            LabeledContent("Brightness") { Slider(value: $item.brightness, in: -0.5...0.5).accessibilityLabel("Brightness").accessibilityIdentifier("brightnessSlider") }
            LabeledContent("Contrast") { Slider(value: $item.contrast, in: 0.5...1.5).accessibilityLabel("Contrast").accessibilityIdentifier("contrastSlider") }
            LabeledContent("Saturation") { Slider(value: $item.saturation, in: 0...2).accessibilityLabel("Saturation").accessibilityIdentifier("saturationSlider") }
            HStack {
                Button("Rotate", systemImage: "rotate.right") { item.quarterTurns = (item.quarterTurns + 1) % 4 }
                    .accessibilityIdentifier("rotateButton")
                Button("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") { item.flipped.toggle() }
                    .accessibilityIdentifier("flipButton")
                Spacer()
                Button("Reset") {
                    item.zoom = 1; item.offset = .zero; item.filter = nil
                    item.brightness = 0; item.contrast = 1; item.saturation = 1; item.quarterTurns = 0; item.flipped = false
                }
            }
        }
        .font(.callout)
    }

    private func cropGesture(size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($zoomStart) { _, start, _ in if start == nil { start = item.zoom } }
            .onChanged { v in item.zoom = min(max((zoomStart ?? item.zoom) * v.magnification, 1), 4) }
            .simultaneously(with: DragGesture()
                .updating($offsetStart) { _, start, _ in if start == nil { start = item.offset } }
                .onChanged { v in
                    let start = offsetStart ?? item.offset
                    // Offset is relative to the overflow, so convert the finger travel into that unit.
                    let f = fillFrame(media: item.shown.size, cell: CGRect(origin: .zero, size: size), zoom: item.zoom, offset: .zero)
                    let ox = (f.width - size.width) / 2, oy = (f.height - size.height) / 2
                    item.offset = CGPoint(x: ox > 0 ? min(max(start.x - v.translation.width / ox, -1), 1) : 0,
                                          y: oy > 0 ? min(max(start.y - v.translation.height / oy, -1), 1) : 0)
                })
    }

    private func showFrame(_ url: URL, at seconds: Double) {
        frameTask?.cancel()
        frameTask = Task {
            if let image = try? await CollageItem.frame(of: url, at: seconds), !Task.isCancelled { handleFrame = image }
        }
    }

    /// After a handle is released the cell thumbnail shows the new start frame.
    private func finishTrim(_ url: URL) {
        frameTask?.cancel()
        frameTask = Task {
            if let image = try? await CollageItem.frame(of: url, at: item.trimStart), !Task.isCancelled {
                item.thumb = image
                item.refreshPreview()
            }
            handleFrame = nil
        }
    }
}
