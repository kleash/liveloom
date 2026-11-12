import AVFoundation
import XCTest
@testable import Liveloom

/// The Recap designs whose choreography is done.
let movingDesigns: [Recap.Design] = [.reveal, .photoDump, .filmReel]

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
            XCTAssertEqual(previewTime(elapsed: elapsed, duration: 3, reduceMotion: true), coverTime(3))
        }
        XCTAssertEqual(coverTime(3), 1.5, accuracy: 1e-9)
        XCTAssertEqual(previewTime(elapsed: 3.4, duration: 3, reduceMotion: false), 0.4, accuracy: 1e-6, "the preview loops over the collage")
        let r = recap(.reveal, 12)
        XCTAssertTrue(poses(.reveal, cells: r.frames, overlays: r.overlays, t: previewTime(elapsed: 0.2, duration: 3, reduceMotion: true), cover: coverTime(3))
            .cells.allSatisfy(\.isRest))
    }

    func testAMovingCollageLastsAtLeast3Seconds() throws {
        let still = try stillItem(CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40)))
        defer { removeFiles([still]) }
        XCTAssertEqual(collageDuration([still], length: 3, motion: nil), 2)
        XCTAssertEqual(collageDuration([still], length: 3, motion: .reveal), 3)
    }
}
