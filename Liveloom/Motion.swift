import UIKit

/// A collage's choreography: how its cells, captions, overlays and backdrop enter in the first `settleTime` seconds and
/// then idle. The preview and every export read it through `poses` and `drawMotionLayer`, so they move alike; nil (every
/// collage but a Recap) is still. Named, so a design (or later Claude) can pick one.
enum Motion: String, Codable, CaseIterable {
    case reveal, toss, filmAdvance, tearOff
}

/// An element's pose relative to where the layout puts it, about its centre. Offsets are fractions of the canvas size.
struct Pose: Equatable {
    var dx: CGFloat = 0, dy: CGFloat = 0
    var scaleX: CGFloat = 1, scaleY: CGFloat = 1
    var rotation: CGFloat = 0 // radians, clockwise
    var opacity: CGFloat = 1
    var contentOpacity: CGFloat = 1 // a cell's picture alone, inside its frame
    var zoom: CGFloat = 1 // a cell's picture inside its cell: the slow push
    var reveal: CGFloat = 1 // how much of a cell's caption shows, left to right
    var z: Double = 0 // above (or below) the layout's drawing order

    static let rest = Pose()
    var isRest: Bool { self == .rest }
}

/// Every entrance is over by this time, so a cover frame from then on (the Live Photo's middle frame) is the settled collage.
let settleTime = 1.2

/// The poses at `t` seconds of the cells (their frames on the unit canvas, by item) and of `overlays`: entrances before
/// settleTime, then an idle loop that is exactly still again at `cover`, the key photo's time. Deterministic.
func poses(_ m: Motion?, cells: [CGRect], overlays: [Overlay], t: Double, cover: Double) -> (cells: [Pose], overlays: [Pose]) {
    guard let m else { return (cells.map { _ in .rest }, overlays.map { _ in .rest }) }
    let n = cells.count
    var shapes = 0
    let overlayPoses = overlays.map { o -> Pose in
        if o.kind == .text { return overlayPose(m, title: true, index: 0, t: t, cover: cover) }
        shapes += 1
        return overlayPose(m, title: false, index: shapes - 1, t: t, cover: cover)
    }
    return (cells.enumerated().map { k, f in cellPose(m, k, of: n, frame: f, t: t, cover: cover) }, overlayPoses)
}

private func cellPose(_ m: Motion, _ k: Int, of n: Int, frame f: CGRect, t: Double, cover: Double) -> Pose {
    var p = Pose()
    let idle = idling(t, cover: cover, k: k)
    switch m {
    case .reveal: // pops in, January to December, with a little overshoot; its label types on just after
        let s = waveStart(k, of: n, dur: 0.42), e = progress(t, s, 0.42)
        p.scaleX = max(0.001, easeOutBack(e)); p.scaleY = p.scaleX
        p.opacity = min(1, e * 4)
        p.reveal = progress(t, s + 0.12, 0.25)
        p.zoom = 1 + 0.05 * abs(idle)
    case .toss: // tossed onto the table one after another: in from off the canvas, spinning, landing with a little bounce
        let s = waveStart(k, of: n, dur: 0.45), q = progress(t, s, 0.45), e = easeOutCubic(q), side: CGFloat = k % 2 == 0 ? -1 : 1
        p.dx = side * (1 - e) * 0.9
        p.dy = (1 - e) * 0.5
        p.rotation = side * (1 - e) * 1.4 + 0.035 * idle // then breathes
        let land = 1 + 0.25 * (1 - e) - 0.05 * bump(progress(t, s + 0.3, 0.15))
        p.scaleX = land; p.scaleY = land
        p.opacity = q > 0 ? 1 : 0
    case .filmAdvance, .tearOff:
        break
    }
    return p
}

private func overlayPose(_ m: Motion, title: Bool, index j: Int, t: Double, cover: Double) -> Pose {
    var p = Pose()
    let idle = idling(t, cover: cover, k: j + 3)
    if title {
        switch m {
        case .reveal: // lands, then a small pulse
            let s = 1 + 0.08 * bump(progress(t, 0.85, 0.3))
            p.scaleX = s; p.scaleY = s
        case .toss, .filmAdvance, .tearOff:
            break
        }
        p.dy = 0.004 * idle
    } else { // stickers pop in last, then wiggle
        let e = progress(t, 0.8 + 0.04 * Double(min(j, 8)), 0.22)
        p.scaleX = max(0.001, easeOutBack(e)); p.scaleY = p.scaleX
        p.opacity = e > 0 ? 1 : 0
        p.rotation = 0.15 * idle
    }
    return p
}

/// Draws the choreography's own layer at `t` on a canvas of `size` (top-left origin): under the cells (`over` false)
/// or over them. The preview's Canvas and the exporter both call this; nothing is drawn where `hasMotionLayer` is false.
func drawMotionLayer(_ m: Motion?, over: Bool, t: Double, cover: Double, size: CGSize, in cg: CGContext) {
    guard let m, hasMotionLayer(m, over: over, t: t, cover: cover) else { return }
    let w = size.width, h = size.height
    switch m {
    case .reveal: // soft confetti drifting down once settled; gone again at the cover
        let colors = ["#FF5E7A", "#FFC23C", "#4CC9F0", "#B5F44A", "#C77DFF"].map { cgColor(hex: $0) }
        cg.setAlpha(ambientFade(t, cover: cover) * 0.85)
        for j in 0..<36 {
            let x = seeded(j, 21) * w, speed = 0.05 + 0.05 * seeded(j, 22)
            let y = ((seeded(j, 23) + speed * CGFloat(t - cover)).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * h
            cg.saveGState()
            cg.translateBy(x: x, y: y)
            cg.rotate(by: CGFloat(t) * (1 + seeded(j, 24) * 2) + seeded(j, 25) * 6)
            cg.setFillColor(colors[j % colors.count])
            cg.fill(CGRect(x: -0.006 * w, y: -0.01 * w, width: 0.012 * w, height: 0.02 * w))
            cg.restoreGState()
        }
    case .toss, .filmAdvance, .tearOff:
        break
    }
}

/// Whether drawMotionLayer draws anything: the exporter skips the layer (and its drawing) otherwise.
func hasMotionLayer(_ m: Motion?, over: Bool, t: Double, cover: Double) -> Bool {
    switch m {
    case .reveal: !over && ambientFade(t, cover: cover) > 0
    case .toss, .filmAdvance, .tearOff, nil: false
    }
}

/// The collage's length in seconds: the longest clip span up to `length`, or 2 s of stills; a moving collage lasts at
/// least 3 s so its cover (the middle) comes after everything has settled.
func collageDuration(_ items: [CollageItem], length: Double, motion: Motion?) -> Double {
    let spans = items.filter { $0.video != nil }.map { $0.trimEnd - $0.trimStart }
    let d = spans.isEmpty ? 2.0 : min(length, spans.max()!)
    return motion == nil ? d : max(d, 3)
}

/// The key photo's time in a collage of `duration` seconds: its middle frame.
func coverTime(_ duration: Double) -> Double { Double(max(1, Int((duration * 30).rounded())) / 2) / 30 }

/// The preview's clock: `elapsed` seconds looped over the collage, or the settled cover under Reduce Motion.
func previewTime(elapsed: Double, duration: Double, reduceMotion: Bool) -> Double {
    reduceMotion ? coverTime(duration) : elapsed.truncatingRemainder(dividingBy: Double(max(1, Int((duration * 30).rounded()))) / 30)
}

// MARK: Timing

/// When element k of n starts an entrance of `dur` seconds: a wave from `from`, at most 0.08 s apart, the last done
/// before settleTime.
func waveStart(_ k: Int, of n: Int, from: Double = 0, dur: Double) -> Double {
    guard n > 1 else { return from }
    return from + Double(k) * min(0.08, (settleTime - 0.03 - dur - from) / Double(n - 1))
}

/// 0 before `start`, 1 from `start + dur`, linear between.
func progress(_ t: Double, _ start: Double, _ dur: Double) -> CGFloat { CGFloat(min(max((t - start) / dur, 0), 1)) }

func easeOutCubic(_ p: CGFloat) -> CGFloat { 1 - pow(1 - p, 3) }

/// Overshoots a little before landing on 1.
func easeOutBack(_ p: CGFloat) -> CGFloat { let c = 1.70158, q = p - 1; return 1 + (c + 1) * pow(q, 3) + c * pow(q, 2) }

/// 0 at both ends, 1 in the middle (exactly 0 outside 0...1).
func bump(_ p: CGFloat) -> CGFloat { p <= 0 || p >= 1 ? 0 : sin(.pi * p) }

/// The idle loop's swing, -1...1: still until settled, easing in, and exactly 0 at `cover`; each element its own pace.
private func idling(_ t: Double, cover: Double, k: Int) -> CGFloat {
    let ramp = min(max((t - settleTime) / 0.4, 0), 1)
    return CGFloat(ramp * sin(2 * .pi * (t - cover) / (2.4 + 0.37 * Double(k % 5))))
}

/// Backdrop effects fade in once settled and out around the cover.
private func ambientFade(_ t: Double, cover: Double) -> CGFloat { CGFloat(min(max((t - settleTime) / 0.4, 0), 1) * min(abs(t - cover) / 0.4, 1)) }
