import Foundation
import Security
import UIKit

/// The user's Anthropic API key, kept only in this device's Keychain.
enum APIKeyStore {
    private static let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.kleash.liveloom.anthropic", kSecAttrAccount: "api-key"]

    static func save(_ key: String) throws {
        delete()
        var add = query
        add[kSecValueData] = Data(key.utf8)
        add[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw CollageError("Couldn't save the key in the Keychain.") }
    }

    #if DEBUG
    /// UI tests launch with -FakeClaudeKey to see the Claude extras without a key; `answer` never sends a request with it.
    static let fakeKey = "fake-key-for-ui-tests"
    #endif

    static func load() -> String? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-FakeClaudeKey") { return fakeKey }
        #endif
        var q = query
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}

/// Claude's answer, exactly as the JSON schema below shapes it.
struct Arrangement: Decodable {
    struct Cell: Decodable { let item: Int; let weight: Double; let zoom: Double; let offsetX: Double; let offsetY: Double }
    struct Band: Decodable { let weight: Double; let cells: [Cell] }
    let axis: String
    let bands: [Band]
    let reason: String
}

/// A JSON-schema object with every property required and nothing else allowed.
private func object(_ properties: [String: Any]) -> [String: Any] {
    ["type": "object", "properties": properties, "required": Array(properties.keys).sorted(), "additionalProperties": false]
}

private let arrangementSchema: [String: Any] = {
    let cell = object(["item": ["type": "integer"], "weight": ["type": "number"], "zoom": ["type": "number"],
                       "offsetX": ["type": "number"], "offsetY": ["type": "number"]])
    let band = object(["weight": ["type": "number"], "cells": ["type": "array", "items": cell]])
    return object(["axis": ["type": "string", "enum": ["rows", "columns"]], "bands": ["type": "array", "items": band], "reason": ["type": "string"]])
}()

private let arrangementSystemPrompt = """
You design photo collages. You receive numbered items (photos, videos, live photos; videos are shown by one frame) \
and the canvas aspect ratio, and you return a layout, the item placed in each cell, and a crop for each cell.

Layout model: "axis" is "rows" or "columns". With "rows", the bands are stacked top to bottom and each band's cells \
sit left to right. With "columns", the bands sit left to right and each band's cells are stacked top to bottom. \
Every "weight" is a relative size (a positive number): a band's weight sets its share of the canvas along the axis, \
and a cell's weight sets its share of its band. Keep every cell at least a tenth of the canvas side, and use at most \
4 cells per band.

Every item index from 0 to n-1 must appear in exactly one cell.

Crop: each item is first scaled to fill its cell completely (centred), then "zoom" enlarges it further (1 = no extra \
zoom, at most 4). "offsetX" and "offsetY" move the visible window within the enlarged item, each from -1 to 1: \
0 is centred; offsetX -1 shows the item's left edge and +1 its right edge; offsetY -1 shows its top edge and +1 its \
bottom edge. Use zoom 1 and offsets 0 unless the subject would otherwise be cut off or lost.

Aim for: cells whose shape matches the item's shape (portrait items in tall cells, landscape items in wide cells); \
the most striking item gets the most area; faces and main subjects stay fully inside their crop. \
Follow the user's instruction when one is given. Put a one-sentence explanation of your choices in "reason".

When asked to choose the best K items, use exactly K distinct items and leave the rest out. Best means: sharp, \
well exposed, with a clear subject; varied (no near-duplicates of each other); and shapes that fit the canvas together.
"""

/// The Messages API request for arranging `items` on a canvas of `aspect`.
/// With `keep`, Claude chooses that many of the items and arranges only those.
func arrangeRequest(items: [CollageItem], aspect: CanvasAspect, instruction: String, keep: Int? = nil, apiKey: String) throws -> URLRequest {
    var content = itemBlocks(items)
    let note = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    let choose = keep.map { " Choose the best \($0) of these \(items.count) items and arrange only those." } ?? ""
    content.append(["type": "text", "text": "Canvas \(aspect.rawValue)." + choose + (note.isEmpty ? "" : " \(note)")])
    return try messagesRequest(system: arrangementSystemPrompt, content: content, schema: arrangementSchema, apiKey: apiKey)
}

/// A numbered text label ("Item 0 (photo, 1.33:1):") and a preview image per item.
private func itemBlocks(_ items: [CollageItem]) -> [[String: Any]] {
    items.enumerated().flatMap { i, item in
        let kind = item.video == nil ? "photo" : item.isLivePhoto ? "live photo" : "video"
        return [["type": "text", "text": String(format: "Item %d (%@, %.2f:1):", i, kind, item.shown.size.width / item.shown.size.height)], imageBlock(item)]
    }
}

/// What the cell shows (the trim-start frame, with the item's edits) as a JPEG of at most 512 px.
private func imageBlock(_ item: CollageItem) -> [String: Any] {
    let thumb = item.shown
    let s = min(1, 512 / max(thumb.size.width, thumb.size.height))
    let size = CGSize(width: (thumb.size.width * s).rounded(), height: (thumb.size.height * s).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.7) { _ in
        thumb.draw(in: CGRect(origin: .zero, size: size))
    }
    return ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]]
}

/// A Messages API request with the app's headers and model, answering as JSON matching `schema`.
private func messagesRequest(system: String, content: [[String: Any]], schema: [String: Any], apiKey: String) throws -> URLRequest {
    var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 180)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "content-type")
    request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
    request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
    request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
        "model": "claude-opus-5-5",
        "max_tokens": 16000,
        "fallbacks": "default",
        "output_config": ["format": ["type": "json_schema", "schema": schema]],
        "system": system,
        "messages": [["role": "user", "content": content]],
    ] as [String: Any])
    return request
}

/// Sends the request and decodes Claude's arrangement; errors are user-facing and never contain the key.
func requestArrangement(_ request: URLRequest, session: URLSession = .shared) async throws -> Arrangement {
    try await answer(request, session: session)
}

/// Sends a Messages request and decodes the JSON text of Claude's answer; errors are user-facing and never contain the key.
private func answer<T: Decodable>(_ request: URLRequest, session: URLSession) async throws -> T {
    #if DEBUG
    if request.value(forHTTPHeaderField: "x-api-key") == APIKeyStore.fakeKey { throw CollageError("Test key: nothing was sent to Claude.") }
    #endif
    let (data, response) = try await session.data(for: request)
    let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else {
        switch status {
        case 401: throw CollageError("That API key was rejected")
        case 429: throw CollageError("Rate limited, try again shortly")
        default:
            let key = request.value(forHTTPHeaderField: "x-api-key") ?? ""
            let message = ((json?["error"] as? [String: Any])?["message"] as? String) ?? "Request failed (HTTP \(status))"
            throw CollageError(key.isEmpty ? message : message.replacingOccurrences(of: key, with: "•••"))
        }
    }
    switch json?["stop_reason"] as? String {
    case "refusal": throw CollageError("Claude declined this request")
    case "max_tokens": throw CollageError("Response was cut off")
    default: break
    }
    guard let blocks = json?["content"] as? [[String: Any]],
          let text = blocks.first(where: { $0["type"] as? String == "text" })?["text"] as? String,
          let answer = try? JSONDecoder().decode(T.self, from: Data(text.utf8))
    else { throw CollageError("Claude's answer couldn't be read") }
    return answer
}

private let captionSystemPrompt = """
You write captions for one photo, video or live photo (a video is shown by one frame) in a photo collage. Return exactly three different options in "captions". Each is at most 6 words, plain text, with no quotation marks. Use no hashtags and no emoji unless the user's instruction asks for them. Follow the user's instruction when one is given.
"""

/// The Messages API request for three caption ideas for `item`.
func captionRequest(item: CollageItem, instruction: String, apiKey: String) throws -> URLRequest {
    let kind = item.video == nil ? "photo" : item.isLivePhoto ? "live photo" : "video"
    let note = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    let content = [imageBlock(item), ["type": "text", "text": "Three short captions for this \(kind)." + (note.isEmpty ? "" : " \(note)")]]
    return try messagesRequest(system: captionSystemPrompt, content: content,
                               schema: object(["captions": ["type": "array", "items": ["type": "string"]]]), apiKey: apiKey)
}

/// Sends the request and returns up to three usable captions (non-empty, at most 6 words); throws if none is usable.
func requestCaptions(_ request: URLRequest, session: URLSession = .shared) async throws -> [String] {
    struct Ideas: Decodable { let captions: [String] }
    let ideas: Ideas = try await answer(request, session: session)
    let usable = ideas.captions.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty && $0.split(whereSeparator: \.isWhitespace).count <= 6 }
    guard !usable.isEmpty else { throw CollageError("Claude's captions couldn't be used") }
    return Array(usable.prefix(3))
}

/// Without `keep`, `order` must use each of `count` items exactly once; with it, exactly `keep` distinct ones.
private func checkOrder(_ order: [Int], count: Int, keep: Int?) throws {
    if let keep {
        guard order.count == keep, Set(order).count == keep, order.allSatisfy((0..<count).contains)
        else { throw CollageError("Claude didn't choose exactly \(keep) different photos") }
    } else {
        guard order.sorted() == Array(0..<count) else { throw CollageError("Claude's layout didn't use each photo exactly once") }
    }
}

/// Validates `a` against `items` and returns the chosen items, reordered and cropped, with their layout; throws
/// (changing nothing) if invalid. Without `keep` every item must be used exactly once; with it, exactly `keep` distinct ones.
func applying(_ a: Arrangement, to items: [CollageItem], keep: Int? = nil) throws -> (items: [CollageItem], layout: Layout) {
    try checkOrder(a.bands.flatMap { $0.cells.map(\.item) }, count: items.count, keep: keep)
    guard !a.bands.isEmpty, a.bands.allSatisfy({ !$0.cells.isEmpty }),
          a.bands.allSatisfy({ $0.weight > 0 && $0.weight.isFinite && $0.cells.allSatisfy { $0.weight > 0 && $0.weight.isFinite } })
    else { throw CollageError("Claude's layout had an empty band or a non-positive size") }
    guard a.bands.count <= 4, a.bands.allSatisfy({ $0.cells.count <= 4 }) else { throw CollageError("Claude's layout had more than 4 bands or 4 cells in a band") }

    let cells = a.bands.flatMap(\.cells)
    let arranged = cells.map { cell in
        var item = items[cell.item]
        item.zoom = min(max(cell.zoom.isFinite ? cell.zoom : 1, 1), 4)
        item.offset = CGPoint(x: min(max(cell.offsetX.isFinite ? cell.offsetX : 0, -1), 1), y: min(max(cell.offsetY.isFinite ? cell.offsetY : 0, -1), 1))
        return item
    }
    let bandWeights = Layout.clamped(a.bands.map { CGFloat($0.weight) })
    let layout = Layout(bandsAreRows: a.axis == "rows", bands: zip(a.bands, bandWeights).map { band, weight in
        Layout.Band(weight: weight, cells: Layout.clamped(band.cells.map { CGFloat($0.weight) }))
    })
    return (arranged, layout)
}

// MARK: Design with Claude

/// What a design sets, as ContentView holds it: the items in cell order, the grid (kept for the item count while a free
/// template shows), the free template, the style and the overlays. Also what each step of design Undo restores.
struct DesignState {
    var items: [CollageItem]
    var layout: Layout?
    var free: FreeTemplate?
    var style: CollageStyle
    var overlays: [Overlay]
}

/// Claude's design, exactly as designSchema shapes it; the current collage is described back to Claude the same way.
struct Design: Codable, Equatable {
    struct Cell: Codable, Equatable { var weight: Double }
    struct Band: Codable, Equatable { var weight: Double; var cells: [Cell] }
    struct Grid: Codable, Equatable { var axis: String; var bands: [Band] }
    struct Item: Codable, Equatable {
        var item: Int
        var zoom, offsetX, offsetY: Double
        var filter: String
        var brightness, contrast, saturation: Double
        var quarterTurns: Int
        var flipped: Bool
        var captionText, captionPosition, captionSize, captionLook: String
        var captionFont, captionColorHex: String? // absent counts as "" (the app's default)
        var captionX, captionY: Double? // absent: captionPosition's preset
    }
    struct Layer: Codable, Equatable {
        var kind, text, font, colorHex, background, place: String
        var x, y, size, rotation: Double
        var animation, shape: String
    }
    var layoutKind: String
    var grid: Grid
    var family: String
    var items: [Item]
    var overlays: [Layer]
    var backgroundHex, gradientHex: String
    var spacing, corners: Double
    var explanation: String
    var titleSpace: String? // a TitleSpace name; absent counts as none
    var titleSpaceSize: Double? // each band's height as a fraction of the canvas height; absent is the default
}

/// A filter's short name ("Mono" for CIPhotoEffectMono), "" for none.
private func filterName(_ filter: String?) -> String { filter.map { String($0.dropFirst("CIPhotoEffect".count)) } ?? "" }

private let designSchema: [String: Any] = {
    let number = ["type": "number"], string = ["type": "string"]
    func names(_ values: [String]) -> [String: Any] { ["type": "string", "enum": values] }
    let cell = object(["weight": number])
    let band = object(["weight": number, "cells": ["type": "array", "items": cell]])
    let grid = object(["axis": names(["rows", "columns"]), "bands": ["type": "array", "items": band]])
    let item = object([
        "item": ["type": "integer"], "zoom": number, "offsetX": number, "offsetY": number,
        "filter": names([""] + photoEffects.map(filterName)), "brightness": number, "contrast": number, "saturation": number,
        "quarterTurns": ["type": "integer"], "flipped": ["type": "boolean"], "captionText": string,
        "captionPosition": names(Caption.Position.allCases.map(\.rawValue)), "captionSize": names(Caption.Size.allCases.map(\.rawValue)),
        "captionLook": names(Overlay.Background.allCases.map(\.rawValue)), "captionFont": names([""] + Overlay.Font.allCases.map(\.rawValue)),
        "captionColorHex": string, "captionX": number, "captionY": number,
    ])
    let layer = object([
        "kind": names(["text", "emoji", "shape"]), "text": string, "font": names([""] + Overlay.Font.allCases.map(\.rawValue)),
        "colorHex": string, "background": names([""] + Overlay.Background.allCases.map(\.rawValue)),
        "place": names([""] + Overlay.Place.allCases.map(\.rawValue)), "x": number, "y": number, "size": number, "rotation": number,
        "animation": names(Overlay.Animation.allCases.map(\.rawValue)), "shape": names([""] + Overlay.Shape.allCases.map(\.rawValue)),
    ])
    return object([
        "layoutKind": names(["grid", "free"]), "grid": grid, "family": names([""] + FreeTemplate.Family.allCases.map(\.rawValue)),
        "items": ["type": "array", "items": item], "overlays": ["type": "array", "items": layer],
        "backgroundHex": string, "gradientHex": string, "spacing": number, "corners": number, "explanation": string,
        "titleSpace": names(TitleSpace.allCases.map(\.rawValue)), "titleSpaceSize": number,
    ])
}()

// One line per name the app supports; each switch is exhaustive, so a new case can't be left out of the prompt.
private extension FreeTemplate.Family {
    var looks: String {
        switch self {
        case .circles: "round photos in rows (staggered where that keeps them as large), sizes slightly varied."
        case .hearts: "heart-shaped photos, each tilted a little, alternating left and right."
        case .arches: "tall to squarish windows with a rounded top, in rows."
        case .honeycomb: "interlocking hexagons."
        case .blobs: "soft organic blob shapes, tilted, in staggered rows."
        case .polaroidScatter: "white polaroid frames with a thick bottom edge and a shadow, tilted and overlapping like prints on a table."
        case .polaroidStack: "prints with a thin white border, a tape strip on top and a shadow, alternately tilted and overlapping."
        case .diagonalBands: "full-bleed bands cut by parallel lines about 10 degrees off horizontal; past 6 items, two columns in a chevron."
        case .slantedGrid: "full-bleed rows split by zig-zag slanted lines."
        case .waveSplit: "full-bleed rows divided by gentle wave lines; past 5 items, two columns."
        case .filmStrip: "black film frames with sprocket holes, in tall strips (up to 4 strips side by side)."
        case .photoBooth: "white photo-booth strips, up to 4 side by side."
        }
    }
}

/// The item counts at which the family's photos stay large (FreeTemplate.Family.largePhotosUpTo, measured).
private func photoCounts(_ f: FreeTemplate.Family) -> String {
    f.largePhotosUpTo >= 12 ? "Photos stay large for 2 to 12 items."
        : "Best for 2 to \(f.largePhotosUpTo) items; with \(f.largePhotosUpTo + 1) or more its photos get small, so prefer grid or slantedGrid."
}

private func describe(_ font: Overlay.Font) -> String {
    switch font {
    case .classic: "bold sans serif, clean and neutral"
    case .modern: "heavy rounded sans serif, friendly"
    case .serif: "bold serif, editorial"
    case .elegant: "high-contrast bold Didone serif, fashion-magazine elegant"
    case .typewriter: "bold typewriter slab serif, a journal or travel note"
    case .strong: "extra-bold condensed geometric sans serif, poster-like and loud"
    case .marker: "handwritten marker"
    case .script: "flowing formal script, for short romantic words"
    case .retro: "wide engraved capitals (lower case shows as small capitals), vintage"
    case .mono: "bold monospaced, techy"
    }
}

private func describe(_ background: Overlay.Background) -> String {
    switch background {
    case .plain: "bare text, no effect. Only on a plain backdrop or in title space"
    case .solid: "an opaque rounded box in colorHex; the text is black or white, whichever reads on it"
    case .dark: "a dark translucent rounded box behind the text"
    case .light: "a light translucent rounded box behind the text"
    case .outline: "hollow letters, only their outline in colorHex. Only on a plain backdrop or in title space"
    case .neon: "letters in colorHex with a soft glow of the same colour; use a bright colour, best on dark backdrop"
    case .shadow: "no box; light text gets a dark shadow and dark text a light glow. Only on a plain backdrop or in title space"
    }
}

private func describe(_ shape: Overlay.Shape) -> String {
    switch shape {
    case .heart: "a filled heart"
    case .star: "a five-pointed star"
    case .arrow: "a block arrow pointing right (rotate it to aim)"
    case .bubble: "a speech bubble (an empty shape; put text over it as a separate overlay)"
    case .sparkle: "a four-pointed twinkle"
    case .tape: "a strip of washi tape, slightly see-through, about three times as wide as tall"
    }
}

private func describe(_ animation: Overlay.Animation) -> String {
    switch animation {
    case .none: "appears at once"
    case .fade: "fades in"
    case .slideUp: "fades in while sliding up a little"
    case .pop: "grows from nothing with a small bounce"
    case .typewriter: "text only: types itself out letter by letter"
    case .roll: "text only: rolls up like an odometer; a number such as a year counts up from the one before"
    case .countdown: "text only: a film leader counts 3, 2, 1, then the text flashes in"
    }
}

private func describeFilter(_ name: String) -> String {
    switch name {
    case "Mono": "black and white, even"
    case "Noir": "black and white, high contrast"
    case "Chrome": "punchy, saturated colour"
    case "Fade": "soft, faded colour"
    case "Instant": "warm instant-camera colour"
    case "Transfer": "warm vintage colour"
    default: "a photo effect"
    }
}

private let designSystemPrompt: String = {
    func list<T>(_ values: [T], _ line: (T) -> String) -> String { values.map { "- " + line($0) }.joined(separator: "\n") }
    let places = Overlay.Place.allCases.map { "\"\($0.rawValue)\" (\(Int(Overlay.centerY($0) * 100))% down)" }.joined(separator: ", ")
    return """
    You design short animated photo stories, collages in the style of social media stories, for the Liveloom app. You \
    receive numbered items (photos, videos and live photos; a video is shown by one frame), the canvas aspect ratio and \
    the user's brief, and you return one complete design as JSON. The app does all the drawing and animating from your \
    instructions; anything outside the ranges below is clamped, and unknown names fall back to defaults.

    What a trendy story means here: one clear focal photo that gets the most room or the most prominent place; a \
    cohesive palette taken from the photos themselves, so the background, text and sticker colours pick up their tones; \
    one short title; a few restrained stickers that support the photos rather than cover them; entrance animations that \
    suit a short loop (the story lasts 3 to 30 seconds and repeats). Prefer legible contrast between text and what is \
    behind it, keep text and stickers clear of faces where you can tell, and let the photos stay the main thing.

    Layout. "layoutKind" is "grid" or "free".

    Grid ("layoutKind": "grid"; set "family" to ""). "grid.axis" is "rows" or "columns". With "rows", the bands are \
    stacked top to bottom and each band's cells sit left to right. With "columns", the bands sit left to right and each \
    band's cells are stacked top to bottom. Every "weight" is a relative size (a positive number): a band's weight sets \
    its share of the canvas along the axis, and a cell's weight sets its share of its band. Keep every cell at least a \
    tenth of the canvas side. Use 1 to 4 bands and 1 to 4 cells per band, with exactly one cell per item you use. \
    "spacing" is the gap between cells and "corners" the cells' corner radius, both in points on a canvas 390 points \
    wide: spacing 0 to 24, corners 0 to 40. "backgroundHex" shows in the gaps; a grid has no gradient, so set \
    "gradientHex" to "".

    Free template ("layoutKind": "free"; set "grid" to {"axis": "rows", "bands": []} and spacing and corners to 0). Name \
    one family in "family"; the app generates its cells for the number of items. Cells come in reading order (rows top \
    to bottom, left to right), except the film strip, the photo booth and diagonal bands with more than 6 items, which \
    go column by column. "backgroundHex" is the backdrop colour and "gradientHex" an optional second colour for a top \
    to bottom gradient ("" for a solid backdrop). The families:
    \(list(FreeTemplate.Family.allCases) { "\($0.rawValue): \($0.looks) \(photoCounts($0)) Default backdrop \($0.background.joined(separator: " to "))." })

    Title space. "titleSpace" is "none", "header", "footer" or "both": a band of plain backdrop kept free of photos at \
    the top, the bottom or both; the grid or free template is laid out in the rest. "titleSpaceSize" is each band's \
    height as a fraction of the canvas height, from \(TitleSpace.sizes.lowerBound) to \(TitleSpace.sizes.upperBound) \
    (both bands are the same height). Size it to the title you write, so the band holds the title with a little \
    padding and no more: roughly the text's height plus 0.02. A one-line title of "size" s is about \
    1.25 × s × (canvas width / canvas height) high, so a 0.1 title on 9:16 needs about 0.09, on 1:1 about 0.145. \
    When you add a title, reserve title space for it ("header" or "footer", or "both" for a title and a subtitle) and \
    place the title there with "place" "Header" or "Footer", which centre it in the band; keep it to one line, size \
    at most 0.08 on 1:1 and 4:5 or 0.11 on 9:16. Without a title, use "none" so the photos get the whole canvas \
    ("titleSpaceSize" is then ignored).

    Items. "items" has one entry per cell, in cell order (a grid band by band, then cell by cell within each band; a \
    free template in the order above). "item" is the item's number. Every item number from 0 to n-1 must appear exactly \
    once, unless you are asked to choose the best K items: then use exactly K different items and leave the rest out. \
    Best means sharp, well exposed, with a clear subject; varied (no near-duplicates of each other); and shapes that fit \
    the canvas together.
    Crop: each item is first scaled to fill its cell completely (centred), then "zoom" enlarges it further (1 = no \
    extra zoom, at most 4). "offsetX" and "offsetY" move the visible window within the enlarged item, each from -1 to 1: \
    0 is centred; offsetX -1 shows the item's left edge and +1 its right edge; offsetY -1 shows its top edge and +1 its \
    bottom edge. Use zoom 1 and offsets 0 unless the subject would otherwise be cut off or lost. Put portrait items in \
    tall cells and landscape items in wide cells where you can.
    "filter" is "" for none, or one of:
    \(list(photoEffects.map(filterName)) { "\($0): \(describeFilter($0))" })
    Colour: "brightness" from -0.5 to 0.5 (0 leaves it unchanged), "contrast" from 0.5 to 1.5 (1 unchanged), \
    "saturation" from 0 to 2 (1 unchanged, 0 is black and white). Use small adjustments that help the photos sit \
    together, or leave 0, 1 and 1.
    "quarterTurns" turns the item clockwise by that many quarter turns (0 to 3) and "flipped" mirrors it left to right; \
    leave 0 and false unless an item is clearly sideways.
    Caption: optional text on the item's own cell. "captionText" is at most 6 words, "" for none. "captionPosition": \
    \(Caption.Position.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")). "captionSize": \
    \(Caption.Size.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")) (small, medium, large, relative to the \
    cell). "captionLook" is one of the text backgrounds below (default "Shadow").
    "captionFont" is "" for the app's semibold sans serif, or one of the overlay fonts below. "captionColorHex" is the \
    text colour, "" for the look's own (white, or black on the light box). "captionX" and "captionY" place the caption's \
    centre in its cell, each 0 to 1 from the cell's top-left corner; the caption is kept inside the cell, so captionY 0 \
    hugs the top and 1 the bottom. Each position has its preset: \
    \(Caption.Position.allCases.map { "\($0.rawValue) is \($0.point.x), \($0.point.y)" }.joined(separator: "; ")). Use the preset \
    of "captionPosition" unless the caption must move, for example off a face.
    Use captions sparingly; the title belongs in an overlay.

    Overlays. "overlays" is drawn over the whole collage, in order (later ones on top), at most 8. "kind" is "text", \
    "emoji" or "shape".
    - text: "text" is at most 8 words, on up to 3 lines (separated by \\n); "colorHex" is the text colour; "font" and \
    "background" as below.
    - emoji: "text" is a single emoji, as a sticker.
    - shape: a drawn sticker; "shape" as below and "colorHex" its fill.
    Fonts:
    \(list(Overlay.Font.allCases) { "\($0.rawValue): \(describe($0))" })
    Text backgrounds:
    \(list(Overlay.Background.allCases) { "\($0.rawValue): \(describe($0))" })
    Shapes:
    \(list(Overlay.Shape.allCases) { "\($0.rawValue): \(describe($0))" })
    Legibility: text over photos must have a box ("Dark box", "Light box" or "Solid box") or sit in the reserved title \
    space; never place text across two photos; keep text off faces.
    Placement: "place" \(places) centres the overlay across the canvas at that height; with "place" "" its centre is \
    "x", "y" in the unit canvas (0 to 1 each, from the top-left corner). "size" is a fraction of the canvas width from \
    0.02 to 0.6: the font size for text and emoji (a title is typically 0.07 to 0.12, an emoji sticker 0.08 to 0.18) \
    and the width for shapes (typically 0.1 to 0.3). "rotation" is in degrees clockwise, -180 to 180; a tilt of a few \
    degrees looks hand-placed. "animation" is how it enters at the start of the story:
    \(list(Overlay.Animation.allCases) { "\($0.rawValue): \(describe($0))" })
    All entrances start together at the beginning of the story and take under a second.

    Colours are "#RRGGBB" hex. Fill every field of every object; a field that doesn't apply carries "" or 0 (for \
    example "shape" "" on a text overlay, "font" "" on a shape, "family" "" on a grid).

    Rules: use every item number exactly once (or exactly K when choosing the best K); at most 8 overlays; captions at \
    most 6 words; title and other overlay texts at most 8 words; no hashtags; emoji stickers are welcome; keep text \
    off faces; text over photos needs a box, otherwise put it in title space; never across two photos; prefer legible \
    contrast; with many items choose a family whose photos stay large at that count, or a grid.

    Follow the user's brief. With a change request you also get the current design (which includes any changes the \
    user made by hand): change what it asks and keep the rest. Overlays the user placed by hand are kept by the app \
    as they are; leave room for them and don't repeat them.

    Put one or two plain sentences for the user in "explanation": the focal photo, the palette and the mood you chose.
    """
}()

private func jsonText<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(value), as: UTF8.self)
}

/// The Messages API request for a whole design of `state`'s items on `aspect`. With `change`, it is a Refine: the
/// current design (with the user's hand edits) and the change request go along. With `keep`, Claude uses only that many.
func designRequest(_ state: DesignState, aspect: CanvasAspect, brief: String, change: String? = nil, keep: Int? = nil, apiKey: String) throws -> URLRequest {
    let text = { (s: String) -> [String: Any] in ["type": "text", "text": s] }
    var content = itemBlocks(state.items)
    let choose = keep.map { " Choose the best \($0) of these \(state.items.count) items and design with only those." } ?? ""
    content.append(text("Canvas \(aspect.rawValue)." + choose))
    let note = brief.trimmingCharacters(in: .whitespacesAndNewlines)
    content.append(text(note.isEmpty ? "Brief: none given; choose what suits the photos." : "Brief: \(note)"))
    let byHand = state.overlays.filter { $0.byClaude != true }
    if !byHand.isEmpty {
        content.append(text("Overlays the user placed by hand (kept as they are): " + (try jsonText(byHand.map(layer)))))
    }
    if let change {
        content.append(text("Current design (JSON): " + (try jsonText(design(of: state)))))
        content.append(text("Change request: " + change.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
    return try messagesRequest(system: designSystemPrompt, content: content, schema: designSchema, apiKey: apiKey)
}

/// Sends the request and decodes Claude's design; errors are user-facing and never contain the key.
func requestDesign(_ request: URLRequest, session: URLSession = .shared) async throws -> Design {
    try await answer(request, session: session)
}

private func layer(_ o: Overlay) -> Design.Layer {
    Design.Layer(kind: o.kind.rawValue, text: o.text, font: o.font.rawValue, colorHex: o.color, background: o.background.rawValue, place: "",
                 x: o.center.x, y: o.center.y, size: o.size, rotation: o.rotation, animation: o.animation.rawValue, shape: o.shape.rawValue)
}

/// `state` described as a design: what Refine sends, and what applying reproduces. Only Claude's own overlays are listed
/// (applying keeps the user's anyway).
func design(of state: DesignState, explanation: String = "") -> Design {
    let free = state.free.flatMap { $0.cells.count == state.items.count ? $0 : nil } // as ContentView's `collage` draws it
    let grid = free == nil ? state.layout.map { l in
        Design.Grid(axis: l.bandsAreRows ? "rows" : "columns", bands: l.bands.map { b in Design.Band(weight: b.weight, cells: b.cells.map { Design.Cell(weight: $0) }) })
    } : nil
    return Design(
        layoutKind: free == nil ? "grid" : "free", grid: grid ?? Design.Grid(axis: "rows", bands: []), family: free?.family.rawValue ?? "",
        items: state.items.enumerated().map { k, item in
            Design.Item(item: k, zoom: item.zoom, offsetX: item.offset.x, offsetY: item.offset.y, filter: filterName(item.filter),
                        brightness: item.brightness, contrast: item.contrast, saturation: item.saturation, quarterTurns: item.quarterTurns,
                        flipped: item.flipped, captionText: item.caption.text, captionPosition: item.caption.position.rawValue,
                        captionSize: item.caption.size.rawValue, captionLook: item.caption.look.rawValue,
                        captionFont: item.caption.font?.rawValue ?? "", captionColorHex: item.caption.color ?? "",
                        captionX: item.caption.point.x, captionY: item.caption.point.y)
        },
        overlays: state.overlays.filter { $0.byClaude == true }.map(layer),
        backgroundHex: free?.background.first ?? Overlay.hex(state.style.background),
        gradientHex: free.flatMap { $0.background.count > 1 ? $0.background[1] : nil } ?? "",
        spacing: state.style.spacing, corners: state.style.cornerRadius, explanation: explanation, titleSpace: state.style.titleSpace.rawValue,
        titleSpaceSize: state.style.titleSpaceSize)
}

private func clamp(_ v: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
    v.isFinite ? min(max(v, range.lowerBound), range.upperBound) : fallback
}

/// "#RRGGBB" (upper case) for a six-digit hex colour with or without "#"; nil otherwise.
private func safeHex(_ s: String) -> String? {
    let t = s.trimmingCharacters(in: .whitespaces).uppercased(), digits = t.hasPrefix("#") ? String(t.dropFirst()) : t
    return digits.count == 6 && digits.allSatisfy(\.isHexDigit) ? "#" + digits : nil
}

/// `s` trimmed and cut to its first `words` words (then joined by spaces), and to at most `lines` lines.
private func limited(_ s: String, words: Int, lines: Int) -> String {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines), w = t.split(whereSeparator: \.isWhitespace)
    if w.count > words { return w.prefix(words).joined(separator: " ") }
    return t.split(separator: "\n", omittingEmptySubsequences: false).prefix(lines).joined(separator: "\n")
}

/// `state` after design `d`, made with the app's own types so the preview, exports and drafts need nothing new. Throws,
/// changing nothing, on a structural problem (item numbers, layout kind, family, grid shape); everything else is made
/// safe: numbers clamped, unknown names defaulted, long text cut, overlays past 8 dropped, bad colours defaulted, bare
/// text centred on a photo given a bar. The
/// user's own overlays are kept on top of Claude's new ones; Claude's earlier ones are replaced.
func applying(_ d: Design, to state: DesignState, aspect: CanvasAspect, keep: Int? = nil) throws -> DesignState {
    try checkOrder(d.items.map(\.item), count: state.items.count, keep: keep)
    let n = d.items.count
    var out = state
    let space = TitleSpace(rawValue: d.titleSpace ?? "") ?? .none
    let range = Double(TitleSpace.sizes.lowerBound)...Double(TitleSpace.sizes.upperBound)
    let spaceSize = CGFloat(clamp(d.titleSpaceSize ?? TitleSpace.defaultSize, range, TitleSpace.defaultSize))
    out.style.titleSpace = space
    out.style.titleSpaceSize = spaceSize
    switch d.layoutKind {
    case "grid":
        let bands = d.grid.bands
        guard !bands.isEmpty, bands.allSatisfy({ !$0.cells.isEmpty }) else { throw CollageError("Claude's grid had no cells or an empty band") }
        guard bands.count <= 4, bands.allSatisfy({ $0.cells.count <= 4 }) else { throw CollageError("Claude's layout had more than 4 bands or 4 cells in a band") }
        guard bands.reduce(0, { $0 + $1.cells.count }) == n else { throw CollageError("Claude's grid didn't have one cell per photo") }
        let weight = { (w: Double) in CGFloat(w > 0 && w.isFinite ? w : 1) }
        out.layout = Layout(bandsAreRows: d.grid.axis != "columns", bands: zip(bands, Layout.clamped(bands.map { weight($0.weight) })).map { band, w in
            Layout.Band(weight: w, cells: Layout.clamped(band.cells.map { weight($0.weight) }))
        })
        out.free = nil
        out.style.background = cgColor(hex: safeHex(d.backgroundHex) ?? "#000000")
        out.style.spacing = clamp(d.spacing, 0...24, 2)
        out.style.cornerRadius = clamp(d.corners, 0...40, 0)
    case "free":
        guard let family = FreeTemplate.Family(rawValue: d.family) else { throw CollageError("Claude chose a template the app doesn't have") }
        // The same family keeps its cells, so cells the user moved with Arrange stay where they are.
        var t = state.free.flatMap { $0.family == family && $0.cells.count == n && $0.aspect == aspect && $0.space == space
            && (space == .none || $0.spaceSize == spaceSize) ? $0 : nil }
            ?? FreeTemplate(family, count: n, aspect: aspect, titleSpace: space, titleSpaceSize: spaceSize)
        t.background = [safeHex(d.backgroundHex) ?? family.background[0]] + (safeHex(d.gradientHex).map { [$0] } ?? [])
        out.free = t
        if state.layout?.cellCount != n { out.layout = Layout.templates(count: n).first }
    default:
        throw CollageError("Claude's design had no usable layout")
    }

    out.items = d.items.map { c in
        var item = state.items[c.item]
        item.zoom = clamp(c.zoom, 1...4, 1)
        item.offset = CGPoint(x: clamp(c.offsetX, -1...1, 0), y: clamp(c.offsetY, -1...1, 0))
        item.filter = photoEffects.first { filterName($0) == c.filter }
        item.brightness = clamp(c.brightness, -0.5...0.5, 0)
        item.contrast = clamp(c.contrast, 0.5...1.5, 1)
        item.saturation = clamp(c.saturation, 0...2, 1)
        item.quarterTurns = min(max(c.quarterTurns, 0), 3)
        item.flipped = c.flipped
        item.caption = Caption(text: limited(c.captionText, words: 6, lines: 2), position: Caption.Position(rawValue: c.captionPosition) ?? .bottom,
                               size: Caption.Size(rawValue: c.captionSize) ?? .medium, look: Overlay.Background(named: c.captionLook) ?? .shadow,
                               font: Overlay.Font(named: c.captionFont ?? ""), color: safeHex(c.captionColorHex ?? ""))
        // A point off the position's preset is a free position.
        let point = CGPoint(x: clamp(c.captionX ?? .nan, 0...1, item.caption.position.point.x), y: clamp(c.captionY ?? .nan, 0...1, item.caption.position.point.y))
        item.caption.center = point == item.caption.position.point ? nil : point
        item.refreshPreview()
        return item
    }

    let designed = d.overlays.compactMap { l -> Overlay? in
        let kind = Overlay.Kind(rawValue: l.kind) ?? .text
        let text = kind == .emoji ? lastEmoji(l.text) ?? "" : kind == .text ? limited(l.text, words: 8, lines: 3) : ""
        guard kind == .shape || !text.isEmpty else { return nil } // nothing to draw
        let animation = Overlay.Animation(rawValue: l.animation) ?? .none
        return Overlay(kind: kind, text: text, font: Overlay.Font(named: l.font) ?? .classic, shape: Overlay.Shape(rawValue: l.shape) ?? .heart,
                       color: safeHex(l.colorHex) ?? "#FFFFFF", background: Overlay.Background(named: l.background) ?? .shadow,
                       center: Overlay.Place(rawValue: l.place).map { CGPoint(x: 0.5, y: Overlay.centerY($0, titleSpace: space, size: spaceSize)) }
                           ?? CGPoint(x: clamp(l.x, 0...1, 0.5), y: clamp(l.y, 0...1, 0.5)),
                       size: clamp(l.size, 0.02...0.6, 0.08), rotation: l.rotation.isFinite ? remainder(l.rotation, 360) : 0,
                       animation: [.typewriter, .roll, .countdown].contains(animation) && kind != .text ? .none : animation, byClaude: true)
    }
    // Bare text centred on a photo gets a bar, so it reads whatever the photo shows.
    let photos = placedCells(out.free.map { .free($0) } ?? .grid(out.layout?.rects ?? []), in: aspect.size, style: out.style).map(\.photo)
    let safe = designed.map { o in
        var o = o
        let c = CGPoint(x: o.center.x * aspect.size.width, y: o.center.y * aspect.size.height)
        if o.kind == .text, [.plain, .shadow, .outline].contains(o.background), photos.contains(where: { $0.contains(c) }) { o.background = o.isLight ? .dark : .light }
        return o
    }
    out.overlays = Array(safe.prefix(8)) + state.overlays.filter { $0.byClaude != true }
    return out
}

/// Design Undo's stack: the state before each design, oldest first; past `limit` the oldest is dropped.
struct DesignHistory<Entry> {
    private(set) var entries: [Entry] = []
    var limit = 10
    var isEmpty: Bool { entries.isEmpty }

    /// Adds `entry` and returns the oldest one if it no longer fits.
    mutating func push(_ entry: Entry) -> Entry? {
        entries.append(entry)
        return entries.count > limit ? entries.removeFirst() : nil
    }

    mutating func pop() -> Entry? { entries.popLast() }
}
