import SwiftUI

// Liveloom's look: a warm, slowly drifting gradient (the icon's indigo, magenta and orange) behind Liquid Glass on
// iOS 26+, thin material before, solid with Reduce Transparency.

extension Color {
    static let loomMagenta = Color(red: 0.93, green: 0.18, blue: 0.56)
    static let loomOrange = Color(red: 1.0, green: 0.55, blue: 0.2)
    static let loomIndigo = Color(red: 0.36, green: 0.27, blue: 0.95)
}

/// A full-screen mesh gradient that drifts slowly; still with Reduce Motion, while `paused`, off-screen or in the background.
struct LoomBackdrop: View {
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false

    var body: some View {
        let still = reduceMotion || paused || !visible || scenePhase != .active
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { context in
            let t = reduceMotion ? 0 : Float(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
            let d = { (speed: Float) in sin(t * speed) * 0.14 }
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5 + d(0.21), 0], [1, 0],
                [0, 0.45 + d(0.17)], [0.5 + d(0.13), 0.5 + d(0.19)], [1, 0.55 + d(0.23)],
                [0, 1], [0.5 + d(0.11), 1], [1, 1],
            ], colors: Self.colors)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }

    // Deep, with the tints well below full brightness so white text and the photos keep their contrast.
    private static let colors: [Color] = {
        let base = Color(red: 0.04, green: 0.02, blue: 0.08)
        let m = Color.loomMagenta.mix(with: base, by: 0.5), o = Color.loomOrange.mix(with: base, by: 0.55), i = Color.loomIndigo.mix(with: base, by: 0.45)
        let ms = Color.loomMagenta.mix(with: base, by: 0.75), is_ = Color.loomIndigo.mix(with: base, by: 0.7)
        return [i, base, m,
                is_, base, ms,
                m, o.mix(with: base, by: 0.3), o]
    }()
}

/// Liquid Glass on iOS 26+, thin material before, a solid fill with Reduce Transparency.
struct LoomGlass<S: Shape>: ViewModifier {
    let shape: S
    var tint: Color?
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var solid

    func body(content: Content) -> some View {
        if solid {
            content.background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Color(.secondarySystemBackground)), in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            content
                .background { if let tint { shape.fill(tint.opacity(0.6)) } }
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(.white.opacity(0.18), lineWidth: 0.5))
        }
    }
}

extension View {
    func loomGlass(tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(LoomGlass(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), tint: tint, interactive: interactive))
    }

    func loomGlass(_ shape: some Shape, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(LoomGlass(shape: shape, tint: tint, interactive: interactive))
    }

    /// The main action on a screen: prominent glass on iOS 26+, bordered prominent before.
    @ViewBuilder func loomProminent(_ tint: Color = .loomMagenta) -> some View {
        if #available(iOS 26.0, *) { buttonStyle(.glassProminent).tint(tint) } else { buttonStyle(.borderedProminent).tint(tint) }
    }

    /// A secondary action: glass on iOS 26+, bordered before.
    @ViewBuilder func loomButton() -> some View {
        if #available(iOS 26.0, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }

    /// Heavy rounded display type for titles.
    func loomTitle(_ style: Font.TextStyle = .largeTitle) -> some View {
        font(.system(style, design: .rounded, weight: .heavy))
    }
}

/// One haptic per event: bump `n` to play `kind` (via .sensoryFeedback), so call sites stay one line.
struct Haptic: Equatable {
    var kind: SensoryFeedback = .selection
    var n = 0

    mutating func play(_ k: SensoryFeedback) {
        kind = k
        n += 1
    }
}
