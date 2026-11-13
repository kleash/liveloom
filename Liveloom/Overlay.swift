import SwiftUI

/// Free text or a sticker over the whole collage, drawn by overlayImage for the preview and every export alike.
/// Every property is a plain value or a small named set, so it round-trips through JSON (drafts, and later Claude).
struct Overlay: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case text, emoji, shape }
    /// Text fonts, all shipped with iOS (`postScript` nil is the system font); older drafts' names decode to the closest.
    enum Font: String, Codable, CaseIterable {
        case classic = "Classic", modern = "Modern", serif = "Serif", elegant = "Elegant", typewriter = "Typewriter"
        case strong = "Strong", marker = "Marker", script = "Script", retro = "Retro", mono = "Mono"

        var postScript: String? {
            switch self {
            case .classic, .modern, .serif: nil
            case .elegant: "Didot-Bold"
            case .typewriter: "AmericanTypewriter-Bold"
            case .strong: "Futura-CondensedExtraBold"
            case .marker: "MarkerFelt-Wide"
            case .script: "SnellRoundhand-Black"
            case .retro: "Copperplate-Bold"
            case .mono: "Menlo-Bold"
            }
        }

        init?(named name: String) {
            guard let f = Font(rawValue: name) ?? ["Rounded": .modern, "Condensed": .strong, "Handwritten": .marker][name] else { return nil }
            self = f
        }
        init(from decoder: Decoder) throws { self = try decodeNamed(decoder, Font.init(named:)) }
    }
    /// The text style (overlays and captions). Older names decode too: "None" was the shadowed text, the bars are the
    /// translucent boxes.
    enum Background: String, Codable, CaseIterable {
        case plain = "Plain", solid = "Solid box", dark = "Dark box", light = "Light box", outline = "Outline", neon = "Neon", shadow = "Shadow"

        var isBox: Bool { self == .solid || self == .dark || self == .light }

        init?(named name: String) {
            guard let b = Background(rawValue: name) ?? ["None": .shadow, "Dark bar": .dark, "Light bar": .light][name] else { return nil }
            self = b
        }
        init(from decoder: Decoder) throws { self = try decodeNamed(decoder, Background.init(named:)) }
    }
    enum Align: String, Codable, CaseIterable {
        case left = "Left", center = "Centre", right = "Right"
        var text: NSTextAlignment { self == .left ? .left : self == .center ? .center : .right }
        var symbol: String { self == .left ? "text.alignleft" : self == .center ? "text.aligncenter" : "text.alignright" }
    }
    enum Shape: String, Codable, CaseIterable { case heart, star, arrow, bubble, sparkle, tape }
    enum Place: String, Codable, CaseIterable { case header = "Header", middle = "Middle", footer = "Footer" }
    /// How it enters at the start of the clip; typewriter and roll are for text only. Roll is an odometer: a number rolls
    /// up from the one before it (2025 to 2026), other text rolls up into place.
    enum Animation: String, Codable, CaseIterable {
        case none = "None", fade = "Fade", slideUp = "Slide up", pop = "Pop", typewriter = "Typewriter", roll = "Roll", countdown = "Countdown"
    }

    var id = UUID()
    var kind = Kind.text
    var text = "" // the text (up to 4 lines), or the emoji
    var font = Font.classic
    var shape = Shape.heart
    var color = "#FFFFFF" // sRGB hex: the text colour or the shape's fill
    var background = Background.shadow // text only: its style
    var center = CGPoint(x: 0.5, y: 0.5) // in the unit canvas, top-left origin
    var size: CGFloat = 0.08 // text and emoji: font size; shapes: width; as a fraction of the canvas width
    var rotation: Double = 0 // degrees, clockwise
    var animation = Animation.none
    var byClaude: Bool? // placed by Design with Claude and not edited since (the next design replaces it); nil in older drafts
    var align: Align? // text lines; nil (and older drafts) is centred

    /// Text with nothing typed: closing the text panel removes it.
    var isBlank: Bool { kind == .text && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Seconds the entrance takes: 0.6, or for typewriter 0.06 per character up to 1.2.
    var animationLength: Double {
        switch animation {
        case .none: 0
        case .typewriter: kind == .text ? min(1.2, 0.06 * Double(text.count)) : 0
        case .roll: kind == .text ? 0.8 : 0
        case .countdown: kind == .text ? 1.1 : 0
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

    /// The text panel's swatches: white, black and a bright palette.
    static let swatches = [("White", "#FFFFFF"), ("Black", "#000000"), ("Red", "#FF3B30"), ("Orange", "#FF9500"), ("Yellow", "#FFD60A"),
                           ("Green", "#34C759"), ("Teal", "#00C7BE"), ("Cyan", "#64D2FF"), ("Blue", "#0A84FF"), ("Indigo", "#5E5CE6"),
                           ("Purple", "#BF5AF2"), ("Pink", "#FF2D55")].map { (name: $0.0, hex: $0.1) }

    static func hex(_ color: CGColor) -> String {
        let c = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components ?? [1, 1, 1]
        let rgb = c.count >= 3 ? Array(c.prefix(3)) : [c[0], c[0], c[0]]
        return "#" + rgb.map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}

/// Decodes a name with `named`, which also accepts older names.
private func decodeNamed<T>(_ decoder: Decoder, _ named: (String) -> T?) throws -> T {
    let container = try decoder.singleValueContainer(), name = try container.decode(String.self)
    guard let value = named(name) else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown name \(name)") }
    return value
}

/// `text` in `font` and `style`, the one drawing of overlay text and captions: its size (the box with one, else the text)
/// at most `width` wide and `lines` lines tall, and a draw call putting its top-left at a point. Glows and shadows spill
/// past the size. `hex` is the text colour, or the solid box's (its text then black or white, whichever reads).
func styledText(_ text: String, font: UIFont, hex: String, style: Overlay.Background, align: Overlay.Align, width: CGFloat, lines: Int)
    -> (size: CGSize, draw: (CGPoint) -> Void)? {
    let ink = Overlay(color: hex), s = font.pointSize, inset = style.isBox ? s * 0.35 : 0
    guard !text.isEmpty, width - 2 * inset >= 1 else { return nil }
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = align.text
    paragraph.lineBreakMode = .byTruncatingTail
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph,
                                                     .foregroundColor: style == .solid ? (ink.isLight ? UIColor.black : .white) : ink.uiColor]
    var passes = 1 // a soft shadow or glow drawn again is denser
    switch style {
    case .shadow: // strong enough to read over a busy photo: a dark shadow under light text, a light glow round dark text
        let shadow = NSShadow()
        shadow.shadowColor = ink.isLight ? UIColor.black.withAlphaComponent(0.8) : UIColor.white.withAlphaComponent(0.9)
        shadow.shadowBlurRadius = s * 0.15
        shadow.shadowOffset = ink.isLight ? CGSize(width: 0, height: s * 0.03) : .zero
        attributes[.shadow] = shadow
        passes = 2
    case .neon:
        let glow = NSShadow()
        glow.shadowColor = ink.uiColor
        glow.shadowBlurRadius = s * 0.35
        attributes[.shadow] = glow
        passes = 3
    case .outline: // hollow letters: a positive width strokes without filling
        attributes[.strokeColor] = ink.uiColor
        attributes[.strokeWidth] = 6
    case .plain, .solid, .dark, .light: break
    }
    let string = NSAttributedString(string: text, attributes: attributes)
    let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
    let room = CGSize(width: width - 2 * inset, height: ceil(font.lineHeight * CGFloat(lines)) + 1)
    let measured = string.boundingRect(with: room, options: options, context: nil)
    let textSize = CGSize(width: ceil(min(measured.width, room.width)), height: ceil(min(measured.height, room.height)))
    let box = CGSize(width: textSize.width + 2 * inset, height: textSize.height + inset)
    return (box, { origin in
        if style.isBox {
            (style == .solid ? ink.uiColor : style == .dark ? UIColor.black.withAlphaComponent(0.6) : UIColor.white.withAlphaComponent(0.85)).setFill()
            UIBezierPath(roundedRect: CGRect(origin: origin, size: box), cornerRadius: s * 0.3).fill()
        }
        for _ in 0..<passes {
            string.draw(with: CGRect(x: origin.x + inset, y: origin.y + inset / 2, width: textSize.width, height: room.height), options: options, context: nil)
        }
    })
}

/// The overlay's drawing, unrotated, centred on the origin, for a canvas `width` pixels wide: its size and a draw call.
/// `shown` characters of a text (typewriter); nil shows all.
private func overlayContent(_ o: Overlay, width: CGFloat, shown: Int? = nil) -> (size: CGSize, draw: () -> Void)? {
    let s = o.size * width
    switch o.kind {
    case .text, .emoji:
        let text = String(o.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(shown ?? .max))
        guard s >= 1, let t = styledText(text, font: o.kind == .emoji ? UIFont.systemFont(ofSize: s) : textFont(o.font, size: s), hex: o.color,
                                         style: o.kind == .emoji ? .plain : o.background, align: o.align ?? .center, width: width * 0.9,
                                         lines: o.kind == .emoji ? 1 : 4)
        else { return nil }
        return (t.size, { t.draw(CGPoint(x: -t.size.width / 2, y: -t.size.height / 2)) })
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
    case .classic: .systemFont(ofSize: s, weight: .bold)
    case .modern: UIFont.systemFont(ofSize: s, weight: .heavy).withDesign(.rounded)
    case .serif: UIFont.systemFont(ofSize: s, weight: .bold).withDesign(.serif)
    default: UIFont(name: f.postScript!, size: s) ?? .systemFont(ofSize: s, weight: .bold) // every name is checked by a test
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
/// into the clip for the entrance animations; nil (or past them) is the finished state. `poses`, one per overlay, move
/// them as the collage's choreography says (see Motion).
func overlayImage(_ overlays: [Overlay], size: CGSize, time: Double? = nil, poses: [Pose]? = nil) -> CGImage? {
    let drawn = overlays.enumerated().compactMap { k, o in
        let p = time.map { o.animationLength > 0 ? min(max($0 / o.animationLength, 0), 1) : 1 } ?? 1
        let shown = o.animation == .typewriter && p < 1 ? Int((p * Double(o.text.count)).rounded(.down)) : nil
        return overlayContent(o, width: size.width, shown: shown).map { (o, p, $0, poses?[k] ?? .rest) }
    }
    guard !drawn.isEmpty, size.width >= 1, size.height >= 1 else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
        let cg = context.cgContext
        for (o, p, content, pose) in drawn {
            let ease = 1 - pow(1 - p, 3) // ease-out cubic
            cg.saveGState()
            cg.translateBy(x: (o.center.x + pose.dx) * size.width, y: (o.center.y + pose.dy) * size.height)
            cg.rotate(by: pose.rotation)
            cg.scaleBy(x: pose.scaleX, y: pose.scaleY)
            var alpha = pose.opacity
            switch o.animation {
            case .fade: alpha *= ease
            case .slideUp: alpha *= ease; cg.translateBy(x: 0, y: (1 - ease) * size.height * 0.08)
            case .pop: // grows from nothing with a small overshoot
                let c = 1.7, q = p - 1, scale = max(1 + (c + 1) * pow(q, 3) + c * pow(q, 2), 0.001)
                alpha *= min(1, p * 4)
                cg.scaleBy(x: scale, y: scale)
            case .none, .typewriter, .roll, .countdown: break
            }
            cg.setAlpha(alpha)
            cg.rotate(by: o.rotation * .pi / 180)
            if o.animation == .countdown, p < 1 { // a film leader: 3, 2, 1 in a sweeping ring, then the text flashes in
                let secs = p * o.animationLength
                if secs < 0.75 {
                    var digit = o
                    digit.text = String(3 - Int(secs / 0.25))
                    let r = max(content.size.width, content.size.height) * 0.6, sweep = secs.truncatingRemainder(dividingBy: 0.25) / 0.25
                    cg.setFillColor(UIColor(white: 1, alpha: 0.25).cgColor)
                    cg.move(to: .zero)
                    cg.addArc(center: .zero, radius: r, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * sweep, clockwise: false)
                    cg.closePath()
                    cg.fillPath()
                    cg.setStrokeColor(UIColor(white: 1, alpha: 0.85).cgColor)
                    cg.setLineWidth(r * 0.05)
                    cg.strokeEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
                    cg.strokeLineSegments(between: [CGPoint(x: -r, y: 0), CGPoint(x: r, y: 0), CGPoint(x: 0, y: -r), CGPoint(x: 0, y: r)])
                    overlayContent(digit, width: size.width)?.draw()
                    cg.restoreGState()
                    continue
                }
                cg.setAlpha(alpha * (Int(secs * 30) % 2 == 0 ? 1 : 0.55)) // flashes as it lands
            }
            if o.animation == .roll, p < 1 { // inside its own box, the number before moves up and out as this one comes in
                let h = content.size.height
                cg.clip(to: CGRect(x: -content.size.width, y: -h / 2, width: 2 * content.size.width, height: h))
                cg.translateBy(x: 0, y: (1 - ease) * h)
                var before = o
                before.text = Int(o.text.trimmingCharacters(in: .whitespacesAndNewlines)).map { String($0 - 1) } ?? ""
                if let b = overlayContent(before, width: size.width) { cg.saveGState(); cg.translateBy(x: 0, y: -h); b.draw(); cg.restoreGState() }
            }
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
    var motion: (poses: [Pose], time: Double?)? // the collage's choreography: each overlay's pose, and its clock while it plays
    let edit: (UUID) -> Void
    @Environment(\.displayScale) private var scale
    @GestureState private var start: Overlay? // the overlay as it was when the current gesture began

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let motion, playStart == nil {
                ForEach(Array(overlays.enumerated()), id: \.element.id) { k, o in // each its own layer, moved as the exporter moves it
                    let p = motion.poses.indices.contains(k) ? motion.poses[k] : .rest, c = CGPoint(x: o.center.x * size.width, y: o.center.y * size.height)
                    // Drawn again only while its entrance plays; then the same image just moves.
                    OverlayImage(overlay: o, size: size, time: motion.time.flatMap { $0 < o.animationLength ? $0 : nil })
                        .scaleEffect(x: p.scaleX, y: p.scaleY, anchor: UnitPoint(x: o.center.x, y: o.center.y))
                        .rotationEffect(.radians(p.rotation), anchor: UnitPoint(x: c.x / max(size.width, 1), y: c.y / max(size.height, 1)))
                        .offset(x: p.dx * size.width, y: p.dy * size.height)
                        .opacity(p.opacity)
                }
            } else if let playStart {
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

/// One overlay drawn by overlayImage over a canvas of `size` points.
private struct OverlayImage: View {
    let overlay: Overlay
    let size: CGSize
    let time: Double?
    @Environment(\.displayScale) private var scale

    var body: some View {
        if let image = overlayImage([overlay], size: CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded()), time: time) {
            Image(decorative: image, scale: scale).resizable().frame(width: size.width, height: size.height).allowsHitTesting(false)
        }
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
                ForEach(Overlay.Animation.allCases.filter { ![.typewriter, .roll, .countdown].contains($0) || overlay.kind == .text }, id: \.self) {
                    Text($0 == .none ? "No entrance" : $0.rawValue) // the menu shows only its choice, so "None" would say nothing
                }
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

/// The compact panel under the collage preview for an overlay's text or a cell's caption: text, font, style, alignment,
/// colour, size and place (overlays also their entrance). Every change shows on the preview above at once.
struct TextPanel: View {
    enum Target { case overlay(Binding<Overlay>), caption(Binding<Caption>) }
    let target: Target
    var centerY: (Overlay.Place) -> CGFloat = { Overlay.centerY($0) } // Header and Footer follow the title space
    var play: () -> Void = {}
    let delete: () -> Void
    let done: () -> Void
    var compact = false // little room above the keyboard: while typing, the style rows wait behind one button
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("textPanelDelete")
                Spacer()
                Text(isCaption ? "Caption" : "Text").font(.headline)
                Spacer()
                Button("Done", action: done).bold().accessibilityIdentifier("textPanelDone")
            }
            TextField("Type something", text: text, axis: .vertical)
                .lineLimit(1...4)
                .focused($typing)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("textPanelText")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if isCaption { chip("Default", font: .system(size: 16, weight: .semibold), selected: font.wrappedValue == nil) { font.wrappedValue = nil } }
                    ForEach(Overlay.Font.allCases, id: \.self) { f in
                        chip(f.rawValue, font: SwiftUI.Font(textFont(f, size: 16) as CTFont), selected: font.wrappedValue == f) { font.wrappedValue = f }
                    }
                }
            }
            .accessibilityIdentifier("textPanelFont")
            if compact && typing { // the keyboard goes, and the rows come back, so the collage above keeps its room
                Button("Style, colour and place", systemImage: "keyboard.chevron.compact.down") { typing = false }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("textPanelMore")
            } else {
                HStack(spacing: 12) {
                    Button { style.wrappedValue = style.wrappedValue.next } label: { stylePreview }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Next style")
                        .accessibilityValue(style.wrappedValue.rawValue)
                        .accessibilityIdentifier("textPanelStyleCycle")
                    Picker("Style", selection: style) { ForEach(Overlay.Background.allCases, id: \.self) { Text($0.rawValue) } }
                        .pickerStyle(.menu)
                        .fixedSize() // never wraps mid-word at large text sizes
                        .accessibilityIdentifier("textPanelStyle")
                    Button("Alignment", systemImage: align.wrappedValue.symbol) { align.wrappedValue = align.wrappedValue.next }
                        .labelStyle(.iconOnly)
                        .accessibilityValue(align.wrappedValue.rawValue)
                        .accessibilityIdentifier("textPanelAlign")
                    switch target {
                    case .overlay(let o): // small and large letters at its ends say what it sizes
                        Slider(value: o.size, in: 0.02...0.6) { Text("Size") } minimumValueLabel: { Image(systemName: "textformat.size.smaller") }
                            maximumValueLabel: { Image(systemName: "textformat.size.larger") }
                            .accessibilityLabel("Size").accessibilityIdentifier("textPanelSize")
                    case .caption(let c):
                        Picker("Size", selection: c.size) { ForEach(Caption.Size.allCases, id: \.self) { Text($0.rawValue) } }
                            .pickerStyle(.segmented).accessibilityIdentifier("textPanelSize")
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(Overlay.swatches, id: \.hex) { swatch in
                            let selected = color.wrappedValue == swatch.hex
                            Button { color.wrappedValue = swatch.hex } label: {
                                Circle().fill(Color(cgColor: cgColor(hex: swatch.hex))).frame(width: 30, height: 30)
                                    .overlay { Circle().strokeBorder(selected ? Color.accentColor : .white.opacity(0.5), lineWidth: selected ? 3 : 1) }
                                    .frame(width: 44, height: 44).contentShape(Rectangle()) // a full-size tap target
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(swatch.name)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("textPanelSwatch-\(swatch.name)")
                        }
                        ColorPicker("Colour", selection: Binding(get: { cgColor(hex: color.wrappedValue) }, set: { color.wrappedValue = Overlay.hex($0) }),
                                    supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityIdentifier("textPanelColor")
                    }
                }
                switch target {
                case .overlay(let o):
                    let places = HStack {
                        ForEach(Overlay.Place.allCases, id: \.self) { p in
                            Button(p.rawValue) { o.wrappedValue.center = CGPoint(x: 0.5, y: centerY(p)) }.accessibilityIdentifier("textPanel\(p.rawValue)")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    ViewThatFits(in: .horizontal) { // one row where it fits, so the collage above keeps its room
                        HStack { places; Spacer(minLength: 0); AnimationRow(overlay: o, play: play).fixedSize() }
                        VStack(spacing: 8) { places; AnimationRow(overlay: o, play: play).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                case .caption(let c):
                    // A preset replaces a position dragged in Adjust mode.
                    Picker("Position", selection: Binding(get: { c.wrappedValue.position }, set: { c.wrappedValue.position = $0; c.wrappedValue.center = nil })) {
                        ForEach(Caption.Position.allCases, id: \.self) { Text($0.rawValue) }
                    }
                        .pickerStyle(.segmented).accessibilityIdentifier("textPanelPosition")
                }
            }
        }
        .font(.callout)
        .frame(maxWidth: 720) // the main column's width on iPad, not spread across the screen
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("textPanel")
        .onAppear { if text.wrappedValue.isEmpty { typing = true } } // just added: type at once
    }

    private var isCaption: Bool { if case .caption = target { true } else { false } }

    /// A font's name drawn in that font.
    private func chip(_ name: String, font: SwiftUI.Font, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(font).lineLimit(1).fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(selected ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("textPanelFont-\(name)")
    }

    /// "Aa" in the current font, colour and style, drawn by the overlay renderer.
    @ViewBuilder private var stylePreview: some View {
        let aa = Overlay(kind: .text, text: "Aa", font: font.wrappedValue ?? .classic, color: color.wrappedValue, background: style.wrappedValue, size: 0.4)
        if let image = overlayImage([aa], size: CGSize(width: 88, height: 88)) {
            Image(decorative: image, scale: 2).frame(width: 44, height: 44).background(.black.opacity(0.25), in: .rect(cornerRadius: 8))
        }
    }

    private var text: Binding<String> {
        let lines = { (t: String) in String(t.split(separator: "\n", omittingEmptySubsequences: false).prefix(4).joined(separator: "\n")) }
        return switch target {
        case .overlay(let o): Binding(get: { o.wrappedValue.text }, set: { o.wrappedValue.text = lines($0) })
        case .caption(let c): Binding(get: { c.wrappedValue.text }, set: { c.wrappedValue.text = lines($0) })
        }
    }

    private var font: Binding<Overlay.Font?> {
        switch target {
        case .overlay(let o): Binding(get: { o.wrappedValue.font }, set: { if let f = $0 { o.wrappedValue.font = f } })
        case .caption(let c): c.font
        }
    }

    private var style: Binding<Overlay.Background> {
        switch target {
        case .overlay(let o): o.background
        case .caption(let c): c.look
        }
    }

    private var align: Binding<Overlay.Align> {
        switch target {
        case .overlay(let o): Binding(get: { o.wrappedValue.align ?? .center }, set: { o.wrappedValue.align = $0 })
        case .caption(let c): Binding(get: { c.wrappedValue.align ?? .center }, set: { c.wrappedValue.align = $0 })
        }
    }

    private var color: Binding<String> {
        switch target {
        case .overlay(let o): o.color
        case .caption(let c): Binding(get: { c.wrappedValue.hex }, set: { c.wrappedValue.color = $0 })
        }
    }
}

private extension CaseIterable where Self: Equatable, AllCases == [Self] {
    /// The case after this one, wrapping round: what a cycle button steps to.
    var next: Self { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
}
