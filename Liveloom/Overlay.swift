import SwiftUI

/// Free text or a sticker over the whole collage, drawn by overlayImage for the preview and every export alike.
/// Every property is a plain value or a small named set, so it round-trips through JSON (drafts, and later Claude).
struct Overlay: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case text, emoji, shape }
    enum Font: String, Codable, CaseIterable { case rounded = "Rounded", serif = "Serif", condensed = "Condensed", marker = "Marker" }
    enum Background: String, Codable, CaseIterable { case none = "None", dark = "Dark bar", light = "Light bar" }
    enum Shape: String, Codable, CaseIterable { case heart, star, arrow, bubble, sparkle, tape }
    enum Place: String, Codable, CaseIterable { case header = "Header", middle = "Middle", footer = "Footer" }
    /// How it enters at the start of the clip; typewriter is for text only.
    enum Animation: String, Codable, CaseIterable { case none = "None", fade = "Fade", slideUp = "Slide up", pop = "Pop", typewriter = "Typewriter" }

    var id = UUID()
    var kind = Kind.text
    var text = "" // the text (up to 3 lines), or the emoji
    var font = Font.rounded
    var shape = Shape.heart
    var color = "#FFFFFF" // sRGB hex: the text colour or the shape's fill
    var background = Background.none
    var center = CGPoint(x: 0.5, y: 0.5) // in the unit canvas, top-left origin
    var size: CGFloat = 0.08 // text and emoji: font size; shapes: width; as a fraction of the canvas width
    var rotation: Double = 0 // degrees, clockwise
    var animation = Animation.none
    var byClaude: Bool? // placed by Design with Claude and not edited since (the next design replaces it); nil in older drafts

    /// Seconds the entrance takes: 0.6, or for typewriter 0.06 per character up to 1.2.
    var animationLength: Double {
        switch animation {
        case .none: 0
        case .typewriter: kind == .text ? min(1.2, 0.06 * Double(text.count)) : 0
        default: 0.6
        }
    }

    /// The centre height for `place`; with title space (bands `size` tall) there, Header and Footer centre in its band.
    static func centerY(_ place: Place, titleSpace: TitleSpace = .none, size: CGFloat = TitleSpace.defaultSize) -> CGFloat {
        switch place {
        case .header: titleSpace.top(size) > 0 ? titleSpace.top(size) / 2 : 0.12
        case .middle: 0.5
        case .footer: titleSpace.bottom(size) > 0 ? 1 - titleSpace.bottom(size) / 2 : 0.88
        }
    }

    var uiColor: UIColor {
        let v = UInt32(color.dropFirst(), radix: 16) ?? 0xFFFFFF
        return UIColor(red: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    /// Light colours (relative luminance over a half) read on dark; dark ones on light.
    var isLight: Bool {
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1
        uiColor.getRed(&r, green: &g, blue: &b, alpha: nil)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.5
    }

    static func hex(_ color: CGColor) -> String {
        let c = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components ?? [1, 1, 1]
        let rgb = c.count >= 3 ? Array(c.prefix(3)) : [c[0], c[0], c[0]]
        return "#" + rgb.map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}

/// The overlay's drawing, unrotated, centred on the origin, for a canvas `width` pixels wide: its size and a draw call.
/// `shown` characters of a text (typewriter); nil shows all.
private func overlayContent(_ o: Overlay, width: CGFloat, shown: Int? = nil) -> (size: CGSize, draw: () -> Void)? {
    let s = o.size * width
    switch o.kind {
    case .text, .emoji:
        let text = String(o.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(shown ?? .max))
        guard !text.isEmpty, s >= 1 else { return nil }
        let font = o.kind == .emoji ? UIFont.systemFont(ofSize: s) : textFont(o.font, size: s)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph, .foregroundColor: o.uiColor]
        // Bare text gets a halo strong enough to read over a busy photo: a dark shadow under light text, a light glow round
        // dark text, drawn twice (below) so it is dense.
        let halo = o.kind == .text && o.background == .none
        if halo {
            let shadow = NSShadow()
            shadow.shadowColor = o.isLight ? UIColor.black.withAlphaComponent(0.8) : UIColor.white.withAlphaComponent(0.9)
            shadow.shadowBlurRadius = s * 0.15
            shadow.shadowOffset = o.isLight ? CGSize(width: 0, height: s * 0.03) : .zero
            attributes[.shadow] = shadow
        }
        let string = NSAttributedString(string: text, attributes: attributes)
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let room = CGSize(width: width * 0.9, height: ceil(font.lineHeight * 3) + 1)
        let measured = string.boundingRect(with: room, options: options, context: nil)
        let textSize = CGSize(width: ceil(min(measured.width, room.width)), height: ceil(min(measured.height, room.height)))
        let inset = o.kind == .text && o.background != .none ? s * 0.35 : 0
        let box = CGSize(width: textSize.width + 2 * inset, height: textSize.height + inset)
        return (box, {
            let rect = CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height)
            if inset > 0 {
                (o.background == .dark ? UIColor.black.withAlphaComponent(0.6) : UIColor.white.withAlphaComponent(0.85)).setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: s * 0.3).fill()
            }
            for _ in 0..<(halo ? 2 : 1) {
                string.draw(with: CGRect(x: rect.minX + inset, y: rect.minY + inset / 2, width: textSize.width, height: room.height), options: options, context: nil)
            }
        })
    case .shape:
        guard s >= 1 else { return nil }
        let aspect: CGFloat = o.shape == .tape ? 0.32 : o.shape == .arrow ? 0.6 : o.shape == .bubble ? 0.8 : 1
        let size = CGSize(width: s, height: s * aspect)
        return (size, {
            let path = shapePath(o.shape)
            path.apply(CGAffineTransform(scaleX: size.width, y: size.height).concatenating(CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2)))
            o.uiColor.withAlphaComponent(o.shape == .tape ? 0.8 : 1).setFill()
            path.fill()
        })
    }
}

/// Font `f` at `s` points (or pixels); overlay text and captions share these.
func textFont(_ f: Overlay.Font, size s: CGFloat) -> UIFont {
    switch f {
    case .rounded: UIFont.systemFont(ofSize: s, weight: .bold).withDesign(.rounded)
    case .serif: UIFont.systemFont(ofSize: s, weight: .semibold).withDesign(.serif)
    case .condensed: .systemFont(ofSize: s, weight: .heavy, width: .condensed)
    case .marker: UIFont(name: "MarkerFelt-Wide", size: s) ?? .systemFont(ofSize: s, weight: .bold)
    }
}

/// The shape in the unit square (top-left origin), stretched to the shape's box when drawn.
private func shapePath(_ shape: Overlay.Shape) -> UIBezierPath {
    let p = UIBezierPath()
    switch shape {
    case .heart:
        p.move(to: CGPoint(x: 0.5, y: 0.98))
        p.addCurve(to: CGPoint(x: 0.02, y: 0.32), controlPoint1: CGPoint(x: 0.3, y: 0.8), controlPoint2: CGPoint(x: 0.02, y: 0.6))
        p.addCurve(to: CGPoint(x: 0.5, y: 0.2), controlPoint1: CGPoint(x: 0.02, y: 0.02), controlPoint2: CGPoint(x: 0.42, y: 0.0))
        p.addCurve(to: CGPoint(x: 0.98, y: 0.32), controlPoint1: CGPoint(x: 0.58, y: 0.0), controlPoint2: CGPoint(x: 0.98, y: 0.02))
        p.addCurve(to: CGPoint(x: 0.5, y: 0.98), controlPoint1: CGPoint(x: 0.98, y: 0.6), controlPoint2: CGPoint(x: 0.7, y: 0.8))
    case .star:
        for k in 0..<10 {
            let a = Double(k) * .pi / 5 - .pi / 2, r = k % 2 == 0 ? 0.5 : 0.2
            let pt = CGPoint(x: 0.5 + r * cos(a), y: 0.53 + r * sin(a))
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
    case .arrow:
        for (k, pt) in [(0.0, 0.35), (0.6, 0.35), (0.6, 0.0), (1.0, 0.5), (0.6, 1.0), (0.6, 0.65), (0.0, 0.65)].enumerated() {
            if k == 0 { p.move(to: CGPoint(x: pt.0, y: pt.1)) } else { p.addLine(to: CGPoint(x: pt.0, y: pt.1)) }
        }
    case .bubble:
        p.append(UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 1, height: 0.78), cornerRadius: 0.2))
        p.move(to: CGPoint(x: 0.22, y: 0.7))
        p.addLine(to: CGPoint(x: 0.14, y: 1))
        p.addLine(to: CGPoint(x: 0.42, y: 0.74))
    case .sparkle:
        p.move(to: CGPoint(x: 0.5, y: 0))
        for pt in [CGPoint(x: 1, y: 0.5), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 0.5), CGPoint(x: 0.5, y: 0)] {
            p.addQuadCurve(to: pt, controlPoint: CGPoint(x: 0.5, y: 0.5))
        }
    case .tape:
        p.move(to: CGPoint(x: 0, y: 0))
        for k in 0...6 { p.addLine(to: CGPoint(x: k % 2 == 0 ? 0.04 : 0, y: Double(k) / 6)) }
        p.addLine(to: CGPoint(x: 0.96, y: 1))
        for k in (0...6).reversed() { p.addLine(to: CGPoint(x: k % 2 == 0 ? 0.96 : 1, y: Double(k) / 6)) }
    }
    p.close()
    return p
}

/// The overlay's unrotated size in a canvas `width` pixels wide (zero when it draws nothing); the preview's touch area.
func overlaySize(_ o: Overlay, width: CGFloat) -> CGSize { overlayContent(o, width: width)?.size ?? .zero }

/// `overlays`, in order, drawn over a transparent canvas of `size` pixels; nil when none draws anything. Everything
/// scales with the canvas width, so the preview (screen pixels) and the exports (output pixels) match. `time` is seconds
/// into the clip for the entrance animations; nil (or past them) is the finished state.
func overlayImage(_ overlays: [Overlay], size: CGSize, time: Double? = nil) -> CGImage? {
    let drawn = overlays.compactMap { o in
        let p = time.map { o.animationLength > 0 ? min(max($0 / o.animationLength, 0), 1) : 1 } ?? 1
        let shown = o.animation == .typewriter && p < 1 ? Int((p * Double(o.text.count)).rounded(.down)) : nil
        return overlayContent(o, width: size.width, shown: shown).map { (o, p, $0) }
    }
    guard !drawn.isEmpty, size.width >= 1, size.height >= 1 else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
        let cg = context.cgContext
        for (o, p, content) in drawn {
            let ease = 1 - pow(1 - p, 3) // ease-out cubic
            cg.saveGState()
            cg.translateBy(x: o.center.x * size.width, y: o.center.y * size.height)
            switch o.animation {
            case .fade: cg.setAlpha(ease)
            case .slideUp: cg.setAlpha(ease); cg.translateBy(x: 0, y: (1 - ease) * size.height * 0.08)
            case .pop: // grows from nothing with a small overshoot
                let c = 1.7, q = p - 1, scale = max(1 + (c + 1) * pow(q, 3) + c * pow(q, 2), 0.001)
                cg.setAlpha(min(1, p * 4))
                cg.scaleBy(x: scale, y: scale)
            case .none, .typewriter: break
            }
            cg.rotate(by: o.rotation * .pi / 180)
            content.draw()
            cg.restoreGState()
        }
    }.cgImage
}

private extension UIFont {
    func withDesign(_ design: UIFontDescriptor.SystemDesign) -> UIFont {
        fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: pointSize) } ?? self
    }
}

/// The last emoji typed into `text`, or nil when there is none (letters, digits and symbols are not emoji here).
func lastEmoji(_ text: String) -> String? {
    text.last { c in
        c.unicodeScalars.contains { $0.properties.isEmojiPresentation } || (c.unicodeScalars.count > 1 && c.unicodeScalars.first!.properties.isEmoji)
    }.map(String.init)
}

/// The overlays over the preview, drawn by overlayImage; each has its own touch area (drag to move, pinch to resize, twist
/// to rotate, tap to select), so touches anywhere else still reach the cells and dividers underneath.
struct OverlayLayer: View {
    @Binding var overlays: [Overlay]
    @Binding var selected: UUID?
    let size: CGSize
    var playStart: Date? // set while the entrance animations play; otherwise the finished state shows
    let edit: (UUID) -> Void
    @Environment(\.displayScale) private var scale
    @GestureState private var start: Overlay? // the overlay as it was when the current gesture began

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let playStart {
                TimelineView(.animation) { context in drawing(time: context.date.timeIntervalSince(playStart)) }
            } else {
                drawing(time: nil)
            }
            ForEach(Array(overlays.enumerated()), id: \.element.id) { i, o in
                let box = overlaySize(o, width: size.width)
                Rectangle().fill(.white.opacity(0.001)) // invisible but touchable
                    .frame(width: max(box.width, 44), height: max(box.height, 44))
                    .overlay {
                        if selected == o.id { Rectangle().strokeBorder(.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])).shadow(radius: 1) }
                    }
                    .rotationEffect(.degrees(o.rotation))
                    .position(x: o.center.x * size.width, y: o.center.y * size.height)
                    .gesture(gestures(o.id))
                    .onTapGesture { tap(o) }
                    .accessibilityElement()
                    .accessibilityLabel(o.kind == .shape ? "\(o.shape.rawValue) sticker" : o.text)
                    .accessibilityHint(o.kind == .text ? "Drag to move, pinch to resize, twist to rotate. Tap to edit." : "Drag to move, pinch to resize, twist to rotate. Tap to select.")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { tap(o) }
                    .accessibilityIdentifier("overlay-\(i)")
            }
            if let o = overlays.first(where: { $0.id == selected }) {
                let box = overlaySize(o, width: size.width)
                HStack(spacing: 14) {
                    Button("Edit") { edit(o.id) }.accessibilityIdentifier("overlayEdit")
                    Button("Delete", role: .destructive) { overlays.removeAll { $0.id == o.id }; selected = nil }
                        .accessibilityIdentifier("overlayBarDelete")
                }
                .font(.callout.bold())
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .fixedSize()
                .position(x: min(max(o.center.x * size.width, 70), size.width - 70),
                          y: max(o.center.y * size.height - max(box.height, 44) / 2 - 22, 18))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Text opens its editor at once; a sticker is selected, showing Edit and Delete.
    private func tap(_ o: Overlay) {
        if o.kind == .text { selected = nil; edit(o.id) } else { selected = o.id }
    }

    @ViewBuilder private func drawing(time: Double?) -> some View {
        if let image = overlayImage(overlays, size: CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded()), time: time) {
            Image(decorative: image, scale: scale).resizable().frame(width: size.width, height: size.height).allowsHitTesting(false)
        }
    }

    private func gestures(_ id: UUID) -> some Gesture {
        let begin = { (s: inout Overlay?) in if s == nil { s = overlays.first { $0.id == id } } }
        return DragGesture()
            .updating($start) { _, s, _ in begin(&s) }
            .onChanged { v in
                update(id) { o, s in
                    o.center = CGPoint(x: min(max(s.center.x + v.translation.width / size.width, 0), 1),
                                       y: min(max(s.center.y + v.translation.height / size.height, 0), 1))
                }
            }
            .simultaneously(with: MagnifyGesture()
                .updating($start) { _, s, _ in begin(&s) }
                .onChanged { v in update(id) { o, s in o.size = min(max(s.size * v.magnification, 0.02), 0.6) } })
            .simultaneously(with: RotateGesture()
                .updating($start) { _, s, _ in begin(&s) }
                .onChanged { v in update(id) { o, s in o.rotation = s.rotation + v.rotation.degrees } })
    }

    private func update(_ id: UUID, _ change: (inout Overlay, Overlay) -> Void) {
        guard let k = overlays.firstIndex(where: { $0.id == id }) else { return }
        change(&overlays[k], start ?? overlays[k])
        overlays[k].byClaude = nil // moved by hand, so the next design keeps it
        selected = id
    }
}

/// Edits an emoji or shape sticker: which one, its colour, placement, size and entrance; Delete removes it. Text
/// overlays use TextPanel.
struct OverlayEditor: View {
    @Binding var overlay: Overlay
    var play: () -> Void = {}
    let delete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if overlay.kind == .shape {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(Overlay.Shape.allCases, id: \.self) { s in
                            Button { overlay.shape = s } label: {
                                let icon = Overlay(kind: .shape, shape: s, color: overlay.color, center: CGPoint(x: 0.5, y: 0.5), size: 0.85)
                                if let image = overlayImage([icon], size: CGSize(width: 96, height: 96)) {
                                    Image(decorative: image, scale: 2).padding(4)
                                        .background(overlay.shape == s ? Color.accentColor.opacity(0.3) : .clear, in: .rect(cornerRadius: 6))
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(s.rawValue)
                            .accessibilityAddTraits(overlay.shape == s ? .isSelected : [])
                            .accessibilityIdentifier("shape-\(s.rawValue)")
                        }
                    }
                    ColorPicker("Colour", selection: Binding(get: { overlay.uiColor.cgColor }, set: { overlay.color = Overlay.hex($0) }), supportsOpacity: false)
                        .accessibilityIdentifier("overlayColor")
                } else {
                    TextField("Emoji", text: Binding(get: { overlay.text }, set: { overlay.text = lastEmoji($0) ?? overlay.text }))
                        .accessibilityHint("Type one emoji from the emoji keyboard.")
                        .accessibilityIdentifier("overlayText")
                }
                HStack {
                    ForEach(Overlay.Place.allCases, id: \.self) { p in
                        Button(p.rawValue) { overlay.center = CGPoint(x: 0.5, y: Overlay.centerY(p)) }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("overlay\(p.rawValue)")
                    }
                }
                LabeledContent("Size") {
                    Slider(value: $overlay.size, in: 0.02...0.6).accessibilityLabel("Size").accessibilityIdentifier("overlaySize")
                }
                AnimationRow(overlay: $overlay, play: play)
                Button("Delete", systemImage: "trash", role: .destructive) { delete() }
                    .accessibilityIdentifier("overlayDelete")
            }
            .navigationTitle(overlay.kind == .emoji ? "Emoji" : "Sticker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.accessibilityIdentifier("overlayDone") }
        }
        .presentationDetents([.medium, .large])
    }
}

/// An overlay's entrance and a Play button that shows it on the preview.
private struct AnimationRow: View {
    @Binding var overlay: Overlay
    let play: () -> Void

    var body: some View {
        HStack {
            // Not $overlay.animation: that's Binding's own animation(_:).
            Picker("Animation", selection: Binding(get: { overlay.animation }, set: { overlay.animation = $0 })) {
                ForEach(Overlay.Animation.allCases.filter { $0 != .typewriter || overlay.kind == .text }, id: \.self) { Text($0.rawValue) }
            }
            .accessibilityIdentifier("overlayAnimation")
            Button("Play", systemImage: "play.fill") { play() }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .disabled(overlay.animationLength == 0)
                .accessibilityHint("Plays the entrance on the collage preview.")
                .accessibilityIdentifier("overlayPlay")
        }
    }
}

/// The compact panel under the collage preview for an overlay's text or a cell's caption: text, font, colour, size,
/// look and place (overlays also their entrance). Every change shows on the preview above at once.
struct TextPanel: View {
    enum Target { case overlay(Binding<Overlay>), caption(Binding<Caption>) }
    let target: Target
    var centerY: (Overlay.Place) -> CGFloat = { Overlay.centerY($0) } // Header and Footer follow the title space
    var play: () -> Void = {}
    let delete: () -> Void
    let done: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("textPanelDelete")
                Spacer()
                Text(isCaption ? "Caption" : "Text").font(.headline)
                Spacer()
                Button("Done", action: done).bold().accessibilityIdentifier("textPanelDone")
            }
            TextField(isCaption ? "Caption" : "Text", text: text, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("textPanelText")
            HStack {
                Picker("Font", selection: font) {
                    if isCaption { Text("Default").tag(Overlay.Font?.none) }
                    ForEach(Overlay.Font.allCases, id: \.self) { Text($0.rawValue).tag(Overlay.Font?.some($0)) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("textPanelFont")
                ColorPicker("Colour", selection: Binding(get: { cgColor(hex: color.wrappedValue) }, set: { color.wrappedValue = Overlay.hex($0) }),
                            supportsOpacity: false)
                    .labelsHidden()
                    .accessibilityIdentifier("textPanelColor")
                switch target {
                case .overlay(let o):
                    Slider(value: o.size, in: 0.02...0.6).accessibilityLabel("Size").accessibilityIdentifier("textPanelSize")
                case .caption(let c):
                    Picker("Size", selection: c.size) { ForEach(Caption.Size.allCases, id: \.self) { Text($0.rawValue) } }
                        .pickerStyle(.segmented).accessibilityIdentifier("textPanelSize")
                }
            }
            switch target {
            case .overlay(let o):
                Picker("Background", selection: o.background) { ForEach(Overlay.Background.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).accessibilityIdentifier("textPanelLook")
                HStack {
                    ForEach(Overlay.Place.allCases, id: \.self) { p in
                        Button(p.rawValue) { o.wrappedValue.center = CGPoint(x: 0.5, y: centerY(p)) }.accessibilityIdentifier("textPanel\(p.rawValue)")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                AnimationRow(overlay: o, play: play).frame(maxWidth: .infinity, alignment: .leading)
            case .caption(let c):
                Picker("Look", selection: c.look) { ForEach(Caption.Look.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented).accessibilityIdentifier("textPanelLook")
                // A preset replaces a position dragged in Adjust mode.
                Picker("Position", selection: Binding(get: { c.wrappedValue.position }, set: { c.wrappedValue.position = $0; c.wrappedValue.center = nil })) {
                    ForEach(Caption.Position.allCases, id: \.self) { Text($0.rawValue) }
                }
                    .pickerStyle(.segmented).accessibilityIdentifier("textPanelPosition")
            }
        }
        .font(.callout)
        .padding()
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("textPanel")
    }

    private var isCaption: Bool { if case .caption = target { true } else { false } }

    private var text: Binding<String> {
        switch target {
        case .overlay(let o): Binding(get: { o.wrappedValue.text }, set: { o.wrappedValue.text = String($0.split(separator: "\n", omittingEmptySubsequences: false).prefix(3).joined(separator: "\n")) })
        case .caption(let c): c.text
        }
    }

    private var font: Binding<Overlay.Font?> {
        switch target {
        case .overlay(let o): Binding(get: { o.wrappedValue.font }, set: { if let f = $0 { o.wrappedValue.font = f } })
        case .caption(let c): c.font
        }
    }

    private var color: Binding<String> {
        switch target {
        case .overlay(let o): o.color
        case .caption(let c): Binding(get: { c.wrappedValue.hex }, set: { c.wrappedValue.color = $0 })
        }
    }
}
