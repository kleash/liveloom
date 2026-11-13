import AVFoundation
import XCTest
@testable import Liveloom

/// The Recap designs whose choreography is done.
let movingDesigns = Recap.Design.allCases

final class MotionTests: XCTestCase {
    /// A Recap design's cells (unit frames) and overlays for `n` picks on `aspect`.
    private func recap(_ design: Recap.Design, _ n: Int, aspect: CanvasAspect = .story) -> (frames: [CGRect], overlays: [Overlay], state: DesignState) {
        let s = Recap.apply(design, to: DesignState(items: [], layout: Layout.templates(count: max(2, n)).first, free: nil, style: CollageStyle(), overlays: []),
                            aspect: aspect, year: 2026).state
        let layout: CollageLayout = design.template(count: n, aspect: aspect).map { .free($0) } ?? .grid(n == 12 ? Recap.grid.rects : Layout.templates(count: max(2, n))[0].rects)
        let placed = placedCells(layout, in: aspect.size, style: s.style)
        return (motionFrames(placed, count: placed.count, canvas: aspect.size), s.overlays, s)
    }

    func testEveryDesignSettlesBy1Point2SecondsAndIsStillAtTheCover() {
        for design in Recap.Design.allCases {
            for n in 1...12 {
                let r = recap(design, n), m = design.motion
                for t in [settleTime, 1.5] {
                    let p = poses(m, cells: r.frames, overlays: r.overlays, t: t, cover: 1.5)
                    XCTAssertTrue(p.cells.allSatisfy(\.isRest) && p.overlays.allSatisfy(\.isRest), "\(design) n=\(n) not settled at \(t)")
                }
                for t in [settleTime, 1.5] { XCTAssertFalse(hasMotionLayer(m, over: false, t: t, cover: 1.5) || hasMotionLayer(m, over: true, t: t, cover: 1.5)) }
                XCTAssertTrue(r.overlays.allSatisfy { $0.animationLength <= settleTime }, "\(design): an overlay entrance outlasts the settle")
            }
        }
    }

    func testMotionIsDeterministicAndTheSameForThePreviewAndTheExport() {
        for design in movingDesigns {
            let r = recap(design, 12)
            let preview = CGSize(width: 390, height: 390 * 16 / 9), export = CanvasAspect.story.size
            let layout: CollageLayout = r.state.free.map { .free($0) } ?? .grid(Recap.grid.rects)
            let a = motionFrames(placedCells(layout, in: preview, style: r.state.style), count: 12, canvas: preview)
            let b = motionFrames(placedCells(layout, in: export, style: r.state.style), count: 12, canvas: export)
            for (x, y) in zip(a, b) { XCTAssertEqual(x.minX, y.minX, accuracy: 1e-4); XCTAssertEqual(x.minY, y.minY, accuracy: 1e-4) } // pixel rounding
            for t in [0.0, 0.3, 0.7, 2.2] {
                let p = poses(design.motion, cells: a, overlays: r.overlays, t: t, cover: 1.5), q = poses(design.motion, cells: b, overlays: r.overlays, t: t, cover: 1.5)
                for (x, y) in zip(p.cells, q.cells) {
                    XCTAssertEqual(x.dx, y.dx, accuracy: 1e-3, "\(design) at \(t)"); XCTAssertEqual(x.scaleX, y.scaleX, accuracy: 1e-3); XCTAssertEqual(x.z, y.z)
                }
                XCTAssertEqual(p.overlays, q.overlays)
                XCTAssertEqual(p.cells.count, 12)
            }
            XCTAssertTrue(poses(design.motion, cells: b, overlays: r.overlays, t: 0.05, cover: 1.5).cells.contains { !$0.isRest }, "\(design) doesn't move")
            XCTAssertTrue(poses(design.motion, cells: b, overlays: r.overlays, t: 2.2, cover: 1.5).cells.contains { !$0.isRest }, "\(design) has no idle loop")
        }
        XCTAssertTrue(poses(nil, cells: [CGRect(x: 0, y: 0, width: 1, height: 1)], overlays: [Overlay()], t: 0.2, cover: 1).cells.allSatisfy(\.isRest), "a still collage moves")
    }

    func testReduceMotionPreviewShowsTheSettledCover() {
        for elapsed in [0.0, 0.37, 1.9, 12.3] {
            XCTAssertEqual(previewTime(elapsed: elapsed, duration: 3, cover: coverTime(3), reduceMotion: true), coverTime(3))
        }
        XCTAssertEqual(coverTime(3), 1.5, accuracy: 1e-9)
        XCTAssertEqual(previewTime(elapsed: 3.4, duration: 3, cover: 1.5, reduceMotion: false), 0.4, accuracy: 1e-6, "the preview loops over the collage")
        let r = recap(.reveal, 12)
        XCTAssertTrue(poses(.reveal, cells: r.frames, overlays: r.overlays, t: previewTime(elapsed: 0.2, duration: 3, cover: coverTime(3), reduceMotion: true), cover: coverTime(3))
            .cells.allSatisfy(\.isRest))
    }

    func testAMovingCollageLastsAtLeast3Seconds() throws {
        let still = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40)))
        defer { removeFiles([still]) }
        XCTAssertEqual(collageDuration([still], length: 3, style: CollageStyle()), 2)
        XCTAssertEqual(collageDuration([still], length: 3, style: CollageStyle(motion: .reveal)), 3)
    }

    // MARK: Animation for any collage

    /// The unit frames of `n` cells on a grid and on two free-template families.
    private func anyLayouts(_ n: Int, aspect: CanvasAspect = .story) -> [(name: String, frames: [CGRect])] {
        let layouts: [(String, CollageLayout)] = [("grid", .grid(Layout.templates(count: n)[0].rects)),
                                                  ("circles", .free(FreeTemplate(.circles, count: n, aspect: aspect))),
                                                  ("polaroidScatter", .free(FreeTemplate(.polaroidScatter, count: n, aspect: aspect)))]
        return layouts.map { name, layout in (name, motionFrames(placedCells(layout, in: aspect.size, style: CollageStyle()), count: n, canvas: aspect.size)) }
    }

    func testEveryAnimationSettlesBy1Point2SecondsOnAnyCollage() {
        let overlays = [Overlay(kind: .text, text: "Hi", animation: .pop)] + (0..<9).map { _ in Overlay(kind: .shape, shape: .heart) }
        for m in Motion.forAnyCollage {
            for n in 2...12 {
                for (name, frames) in anyLayouts(n) {
                    XCTAssertEqual(frames.count, n)
                    for t in [settleTime, 1.5] {
                        let p = poses(m, cells: frames, overlays: overlays, t: t, cover: 1.5)
                        XCTAssertTrue(p.cells.allSatisfy(\.isRest) && p.overlays.allSatisfy(\.isRest), "\(m) \(name) n=\(n) not settled at \(t)")
                        XCTAssertFalse(hasMotionLayer(m, over: false, t: t, cover: 1.5) || hasMotionLayer(m, over: true, t: t, cover: 1.5))
                    }
                    XCTAssertTrue(poses(m, cells: frames, overlays: [], t: 0.1, cover: 1.5).cells.contains { !$0.isRest }, "\(m) \(name) doesn't move")
                    XCTAssertTrue(poses(m, cells: frames, overlays: [], t: 2.2, cover: 1.5).cells.contains { !$0.isRest }, "\(m) \(name) has no idle loop")
                }
            }
        }
    }

    func testRecapTearOffDrawsItsCalendarButFlipInDrawsNothing() {
        let frames = anyLayouts(6)[0].frames, size = CGSize(width: 90, height: 160)
        func inked(_ m: Motion, over: Bool, t: Double) -> Int {
            let ctx = CGContext(data: nil, width: 90, height: 160, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.translateBy(x: 0, y: 160); ctx.scaleBy(x: 1, y: -1) // top-left origin, as the exporter draws
            drawMotionLayer(m, over: over, cells: frames, t: t, cover: 1.5, size: size, in: ctx)
            let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
            return stride(from: 3, to: ctx.bytesPerRow * 160, by: 4).filter { bytes[$0] > 0 }.count
        }
        XCTAssertGreaterThan(inked(.tearOff, over: true, t: 0.1), 100, "the 2026 cover page")
        XCTAssertGreaterThan(inked(.tearOff, over: false, t: 0.1), 100, "the backboard")
        for t in stride(from: 0.0, to: 3, by: 0.1) {
            XCTAssertFalse(hasMotionLayer(.flipIn, over: true, t: t, cover: 1.5) || hasMotionLayer(.flipIn, over: false, t: t, cover: 1.5))
            XCTAssertEqual(inked(.flipIn, over: true, t: t) + inked(.flipIn, over: false, t: t), 0)
        }
    }

    func testDurationDelayAndSpeedStretchTheChoreography() throws {
        let still = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40)))
        defer { removeFiles([still]) }
        let frames = anyLayouts(6)[0].frames, title = [Overlay(kind: .text, text: "Hi", animation: .pop)]
        for m in Motion.forAnyCollage {
            for (delay, duration) in [(0.0, 0.5), (0, 1.2), (0.5, 2), (1, 4), (0.3, 3.3)] {
                var s = CollageStyle(motion: m)
                s.motionDelay = delay; s.motionDuration = duration
                let label = "\(m) delay \(delay) duration \(duration)", total = collageDuration([still], length: 3, style: s), cover = coverTime(total, style: s)
                func pose(_ t: Double) -> (cells: [Pose], overlays: [Pose]) { poses(m, cells: frames, overlays: title, t: s.motionTime(t), cover: s.motionTime(cover)) }
                XCTAssertEqual(s.motionTime(delay + duration), settleTime, accuracy: 1e-9)
                XCTAssertTrue(pose(delay + duration).cells.allSatisfy(\.isRest) && pose(delay + duration).overlays.allSatisfy(\.isRest), "\(label): not settled at its end")
                XCTAssertTrue(pose(delay + duration * 0.6).cells.contains { !$0.isRest }, "\(label): settled early")
                XCTAssertEqual(pose(delay * 0.5).cells, pose(0).cells, "\(label): moves during its delay")
                // The collage is long enough and its cover, a whole frame after the entrance, settled and in the collage.
                XCTAssertEqual(total, max(3, delay + duration + 1), accuracy: 1e-9, label)
                XCTAssertGreaterThanOrEqual(cover, delay + duration + 0.1 - 1e-9, label)
                XCTAssertLessThan(cover, total, label)
                XCTAssertEqual((cover * 30).rounded(), cover * 30, accuracy: 1e-6, label)
                XCTAssertTrue(pose(cover).cells.allSatisfy(\.isRest) && pose(cover).overlays.allSatisfy(\.isRest), "\(label): the cover moves")
                XCTAssertFalse(hasMotionLayer(m, over: false, t: s.motionTime(cover), cover: s.motionTime(cover)) || hasMotionLayer(m, over: true, t: s.motionTime(cover), cover: s.motionTime(cover)))
            }
        }
        XCTAssertEqual(coverTime(3, style: CollageStyle(motion: .reveal)), 1.5, accuracy: 1e-9, "the default cover is still the middle")
        XCTAssertEqual(collageDuration([still], length: 5, style: CollageStyle(motion: .toss, motionDuration: 4, motionDelay: 0.5)), 5.5, accuracy: 1e-9, "the length grows to fit")
        // Speed runs the idle loop faster or slower: the same pose comes 1.6x sooner on Fast, 0.6x as soon on Slow.
        for (speed, factor) in [(MotionSpeed.slow, 0.6), (.normal, 1), (.fast, 1.6)] {
            let s = CollageStyle(motion: .toss, motionSpeed: speed)
            XCTAssertEqual(s.motionTime(settleTime + 1), settleTime + factor, accuracy: 1e-9)
        }
        let slow = CollageStyle(motion: .toss, motionSpeed: .slow), fast = CollageStyle(motion: .toss, motionSpeed: .fast)
        XCTAssertNotEqual(poses(.toss, cells: frames, overlays: [], t: slow.motionTime(2.4), cover: slow.motionTime(1.5)).cells,
                          poses(.toss, cells: frames, overlays: [], t: fast.motionTime(2.4), cover: fast.motionTime(1.5)).cells)
    }

    func testDraftKeepsTheAnimationAndOldDraftsGetTheDefaults() throws {
        let items = [try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40))),
                     try stillItem(CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40)))]
        defer { removeFiles(items) }
        let style = CollageStyle(motion: .flipIn, motionDuration: 2.5, motionSpeed: .fast, motionDelay: 0.4)
        let id = try saveDraft(items: items, layout: Layout.templates(count: 2)[0], aspect: .square, style: style, quality: .hd, length: 3)
        defer { deleteDraft(id) }
        let draft = try XCTUnwrap(loadDrafts().first { $0.id == id })
        XCTAssertEqual(draft.style.motion, .flipIn)
        XCTAssertEqual(draft.style.motionDuration, 2.5)
        XCTAssertEqual(draft.style.motionSpeed, .fast)
        XCTAssertEqual(draft.style.motionDelay, 0.4)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: try JSONEncoder().encode(draft)) as? [String: Any])
        for key in ["motionDuration", "motionSpeed", "motionDelay"] { json[key] = nil } // a draft saved before they could be set
        let old = try JSONDecoder().decode(Draft.self, from: try JSONSerialization.data(withJSONObject: json)).style
        XCTAssertEqual(old.motion, .flipIn)
        XCTAssertEqual(old.motionDuration, settleTime)
        XCTAssertEqual(old.motionSpeed, .normal)
        XCTAssertEqual(old.motionDelay, 0)
    }

    /// Each animation on 6 stills in a grid: the Live Photo's cover is the settled collage, at the default timing and at a
    /// longer, later one. Leaves a frame strip of each in /tmp/liveloom-shots/motion-any.
    func testEveryAnimationExportsWithASettledCover() async throws {
        let items = try (0..<6).map { k in
            try stillItem(CIFilter(name: "CILinearGradient", parameters: [
                "inputPoint0": CIVector(x: 0, y: 200), "inputColor0": CIColor(color: UIColor(hue: CGFloat(k) / 6, saturation: 0.6, brightness: 0.95, alpha: 1)),
                "inputPoint1": CIVector(x: 160, y: 0), "inputColor1": CIColor(color: UIColor(hue: CGFloat(k) / 6 + 0.1, saturation: 0.8, brightness: 0.5, alpha: 1)),
            ])!.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: 160, height: 200)))
        }
        defer { removeFiles(items) }
        let layout = CollageLayout.grid(Layout.templates(count: 6)[0].rects), canvas = CGSize(width: 540, height: 960)
        let title = [Overlay(kind: .text, text: "Summer", center: CGPoint(x: 0.5, y: 0.5), size: 0.1, animation: .pop)]
        var still = CollageStyle()
        still.spacing = 6
        let settled = try await exportPhoto(items: items, layout: layout, canvas: canvas, style: still, overlays: title)
        defer { try? FileManager.default.removeItem(at: settled) }
        for m in Motion.forAnyCollage {
            for (delay, duration) in [(0.0, settleTime), (0.5, 2)] {
                var s = still
                s.motion = m; s.motionDelay = delay; s.motionDuration = duration
                let live = try await exportLivePhoto(items: items, layout: layout, canvas: canvas, style: s, overlays: title)
                defer { for url in [live.photo, live.video] { try? FileManager.default.removeItem(at: url) } }
                let length = try await AVURLAsset(url: live.video).load(.duration).seconds
                XCTAssertEqual(length, max(3, delay + duration + 1), accuracy: 0.05, "\(m)")
                let a = try pixels(live.photo), b = try pixels(settled)
                var diff = 0.0, count = 0
                for i in stride(from: 0, to: a.data.count, by: 4 * 7) { diff += abs(Double(a.data[i]) - Double(b.data[i])) / 255; count += 1 }
                XCTAssertLessThan(diff / Double(count), 0.015, "\(m) delay \(delay) duration \(duration): the cover isn't the settled collage")
                if delay == 0 {
                    try await frameStrip(live.video, times: [0, 0.3, 0.6, 0.9, 1.2, 2.0], name: "\(m.rawValue)-0-0.3-0.6-0.9-1.2-2.0s.jpg", folder: "motion-any")
                }
            }
        }
    }
}
