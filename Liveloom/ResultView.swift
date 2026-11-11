import AVFoundation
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

/// A muted video looping in place, aspect-fit, optionally only `range`.
struct LoopingPlayer: UIViewRepresentable {
    let url: URL
    var range: CMTimeRange?

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var looper: AVPlayerLooper?
    }

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        let player = AVQueuePlayer()
        player.isMuted = true
        let item = AVPlayerItem(url: url)
        view.looper = range.map { AVPlayerLooper(player: player, templateItem: item, timeRange: $0) } ?? AVPlayerLooper(player: player, templateItem: item)
        (view.layer as! AVPlayerLayer).player = player
        (view.layer as! AVPlayerLayer).videoGravity = .resizeAspect
        player.play()
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {}

    // Take the size offered, never the video's pixel size.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PlayerUIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
