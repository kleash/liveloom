import SwiftUI

/// A collage drawn in code: six gradient tiles in a real template's shapes that glide into the next template every few
/// seconds (grid, hearts, polaroid scatter, film strip) and shift colours. Still under Reduce Motion and while off-screen.
struct DemoCollage: View {
    var interval: Double = 2.8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var step = 0
    @State private var visible = false

    private static let layouts: [CollageLayout] = [
        .grid(Layout.templates(count: 6)[0].rects),
        .free(FreeTemplate(.hearts, count: 6, aspect: .story)),
        .free(FreeTemplate(.polaroidScatter, count: 6, aspect: .story)),
        .free(FreeTemplate(.filmStrip, count: 6, aspect: .story)),
    ]
    private static let palette: [[Color]] = [
        [.loomMagenta, .loomOrange], [.loomIndigo, .loomMagenta], [.loomOrange, .yellow],
        [.teal, .loomIndigo], [.pink, .purple], [.yellow, .loomMagenta],
    ]
    private static let symbols = ["heart.fill", "sun.max.fill", "camera.fill", "sparkles", "music.note", "birthday.cake.fill"]

    var body: some View {
        GeometryReader { geo in
            let layout = Self.layouts[step % Self.layouts.count]
            let background: Color = if case .free(let t) = layout { Color(cgColor: t.backdrop.top) } else { .black }
            let placed = placedCells(layout, in: geo.size, style: CollageStyle(spacing: 6, cornerRadius: 14))
            ZStack(alignment: .topLeading) {
                background
                ForEach(placed, id: \.item) { p in
                    let colors = Self.palette[(p.item + step) % Self.palette.count]
                    PlacedCellView(cell: p) {
                        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay {
                                Image(systemName: Self.symbols[p.item % Self.symbols.count])
                                    .font(.system(size: min(p.photo.width, p.photo.height) * 0.32, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                            .frame(width: p.photo.width, height: p.photo.height)
                            .clipShape(CellMask(path: p.mask, origin: p.photo.origin))
                    }
                }
            }
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityHidden(true)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .task(id: visible && !reduceMotion && scenePhase == .active) {
            guard visible, !reduceMotion, scenePhase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                if Task.isCancelled { break }
                withAnimation(.spring(duration: 0.9, bounce: 0.25)) { step += 1 }
            }
        }
    }
}

/// The empty state's sample: a 9:16 "day in my life" of three horizontal bands playing at once, each a scene drawn in code
/// with a lowercase caption in the story text styles (drawn by the overlay renderer). A band with a `clip` plays that
/// looping clip instead of its drawing. Still under Reduce Motion, while off-screen and in the background.
struct DayBands: View {
    struct Band {
        enum Scene { case swim, streetFood, goldenHour }
        var scene: Scene
        var caption: Overlay // centre and size in the band
        var clip: String? // a file in the app bundle ("swim.mov") or a file URL; nil draws `scene`

        /// The clip to play: nil without one, or when it can't be found (the drawing stands in).
        func clipURL(in bundle: Bundle = .main) -> URL? {
            guard let clip else { return nil }
            if let url = URL(string: clip), url.isFileURL { return FileManager.default.fileExists(atPath: url.path) ? url : nil }
            return bundle.url(forResource: clip, withExtension: nil)
        }
    }

    static let bands = [
        Band(scene: .swim, caption: Overlay(kind: .text, text: "morning swim", font: .modern, color: "#FFFFFF", background: .solid,
                                            center: CGPoint(x: 0.3, y: 0.8), size: 0.075)),
        Band(scene: .streetFood, caption: Overlay(kind: .text, text: "street food run", font: .marker, color: "#FFB340", background: .neon,
                                                  center: CGPoint(x: 0.66, y: 0.22), size: 0.08)),
        Band(scene: .goldenHour, caption: Overlay(kind: .text, text: "golden hour", font: .elegant, color: "#FFFFFF", background: .shadow,
                                                  center: CGPoint(x: 0.5, y: 0.8), size: 0.085)),
    ]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var scale
    @State private var visible = false

    var body: some View {
        let active = visible && !reduceMotion && scenePhase == .active
        GeometryReader { geo in
            let gap: CGFloat = 3, h = (geo.size.height - 2 * gap) / 3, size = CGSize(width: geo.size.width, height: h)
            VStack(spacing: gap) {
                ForEach(Self.bands.indices, id: \.self) { i in
                    let band = Self.bands[i]
                    ZStack {
                        if active, let url = band.clipURL() {
                            LoopingPlayer(url: url, fill: true)
                        } else {
                            TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { context in
                                Canvas { ctx, s in band.scene.draw(in: &ctx, size: s, time: active ? context.date.timeIntervalSinceReferenceDate : 0) }
                            }
                        }
                        if let caption = overlayImage([band.caption], size: CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())) {
                            Image(decorative: caption, scale: scale).resizable()
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                }
            }
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .background(.black)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityHidden(true)
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
}

extension DayBands.Band.Scene {
    /// The scene at `time` seconds: slow gradients and shapes that suggest the footage.
    func draw(in ctx: inout GraphicsContext, size s: CGSize, time t: Double) {
        let rect = CGRect(origin: .zero, size: s), w = s.width, h = s.height
        func gradient(_ hex: [String]) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: hex.map { Color(cgColor: cgColor(hex: $0)) }), startPoint: .zero, endPoint: CGPoint(x: 0, y: h))
        }
        switch self {
        case .swim: // a pool from above: drifting light bands on the water, and glints
            ctx.fill(Path(rect), with: gradient(["#5AD2F4", "#0A6BB8"]))
            for k in 0..<4 {
                var wave = Path()
                let y0 = h * (0.2 + 0.22 * Double(k)), amp = h * 0.05, phase = t * (0.6 + 0.15 * Double(k)) + Double(k)
                wave.move(to: CGPoint(x: 0, y: y0))
                for x in stride(from: 0.0, through: w, by: 6) { wave.addLine(to: CGPoint(x: x, y: y0 + amp * sin(x / w * 2 * .pi * 1.5 + phase))) }
                ctx.stroke(wave, with: .color(.white.opacity(0.28)), lineWidth: h * 0.035)
            }
            for k in 0..<9 {
                let x = w * (0.08 + 0.105 * Double(k)), y = h * (0.15 + 0.7 * abs(sin(Double(k) * 1.7))), a = 0.5 + 0.5 * sin(t * 2.4 + Double(k) * 1.3)
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: h * 0.05, height: h * 0.05)), with: .color(.white.opacity(0.7 * a)))
            }
        case .streetFood: // a night street: warm bokeh rising and a string of lights
            ctx.fill(Path(rect), with: gradient(["#2A0F45", "#7A2E5A", "#E8743B"]))
            var blurred = ctx
            blurred.addFilter(.blur(radius: h * 0.03))
            let warm: [Color] = [.orange, .yellow, .pink, Color(cgColor: cgColor(hex: "#FF5E3A"))]
            for k in 0..<12 {
                let r = h * (0.07 + 0.05 * abs(sin(Double(k) * 2.3))), x = w * Double((k * 37) % 100) / 100
                let y = h * (1.1 - ((t * 0.05 * (1 + Double(k % 3)) + Double(k) * 0.29).truncatingRemainder(dividingBy: 1.3)))
                blurred.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(warm[k % warm.count].opacity(0.55)))
            }
            for k in 0...14 {
                let x = w * Double(k) / 14, y = h * (0.12 + 0.12 * sin(Double(k) / 14 * .pi)), on = 0.6 + 0.4 * sin(t * 3 + Double(k))
                ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)), with: .color(.yellow.opacity(on)))
            }
        case .goldenHour: // a low sun breathing over dark hills
            ctx.fill(Path(rect), with: gradient(["#FF9A5A", "#FF6F91", "#6B3FA0"]))
            let sun = CGPoint(x: w * (0.5 + 0.05 * sin(t * 0.3)), y: h * (0.62 + 0.04 * sin(t * 0.5))), r = h * (0.22 + 0.015 * sin(t * 1.2))
            var glow = ctx
            glow.addFilter(.blur(radius: h * 0.12))
            glow.fill(Path(ellipseIn: CGRect(x: sun.x - 2 * r, y: sun.y - 2 * r, width: 4 * r, height: 4 * r)), with: .color(Color(cgColor: cgColor(hex: "#FFD27A")).opacity(0.8)))
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: 2 * r, height: 2 * r)), with: .color(Color(cgColor: cgColor(hex: "#FFE9A8"))))
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: h))
            for x in stride(from: 0.0, through: w, by: 8) { hills.addLine(to: CGPoint(x: x, y: h * (0.78 + 0.07 * sin(x / w * 5 + 1) + 0.04 * sin(x / w * 11)))) }
            hills.addLine(to: CGPoint(x: w, y: h))
            ctx.fill(hills, with: .color(Color(cgColor: cgColor(hex: "#2B1638"))))
        }
    }
}

/// The empty state: the day-in-my-life sample, the promise, a glowing Choose Photos (`pick`) and three chips.
struct EmptyHero<Pick: View>: View {
    let wide: Bool
    @ViewBuilder var pick: Pick
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 22))
        layout {
            DayBands()
                .frame(maxWidth: wide ? 260 : 230, maxHeight: wide ? 300 : 360)
                // A short window (iPhone Duo's cover screen, a small iPad window) shrinks it, so Choose photos stays in view.
                .containerRelativeFrame(.vertical) { h, _ in min(h * (wide ? 0.9 : 0.45), wide ? 300 : 360) }
                .rotationEffect(.degrees(-3))
                .shadow(color: .loomMagenta.opacity(0.45), radius: 30, y: 10)
            VStack(spacing: 16) {
                Text("Your memories, moving.")
                    .loomTitle()
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("Turn Live Photos and videos into one moving collage — a Live Photo you can post anywhere.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                pick
                    .shadow(color: .loomMagenta.opacity(glow ? 0.9 : 0.4), radius: glow ? 26 : 12)
                    .scaleEffect(glow ? 1.03 : 1)
                HStack(spacing: 8) {
                    chip("Live Photos", "livephoto")
                    chip("4K", "4k.tv")
                    chip("Private", "lock.fill")
                }
                .accessibilityElement(children: .combine)
            }
            .frame(maxWidth: 460)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { glow = true }
        }
    }

    private func chip(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .loomGlass(Capsule(), tint: .loomMagenta.opacity(0.2))
    }
}
