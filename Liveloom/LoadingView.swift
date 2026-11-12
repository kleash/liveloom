import SwiftUI

/// Shown while picks load: the collage's grid as shimmering placeholders that fill in with each item as it's ready,
/// a live count and a line that rotates between what's loading now and tips.
struct LoadingView: View {
    let kinds: [String] // "Live Photo", "Video" or "Photo" per pick, from its content types
    let items: [CollageItem?] // nil until loaded
    let layout: Layout
    let aspect: CGFloat
    let style: CollageStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let ready = items.filter { $0 != nil }.count
        // loadInOrder starts picks in order, 4 at a time, so the unready ones among the first ready + 4 are in flight.
        let inFlight = items.indices.filter { items[$0] == nil && $0 < ready + 4 }
        VStack(spacing: 10) {
            Text("Weaving your collage").font(.headline).accessibilityHidden(true)
            Text("\(ready) of \(items.count) ready").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                .accessibilityLabel("Loading, \(ready) of \(items.count) ready")
                .accessibilityIdentifier("loadingCount")
            ProgressView(value: Double(ready), total: Double(max(items.count, 1))).accessibilityHidden(true)
            grid.accessibilityHidden(true)
            TipLine(statuses: inFlight.map { i in
                switch kinds[i] {
                case "Live Photo": "Reading the motion in Live Photo \(i + 1)…"
                case "Video": "Copying video \(i + 1)…"
                default: "Reading photo \(i + 1)…"
                }
            })
        }
        .animation(.easeOut(duration: 0.35), value: ready)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("loadingView")
    }

    private var grid: some View {
        GeometryReader { geo in
            let size = geo.size, rects = layout.rects
            ZStack(alignment: .topLeading) {
                Color(cgColor: style.background)
                ForEach(rects.indices, id: \.self) { i in
                    let cell = cellFrame(rects[i], in: size, gap: style.gap(size.width))
                    Group {
                        if let item = items[i] {
                            CroppedImage(image: item.shown, zoom: 1, offset: .zero, size: cell.size)
                                .overlay(alignment: .topLeading) {
                                    badge(item.isLivePhoto ? "Live Photo" : item.video != nil ? "Video" : "Photo")
                                }
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85)))
                        } else {
                            placeholder(kinds[i], size: cell.size, delay: (cell.minX / size.width + cell.minY / size.height) / 3)
                        }
                    }
                    .clipShape(.rect(cornerRadius: style.radius(size.width)))
                    .offset(x: cell.minX, y: cell.minY)
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
    }

    /// A grey tile with the pick's symbol and, unless Reduce Motion is on, a light band sweeping across it.
    private func placeholder(_ kind: String, size: CGSize, delay: Double) -> some View {
        Rectangle().fill(.gray.opacity(0.35))
            .overlay { Shimmer(width: size.width, delay: delay) }
            .overlay { Image(systemName: symbol(kind)).font(.title3).foregroundStyle(.white.opacity(0.7)) }
            .frame(width: size.width, height: size.height)
    }

    private func badge(_ kind: String) -> some View {
        ViewThatFits {
            Label(kind, systemImage: symbol(kind))
            Image(systemName: symbol(kind))
        }
        .font(.caption2.weight(.semibold))
        .lineLimit(1)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(.ultraThinMaterial, in: .capsule)
        .padding(4)
    }

    private func symbol(_ kind: String) -> String { kind == "Live Photo" ? "livephoto" : kind == "Video" ? "video" : "photo" }
}

/// A light band sweeping across, every 1.6 s from `delay`; nothing under Reduce Motion. The caller clips it.
struct Shimmer: View {
    let width: CGFloat
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate / 1.6 - delay
                LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: width * 0.6)
                    .offset(x: ((t - t.rounded(.down)) * 2 - 1) * width * 1.1)
            }
            .allowsHitTesting(false)
        }
    }
}

/// One line that changes every 3 s with a cross-fade, alternating `statuses` (what's happening now) with tips.
struct TipLine: View {
    var statuses: [String] = []

    static let tips = [
        "Tap a cell to crop, trim or add a filter.",
        "Long-press a cell and drag it onto another to swap them.",
        "Drag the white handles to resize cells.",
        "Length goes up to 30 seconds.",
        "Choose 4K for a sharper export.",
        "Save as Video keeps the full length of a long collage.",
        "Save Draft keeps a collage to finish later.",
        "Optional: with your own Claude key, Auto-arrange picks the layout, order and crops.",
    ]

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 3)) { context in
            let tick = Int((context.date.timeIntervalSinceReferenceDate / 3).rounded())
            let line = statuses.isEmpty ? Self.tips[tick % Self.tips.count]
                : tick % 2 == 0 ? statuses[tick / 2 % statuses.count] : Self.tips[tick / 2 % Self.tips.count]
            ZStack {
                Text(line).id(line).transition(.opacity)
            }
            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .lineLimit(2, reservesSpace: true)
            .frame(maxWidth: .infinity)
            .animation(.easeInOut(duration: 0.6), value: line)
        }
        .accessibilityHidden(true) // a line changing every 3 s would keep interrupting VoiceOver
    }
}
