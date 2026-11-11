import AVFoundation
import XCTest
@testable import Liveloom

/// Pixels of free templates in the exports: shapes, frames, splits, film, gradients, tilted captions; memory and drafts.
final class FreeExportTests: XCTestCase {
    private typealias Bitmap = (data: [UInt8], width: Int, height: Int)
    private let square = CanvasAspect.square.size

    private func solid(_ c: CIColor) throws -> CollageItem { try stillItem(CIImage(color: c).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 400))) }

    private func bitmap(_ image: CGImage) -> Bitmap {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (data, w, h)
    }

    /// The exported still (Save as Photo) of `t`, as top-left-origin RGBA.
    private func render(_ t: FreeTemplate, _ items: [CollageItem], canvas: CGSize? = nil) async throws -> Bitmap {
        let url = try await exportPhoto(items: items, layout: .free(t), canvas: canvas ?? square)
        defer { try? FileManager.default.removeItem(at: url) }
        return bitmap(try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }))
    }

    private func px(_ p: Bitmap, _ x: CGFloat, _ y: CGFloat) -> [Double] {
        let i = (Int(y) * p.width + Int(x)) * 4
        return [Double(p.data[i]) / 255, Double(p.data[i + 1]) / 255, Double(p.data[i + 2]) / 255]
    }

    private func isRed(_ c: [Double]) -> Bool { c[0] > 0.8 && c[1] < 0.25 && c[2] < 0.25 }
    private func isGreen(_ c: [Double]) -> Bool { c[1] > 0.8 && c[0] < 0.25 && c[2] < 0.25 }
    private func isBlue(_ c: [Double]) -> Bool { c[2] > 0.8 && c[0] < 0.25 && c[1] < 0.25 }

    private func one(_ cell: FreeTemplate.Cell, background: [String] = ["#00FF00"]) -> FreeTemplate {
        FreeTemplate(family: .circles, aspect: .square, cells: [cell], background: background)
    }

    func testCircleShowsPhotoInsideAndBackgroundAtItsCorner() async throws {
        let p = try await render(one(.init(frame: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), shape: .circle)), [try solid(.red)])
        XCTAssert(isRed(px(p, 540, 540)), "centre \(px(p, 540, 540))")
        XCTAssert(isRed(px(p, 540, 230)), "top of the circle \(px(p, 540, 230))")
        XCTAssert(isGreen(px(p, 236, 236)), "bounding-box corner \(px(p, 236, 236))")
        XCTAssert(isGreen(px(p, 840, 840)), "bounding-box corner \(px(p, 840, 840))")
    }

    func testHeartIsNotARectangle() async throws {
        let f = CGRect(x: 216, y: 216, width: 648, height: 648) // 0.2...0.8 of the canvas; the heart fills it
        let p = try await render(one(.init(frame: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), shape: .heart)), [try solid(.red)])
        let at = { (x: CGFloat, y: CGFloat) in self.px(p, f.minX + x * f.width, f.minY + y * f.height) }
        for (x, y) in [(0.5, 0.55), (0.25, 0.35), (0.75, 0.35), (0.5, 0.9)] { XCTAssert(isRed(at(x, y)), "inside (\(x), \(y)): \(at(x, y))") }
        for (x, y) in [(0.5, 0.08), (0.06, 0.9), (0.94, 0.9), (0.04, 0.04)] { XCTAssert(isGreen(at(x, y)), "outside (\(x), \(y)): \(at(x, y))") }
    }

    func testPolaroidHasWhiteFrameAndShadow() async throws {
        let cell = FreeTemplate.Cell(frame: CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6), decoration: .polaroid)
        let p = try await render(one(cell, background: ["#808080"]), [try solid(.red)])
        let f = CGRect(x: 270, y: 216, width: 540, height: 648) // insets: 32 px top and sides, 135 px bottom
        XCTAssert(isRed(px(p, f.midX, f.minY + 250)), "photo \(px(p, f.midX, f.minY + 250))")
        for (x, y) in [(f.midX, f.maxY - 67), (f.minX + 14, f.midY), (f.maxX - 14, f.midY), (f.midX, f.minY + 14)] {
            XCTAssert(px(p, x, y).allSatisfy { $0 > 0.9 }, "frame at (\(x), \(y)) should be white: \(px(p, x, y))")
        }
        let bg = px(p, 60, 60), below = px(p, f.midX, f.maxY + 5), above = px(p, f.midX, f.minY - 5)
        XCTAssertEqual(bg[0], 0.5, accuracy: 0.05)
        XCTAssertLessThan(below[0], bg[0] - 0.03, "no shadow just below the print: \(below) vs background \(bg)")
        XCTAssertLessThan(below[0], above[0], "the shadow should fall downwards: below \(below), above \(above)")
    }

    func testDiagonalSplitHasACellOnEachSideAndANarrowSeam() async throws {
        let t = FreeTemplate(.diagonalBands, count: 2, aspect: .square)
        let p = try await render(t, [try solid(.red), try solid(.blue)])
        let gap = 3 * square.width / 390
        for x: CGFloat in [200, 540, 880] {
            // The seam is the line through (0, 0.5 + t) and (1, 0.5 - t).
            let c = t.cells[0], seam = c.frame.minY + c.points![3].y * c.frame.height // bottom-left corner of the top band
            let slope = (c.frame.minY + c.points![2].y * c.frame.height - seam) // y at x = 1 minus y at x = 0
            let y = (seam + slope * x / square.width) * square.height
            XCTAssert(isRed(px(p, x, y - 30)), "above the seam at x \(x): \(px(p, x, y - 30))")
            XCTAssert(isBlue(px(p, x, y + 30)), "below the seam at x \(x): \(px(p, x, y + 30))")
            let run = stride(from: y - 30, to: y + 30, by: 1).filter { !isRed(px(p, x, $0)) && !isBlue(px(p, x, $0)) }.count
            print("diagonal seam at x \(x): \(run) px not red or blue (gap \(gap))")
            XCTAssertLessThanOrEqual(CGFloat(run), gap / cos(10 * .pi / 180) + 6, "seam wider than the spacing at x \(x)")
            XCTAssertGreaterThan(run, 0, "no seam at x \(x)")
        }
    }

    func testFilmStripHasSprocketHoles() async throws {
        let t = FreeTemplate(.filmStrip, count: 2, aspect: .square)
        let p = try await render(t, [try solid(.red), try solid(.red)])
        let cell = try XCTUnwrap(placedCells(.free(t), in: square, style: CollageStyle()).first { $0.item == 0 })
        let holes = sprocketHoles(cell.frame.size)
        XCTAssertGreaterThan(holes.count, 2)
        for hole in holes.prefix(3) {
            let c = px(p, cell.frame.minX + hole.midX, cell.frame.minY + hole.midY)
            XCTAssert(c.allSatisfy { $0 > 0.85 }, "sprocket hole \(hole) should be light: \(c)")
        }
        let between = px(p, cell.frame.minX + holes[0].midX, cell.frame.minY + (holes[0].maxY + holes[2].minY) / 2)
        XCTAssert(between.allSatisfy { $0 < 0.2 }, "film between holes should be black: \(between)")
        XCTAssert(isRed(px(p, cell.photo.midX, cell.photo.midY)), "photo \(px(p, cell.photo.midX, cell.photo.midY))")
    }

    func testGradientBackgroundRunsTopToBottom() async throws {
        let t = one(.init(frame: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)), background: ["#FF0000", "#0000FF"])
        let p = try await render(t, [try solid(.green)])
        let top = px(p, 40, 10), bottom = px(p, 40, 1070), middle = px(p, 40, 540)
        XCTAssert(top[0] > 0.85 && top[2] < 0.15, "top \(top)")
        XCTAssert(bottom[2] > 0.85 && bottom[0] < 0.15, "bottom \(bottom)")
        XCTAssert(middle[0] > 0.2 && middle[2] > 0.2, "middle should be a mix: \(middle)")
    }

    /// A caption at the top of a cell tilted 90° clockwise ends up along the cell's right side.
    func testCaptionTurnsWithItsCell() async throws {
        var item = try solid(.black)
        item.caption = Caption(text: "Hello world", position: .top, size: .large)
        func light(_ rotation: Double) async throws -> (top: Int, right: Int) {
            let t = one(.init(frame: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), rotation: rotation), background: ["#000000"])
            let p = try await render(t, [item])
            func count(_ r: CGRect) -> Int {
                stride(from: r.minY, to: r.maxY, by: 2).reduce(0) { n, y in n + stride(from: r.minX, to: r.maxX, by: 2).filter { x in px(p, x, y).allSatisfy { $0 > 0.85 } }.count }
            }
            return (count(CGRect(x: 270, y: 270, width: 540, height: 150)), count(CGRect(x: 660, y: 270, width: 150, height: 540)))
        }
        let upright = try await light(0), turned = try await light(90)
        print("caption light pixels: upright \(upright), turned \(turned)")
        XCTAssert(upright.top > 100 && upright.right < upright.top / 4, "upright caption should be along the top: \(upright)")
        XCTAssert(turned.right > 100 && turned.top < turned.right / 4, "turned caption should be along the right: \(turned)")
    }

    /// A tilted scrapbook export as a Live Photo: video frame and key photo show the same tilted prints.
    func testScrapbookLivePhotoMatchesItsKeyPhoto() async throws {
        let t = FreeTemplate(.polaroidScatter, count: 3, aspect: .portrait)
        let canvas = CanvasAspect.portrait.size
        let items = [try solid(.red), try solid(.green), try solid(.blue)]
        let out = try await exportLivePhoto(items: items, layout: .free(t), canvas: canvas)
        defer { for url in [out.photo, out.video] { try? FileManager.default.removeItem(at: url) } }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: out.video))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = bitmap(try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image)
        let key = bitmap(try XCTUnwrap(CGImageSourceCreateWithURL(out.photo as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }))
        for p in placedCells(.free(t), in: canvas, style: CollageStyle()) {
            let a = px(frame, p.frame.midX, p.frame.midY), b = px(key, p.frame.midX, p.frame.midY)
            XCTAssertLessThan(zip(a, b).map { abs($0 - $1) }.max()!, 0.1, "cell \(p.item): video \(a) vs key photo \(b)")
        }
    }

    // MARK: Memory

    /// One 4K clip, 1 s, red then blue (enough for the decoder and encoder to run as with real footage).
    private func clip4K() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let size = CGSize(width: 3840, height: 2160)
        let codec: AVVideoCodecType = writer.canApply(outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: 3840, AVVideoHeightKey: 2160], forMediaType: .video) ? .hevc : .h264
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: codec, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        writer.add(input)
        XCTAssert(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for i in 0..<30 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.transformed(by: CGAffineTransform(translationX: CGFloat(i * 37), y: CGFloat(i * 23)))
                .settingAlphaOne(in: CGRect(origin: .zero, size: size))
            let base = CIImage(color: i < 15 ? .red : .blue).cropped(to: CGRect(origin: .zero, size: size))
            ciContext.render(noise.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.04, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.04, z: 0, w: 0),
                                                                                "inputBVector": CIVector(x: 0, y: 0, z: 0.04, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                                                                                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
                .applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: base]).cropped(to: base.extent),
                             to: buffer!, bounds: base.extent, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            XCTAssert(adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    func testTwelveShapedCellsMemoryIsCloseToTheGrid() async throws {
        let clip = try await clip4K()
        let items = Array(repeating: try await CollageItem(video: clip), count: 12), canvas = CanvasAspect.story.size
        var peaks: [String: Double] = [:]
        for (name, layout) in [("grid", CollageLayout.grid(Layout.templates(count: 12)[0].rects)),
                               ("circles", .free(FreeTemplate(.circles, count: 12, aspect: .story))),
                               ("polaroids", .free(FreeTemplate(.polaroidScatter, count: 12, aspect: .story)))] {
            let run = try await peakFootprint { try await exportLivePhoto(items: items, layout: layout, canvas: canvas) }
            peaks[name] = run.peakMB
            print(String(format: "MEMORY 12x4K clip at HD, %@: peak footprint %.0f MB (baseline %.0f MB), %.1f s", name, run.peakMB, run.baselineMB, run.seconds))
            for url in [run.result.photo, run.result.video] { try? FileManager.default.removeItem(at: url) }
        }
        XCTAssertLessThan(peaks["circles"]!, peaks["grid"]! * 1.15 + 40, "shaped cells cost much more memory than the grid")
        XCTAssertLessThan(peaks["polaroids"]!, peaks["grid"]! * 1.15 + 60, "decorated cells cost much more memory than the grid")
    }

    // MARK: Drafts

    func testDraftKeepsTheFreeTemplateAndOldDraftsOpen() async throws {
        let items = [try solid(.red), try solid(.blue), try solid(.green)]
        var t = FreeTemplate(.hearts, count: 3, aspect: .portrait, titleSpace: .header)
        t.cells[1].rotation = 25
        t.background = ["#123456", "#654321"]
        let layout = Layout.templates(count: 3)[0]
        var style = CollageStyle()
        style.titleSpace = .header
        style.titleSpaceSize = 0.2
        let id = try saveDraft(items: items, layout: layout, aspect: .portrait, style: style, quality: .hd, length: 3, template: t)
        defer { deleteDraft(id); removeFiles(items) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        XCTAssertEqual(draft.template, t)
        XCTAssertEqual(draft.template?.space, .header)
        XCTAssertEqual(draft.style.titleSpace, .header)
        XCTAssertEqual(draft.style.titleSpaceSize, 0.2)
        XCTAssertEqual(draft.layout, layout)
        removeFiles(try await openDraft(draft))

        // A draft saved before free templates has no "template" key.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(draft)) as? [String: Any])
        json["template"] = nil
        json["titleSpace"] = nil // nor title space
        json["titleSpaceSize"] = nil
        let old = try JSONDecoder().decode(Draft.self, from: try JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.template)
        XCTAssertEqual(old.style.titleSpace, .none)
        XCTAssertEqual(old.style.titleSpaceSize, TitleSpace.oldSize, "older drafts keep their 14% bands")
        // A free template saved before the size could be set has no "titleSpaceSize": it keeps 14%.
        var oldTemplate = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(FreeTemplate(.hearts, count: 3, aspect: .portrait, titleSpace: .header))) as? [String: Any])
        oldTemplate["titleSpaceSize"] = nil
        XCTAssertEqual(try JSONDecoder().decode(FreeTemplate.self, from: try JSONSerialization.data(withJSONObject: oldTemplate)).spaceSize, 0.14)
        let opened = try await openDraft(old)
        defer { removeFiles(opened) }
        XCTAssertEqual(opened.count, 3)

        // A template that doesn't match the items is reported as damage.
        var bad = draft
        bad.template = FreeTemplate(.hearts, count: 4, aspect: .portrait)
        do { _ = try await openDraft(bad); XCTFail("mismatched template should fail") } catch {}
    }
}
