import PhotosUI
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

/// The item's caption over a cell of `size` points, drawn by captionImage exactly as the export draws it.
struct CaptionOverlay: View {
    let caption: Caption
    let size: CGSize
    @Environment(\.displayScale) private var scale

    var body: some View {
        if let image = captionImage(caption, size: CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())) {
            Image(decorative: image, scale: scale).resizable().frame(width: size.width, height: size.height).allowsHitTesting(false)
        }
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
    var proxy: URL? // the clip's small preview copy, played over the selected range
    var instruction = "" // the collage's Auto-arrange instruction, also used for caption ideas
    var onRemove: (() -> Void)? // removes the item from the collage; nil (Remove disabled) when only 2 items are left
    var onSwap: () -> Void = {} // closes the editor and asks for the cell to swap with
    var onReplace: (PhotosPickerItem) -> Void = { _ in } // puts the picked item in this cell
    @State private var replacement: PhotosPickerItem?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var zoomStart: CGFloat? // reset by SwiftUI when a gesture ends or is cancelled
    @GestureState private var offsetStart: CGPoint?
    @State private var handleFrame: UIImage? // frame at the trim handle being dragged
    @State private var frameTask: Task<Void, Never>?
    @State private var strip: [UIImage] = [] // filmstrip frames across the whole clip
    @State private var ideas: [String] = [] // caption suggestions from Claude
    @State private var suggesting = false
    @State private var ideaError = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack {
                    Button("Swap", systemImage: "arrow.left.arrow.right") { onSwap() }
                        .accessibilityHint("Then tap the cell to swap this one with.")
                        .accessibilityIdentifier("swapButton")
                    PhotosPicker(selection: $replacement, matching: .any(of: [.images, .videos, .livePhotos]), photoLibrary: .shared()) {
                        Label("Replace", systemImage: "photo.badge.arrow.down")
                    }
                    .accessibilityHint("Picks another photo or video for this cell.")
                    .accessibilityIdentifier("replaceButton")
                }
                .buttonStyle(.bordered)
                .font(.callout)
                .onChange(of: replacement) { if let replacement { onReplace(replacement) } }
                GeometryReader { geo in
                    let size = geo.size.width / geo.size.height > cellAspect
                        ? CGSize(width: geo.size.height * cellAspect, height: geo.size.height)
                        : CGSize(width: geo.size.width, height: geo.size.width / cellAspect)
                    CroppedImage(image: handleFrame ?? item.shown, zoom: item.zoom, offset: item.offset, size: size) {
                        // What the Live Photo will contain: the selected range, looping, with the crop and look; a handle drag shows its frame instead.
                        if handleFrame == nil, !reduceMotion, let proxy {
                            LoopingPlayer(url: proxy, range: item.trimRange, look: item, fill: true).id(item.playbackKey)
                        }
                    }
                        .overlay { CaptionOverlay(caption: item.caption, size: size) }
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
                        captionControls

                        if let url = item.video { trimmer(url) }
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
                ToolbarItem(placement: .topBarLeading) {
                    // An HStack label: the toolbar would show a Label's icon alone.
                    Button(role: .destructive) { onRemove?() } label: { HStack(spacing: 4) { Image(systemName: "trash"); Text("Remove") } }
                        .tint(.red)
                        .accessibilityLabel("Remove")
                        .disabled(onRemove == nil)
                        .accessibilityHint(onRemove == nil ? "A collage needs at least 2 items." : "Removes this item; the layout closes the gap.")
                        .accessibilityIdentifier("removeItemButton")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("editorDone")
                }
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

    /// Caption text with Claude's ideas as chips, and its position, size and look.
    private var captionControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Caption", text: $item.caption.text)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("captionField")
                Button { Task { await suggest() } } label: { Label("Suggest", systemImage: "sparkles") }
                    .buttonStyle(.bordered)
                    .disabled(APIKeyStore.load() == nil || suggesting)
                    .accessibilityLabel("Suggest with Claude")
                    .accessibilityHint(APIKeyStore.load() == nil ? "Save a Claude API key first, with the sparkles button." : "Claude suggests three captions.")
                    .accessibilityIdentifier("suggestCaptionButton")
                if suggesting { ProgressView().accessibilityLabel("Waiting for Claude") }
            }
            if !ideas.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(ideas, id: \.self) { idea in
                            Button(idea) { item.caption.text = idea }.buttonStyle(.bordered).font(.caption)
                        }
                    }
                }
            }
            if !ideaError.isEmpty { Text(ideaError).font(.caption).foregroundStyle(.secondary) }
            Picker("Position", selection: $item.caption.position) {
                ForEach(Caption.Position.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented).accessibilityIdentifier("captionPosition")
            HStack {
                Picker("Size", selection: $item.caption.size) {
                    ForEach(Caption.Size.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented).frame(maxWidth: 120).accessibilityIdentifier("captionSize")
                Picker("Look", selection: $item.caption.look) {
                    ForEach(Caption.Look.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented).accessibilityIdentifier("captionLook")
            }
        }
        .font(.callout)
    }

    private func suggest() async {
        guard let key = APIKeyStore.load() else { return }
        suggesting = true
        defer { suggesting = false }
        do {
            ideas = try await requestCaptions(try captionRequest(item: item, instruction: instruction, apiKey: key))
            ideaError = ""
        } catch {
            ideaError = error.localizedDescription
        }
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

    /// The clip's frames in a strip, the selection between two yellow handles (the rest dimmed), its times, and the
    /// cover frame: the middle of the selection, which the Live Photo shows when it isn't playing.
    private func trimmer(_ url: URL) -> some View {
        let d = max(item.duration, 0.01)
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width, x = { (t: Double) in CGFloat(t / d) * w }
                let cover = x((item.trimStart + item.trimEnd) / 2)
                ZStack(alignment: .topLeading) {
                    Text("Cover frame").font(.caption2).foregroundStyle(.secondary).fixedSize()
                        .position(x: min(max(cover, 34), w - 34), y: 7)
                    HStack(spacing: 0) {
                        ForEach(strip.indices, id: \.self) { k in
                            Image(uiImage: strip[k]).resizable().scaledToFill().frame(width: w / CGFloat(strip.count), height: 48).clipped()
                        }
                    }
                    .frame(width: w, height: 48, alignment: .leading)
                    .background(.gray.opacity(0.3))
                    .overlay(alignment: .leading) { Color.black.opacity(0.55).frame(width: x(item.trimStart)) }
                    .overlay(alignment: .trailing) { Color.black.opacity(0.55).frame(width: w - x(item.trimEnd)) }
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4).strokeBorder(.yellow, lineWidth: 3)
                            .frame(width: x(item.trimEnd) - x(item.trimStart)).offset(x: x(item.trimStart))
                    }
                    .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: 2).shadow(radius: 1).offset(x: cover - 1) }
                    .offset(y: 16)
                    handle(url, end: false, at: x(item.trimStart), width: w, duration: d)
                    handle(url, end: true, at: x(item.trimEnd), width: w, duration: d)
                }
                .coordinateSpace(name: "trimStrip")
            }
            .frame(height: 68)
            .accessibilityElement(children: .contain)
            HStack {
                Text(String(format: "%.1f s", item.trimStart))
                Spacer()
                Text(String(format: "%.1f s selected", item.trimEnd - item.trimStart)).bold()
                Spacer()
                Text(String(format: "%.1f s", item.trimEnd))
            }
            .font(.caption.monospacedDigit())
            Text("Drag the yellow handles: between 0.5 and \(Int(maxSpan)) seconds play in the Live Photo.").font(.caption).foregroundStyle(.secondary)
        }
        .task(id: url) { strip = await filmstrip(proxy ?? url) }
    }

    private func handle(_ url: URL, end: Bool, at x: CGFloat, width: CGFloat, duration: Double) -> some View {
        let value = Binding(get: { end ? item.trimEnd : item.trimStart }, set: { t in
            if end { item.setTrimEnd(t, maxSpan: maxSpan) } else { item.setTrimStart(t, maxSpan: maxSpan) }
            showFrame(url, at: end ? item.trimEnd : item.trimStart)
        })
        return RoundedRectangle(cornerRadius: 3).fill(.yellow)
            .overlay { Image(systemName: end ? "chevron.compact.right" : "chevron.compact.left").foregroundStyle(.black) }
            .frame(width: 16, height: 56)
            .contentShape(Rectangle().inset(by: -12))
            .offset(x: x - 8, y: 12)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trimStrip"))
                .onChanged { v in value.wrappedValue = Double(min(max(v.location.x, 0), width) / width) * duration }
                .onEnded { _ in finishTrim(url) })
            // To VoiceOver and UI tests each handle is a slider over the clip.
            .accessibilityRepresentation {
                Slider(value: value, in: 0...duration) { Text(end ? "End" : "Start") } onEditingChanged: { if !$0 { finishTrim(url) } }
            }
            .accessibilityLabel(end ? "Trim end" : "Trim start")
            .accessibilityValue(String(format: "%.1f seconds", end ? item.trimEnd : item.trimStart))
            .accessibilityIdentifier(end ? "trimEnd" : "trimStart")
    }

    /// Ten frames spread over the clip.
    private func filmstrip(_ url: URL) async -> [UIImage] {
        var frames: [UIImage] = []
        for k in 0..<10 {
            guard let image = try? await CollageItem.frame(of: url, at: item.duration * (Double(k) + 0.5) / 10) else { continue }
            frames.append(image)
        }
        return frames
    }

    /// The frame at a handle, through the item's look, so a drag scrubs what the Live Photo will show.
    private func showFrame(_ url: URL, at seconds: Double) {
        frameTask?.cancel()
        frameTask = Task {
            guard let image = try? await CollageItem.frame(of: url, at: seconds), !Task.isCancelled else { return }
            var look = item
            look.thumb = image
            look.refreshPreview()
            handleFrame = look.shown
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
