import AVFoundation
import os
import Photos
import PhotosUI
import SwiftUI

/// The saved collage, full screen: the Live Photo playing in a loop (or the video, or the image), its status, Share and Done.
struct ResultView: View {
    let kind: String // "Live Photo", "Video" or "Photo"
    let files: [URL] // photo + video, the video, or the photo
    let aspect: CGFloat // canvas width / height
    let status: String
    @Environment(\.dismiss) private var dismiss
    @State private var livePhoto: PHLivePhoto?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Sized from the canvas aspect alone, so no media view can push it past the screen.
                Color.clear
                    .aspectRatio(aspect, contentMode: .fit)
                    .overlay { media }
                    .clipped()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel(kind == "Live Photo" ? "Created Live Photo, playing" : "Created \(kind.lowercased())")
                    .accessibilityIdentifier("resultView")
                Text(status).font(.callout).multilineTextAlignment(.center).accessibilityIdentifier("resultStatus")
            }
            .padding()
            .navigationTitle(kind)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(items: files) { Label("Share", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("resultShare")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("resultDone")
                }
            }
        }
        .task {
            guard kind == "Live Photo" else { return }
            PHLivePhoto.request(withResourceFileURLs: files, placeholderImage: nil, targetSize: .zero, contentMode: .aspectFit) { live, _ in
                Task { @MainActor in if let live { livePhoto = live } }
            }
        }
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
