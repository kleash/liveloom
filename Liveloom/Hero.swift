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

/// The empty state: the demo collage, the promise, a glowing Choose Photos (`pick`) and three chips.
struct EmptyHero<Pick: View>: View {
    let wide: Bool
    @ViewBuilder var pick: Pick
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 22))
        layout {
            DemoCollage()
                .frame(maxWidth: wide ? 260 : 230, maxHeight: wide ? 300 : 360)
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
