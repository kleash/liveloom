import AVFoundation
import Photos
import VideoToolbox
import XCTest
@testable import Liveloom

final class ExportTests: XCTestCase {
    private func fixture(_ name: String) throws -> URL {
        guard let url = Bundle(for: Self.self).url(forResource: name, withExtension: "mov", subdirectory: "Fixtures") else {
            throw XCTSkip("Fixture \(name).mov is absent: put Live Photo pairs in Fixtures/ (see Fixtures/README.md) to run this test.")
        }
        return url
    }

    /// A solid-colour test clip showing each colour for its duration, tagged with `transform`. `hlg` makes it 10-bit HEVC HLG.
    /// `look` turns each frame (the colour, frame index) into the picture actually written.
    private func makeVideo(_ segments: [(CIColor, Double)], size: CGSize = CGSize(width: 320, height: 240), fps: Int32 = 30,
                           codec: AVVideoCodecType = .h264, hlg: Bool = false, transform: CGAffineTransform = .identity,
                           look: ((CIImage, Int) -> CIImage)? = nil) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        var settings: [String: Any] = [AVVideoCodecKey: codec, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height]
        if hlg {
            settings[AVVideoCompressionPropertiesKey] = [AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel]
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                                                  AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                                                  AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.transform = transform
        let format = hlg ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: format, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        writer.add(input)
        XCTAssert(writer.startWriting(), "\(writer.error.map { "\($0)" } ?? "")")
        writer.startSession(atSourceTime: .zero)
        let space = CGColorSpace(name: hlg ? CGColorSpace.itur_2100_HLG : CGColorSpace.sRGB)!
        var frame = 0, end = 0.0
        for (color, seconds) in segments {
            end += seconds
            while Double(frame) / Double(fps) < end - 1e-9 {
                while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
                if hlg {
                    CVBufferSetAttachment(buffer!, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020, .shouldPropagate)
                    CVBufferSetAttachment(buffer!, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_2100_HLG, .shouldPropagate)
                    CVBufferSetAttachment(buffer!, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020, .shouldPropagate)
                }
                let base = CIImage(color: color).cropped(to: CGRect(origin: .zero, size: size))
                ciContext.render(look?(base, frame) ?? base, to: buffer!,
                                 bounds: CGRect(origin: .zero, size: size), colorSpace: space)
                XCTAssert(adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: fps)))
                frame += 1
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frame), timescale: fps))
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, "\(writer.error.map { "\($0)" } ?? "")")
        return url
    }

    /// 400x400 still: red top-left, green top-right, blue bottom-left, yellow bottom-right.
    private func quadrants() -> CIImage {
        let q = { (c: CIColor, x: CGFloat, y: CGFloat) in CIImage(color: c).cropped(to: CGRect(x: x, y: y, width: 200, height: 200)) }
        return q(.red, 0, 200).composited(over: q(.green, 200, 200)).composited(over: q(.blue, 0, 0)).composited(over: q(.yellow, 200, 0))
    }

    /// RGBA8 pixels of the video's frame at `seconds` as AVFoundation displays it (track transform applied), top-left origin.
    private func pixels(_ video: URL, at seconds: Double) async throws -> (data: [UInt8], width: Int, height: Int) {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return bitmap(try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

    private func bitmap(_ image: CGImage) -> (data: [UInt8], width: Int, height: Int) {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (data, w, h)
    }

    /// Per-channel RGB values (0...1) of every 4th pixel inside `rect` (pixels, top-left origin), inset to skip edge bleed.
    private func samples(_ p: (data: [UInt8], width: Int, height: Int), _ rect: CGRect) -> [[Double]] {
        let r = rect.insetBy(dx: 10, dy: 10)
        return stride(from: Int(r.minY), to: Int(r.maxY), by: 4).flatMap { y in
            stride(from: Int(r.minX), to: Int(r.maxX), by: 4).map { x in
                let i = (y * p.width + x) * 4
                return [Double(p.data[i]) / 255, Double(p.data[i + 1]) / 255, Double(p.data[i + 2]) / 255]
            }
        }
    }

    private func mean(_ s: [[Double]]) -> [Double] { (0..<3).map { c in s.map { $0[c] }.reduce(0, +) / Double(s.count) } }

    /// Mean colour of each cell of an n×n grid over the whole picture, row by row, each cell inset by a fifth.
    private func grid(_ p: (data: [UInt8], width: Int, height: Int), _ n: Int) -> [[Double]] {
        let w = Double(p.width) / Double(n), h = Double(p.height) / Double(n)
        return (0..<n * n).map { i in mean(samples(p, CGRect(x: Double(i % n) * w, y: Double(i / n) * h, width: w, height: h).insetBy(dx: w / 5, dy: h / 5))) }
    }

    /// Largest per-channel difference.
    private func distance(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.max()! }

    /// `clip` exported alone, one cell on a 1080-wide canvas of its displayed aspect (so nothing is cropped); the video URL.
    private func exportAlone(_ clip: URL) async throws -> URL {
        let item = try await CollageItem(video: clip)
        let canvas = CGSize(width: 1080, height: (540 * item.thumb.size.height / item.thumb.size.width).rounded() * 2)
        return try await exportLivePhoto(items: [item], rects: [CGRect(x: 0, y: 0, width: 1, height: 1)], canvas: canvas).video
    }

    /// Adds noise (0...0.04 linear per channel, about 0...0.22 in sRGB) that moves every frame, standing in for real footage.
    private func movingNoise(_ base: CIImage, _ frame: Int) -> CIImage {
        CIFilter(name: "CIRandomGenerator")!.outputImage!
            .transformed(by: CGAffineTransform(translationX: CGFloat(frame * 37), y: CGFloat(frame * 23)))
            .settingAlphaOne(in: base.extent) // its alpha is random too, and CIColorMatrix would divide by it
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.04, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.04, z: 0, w: 0),
                                                          "inputBVector": CIVector(x: 0, y: 0, z: 0.04, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                                                          "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
            .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: base])
            .cropped(to: base.extent)
    }

    // MARK: Orientation (ground truth: AVAssetImageGenerator with the track transform applied)

    func testClipOrientationMatchesAVFoundation() async throws {
        let w: CGFloat = 320, h: CGFloat = 240
        let picture = quadrants().transformed(by: CGAffineTransform(scaleX: w / 400, y: h / 400))
        let turns: [(String, CGAffineTransform)] = [ // as an iPhone writes them
            ("0°", .identity),
            ("90°", CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)),
            ("180°", CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h)),
            ("270°", CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)),
        ]
        for (name, transform) in turns {
            let clip = try await makeVideo([(.black, 0.5)], size: CGSize(width: w, height: h), transform: transform) { _, _ in picture }
            let truth = grid(try await pixels(clip, at: 0), 2)
            XCTAssertGreaterThan(distance(truth[0], truth[3]), 0.5, "\(name): test clip has no distinct quadrants \(truth)")
            let out = grid(try await pixels(try await exportAlone(clip), at: 0), 2)
            for q in 0..<4 {
                XCTAssertLessThan(distance(out[q], truth[q]), 0.15, "\(name) quadrant \(q): export \(out[q]) vs AVFoundation \(truth[q])")
            }
        }
    }

    func testFixtureLivePhotoOrientationMatchesAVFoundation() async throws {
        for name in ["live1", "live2", "live3"] {
            let clip = try fixture(name)
            let truth = grid(try await pixels(clip, at: 0), 4)
            let out = grid(try await pixels(try await exportAlone(clip), at: 0), 4)
            let matched = zip(out, truth).map(distance).reduce(0, +) / 16
            let turned = zip(out, truth.reversed()).map(distance).reduce(0, +) / 16 // the export upside down, for scale
            print(String(format: "%@ orientation: mean grid difference %.3f (vs %.3f if upside down)", name, matched, turned))
            XCTAssertLessThan(matched, 0.12, "\(name): export doesn't match AVFoundation's orientation")
        }
    }

    func testExportProducesGenuineLivePhoto() async throws {
        let rotated = try await makeVideo([(.green, 1), (.blue, 1.5)], transform: CGAffineTransform(rotationAngle: .pi / 2).translatedBy(x: 0, y: -240))
        let items = [try await CollageItem(video: try fixture("live1")), try await CollageItem(video: try fixture("live2")),
                     try stillItem(quadrants()), try await CollageItem(video: rotated)]
        let layout = Layout.templates(count: 4)[0]
        let canvas = CanvasAspect.story.size
        let out = try await exportLivePhoto(items: items, rects: layout.rects, canvas: canvas)

        // Video: size, duration (the longest span, capped at the 3 s default length), pairing metadata.
        let asset = AVURLAsset(url: out.video)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        let expected = min(3, items.compactMap { $0.video == nil ? nil : $0.trimEnd - $0.trimStart }.max()!)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, expected, accuracy: 0.05)
        let identifier = try await AVMetadataItem.metadataItems(from: try await asset.load(.metadata), filteredByIdentifier: .quickTimeMetadataContentIdentifier)
            .first?.load(.stringValue)
        let id = try XCTUnwrap(identifier, "no content identifier")

        let metaTracks = try await asset.loadTracks(withMediaType: .metadata)
        let metaTrack = try XCTUnwrap(metaTracks.first, "no metadata track")
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: metaTrack, outputSettings: nil)
        let adaptor = AVAssetReaderOutputMetadataAdaptor(assetReaderTrackOutput: output)
        reader.add(output)
        reader.startReading()
        let group = try XCTUnwrap(adaptor.nextTimedMetadataGroup())
        XCTAssertEqual(group.items.first?.identifier?.rawValue, "mdta/com.apple.quicktime.still-image-time")
        XCTAssertEqual(group.timeRange.start.seconds, duration / 2, accuracy: 0.05)

        // Photo: MakerApple 17 matches.
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(out.photo as CFURL, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let maker = props?[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any]
        XCTAssertEqual(maker?["17"] as? String, id)

        // Photos accepts the pair as a Live Photo.
        let loaded = expectation(description: "live photo")
        var live: PHLivePhoto?
        PHLivePhoto.request(withResourceFileURLs: [out.photo, out.video], placeholderImage: nil, targetSize: .zero, contentMode: .aspectFit) { photo, info in
            if let error = info[PHLivePhotoInfoErrorKey] { XCTFail("PHLivePhoto error \(error)") }
            if info[PHLivePhotoInfoCancelledKey] as? Bool == true { XCTFail("PHLivePhoto cancelled") }
            if (info[PHLivePhotoInfoIsDegradedKey] as? Bool) != true, live == nil { live = photo; loaded.fulfill() }
        }
        await fulfillment(of: [loaded], timeout: 60)
        XCTAssertNotNil(live)

        // Every cell has content; every video cell moves between the first and middle frame (a shorter clip loops, so its last frame may repeat its first).
        let first = try await pixels(out.video, at: 0), middle = try await pixels(out.video, at: duration / 2)
        for (k, r) in layout.rects.enumerated() {
            let cell = cellFrame(r, in: canvas, gap: cellGap)
            let brightness = mean(samples(middle, cell)).reduce(0, +) / 3
            XCTAssertGreaterThan(brightness, 0.03, "cell \(k) is black")
            if items[k].video != nil {
                let a = samples(first, cell), b = samples(middle, cell)
                var total = 0.0
                for (p, q) in zip(a, b) { total += (abs(p[0] - q[0]) + abs(p[1] - q[1]) + abs(p[2] - q[2])) / 3 }
                let diff = total / Double(a.count)
                print("cell \(k) brightness \(String(format: "%.3f", brightness)) motion \(String(format: "%.4f", diff))")
                XCTAssertGreaterThan(diff, 0.003, "video cell \(k) doesn't move")
            }
        }

        // Save and read back.
        // Requesting returns at once when the grant exists; the timeout turns a would-be prompt into a failure.
        let granted = expectation(description: "photos access")
        var status = PHAuthorizationStatus.notDetermined
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status = $0; granted.fulfill() }
        await fulfillment(of: [granted], timeout: 10)
        print("photos status preflight addOnly=\(PHPhotoLibrary.authorizationStatus(for: .addOnly).rawValue) readWrite=\(PHPhotoLibrary.authorizationStatus(for: .readWrite).rawValue) requested=\(status.rawValue)")
        guard status == .authorized else {
            return XCTFail("Photos access not granted (status \(status.rawValue)). Run: xcrun simctl privacy <udid> grant photos com.kleash.liveloom")
        }
        let localID = try await saveLivePhoto(photo: out.photo, video: out.video)
        let asset2 = try XCTUnwrap(PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject)
        XCTAssert(asset2.mediaSubtypes.contains(.photoLive), "saved asset is not a Live Photo: \(asset2.mediaSubtypes)")
    }

    func testTrimStartIsHonoured() async throws {
        var video = try await CollageItem(video: try await makeVideo([(.red, 1), (.blue, 1.5)]))
        video.setTrimStart(1.3)
        video.setTrimEnd(2.3)
        let rects = Layout(bandsAreRows: false, bands: [.init(weight: 1, cells: [1]), .init(weight: 1, cells: [1])]).rects
        let out = try await exportLivePhoto(items: [video, try stillItem(quadrants())], rects: rects, canvas: CanvasAspect.square.size)
        let duration = try await AVURLAsset(url: out.video).load(.duration).seconds
        XCTAssertEqual(duration, 1.0, accuracy: 0.05)
        let frame = try await pixels(out.video, at: 0)
        let c = mean(samples(frame, cellFrame(rects[0], in: CanvasAspect.square.size, gap: cellGap)))
        XCTAssert(c[2] > 0.8 && c[0] < 0.2, "first frame should be blue, got \(c)")
    }

    func testCropZoomAndPanIsHonoured() async throws {
        var still = try stillItem(quadrants())
        still.zoom = 2
        still.offset = CGPoint(x: -1, y: -1) // top-left corner
        let rects = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1]), .init(weight: 1, cells: [1])]).rects
        let canvas = CanvasAspect.square.size
        let out = try await exportLivePhoto(items: [still, try stillItem(quadrants())], rects: rects, canvas: canvas)
        let frame = try await pixels(out.video, at: 0)
        let s = samples(frame, cellFrame(rects[0], in: canvas, gap: cellGap))
        XCTAssert(s.allSatisfy { $0[0] > 0.8 && $0[1] < 0.2 && $0[2] < 0.2 }, "cell should be entirely red")
    }

    func testTwelveItemsExport() async throws {
        let colors: [CIColor] = [.red, .green, .blue, .yellow, .cyan, .magenta, .white, .gray, CIColor(red: 1, green: 0.5, blue: 0)]
        var items = try await ["live1", "live2", "live3"].asyncMap { try await CollageItem(video: try self.fixture($0)) }
        items += try colors.map { try stillItem(CIImage(color: $0).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 400))) }
        let out = try await exportLivePhoto(items: items, rects: Layout.templates(count: 12)[0].rects, canvas: CanvasAspect.story.size)
        let tracks = try await AVURLAsset(url: out.video).loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
    }

    // MARK: Editing, swapping, styling, saving as video

    func testCellLookAdjustments() throws {
        var item = try stillItem(quadrants())
        func corners() -> (tl: [Double], tr: [Double], bl: [Double]) {
            let image = cellLook(quadrants(), item)
            let p = bitmap(ciContext.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!)
            return (mean(samples(p, CGRect(x: 0, y: 0, width: 200, height: 200))), mean(samples(p, CGRect(x: 200, y: 0, width: 200, height: 200))),
                    mean(samples(p, CGRect(x: 0, y: 200, width: 200, height: 200))))
        }
        item.saturation = 0
        for c in [corners().tl, corners().tr, corners().bl] {
            XCTAssertEqual(c[0], c[1], accuracy: 0.02)
            XCTAssertEqual(c[1], c[2], accuracy: 0.02)
        }
        item.saturation = 1
        item.quarterTurns = 1 // clockwise: red top-left moves to top-right
        XCTAssert(corners().tr[0] > 0.9 && corners().tr[1] < 0.1, "\(corners().tr)")
        item.quarterTurns = 0
        item.flipped = true // mirrored: red top-right, green top-left
        XCTAssert(corners().tr[0] > 0.9 && corners().tr[1] < 0.1, "\(corners().tr)")
        XCTAssert(corners().tl[1] > 0.9 && corners().tl[0] < 0.1, "\(corners().tl)")
        item.refreshPreview()
        XCTAssertNotNil(item.preview)
    }

    func testFilterChangesExport() async throws {
        let rects = Layout.templates(count: 2)[0].rects, canvas = CanvasAspect.square.size
        var filtered = try stillItem(quadrants())
        filtered.filter = "CIPhotoEffectNoir"
        let plain = try await exportLivePhoto(items: [try stillItem(quadrants()), try stillItem(quadrants())], rects: rects, canvas: canvas)
        let noir = try await exportLivePhoto(items: [filtered, try stillItem(quadrants())], rects: rects, canvas: canvas)
        let a = mean(samples(try await pixels(plain.video, at: 0), cellFrame(rects[0], in: canvas, gap: cellGap)))
        let b = mean(samples(try await pixels(noir.video, at: 0), cellFrame(rects[0], in: canvas, gap: cellGap)))
        XCTAssertGreaterThan(abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2]), 0.1, "\(a) vs \(b)")
        XCTAssertEqual(b[0], b[2], accuracy: 0.03) // noir is grey
    }

    func testSwapCarriesEdits() async throws {
        var red = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 300)))
        red.zoom = 2.5
        var clip = try await CollageItem(video: try await makeVideo([(.red, 1), (.blue, 1.5)]))
        clip.setTrimStart(1.2)
        var items = [clip, red]
        items.swapAt(0, 1)
        XCTAssertEqual(items[0].zoom, 2.5)
        XCTAssertEqual(items[1].trimStart, 1.2, accuracy: 1e-9)
        let rects = Layout.templates(count: 2)[0].rects, canvas = CanvasAspect.square.size
        let out = try await exportLivePhoto(items: items, rects: rects, canvas: canvas)
        let frame = try await pixels(out.video, at: 0)
        let c0 = mean(samples(frame, cellFrame(rects[0], in: canvas, gap: cellGap))), c1 = mean(samples(frame, cellFrame(rects[1], in: canvas, gap: cellGap)))
        XCTAssert(c0[0] > 0.8 && c0[2] < 0.2, "cell 0 should be the red still, got \(c0)")
        XCTAssert(c1[2] > 0.8 && c1[0] < 0.2, "cell 1 should be the clip from its 1.2 s trim (blue), got \(c1)")
    }

    func testStylingFillsGapsAndCorners() async throws {
        var style = CollageStyle()
        style.spacing = 24
        style.cornerRadius = 40
        style.background = CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
        let red = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 300)))
        let rects = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1, 1])]).rects, canvas = CanvasAspect.story.size
        let out = try await exportLivePhoto(items: [red, red], rects: rects, canvas: canvas, style: style)
        let p = try await pixels(out.video, at: 0)
        func pixel(_ x: Int, _ y: Int) -> [Double] { let i = (y * p.width + x) * 4; return [Double(p.data[i]) / 255, Double(p.data[i + 1]) / 255, Double(p.data[i + 2]) / 255] }
        let gap = pixel(540, 960), corner = pixel(6, 6), inside = pixel(270, 960)
        XCTAssert(gap[1] > 0.8 && gap[0] < 0.2, "gap should be background green, got \(gap)")
        XCTAssert(corner[1] > 0.8 && corner[0] < 0.2, "rounded corner should show background, got \(corner)")
        XCTAssert(inside[0] > 0.8 && inside[1] < 0.2, "cell should be red, got \(inside)")
    }

    func testDefaultBackgroundGapIsBlack() async throws {
        var style = CollageStyle()
        style.spacing = 24 // wide enough to sample; the colour stays the default (a greyscale CGColor)
        let red = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 300)))
        let rects = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1, 1])]).rects
        let out = try await exportLivePhoto(items: [red, red], rects: rects, canvas: CanvasAspect.story.size, style: style)
        let gap = mean(samples(try await pixels(out.video, at: 0), CGRect(x: 520, y: 400, width: 40, height: 1100)))
        XCTAssert(gap.allSatisfy { $0 < 0.1 }, "gap should be black, got \(gap)")
    }

    func testSaveAsVideo() async throws {
        let out = try await exportLivePhoto(items: [try stillItem(quadrants()), try await CollageItem(video: try await makeVideo([(.green, 1)]))],
                                            rects: Layout.templates(count: 2)[0].rects, canvas: CanvasAspect.square.size)
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            return XCTFail("Photos access not granted. Run: xcrun simctl privacy <udid> grant photos com.kleash.liveloom")
        }
        let id = try await saveVideo(out.video)
        let asset = try XCTUnwrap(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        XCTAssertEqual(asset.mediaType, .video)
    }

    func testExportReportsStages() async throws {
        let items = [try stillItem(quadrants()), try await CollageItem(video: try await makeVideo([(.green, 1)])),
                     try await CollageItem(video: try await makeVideo([(.red, 1)]))]
        nonisolated(unsafe) var stages: [String] = [], last = 0.0, monotonic = true
        let out = try await exportLivePhoto(items: items, rects: Layout.templates(count: 3)[0].rects, canvas: CanvasAspect.square.size) { p, s in
            monotonic = monotonic && p >= last
            last = p
            if stages.last != s { stages.append(s) }
        }
        XCTAssertEqual(stages, ["Preparing photos", "Preparing clip 1 of 2", "Preparing clip 2 of 2", "Composing frames"])
        XCTAssertTrue(monotonic, "progress went backwards")
        XCTAssertEqual(last, 1, accuracy: 1e-9)
        for url in [out.photo, out.video] { try? FileManager.default.removeItem(at: url) }
    }

    /// The moving preview's proxy: upright (orientation baked in, identity transform), at most 480 px, same pictures and timing.
    func testProxyIsSmallUprightAndMatchesTheClip() async throws {
        let w: CGFloat = 1280, h: CGFloat = 720
        let picture = quadrants().transformed(by: CGAffineTransform(scaleX: w / 400, y: h / 400))
        for (name, transform) in [("0°", CGAffineTransform.identity), ("90°", CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0))] {
            let clip = try await makeVideo([(.black, 1.5)], size: CGSize(width: w, height: h), transform: transform) { _, _ in picture }
            let proxy = try await makeProxy(clip)
            defer { try? FileManager.default.removeItem(at: proxy) }
            let tracks = try await AVURLAsset(url: proxy).loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let (size, t) = try await track.load(.naturalSize, .preferredTransform)
            XCTAssertEqual(t, .identity, name)
            XCTAssertEqual(size, name == "0°" ? CGSize(width: 480, height: 270) : CGSize(width: 270, height: 480), name)
            let clipDuration = try await AVURLAsset(url: clip).load(.duration).seconds
            let proxyDuration = try await AVURLAsset(url: proxy).load(.duration).seconds
            XCTAssertEqual(proxyDuration, clipDuration, accuracy: 0.05, name)
            let truth = grid(try await pixels(clip, at: 0.5), 2), out = grid(try await pixels(proxy, at: 0.5), 2)
            for q in 0..<4 { XCTAssertLessThan(distance(out[q], truth[q]), 0.15, "\(name) quadrant \(q): proxy \(out[q]) vs clip \(truth[q])") }
        }
    }

    /// Light pixels (a white caption on black) in the top, middle and bottom thirds of the canvas.
    private func lightThirds(_ p: (data: [UInt8], width: Int, height: Int)) -> [Int] {
        (0..<3).map { t in
            samples(p, CGRect(x: 0, y: CGFloat(p.height * t / 3), width: CGFloat(p.width), height: CGFloat(p.height / 3)))
                .filter { $0.allSatisfy { $0 > 0.85 } }.count
        }
    }

    func testCaptionIsBurnedIntoEveryExportAtItsPosition() async throws {
        let black = try stillItem(CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400)))
        let canvas = CanvasAspect.square.size, rects = [CGRect(x: 0, y: 0, width: 1, height: 1)]
        var firstLightRow = 0, lastLightRow = 0
        func photo(_ caption: Caption?) async throws -> [Int] {
            var item = black
            if let caption { item.caption = caption }
            let url = try await exportPhoto(items: [item], rects: rects, canvas: canvas)
            defer { try? FileManager.default.removeItem(at: url) }
            let image = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            let p = bitmap(image)
            let light = (0..<p.height).filter { y in stride(from: 0, to: p.width, by: 2).contains { x in p.data[(y * p.width + x) * 4] > 216 } }
            (firstLightRow, lastLightRow) = (light.first ?? 0, light.last ?? 0)
            return lightThirds(p)
        }
        let none = try await photo(nil)
        XCTAssertEqual(none, [0, 0, 0], "no caption, no light pixels")
        let bottom = try await photo(Caption(text: "Hello world", position: .bottom))
        XCTAssert(bottom[2] > 50 && bottom[0] == 0 && bottom[1] == 0, "bottom caption: \(bottom)")
        let top = try await photo(Caption(text: "Hello world", position: .top))
        XCTAssert(top[0] > 50 && top[1] == 0 && top[2] == 0, "top caption: \(top)")
        // Padding is 6% of the cell's shorter side (65 px here), and the text starts below it.
        XCTAssertGreaterThanOrEqual(firstLightRow, 65, "top caption touches the cell edge")
        _ = try await photo(Caption(text: "Hello world", position: .bottom))
        XCTAssertLessThanOrEqual(lastLightRow, 1080 - 65, "bottom caption touches the cell edge")
        let large = try await photo(Caption(text: "Hi", position: .bottom, size: .large)), small = try await photo(Caption(text: "Hi", position: .bottom, size: .small))
        XCTAssertGreaterThan(large[2], small[2], "size L should cover more than S")
        // A long caption wraps to at most 2 lines and stays inside the cell.
        let long = try await photo(Caption(text: String(repeating: "wrapping words ", count: 20), position: .middle))
        XCTAssert(long[1] > 0 && long[0] == 0 && long[2] == 0, "long middle caption: \(long)")

        var item = black
        item.caption = Caption(text: "Hello world", position: .bottom, look: .dark)
        let live = try await exportLivePhoto(items: [item], rects: rects, canvas: canvas)
        defer { for url in [live.photo, live.video] { try? FileManager.default.removeItem(at: url) } }
        let frame = lightThirds(try await pixels(live.video, at: 1))
        XCTAssert(frame[2] > 50 && frame[0] == 0 && frame[1] == 0, "Live Photo video frame: \(frame)")
    }

    func testCaptionsSurviveDraftsAndOldDraftsStillOpen() async throws {
        var items = try await draftItems()
        items[0].caption = Caption(text: "Beach day", position: .top, size: .large, look: .light)
        let layout = Layout(bandsAreRows: false, bands: [.init(weight: 1, cells: [1]), .init(weight: 1, cells: [1])])
        let id = try saveDraft(items: items, layout: layout, aspect: .square, style: CollageStyle(), quality: .hd, length: 3)
        defer { deleteDraft(id) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        let opened = try await openDraft(draft)
        defer { removeFiles(opened) }
        XCTAssertEqual(opened[0].caption, items[0].caption)
        XCTAssertEqual(opened[1].caption, Caption())

        // A draft saved before captions existed has no "caption" key on its items.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(draft)) as? [String: Any])
        json["items"] = (json["items"] as? [[String: Any]])?.map { var item = $0; item["caption"] = nil; return item }
        let oldData = try JSONSerialization.data(withJSONObject: json)
        XCTAssertFalse(String(decoding: oldData, as: UTF8.self).contains("caption"))
        let old = try JSONDecoder().decode(Draft.self, from: oldData)
        let reopened = try await openDraft(old)
        defer { removeFiles(reopened) }
        XCTAssertEqual(reopened.count, 2)
        XCTAssertEqual(reopened[0].caption, Caption())
    }

    func testSaveAsPhotoIsTheKeyFrameAsAPlainStill() async throws {
        // A 2 s clip, red then blue: the key frame (the middle, 1.0 s) is blue, as in the Live Photo's key photo.
        let clip = try await CollageItem(video: try await makeVideo([(.red, 1), (.blue, 1)]))
        let items = [clip, try stillItem(quadrants())], rects = Layout.templates(count: 2)[0].rects
        let canvas = ExportQuality.uhd.canvas(.square)
        let photo = try await exportPhoto(items: items, rects: rects, canvas: canvas)
        let live = try await exportLivePhoto(items: items, rects: rects, canvas: canvas)
        defer { for url in [photo, live.photo, live.video] { try? FileManager.default.removeItem(at: url) } }
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(photo as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 2160)
        XCTAssertEqual(props[kCGImagePropertyPixelHeight] as? Int, 2160)
        XCTAssertNil(props[kCGImagePropertyMakerAppleDictionary], "a plain still must not carry the Live Photo identifier")
        let still = bitmap(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        let key = bitmap(try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(live.photo as CFURL, nil)), 0, nil)))
        let cell = cellFrame(rects[0], in: canvas, gap: CollageStyle().gap(canvas.width)).insetBy(dx: 40, dy: 40)
        let a = mean(samples(still, cell))
        XCTAssert(a[2] > 0.7 && a[0] < 0.3, "key frame should be blue, got \(a)")
        XCTAssertLessThan(distance(a, mean(samples(key, cell))), 0.05, "photo differs from the Live Photo's key photo")

        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            return XCTFail("Photos access not granted. Run: xcrun simctl privacy <udid> grant photos com.kleash.liveloom")
        }
        let id = try await savePhoto(photo)
        let asset = try XCTUnwrap(PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject)
        XCTAssertEqual(asset.mediaType, .image)
        XCTAssertFalse(asset.mediaSubtypes.contains(.photoLive))
        XCTAssertEqual(asset.pixelWidth, 2160)
        XCTAssertEqual(asset.pixelHeight, 2160)
    }

    // MARK: One by one

    func testStartDelaysAreAWaveDoneByTheCoverFrame() {
        XCTAssertEqual((0..<3).map { startDelay($0, count: 3, keyIndex: 45) }, [0, 6, 12], "0.2 s apart")
        let twelve = (0..<12).map { startDelay($0, count: 12, keyIndex: 45) }
        XCTAssertEqual(twelve.first, 0)
        XCTAssertEqual(twelve, twelve.sorted())
        XCTAssertLessThanOrEqual(twelve.last!, 36, "the wave takes at most 1.2 s, even for 12")
        XCTAssertGreaterThan(twelve.last!, 30, "the wave spreads over about 1.2 s")
        XCTAssertLessThanOrEqual(startDelay(5, count: 6, keyIndex: 15), 15, "a short collage's wave is done by its cover frame")
        XCTAssertEqual(startDelay(0, count: 1, keyIndex: 45), 0)
    }

    /// One by one: before its delay a cell shows its clip's first frame, after it the clip as Together plays it, `delay`
    /// frames later; the cover (key photo and the photo export) shows every cell alive.
    func testOneByOneHoldsEachCellsFirstFrameUntilItsTurn() async throws {
        // A 2 s clip whose colour changes every 0.1 s (3 frames), in three cells side by side.
        let colors: [(CIColor, Double)] = (0..<20).map { (j: Int) -> (CIColor, Double) in
            let r = CGFloat(j % 3) / 2, g = CGFloat(j / 3 % 3) / 2, b = CGFloat(j / 9 % 3) / 2
            return (CIColor(red: r, green: g, blue: b), 0.1)
        }
        let clip = try await makeVideo(colors)
        let items = try await [clip, clip, clip].asyncMap { try await CollageItem(video: $0) }
        let rects = Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1, 1, 1])]).rects, canvas = CanvasAspect.square.size
        var wave = CollageStyle()
        wave.start = .oneByOne
        let together = try await exportLivePhoto(items: items, rects: rects, canvas: canvas)
        let oneByOne = try await exportLivePhoto(items: items, rects: rects, canvas: canvas, style: wave)
        let photo = try await exportPhoto(items: items, rects: rects, canvas: canvas, style: wave)
        defer { for url in [together.photo, together.video, oneByOne.photo, oneByOne.video, photo, clip] { try? FileManager.default.removeItem(at: url) } }
        let frames = 60, key = frames / 2
        let delays = (0..<3).map { startDelay($0, count: 3, keyIndex: key) }
        XCTAssertEqual(delays, [0, 6, 12])
        let cells = rects.map { cellFrame($0, in: canvas, gap: cellGap) }
        func colour(_ video: URL, _ frame: Int, _ k: Int) async throws -> [Double] { mean(samples(try await pixels(video, at: Double(frame) / 30), cells[k])) }
        for i in [0, 4, 7, 11, 13, 25, 50] {
            for k in 0..<3 {
                let expected = try await colour(together.video, i < delays[k] ? 0 : i - delays[k], k)
                let got = try await colour(oneByOne.video, i, k)
                XCTAssertLessThan(distance(got, expected), 0.08, "frame \(i) cell \(k): \(got), expected \(expected)")
            }
        }
        let first = try await colour(together.video, 0, 2)
        let late = try await colour(oneByOne.video, 11, 2)
        XCTAssertLessThan(distance(late, first), 0.08, "the last cell starts late")
        // The cover: every cell alive, in the key photo and the photo export alike.
        let cover = bitmap(try XCTUnwrap(CGImageSourceCreateWithURL(oneByOne.photo as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }))
        let still = bitmap(try XCTUnwrap(CGImageSourceCreateWithURL(photo as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }))
        for k in 0..<3 {
            let alive = try await colour(together.video, key - delays[k], k), c = mean(samples(cover, cells[k]))
            XCTAssertLessThan(distance(c, alive), 0.08, "cover cell \(k) isn't at its own frame \(key - delays[k])")
            let start = try await colour(together.video, 0, k)
            XCTAssertGreaterThan(distance(c, start), 0.3, "cover cell \(k) still shows its first frame")
            XCTAssertLessThan(distance(mean(samples(still, cells[k])), c), 0.06, "the photo export differs from the cover")
        }
    }

    /// The Recap's reveal with 12 moving clips, One by one: at frame 24 the first months play while the last still hold
    /// their first frame, and the cover has every month alive. Leaves a strip of frames 0, 6, 12, 18, 24 and 36 in
    /// /tmp/liveloom-shots/recap for judging the wave by eye.
    func testRevealOneByOneWave() async throws {
        let colors: [(CIColor, Double)] = (0..<12).map { (j: Int) -> (CIColor, Double) in
            let c = UIColor(hue: CGFloat(j) / 12, saturation: 0.7, brightness: 0.9, alpha: 1)
            return (CIColor(color: c), 0.25)
        }
        let clip = try await makeVideo(colors, look: movingNoise)
        defer { try? FileManager.default.removeItem(at: clip) }
        let items = try await Array(repeating: clip, count: 12).asyncMap { try await CollageItem(video: $0) }
        var s = Recap.apply(.reveal, to: DesignState(items: items, layout: Recap.grid, free: nil, style: CollageStyle(), overlays: []), aspect: .story, year: 2026).state
        XCTAssertEqual(s.style.start, .oneByOne)
        s.style.motion = nil // the clips' own timing, without the cells popping in
        let canvas = CanvasAspect.story.size
        let out = try await exportLivePhoto(items: s.items, layout: .grid(Recap.grid.rects), canvas: canvas, style: s.style, overlays: s.overlays)
        defer { for url in [out.photo, out.video] { try? FileManager.default.removeItem(at: url) } }
        let cells = placedCells(.grid(Recap.grid.rects), in: canvas, style: s.style).map { $0.photo.insetBy(dx: $0.photo.width * 0.3, dy: $0.photo.height * 0.3) }
        let first = try await pixels(out.video, at: 0), at24 = try await pixels(out.video, at: 24.0 / 30)
        XCTAssertGreaterThan(distance(mean(samples(at24, cells[0])), mean(samples(first, cells[0]))), 0.1, "January isn't playing by frame 24")
        XCTAssertLessThan(distance(mean(samples(at24, cells[11])), mean(samples(first, cells[11]))), 0.05, "December started before its turn")
        let cover = bitmap(try XCTUnwrap(CGImageSourceCreateWithURL(out.photo as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }))
        for k in 0..<12 { XCTAssertGreaterThan(distance(mean(samples(cover, cells[k])), mean(samples(first, cells[k]))), 0.1, "month \(k + 1) still on the cover") }

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: out.video))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frames = [0, 6, 12, 18, 24, 36], w = 270, h = 480, pad = 8
        let ctx = CGContext(data: nil, width: frames.count * (w + pad) - pad, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: h))
        for (n, f) in frames.enumerated() {
            let image = try await generator.image(at: CMTime(value: CMTimeValue(f), timescale: 30)).image
            ctx.draw(image, in: CGRect(x: n * (w + pad), y: 0, width: w, height: h))
        }
        let dir = URL(fileURLWithPath: "/tmp/liveloom-shots/recap")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(dir.appendingPathComponent("one-by-one-frames-0-6-12-18-24-36.jpg") as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    func testDraftKeepsTheStartAndOldDraftsStartTogether() async throws {
        let items = [try stillItem(quadrants()), try stillItem(quadrants())]
        defer { removeFiles(items) }
        var style = CollageStyle()
        style.start = .oneByOne
        let id = try saveDraft(items: items, layout: Layout.templates(count: 2)[0], aspect: .square, style: style, quality: .hd, length: 3)
        defer { deleteDraft(id) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        XCTAssertEqual(draft.style.start, .oneByOne)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(draft)) as? [String: Any])
        json["start"] = nil // a draft saved before One by one
        XCTAssertEqual(try JSONDecoder().decode(Draft.self, from: try JSONSerialization.data(withJSONObject: json)).style.start, .together)
    }

    // MARK: Quality and length

    func test4KExportIsHEVCLivePhoto() async throws {
        let rects = Layout.templates(count: 2)[0].rects, canvas = ExportQuality.uhd.canvas(.story)
        XCTAssertEqual(canvas, CGSize(width: 2160, height: 3840))
        let clip = try await CollageItem(video: try await makeVideo([(.green, 1), (.blue, 1)]))
        let out = try await exportLivePhoto(items: [clip, try stillItem(quadrants())], rects: rects, canvas: canvas)
        let track = try await AVURLAsset(url: out.video).loadTracks(withMediaType: .video)[0]
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, canvas)
        let format = try await track.load(.formatDescriptions)[0]
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(format), kCMVideoCodecType_HEVC, "4K should be HEVC (hvc1)")
        let props = CGImageSourceCreateWithURL(out.photo as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any]
        XCTAssertEqual(props?[kCGImagePropertyPixelWidth] as? Int, 2160)
        XCTAssertEqual(props?[kCGImagePropertyPixelHeight] as? Int, 3840)
        let c = mean(samples(try await pixels(out.video, at: 0), cellFrame(rects[0], in: canvas, gap: CollageStyle().gap(canvas.width))))
        XCTAssert(c[1] > 0.8 && c[2] < 0.2, "clip cell should start green, got \(c)") // the H.264 test clip's green carries some red

        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            return XCTFail("Photos access not granted. Run: xcrun simctl privacy <udid> grant photos com.kleash.liveloom")
        }
        let localID = try await saveLivePhoto(photo: out.photo, video: out.video)
        let asset = try XCTUnwrap(PHAsset.fetchAssets(withLocalIdentifiers: [localID], options: nil).firstObject)
        XCTAssert(asset.mediaSubtypes.contains(.photoLive), "4K asset is not a Live Photo: \(asset.mediaSubtypes)")
        XCTAssertEqual(asset.pixelWidth, 2160)
    }

    func testHDExportStaysH264() async throws {
        let out = try await exportLivePhoto(items: [try stillItem(quadrants()), try stillItem(quadrants())],
                                            rects: Layout.templates(count: 2)[0].rects, canvas: ExportQuality.hd.canvas(.story))
        let track = try await AVURLAsset(url: out.video).loadTracks(withMediaType: .video)[0]
        let format = try await track.load(.formatDescriptions)[0]
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(format), kCMVideoCodecType_H264)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
    }

    func testLongCollageLoopsShorterClip() async throws {
        let long = try await CollageItem(video: try await makeVideo([(.green, 6)]), length: 10)
        let short = try await CollageItem(video: try await makeVideo([(.red, 1), (.blue, 1)]), length: 10)
        XCTAssertEqual(long.trimEnd, 6, accuracy: 0.05) // default span: the first min(length, clip) seconds
        XCTAssertEqual(short.trimEnd, 2, accuracy: 0.05)
        let five = try await CollageItem(video: try await makeVideo([(.green, 6)]), length: 5)
        XCTAssertEqual(five.trimEnd, 5, accuracy: 1e-9)
        let rects = Layout.templates(count: 2)[0].rects, canvas = CanvasAspect.square.size
        let out = try await exportLivePhoto(items: [long, short], rects: rects, canvas: canvas, length: 10)
        let duration = try await AVURLAsset(url: out.video).load(.duration).seconds
        XCTAssertEqual(duration, 6, accuracy: 0.05) // min(length 10, longest span 6)
        func color(_ k: Int, _ t: Double) async throws -> [Double] {
            mean(samples(try await pixels(out.video, at: t), cellFrame(rects[k], in: canvas, gap: cellGap)))
        }
        let at05 = try await color(1, 0.5), at15 = try await color(1, 1.5), at25 = try await color(1, 2.5), at55 = try await color(1, 5.5)
        print("2 s clip in a 6 s collage: 0.5 s \(at05), 1.5 s \(at15), 2.5 s \(at25), 5.5 s \(at55)")
        XCTAssert(at05[0] > 0.8 && at05[2] < 0.2, "0.5 s should be red, got \(at05)")
        XCTAssertGreaterThan(distance(at05, at15), 0.5, "the short clip should change colour")
        XCTAssertLessThan(distance(at25, at05), 0.1, "2.5 s should loop back to the 0.5 s colour")
        XCTAssertLessThan(distance(at55, at15), 0.1, "5.5 s should be the 1.5 s colour, third loop")
        let longAt55 = try await color(0, 5.5)
        XCTAssert(longAt55[1] > 0.8 && longAt55[2] < 0.2, "the 6 s clip should still play at 5.5 s, got \(longAt55)")
        // The same items at the default 3 s length stop at 3 s.
        let short3 = try await exportLivePhoto(items: [long, short], rects: rects, canvas: canvas)
        let duration3 = try await AVURLAsset(url: short3.video).load(.duration).seconds
        XCTAssertEqual(duration3, 3, accuracy: 0.05)
    }

    // MARK: Drafts

    private func draftItems() async throws -> [CollageItem] {
        var still = try stillItem(quadrants())
        still.zoom = 2; still.offset = CGPoint(x: -0.5, y: 0.25); still.filter = "CIPhotoEffectMono"
        still.brightness = 0.1; still.contrast = 1.2; still.saturation = 0.5; still.quarterTurns = 1; still.flipped = true
        still.refreshPreview()
        var clip = try await CollageItem(video: try await makeVideo([(.red, 1), (.blue, 2)]), length: 10)
        clip.isLivePhoto = true
        clip.setTrimStart(1.0, maxSpan: 10)
        clip.setTrimEnd(2.5, maxSpan: 10)
        return [still, clip]
    }

    func testDraftRoundTripAndUpdateInPlace() async throws {
        let items = try await draftItems()
        let layout = Layout(bandsAreRows: false, bands: [.init(weight: 2, cells: [1]), .init(weight: 1, cells: [1])])
        var style = CollageStyle()
        style.spacing = 10; style.cornerRadius = 12; style.background = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let id = try saveDraft(items: items, layout: layout, aspect: .portrait, style: style, quality: .uhd, length: 10)
        defer { deleteDraft(id) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        XCTAssertFalse(draft.items.contains { $0.file.contains("/") }, "file names must be relative")
        XCTAssertTrue(FileManager.default.fileExists(atPath: draft.folder.appendingPathComponent("thumb.jpg").path))
        XCTAssertEqual(draft.layout, layout); XCTAssertEqual(draft.aspect, .portrait)
        XCTAssertEqual(draft.quality, .uhd); XCTAssertEqual(draft.length, 10)
        XCTAssertEqual(draft.style.spacing, 10); XCTAssertEqual(draft.style.cornerRadius, 12)
        XCTAssertEqual(draft.style.background.components?.map { Double($0) } ?? [], [1, 0, 0, 1])

        let opened = try await openDraft(draft)
        defer { removeFiles(opened) }
        XCTAssertEqual(opened.count, 2)
        let (s, c) = (opened[0], opened[1])
        XCTAssertNotNil(s.still); XCTAssertNil(s.video)
        XCTAssertEqual(s.stillSize, items[0].stillSize)
        XCTAssertEqual(s.zoom, 2); XCTAssertEqual(s.offset, CGPoint(x: -0.5, y: 0.25)); XCTAssertEqual(s.filter, "CIPhotoEffectMono")
        XCTAssertEqual(s.brightness, 0.1); XCTAssertEqual(s.contrast, 1.2); XCTAssertEqual(s.saturation, 0.5)
        XCTAssertEqual(s.quarterTurns, 1); XCTAssertTrue(s.flipped); XCTAssertNotNil(s.preview)
        XCTAssertNotNil(c.video); XCTAssertTrue(c.isLivePhoto)
        XCTAssertEqual(c.trimStart, 1.0, accuracy: 1e-9); XCTAssertEqual(c.trimEnd, 2.5, accuracy: 1e-9)
        XCTAssertEqual(c.duration, items[1].duration, accuracy: 1e-6)
        XCTAssertFalse(opened.contains { $0.video?.path.hasPrefix(draftsFolder.path) == true || $0.still?.path.hasPrefix(draftsFolder.path) == true },
                       "an opened draft works on temporary copies")

        // Saving again (as the app does after opening it) updates the same draft and drops its old media.
        var edited = opened
        edited[0].zoom = 3
        XCTAssertEqual(try saveDraft(id: id, items: edited, layout: layout, aspect: .square, style: style, quality: .hd, length: 5), id)
        XCTAssertEqual(loadDrafts().filter { $0.id == id }.count, 1)
        let updated = try XCTUnwrap(loadDrafts().first { $0.id == id })
        XCTAssertEqual(updated.items[0].zoom, 3); XCTAssertEqual(updated.aspect, .square); XCTAssertEqual(updated.quality, .hd); XCTAssertEqual(updated.length, 5)
        let files = try FileManager.default.contentsOfDirectory(atPath: draft.folder.path)
        XCTAssertEqual(Set(files), Set(updated.items.map(\.file) + ["draft.json", "thumb.jpg"]))
    }

    func testDraftDeleteAndTempCleanup() async throws {
        let items = try await draftItems()
        let id = try saveDraft(items: items, layout: Layout.templates(count: 2)[0], aspect: .story, style: CollageStyle(), quality: .hd, length: 3)
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        let media = draft.items.map { draft.folder.appendingPathComponent($0.file).path }
        // The collage's temp cleanup (re-pick, open another draft) runs on both the originals and an opened copy.
        removeFiles(items)
        removeFiles(try await openDraft(draft))
        XCTAssert(media.allSatisfy { FileManager.default.fileExists(atPath: $0) }, "temp cleanup deleted draft media")
        let reopened = try await openDraft(draft)
        removeFiles(reopened)
        deleteDraft(id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: draft.folder.path))
        XCTAssertNil(loadDrafts().first { $0.id == id })
    }

    func testDraftWithMissingMediaReportsError() async throws {
        let id = try saveDraft(items: try await draftItems(), layout: Layout.templates(count: 2)[0], aspect: .story, style: CollageStyle(), quality: .hd, length: 3)
        defer { deleteDraft(id) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        try FileManager.default.removeItem(at: draft.folder.appendingPathComponent(draft.items[1].file))
        do {
            _ = try await openDraft(draft)
            XCTFail("opening a draft with missing media should fail")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Item 2's media is missing from this draft.")
        }
        // Unreadable media (garbage in place of the image) is reported too.
        try Data("not an image".utf8).write(to: draft.folder.appendingPathComponent(draft.items[0].file))
        try FileManager.default.copyItem(at: draft.folder.appendingPathComponent(draft.items[0].file), to: draft.folder.appendingPathComponent(draft.items[1].file))
        do {
            _ = try await openDraft(draft)
            XCTFail("opening a draft with unreadable media should fail")
        } catch {
            XCTAssert(error.localizedDescription.hasPrefix("Item 1 of this draft couldn't be read"), error.localizedDescription)
        }
    }

    // MARK: Large inputs

    private let memoryBoundMB = 700.0
    // Measured 1131 MB (4K 3 s) and 1132 MB (4K 10 s) for 12 cells against 511 MB at HD: the 4K compose/encode phase
    // (4x the pixels per frame) sets the peak, not the length. About 15% headroom over that.
    private let memoryBound4KMB = 1300.0

    func testTwelve4KClipsStayWithinMemory() async throws { try await twelve4KClips(zoom: 1) }

    func testTwelve4KClipsAtZoom4StayWithinMemory() async throws { try await twelve4KClips(zoom: 4) }

    /// Twelve cells of one 4K clip (moving noise over red, then blue) at `zoom`, against memoryBoundMB.
    private func twelve4KClips(zoom: CGFloat) async throws {
        let width4K = CGSize(width: 3840, height: 2160)
        let probe = try AVAssetWriter(outputURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov"), fileType: .mov)
        let codec: AVVideoCodecType = probe.canApply(outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: 3840, AVVideoHeightKey: 2160], forMediaType: .video) ? .hevc : .h264
        print("4K test clip codec: \(codec.rawValue)")
        let clip = try await makeVideo([(.red, 0.5), (.blue, 0.5)], size: width4K, codec: codec, look: movingNoise)
        var item = try await CollageItem(video: clip)
        item.zoom = zoom
        let items = Array(repeating: item, count: 12)
        let rects = Layout.templates(count: 12)[0].rects
        let run = try await peakFootprint { try await exportLivePhoto(items: items, rects: rects, canvas: CanvasAspect.story.size) }
        print(String(format: "12x4K export at zoom %.0f: peak footprint %.0f MB (baseline %.0f MB), %.1f s", zoom, run.peakMB, run.baselineMB, run.seconds))
        XCTAssertLessThan(run.peakMB, memoryBoundMB)
        let duration = try await AVURLAsset(url: run.result.video).load(.duration).seconds
        XCTAssertEqual(duration, 1.0, accuracy: 0.05)
        let frame = try await pixels(run.result.video, at: 0)
        for (k, r) in rects.enumerated() {
            let c = mean(samples(frame, cellFrame(r, in: CanvasAspect.story.size, gap: cellGap)))
            XCTAssert(c[0] > 0.7 && c[2] < 0.3, "cell \(k) should be red, got \(c)")
        }
    }

    /// Twelve cells of one 10 s 4K clip at HD 3 s, 4K 3 s and 4K 10 s: peak memory, time and temporary disk.
    func testLong4KCollageMemoryIsBounded() async throws {
        let probe = try AVAssetWriter(outputURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov"), fileType: .mov)
        let codec: AVVideoCodecType = probe.canApply(outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: 3840, AVVideoHeightKey: 2160], forMediaType: .video) ? .hevc : .h264
        let clip = try await makeVideo([(.red, 5), (.blue, 5)], size: CGSize(width: 3840, height: 2160), codec: codec, look: movingNoise)
        let rects = Layout.templates(count: 12)[0].rects
        // Only folders this test's exports create count; anything already there belongs to someone else.
        let tmp = FileManager.default.temporaryDirectory
        func frameDirs() -> Set<URL> {
            Set(((try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasSuffix("-frames") })
        }
        let preexisting = frameDirs()
        func framesDiskMB() -> Double {
            frameDirs().subtracting(preexisting).flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.fileSizeKey])) ?? [] }
                .reduce(0) { $0 + Double((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) } / 1_048_576
        }
        var peaks: [Double] = []
        for (name, quality, length) in [("HD 3 s", ExportQuality.hd, 3.0), ("4K 3 s", .uhd, 3), ("4K 10 s", .uhd, 10)] {
            let items = Array(repeating: try await CollageItem(video: clip, length: length), count: 12)
            let canvas = quality.canvas(.story)
            let start = Date()
            nonisolated(unsafe) var phase1: Double?, diskMB = 0.0, lastProgress = 0.0, monotonic = true
            let run = try await peakFootprint {
                try await exportLivePhoto(items: items, rects: rects, canvas: canvas, length: length) { p, _ in
                    monotonic = monotonic && p >= lastProgress
                    lastProgress = p
                    if p > 0.5, phase1 == nil { phase1 = Date().timeIntervalSince(start); diskMB = framesDiskMB() }
                }
            }
            peaks.append(run.peakMB)
            print(String(format: "MEMORY %@ 12x4K clip: peak footprint %.0f MB (baseline %.0f MB), %.1f s (phase 1 %.1f s), intermediates %.0f MB on disk",
                         name, run.peakMB, run.baselineMB, run.seconds, phase1 ?? -1, diskMB))
            XCTAssertTrue(monotonic, "\(name): progress went backwards")
            XCTAssertEqual(lastProgress, 1, accuracy: 1e-9)
            XCTAssertEqual(framesDiskMB(), 0, "\(name): intermediates left behind")
            let duration = try await AVURLAsset(url: run.result.video).load(.duration).seconds
            XCTAssertEqual(duration, length, accuracy: 0.05)
            let first = try await pixels(run.result.video, at: 0), last = try await pixels(run.result.video, at: length - 0.5)
            let cell = cellFrame(rects[11], in: canvas, gap: CollageStyle().gap(canvas.width))
            let a = mean(samples(first, cell)), b = mean(samples(last, cell))
            XCTAssert(a[0] > 0.7 && a[2] < 0.3, "\(name): first frame should be red, got \(a)")
            if length > 5 { XCTAssert(b[2] > 0.7 && b[0] < 0.3, "\(name): last second should be blue, got \(b)") }
            for url in [run.result.photo, run.result.video] { try? FileManager.default.removeItem(at: url) }
        }
        XCTAssertLessThan(peaks[2], memoryBound4KMB)
        XCTAssertLessThan(peaks[2], peaks[1] + 50, "4K memory grows with collage length")
    }

    /// Intermediates left by an export that was killed mid-way are swept by the next export.
    func testStaleExportFramesAreRemovedByTheNextExport() async throws {
        let stale = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-frames")
        let staleReel = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-reel") // a killed Recap Reel's
        for dir in [stale, staleReel] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(count: 1000).write(to: dir.appendingPathComponent("0-0.jpg"))
        }
        let rects = Layout.templates(count: 2)[0].rects
        let photo = try await exportPhoto(items: [try stillItem(quadrants()), try stillItem(quadrants())], rects: rects, canvas: CanvasAspect.square.size)
        defer { try? FileManager.default.removeItem(at: photo) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path), "stale intermediates were not removed")
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleReel.path), "a stale Recap Reel's frames were not removed")
    }

    func testTwelve48MPStillsStayWithinMemory() async throws {
        let big = quadrants().transformed(by: CGAffineTransform(scaleX: 8064 / 400, y: 6048 / 400))
        let item = try stillItem(big)
        XCTAssertEqual(item.stillSize, CGSize(width: 8064, height: 6048))
        let items = Array(repeating: item, count: 12)
        let rects = Layout.templates(count: 12)[0].rects
        let run = try await peakFootprint { try await exportLivePhoto(items: items, rects: rects, canvas: CanvasAspect.story.size) }
        print(String(format: "12x48MP export: peak footprint %.0f MB (baseline %.0f MB), %.1f s", run.peakMB, run.baselineMB, run.seconds))
        XCTAssertLessThan(run.peakMB, memoryBoundMB)
        // Cells are taller than the 4:3 image, so each shows a centre strip: the left half red/blue, right half green/yellow.
        let frame = try await pixels(run.result.video, at: 0)
        let cell = cellFrame(rects[0], in: CanvasAspect.story.size, gap: cellGap)
        let topLeft = mean(samples(frame, CGRect(x: cell.minX, y: cell.minY, width: cell.width / 2 - 20, height: cell.height / 2 - 20)))
        XCTAssert(topLeft[0] > 0.8 && topLeft[1] < 0.2 && topLeft[2] < 0.2, "cell 0 top-left should be red, got \(topLeft)")
    }

    func testSixtyFPSSourceGivesThirtyFPSOutput() async throws {
        let clip = try await makeVideo([(.green, 0.75), (.blue, 0.75)], fps: 60)
        let item = try await CollageItem(video: clip)
        let rects = Layout.templates(count: 2)[0].rects
        let out = try await exportLivePhoto(items: [item, try stillItem(quadrants())], rects: rects, canvas: CanvasAspect.square.size)
        let asset = AVURLAsset(url: out.video)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 1.5, accuracy: 0.02)
        let track = try await asset.loadTracks(withMediaType: .video)[0]
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        reader.startReading()
        var count = 0
        while let sample = output.copyNextSampleBuffer() { count += CMSampleBufferGetNumSamples(sample) } // skips marker buffers
        XCTAssertEqual(count, 45)
    }

    func testHLGClipIsToneMappedNotWashedOut() async throws {
        let grey = CIColor(red: 0.5, green: 0.5, blue: 0.5, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!
        let clip = try await makeVideo([(grey, 1)], size: CGSize(width: 640, height: 360), codec: .hevc, hlg: true)
        let track = try await AVURLAsset(url: clip).loadTracks(withMediaType: .video)[0]
        let format = try await track.load(.formatDescriptions)[0]
        XCTAssertEqual(CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String,
                       kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String, "test clip isn't tagged HLG")
        let rects = Layout.templates(count: 2)[0].rects
        let out = try await exportLivePhoto(items: [try await CollageItem(video: clip), try stillItem(quadrants())], rects: rects, canvas: CanvasAspect.square.size)
        let c = mean(samples(try await pixels(out.video, at: 0.5), cellFrame(rects[0], in: CanvasAspect.square.size, gap: cellGap)))
        print("HLG mid-grey came out as \(c)")
        XCTAssert(c.allSatisfy { $0 > 0.35 && $0 < 0.65 }, "mid-grey should stay mid-grey, got \(c)")
    }
}

/// The default spacing in output pixels (every test canvas is 1080 wide).
let cellGap = CollageStyle().gap(1080)

/// A still item backed by a JPEG of `image`, as the picker would hand over.
func stillItem(_ image: CIImage) throws -> CollageItem {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
    try ciContext.writeJPEGRepresentation(of: image, to: url, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    return try CollageItem(still: url)
}

/// Samples this process's phys_footprint (what jetsam counts) every 10 ms while `work` runs.
func peakFootprint<T>(_ work: () async throws -> T) async rethrows -> (result: T, peakMB: Double, baselineMB: Double, seconds: Double) {
    func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return kr == KERN_SUCCESS ? info.phys_footprint : 0
    }
    let baseline = footprint()
    nonisolated(unsafe) var peak = baseline, running = true
    let sampler = Thread { while running { peak = max(peak, footprint()); usleep(10_000) } }
    sampler.start()
    let start = Date()
    let result = try await work()
    running = false
    return (result, Double(max(peak, footprint())) / 1_048_576, Double(baseline) / 1_048_576, Date().timeIntervalSince(start))
}

private extension Array {
    func asyncMap<T>(_ f: (Element) async throws -> T) async rethrows -> [T] {
        var out: [T] = []
        for e in self { out.append(try await f(e)) }
        return out
    }
}
