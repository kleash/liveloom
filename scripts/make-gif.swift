// Turns the start of a movie into a looping GIF (used for docs/assets/recap.gif from a Recap tear-off export).
//   swift scripts/make-gif.swift <movie> <out.gif> [width=360] [seconds=3.5] [fps=12]
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let a = CommandLine.arguments
guard a.count >= 3 else { print("usage: make-gif.swift <movie> <out.gif> [width] [seconds] [fps]"); exit(1) }
let width = a.count > 3 ? Double(a[3])! : 360, seconds = a.count > 4 ? Double(a[4])! : 3.5, fps = a.count > 5 ? Double(a[5])! : 12
let gen = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: a[1])))
gen.appliesPreferredTrackTransform = true
gen.maximumSize = CGSize(width: width, height: 10_000)
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = .zero
let n = Int(seconds * fps)
guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, UTType.gif.identifier as CFString, n, nil) else { exit(1) }
CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
let frame = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
for i in 0..<n {
    let image = try gen.copyCGImage(at: CMTime(seconds: Double(i) / fps, preferredTimescale: 600), actualTime: nil)
    CGImageDestinationAddImage(dest, image, frame)
}
guard CGImageDestinationFinalize(dest) else { print("can't write \(a[2])"); exit(1) }
print("\(n) frames -> \(a[2])")
