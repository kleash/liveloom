import UIKit

/// A collage's choreography: how its cells, captions, overlays and backdrop enter in the first `settleTime` seconds and
/// then idle. The preview and every export read it through `poses` and `drawMotionLayer`, so they move alike; nil (every
/// collage the user hasn't animated) is still. Named, so a design (or later Claude) can pick one.
enum Motion: String, Codable, CaseIterable {
    case reveal, toss, filmAdvance, tearOff, slideIn, flipIn

    /// The Style tab's Animation choices; filmAdvance and tearOff need their Recap design's art.
    static let forAnyCollage: [Motion] = [.reveal, .toss, .slideIn, .flipIn]

    var title: String {
        switch self {
        case .reveal: "Pop in"
        case .toss: "Toss"
        case .slideIn: "Slide in"
        case .flipIn: "Flip in"
        case .filmAdvance: "Film reel"
        case .tearOff: "Tear-off calendar"
        }
    }
}

/// How fast the idle loop runs once the entrance is done.
enum MotionSpeed: String, Codable, CaseIterable {
    case slow = "Slow", normal = "Normal", fast = "Fast"
    var factor: Double { switch self { case .slow: 0.6; case .normal: 1; case .fast: 1.6 } }
}

extension CollageStyle {
    /// When, in seconds, the entrance is over.
    var motionEnd: Double { motionDelay + motionDuration }

    /// The choreography's clock (the one `poses` and `drawMotionLayer` take) at `t` seconds into the collage: held at 0
    /// for the delay, the entrance stretched from settleTime to Duration, then the idle loop at Speed.
    func motionTime(_ t: Double) -> Double {
        t < motionEnd ? max(0, t - motionDelay) * settleTime / motionDuration : settleTime + (t - motionEnd) * motionSpeed.factor
    }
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
    case .filmAdvance: // the strip runs up into place like film advancing, then each frame flickers on; it drifts slowly after
        p.dy = (1 - easeOutCubic(progress(t, 0, 0.55))) * 1.05 + 0.006 * idling(t, cover: cover, k: 0)
        let q = t - waveStart(k, of: n, from: 0.5, dur: 0.25)
        p.contentOpacity = q < 0 ? 0 : q >= 0.25 ? 1 : [1, 0.15, 0.85, 0.3, 1][min(4, Int(q / 0.05))]
    case .tearOff: // the calendar block: pages tear off one by one, January first, and fly to their places
        let b = block(f), s = waveStart(k, of: n, from: 0.22, dur: 0.4), q = progress(t, s, 0.4), e = easeOutCubic(q)
        let side: CGFloat = k % 2 == 0 ? -1 : 1, scale = b.scale + (1 - b.scale) * e
        p.dx = (1 - e) * (b.center.x - f.midX)
        p.dy = (1 - e) * (b.center.y - f.midY) - 0.12 * bump(q) // lifted as it flies
        p.scaleX = scale
        p.scaleY = scale * (1 - 0.3 * bump(q)) // curled
        p.rotation = side * 0.5 * bump(q) + 0.02 * idle // then sways
        p.z = q <= 0 ? Double(100 - k) : q < 1 ? 300 : 0 // stacked with January on top, flying over everything
    case .slideIn: // film advance for any layout: in from alternating sides, overshooting a touch; then a slow push
        let s = waveStart(k, of: n, dur: 0.45), q = progress(t, s, 0.45), side: CGFloat = k % 2 == 0 ? -1 : 1
        p.dx = side * (1 - easeOutBack(q)) * 1.2
        p.opacity = q > 0 ? 1 : 0
        p.zoom = 1 + 0.04 * abs(idle)
    case .flipIn: // tear-off's page motion without the calendar: each cell drops from above, flipping open, then sways
        let s = waveStart(k, of: n, dur: 0.45), q = progress(t, s, 0.45), e = easeOutCubic(q), side: CGFloat = k % 2 == 0 ? -1 : 1
        p.dy = -(1 - e) * 0.3
        p.scaleY = max(0.001, easeOutBack(q))
        p.rotation = side * 0.3 * bump(q) + 0.02 * idle
        p.opacity = q > 0 ? 1 : 0
        p.z = q > 0 && q < 1 ? 300 : 0 // over the settled cells while it falls
    }
    return p
}

/// Where the tear-off calendar's block stands: a page `f` (unit canvas) shrunk or grown to half the canvas width, centred.
private func block(_ f: CGRect) -> (center: CGPoint, scale: CGFloat) { (CGPoint(x: 0.5, y: 0.56), 0.5 / max(f.width, 0.01)) }

private func overlayPose(_ m: Motion, title: Bool, index j: Int, t: Double, cover: Double) -> Pose {
    var p = Pose()
    let idle = idling(t, cover: cover, k: j + 3)
    if title {
        switch m {
        case .reveal: // lands, then a small pulse
            let s = 1 + 0.08 * bump(progress(t, 0.85, 0.3))
            p.scaleX = s; p.scaleY = s
        case .tearOff: // drops in once the pages are down
            let e = easeOutBack(progress(t, 0.85, 0.32))
            p.dy = (e - 1) * 0.12
            p.opacity = progress(t, 0.85, 0.08)
        case .toss, .filmAdvance, .slideIn, .flipIn:
            break
        }
        p.dy += 0.004 * idle
    } else { // stickers pop in last, then wiggle
        let e = progress(t, 0.8 + 0.04 * Double(min(j, 4)), 0.22) // the last done by 1.18 s
        p.scaleX = max(0.001, easeOutBack(e)); p.scaleY = p.scaleX
        p.opacity = e > 0 ? 1 : 0
        p.rotation = 0.15 * idle
    }
    return p
}

/// Draws the choreography's own layer at `t` on a canvas of `size` (top-left origin): under the cells (`over` false)
/// or over them. The preview's Canvas and the exporter both call this; nothing is drawn where `hasMotionLayer` is false.
func drawMotionLayer(_ m: Motion?, over: Bool, cells: [CGRect], t: Double, cover: Double, size: CGSize, in cg: CGContext) {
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
    case .filmAdvance:
        if over, t > 0.5, t < 1.15 { // a warm light leak sweeps across as the frames come on
            let q = progress(t, 0.5, 0.65), x = (-0.6 + 2.2 * q) * w
            cg.setAlpha(bump(q) * 0.55)
            let colors = [UIColor(red: 1, green: 0.55, blue: 0.2, alpha: 0), UIColor(red: 1, green: 0.45, blue: 0.25, alpha: 1),
                          UIColor(red: 1, green: 0.85, blue: 0.5, alpha: 0)].map(\.cgColor) as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.5, 1])!
            cg.drawLinearGradient(gradient, start: CGPoint(x: x - 0.35 * w, y: 0), end: CGPoint(x: x + 0.35 * w + 0.3 * h, y: 0.6 * h), options: [])
        }
        if over, ambientFade(t, cover: cover) > 0 { // grain once settled, a new scatter every frame
            cg.setAlpha(ambientFade(t, cover: cover) * 0.35)
            let frame = Int((t * 30).rounded())
            cg.setFillColor(UIColor.white.cgColor)
            for j in 0..<220 {
                let r = (0.8 + 1.6 * seeded(j, frame &* 3 &+ 1)) * w / 1080
                cg.fillEllipse(in: CGRect(x: seeded(j, frame &* 3 &+ 2) * w, y: seeded(j, frame &* 3 &+ 3) * h, width: r, height: r))
            }
        }
    case .tearOff:
        guard let first = cells.first else { return }
        let b = block(first), pw = first.width * b.scale * w, ph = first.height * b.scale * h
        let page = CGRect(x: b.center.x * w - pw / 2, y: b.center.y * h - ph / 2, width: pw, height: ph)
        if !over { // the backboard under the stack, gone once the last page has left
            cg.setAlpha(1 - progress(t, waveStart(cells.count - 1, of: cells.count, from: 0.22, dur: 0.4) + 0.1, 0.2))
            cg.setFillColor(UIColor(white: 0.18, alpha: 1).cgColor)
            cg.addPath(CGPath(roundedRect: page.insetBy(dx: -0.04 * pw, dy: -0.04 * pw), cornerWidth: 0.03 * pw, cornerHeight: 0.03 * pw, transform: nil))
            cg.fillPath()
            cg.setFillColor(UIColor(white: 0.32, alpha: 1).cgColor)
            cg.fill(CGRect(x: page.minX - 0.04 * pw, y: page.minY - 0.06 * pw, width: pw * 1.08, height: 0.08 * pw))
            return
        }
        // The "2026" cover page tears off first, curling up and away.
        let q = progress(t, 0.05, 0.3)
        cg.setAlpha(1 - q)
        cg.translateBy(x: page.midX + q * 0.35 * w, y: page.minY - q * 0.6 * h)
        cg.rotate(by: q * 0.9)
        cg.scaleBy(x: 1, y: 1 - 0.3 * bump(q))
        cg.setShadow(offset: CGSize(width: 0, height: 0.02 * pw), blur: 0.06 * pw, color: UIColor(white: 0, alpha: 0.4).cgColor)
        cg.addPath(tornPage(CGRect(x: -pw / 2, y: 0, width: pw, height: ph)))
        cg.setFillColor(cgColor(hex: "#F7F2EA"))
        cg.fillPath()
        cg.setShadow(offset: .zero, blur: 0)
        let year = NSAttributedString(string: String(Recap.year()), attributes: [.font: textFont(.strong, size: 0.36 * pw), .foregroundColor: UIColor(cgColor: cgColor(hex: "#1F1D1A"))])
        UIGraphicsPushContext(cg)
        year.draw(at: CGPoint(x: -year.size().width / 2, y: ph / 2 - year.size().height / 2))
        UIGraphicsPopContext()
    case .toss, .slideIn, .flipIn:
        break
    }
}

/// A calendar page `r` (top-left origin) whose top edge is torn along its perforation: small teeth.
func tornPage(_ r: CGRect) -> CGPath {
    let p = CGMutablePath(), teeth = 24, tooth = r.width / CGFloat(teeth)
    p.move(to: CGPoint(x: r.minX, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY))
    for j in 0..<teeth {
        p.addLine(to: CGPoint(x: r.minX + (CGFloat(j) + 0.5) * tooth, y: r.minY + tooth * (0.35 + 0.3 * seeded(j, 31))))
        p.addLine(to: CGPoint(x: r.minX + CGFloat(j + 1) * tooth, y: r.minY))
    }
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    p.closeSubpath()
    return p
}

/// Whether drawMotionLayer draws anything: the exporter skips the layer (and its drawing) otherwise.
func hasMotionLayer(_ m: Motion?, over: Bool, t: Double, cover: Double) -> Bool {
    switch m {
    case .reveal: !over && ambientFade(t, cover: cover) > 0
    case .filmAdvance: over && ((t > 0.5 && t < 1.15) || ambientFade(t, cover: cover) > 0)
    case .tearOff: over ? t < 0.35 : t < 1.1 // the cover page, then the backboard
    case .toss, .slideIn, .flipIn, nil: false
    }
}

/// The collage's length in seconds: the longest clip span up to `length`, or 2 s of stills; a moving collage lasts at
/// least 3 s, and 1 s past its entrance, so its cover comes after everything has settled.
func collageDuration(_ items: [CollageItem], length: Double, style: CollageStyle) -> Double {
    let spans = items.filter { $0.video != nil }.map { $0.trimEnd - $0.trimStart }
    let d = spans.isEmpty ? 2.0 : min(length, spans.max()!)
    return style.motion == nil ? d : max(d, 3, style.motionEnd + 1)
}

/// The key photo's time in a collage of `duration` seconds: its middle frame, or just after a later-ending entrance.
func coverTime(_ duration: Double, style: CollageStyle = CollageStyle()) -> Double {
    let middle = Double(max(1, Int((duration * 30).rounded())) / 2) / 30
    return style.motion == nil ? middle : max(middle, ((style.motionEnd + 0.1) * 30 - 1e-6).rounded(.up) / 30) // a whole frame
}

/// The preview's clock: `elapsed` seconds looped over the collage, or the settled `cover` under Reduce Motion.
func previewTime(elapsed: Double, duration: Double, cover: Double, reduceMotion: Bool) -> Double {
    reduceMotion ? cover : elapsed.truncatingRemainder(dividingBy: Double(max(1, Int((duration * 30).rounded()))) / 30)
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
