import AVFoundation
import SwiftUI
import XCTest
@testable import Liveloom

/// Moving the item editor's sliders and filter chips must never hold the main thread for long, with 12 items
/// (4K clips, a 48 MP still) laid out behind the editor and the edited clip zoomed to 4x.
@MainActor
final class EditorResponsivenessTests: XCTestCase {
    private final class Model: ObservableObject { @Published var items: [CollageItem] = [] }

    /// The preview's cells as ContentView draws them while the editor is open (players paused), with the editor over them.
    private struct Harness: View {
        @ObservedObject var model: Model
        let proxies: [UUID: URL]
        var body: some View {
            ZStack {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(90)), count: 4)) {
                    ForEach(model.items, id: \.id) { item in
                        CroppedImage(image: item.shown, zoom: item.zoom, offset: item.offset, size: CGSize(width: 90, height: 120))
                            .overlay { CaptionOverlay(caption: item.caption, size: CGSize(width: 90, height: 120)) }
                    }
                }
                ItemEditor(item: $model.items[0], cellAspect: 0.75, proxy: proxies[model.items[0].id]).background(.background)
            }
        }
    }

    /// A 2 s 4K clip of moving noise.
    private func make4KClip() async throws -> URL {
        let size = CGSize(width: 3840, height: 2160)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        writer.add(input)
        XCTAssert(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!
        for frame in 0..<60 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            let image = noise.transformed(by: CGAffineTransform(translationX: CGFloat(frame * 37), y: 0)).settingAlphaOne(in: CGRect(origin: .zero, size: size))
            ciContext.render(image, to: buffer!, bounds: CGRect(origin: .zero, size: size), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return url
    }

    func testSlidersAndFiltersKeepTheMainThreadResponsive() async throws {
        let clip = try await make4KClip()
        let proxy = try await makeProxy(clip)
        let still = try stillItem(CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: 8064, height: 6048)))
        var items: [CollageItem] = []
        var proxies: [UUID: URL] = [:]
        for k in 0..<12 {
            if k % 3 == 2 {
                items.append(try CollageItem(still: still.still!))
            } else {
                var item = try await CollageItem(video: clip)
                item.caption.text = "Cell \(k)"
                proxies[item.id] = proxy
                items.append(item)
            }
        }
        items[0].zoom = 4
        let model = Model()
        model.items = items

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 430, height: 932))
        window.rootViewController = UIHostingController(rootView: Harness(model: model, proxies: proxies))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))

        // Heartbeat: a 5 ms main run-loop timer; a gap beyond that is time the main thread was busy.
        var last = CACurrentMediaTime(), worst = 0.0, busy = 0.0
        let beat = Timer(timeInterval: 0.005, repeats: true) { _ in
            let now = CACurrentMediaTime()
            worst = max(worst, now - last)
            busy += max(0, now - last - 0.005)
            last = now
        }
        RunLoop.main.add(beat, forMode: .common)
        defer { beat.invalidate() }

        // Each slider dragged back and forth at 60 Hz (as a finger drag delivers it), then every filter chip in turn;
        // once with `apply` false first, for the loop's own time and the main thread's background load.
        let sliders: [(WritableKeyPath<CollageItem, Double>, ClosedRange<Double>)] = [(\.brightness, -0.5...0.5), (\.contrast, 0.5...1.5), (\.saturation, 0...2)]
        func drag(apply: Bool) async throws -> (seconds: Double, worst: Double, busy: Double) {
            (worst, busy, last) = (0, 0, CACurrentMediaTime())
            let start = CACurrentMediaTime()
            for (path, range) in sliders {
                for k in 0..<120 {
                    let phase = abs(Double(k % 60) - 30) / 30 // 1 → 0 → 1, twice
                    if apply { model.items[0][keyPath: path] = range.lowerBound + phase * (range.upperBound - range.lowerBound) }
                    try await Task.sleep(for: .milliseconds(16))
                }
            }
            for name in [nil] + photoEffects.map(Optional.some) + [nil] {
                if apply { model.items[0].filter = name }
                try await Task.sleep(for: .milliseconds(100))
            }
            return (CACurrentMediaTime() - start, worst, busy)
        }
        let idle = try await drag(apply: false), moved = try await drag(apply: true)
        // Then it must settle: the next 2 s must stay responsive too.
        (worst, busy, last) = (0, 0, CACurrentMediaTime())
        try await Task.sleep(for: .seconds(2))
        print(String(format: "EDITOR TIMING drag %.2f s (idle loop %.2f s); main thread busy %.2f s (idle loop %.2f s), worst stall %.0f ms; after: worst %.0f ms",
                     moved.seconds, idle.seconds, moved.busy, idle.busy, moved.worst * 1000, worst * 1000))
        // Measured on the simulator: 87% busy when each tick rendered the look on the main thread, 15% since.
        XCTAssertLessThan(moved.busy, moved.seconds * 0.4, "slider ticks kept the main thread busy")
        XCTAssertLessThan(moved.worst, 0.25, "a slider tick held the main thread")
        XCTAssertLessThan(worst, 0.25, "the main thread was still busy after the drag")
        XCTAssertLessThan(moved.seconds, idle.seconds * 1.5, "slider ticks fell behind")
        XCTAssertNotNil(model.items[0].preview, "the edited look isn't shown")
    }
}
