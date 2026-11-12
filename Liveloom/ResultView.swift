import AVFoundation
import os
import Photos
import PhotosUI
import SwiftUI

/// The saved collage, full screen, celebrated: it springs in with confetti and a success haptic; Share first, then
/// Make another and Done. The Live Photo plays in a loop (or the video, or the image).
struct ResultView: View {
    let kind: String // "Live Photo", "Video" or "Photo"
    let files: [URL] // photo + video, the video, or the photo
    let aspect: CGFloat // canvas width / height
    let status: String
    var makeAnother: () -> Void = {}
    /// What next, for a Live Photo: the wording lives here only (no app names until sharing is tested in each).
    static let liveTips: [(symbol: String, text: String)] = [
        ("play.square.stack", "Post it moving — in apps that support Live Photos, pick it from your gallery and choose the looping effect."),
        ("paperplane.fill", "Send it to the people in it."),
    ]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var livePhoto: PHLivePhoto?
    @State private var shown = false

    var body: some View {
        ZStack {
            LoomBackdrop()
            if shown && !reduceMotion { LoomConfetti().ignoresSafeArea().allowsHitTesting(false) }
            VStack(spacing: 16) {
                Text(kind == "Photo" ? "Saved!" : "It moves!")
                    .loomTitle()
                    .accessibilityAddTraits(.isHeader)
                // Sized from the canvas aspect alone, so no media view can push it past the screen.
                Color.clear
                    .aspectRatio(aspect, contentMode: .fit)
                    .overlay { media }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .loomMagenta.opacity(0.5), radius: 26, y: 8)
                    .scaleEffect(shown || reduceMotion ? 1 : 0.6)
                    .rotationEffect(.degrees(shown || reduceMotion ? 0 : -6))
                    .opacity(shown || reduceMotion ? 1 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel(kind == "Live Photo" ? "Created Live Photo, playing" : "Created \(kind.lowercased())")
                    .accessibilityIdentifier("resultView")
                Label(status, systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("resultStatus")
                    .accessibilityLabel(status)
                Group {
                    if kind == "Live Photo" {
                        Button { if let livePhoto { shareLivePhoto(livePhoto) } } label: { shareLabel }
                            .disabled(livePhoto == nil)
                    } else {
                        ShareLink(items: files) { shareLabel }
                    }
                }
                .loomProminent()
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .accessibilityIdentifier("resultShare")
                if kind == "Live Photo" {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Self.liveTips, id: \.text) { tip in
                            Label(tip.text, systemImage: tip.symbol).font(.footnote)
                        }
                    }
                    .frame(maxWidth: 420, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("resultTips")
                }
                HStack(spacing: 12) {
                    Button { dismiss(); makeAnother() } label: { Label("Make another", systemImage: "plus").frame(maxWidth: .infinity) }
                        .accessibilityHint("Starts a new collage; this one is in Photos.")
                        .accessibilityIdentifier("resultAnother")
                    Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("resultDone")
                }
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .loomButton()
                .buttonBorderShape(.capsule)
                .frame(maxWidth: 420)
            }
            .padding()
        }
        .sensoryFeedback(.success, trigger: shown)
        .task {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.35)) { shown = true }
            guard kind == "Live Photo" else { return }
            PHLivePhoto.request(withResourceFileURLs: files, placeholderImage: nil, targetSize: .zero, contentMode: .aspectFit) { live, _ in
                Task { @MainActor in if let live { livePhoto = live } }
            }
        }
    }

    private var shareLabel: some View {
        Label("Share", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: 420).padding(.vertical, 4)
    }

    /// Hands the share sheet the PHLivePhoto itself, as Photos does: one item typed com.apple.live-photo, offered as
    /// "Save Live Photo" and to apps that take Live Photos. (Sharing the two files sends a photo plus a video, and
    /// PHLivePhoto's Transferable exports nothing, so ShareLink can't do it.)
    private func shareLivePhoto(_ livePhoto: PHLivePhoto) {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              var top = window.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [livePhoto], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view // iPad: a popover needs an anchor
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 100, width: 0, height: 0)
        top.present(sheet, animated: true)
    }

    @ViewBuilder private var media: some View {
        switch kind {
        case "Live Photo":
            if let livePhoto { LivePhotoView(livePhoto: livePhoto) } else { ProgressView() }
        case "Video":
            LoopingPlayer(url: files[0])
        default:
            if let image = UIImage(contentsOfFile: files[0].path) { Image(uiImage: image).resizable().scaledToFit() }
        }
    }
}

/// A short burst of confetti on a Canvas: about 3 seconds, then it stops drawing.
struct LoomConfetti: View {
    private struct Bit {
        var x, vx, vy, spin: Double
        var color: Color
        var round: Bool
    }

    @State private var bits: [Bit] = (0..<90).map { _ in
        Bit(x: .random(in: 0.15...0.85), vx: .random(in: -260...260), vy: .random(in: -950 ... -450), spin: .random(in: -8...8),
            color: [Color.loomMagenta, .loomOrange, .loomIndigo, .yellow, .pink, .white].randomElement()!, round: .random())
    }
    @State private var start = Date()
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(paused: finished)) { context in
            Canvas { gc, size in
                let t = context.date.timeIntervalSince(start)
                for b in bits {
                    var piece = gc
                    piece.opacity = max(0, 1 - t / 3)
                    piece.translateBy(x: b.x * size.width + b.vx * t, y: size.height * 0.7 + b.vy * t + 320 * t * t) // thrown up, then falling
                    piece.rotate(by: .radians(b.spin * t))
                    piece.fill(b.round ? Path(ellipseIn: CGRect(x: -5, y: -5, width: 10, height: 10)) : Path(CGRect(x: -4, y: -7, width: 8, height: 14)),
                               with: .color(b.color))
                }
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(3.2))
            finished = true
        }
        .accessibilityHidden(true)
    }
}

/// A muted video looping in place, optionally only `range`, aspect-fit (or `fill`). With `look`, each frame goes through
/// that item's cellLook (rotate, flip, filter, colour), as the export applies it; the caller crops and frames the result.
struct LoopingPlayer: UIViewRepresentable {
    let url: URL
    var range: CMTimeRange?
    var look: CollageItem?
    var fill = false

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
        var gone = false
        let look = OSAllocatedUnfairLock<CollageItem?>(uncheckedState: nil) // read by the composition each frame, so a slider needn't rebuild the player
    }

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.isUserInteractionEnabled = false // taps, swaps and drags belong to the cell
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        view.look.withLockUnchecked { $0 = look }
        let (url, range, look) = (url, range, look)
        Task { @MainActor in
            let item = AVPlayerItem(url: url)
            if let look, look.isEdited, let composition = try? await lookComposition(url, look, current: view.look) { item.videoComposition = composition }
            guard !view.gone else { return }
            view.looper = range.map { AVPlayerLooper(player: player, templateItem: item, timeRange: $0) } ?? AVPlayerLooper(player: player, templateItem: item)
            player.play()
        }
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) { view.look.withLockUnchecked { $0 = look } }

    static func dismantleUIView(_ view: PlayerUIView, coordinator: ()) {
        view.gone = true // stop decoding now, not when SwiftUI lets go of the view
        view.looper?.disableLooping()
        view.playerLayer.player?.pause()
        view.playerLayer.player?.replaceCurrentItem(with: nil)
    }

    // Take the size offered, never the video's pixel size.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PlayerUIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

extension CollageItem {
    var trimRange: CMTimeRange {
        CMTimeRange(start: CMTime(seconds: trimStart, preferredTimescale: 600), end: CMTime(seconds: trimEnd, preferredTimescale: 600))
    }

    /// Changes whenever a player of this item must be made anew: the range, the render size (turns), or whether it
    /// needs a look composition at all. Other look changes reach the playing composition through LoopingPlayer.look.
    var playbackKey: String {
        "\(id) \(trimStart) \(trimEnd) \(quarterTurns) \(isEdited)"
    }
}

/// Applies the `current` look (else `item`'s) through cellLook to every frame of an upright clip (a proxy), at `item`'s turned size.
private func lookComposition(_ url: URL, _ item: CollageItem, current: OSAllocatedUnfairLock<CollageItem?>) async throws -> AVVideoComposition {
    let asset = AVURLAsset(url: url)
    let composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
        request.finish(with: cellLook(request.sourceImage, current.withLockUnchecked { $0 } ?? item), context: ciContext)
    }
    if let track = try await asset.loadTracks(withMediaType: .video).first {
        composition.renderSize = item.turned(try await track.load(.naturalSize))
    }
    return composition
}
