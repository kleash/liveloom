// Copies Live Photo pairs (name.jpeg + name.mov) to <out-dir> with the photo's capture date moved to <start> plus one
// minute per file, in the order given, so the simulator's photo picker lists them last (newest), in that order.
// The date strings are patched in place (same length), so the image data and the Live Photo pairing metadata are
// untouched. Used by the screenshot steps in appstore/screenshots.md:
//   swift scripts/redate-media.swift <out-dir> "2026:12:01 09:00:00" a.jpeg b.jpeg ...
import Foundation
import ImageIO

let args = CommandLine.arguments
guard args.count > 3 else { print("usage: redate-media.swift <out-dir> <yyyy:MM:dd HH:mm:ss> <jpeg>..."); exit(1) }
let out = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let exifFmt = DateFormatter(), xmpFmt = DateFormatter()
for (f, s) in [(exifFmt, "yyyy:MM:dd HH:mm:ss"), (xmpFmt, "yyyy-MM-dd'T'HH:mm:ss")] { f.dateFormat = s; f.locale = Locale(identifier: "en_US_POSIX") }
guard let start = exifFmt.date(from: args[2]) else { print("bad date \(args[2])"); exit(1) }

func exifDate(_ url: URL) -> String? {
    guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
          let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return nil }
    return (p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String
}

for (i, path) in args.dropFirst(3).enumerated() {
    let src = URL(fileURLWithPath: path), date = start.addingTimeInterval(Double(i) * 60)
    guard let old = exifDate(src), let oldDate = exifFmt.date(from: old) else { print("no capture date in \(path)"); exit(1) }
    var data = try Data(contentsOf: src)
    for f in [exifFmt, xmpFmt] {
        let from = Data(f.string(from: oldDate).utf8), to = Data(f.string(from: date).utf8)
        while let r = data.range(of: from) { data.replaceSubrange(r, with: to) }
    }
    let dst = out.appendingPathComponent(src.lastPathComponent)
    try data.write(to: dst)
    let mov = src.deletingPathExtension().appendingPathExtension("mov"), movDst = out.appendingPathComponent(mov.lastPathComponent)
    try? FileManager.default.removeItem(at: movDst)
    try FileManager.default.copyItem(at: mov, to: movDst)
    let now = exifDate(dst)
    guard now == exifFmt.string(from: date) else { print("date not written for \(path): \(now ?? "nil")"); exit(1) } // self-check
    print("\(src.lastPathComponent): \(old) -> \(now!)")
}
