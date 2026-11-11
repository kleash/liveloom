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

    static func load() -> String? {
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
    var content: [[String: Any]] = []
    for (i, item) in items.enumerated() {
        let kind = item.video == nil ? "photo" : item.isLivePhoto ? "live photo" : "video"
        content.append(["type": "text", "text": String(format: "Item %d (%@, %.2f:1):", i, kind, item.shown.size.width / item.shown.size.height)])
        content.append(imageBlock(item))
    }
    let note = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    let choose = keep.map { " Choose the best \($0) of these \(items.count) items and arrange only those." } ?? ""
    content.append(["type": "text", "text": "Canvas \(aspect.rawValue)." + choose + (note.isEmpty ? "" : " \(note)")])
    return try messagesRequest(system: arrangementSystemPrompt, content: content, schema: arrangementSchema, apiKey: apiKey)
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

/// Validates `a` against `items` and returns the chosen items, reordered and cropped, with their layout; throws
/// (changing nothing) if invalid. Without `keep` every item must be used exactly once; with it, exactly `keep` distinct ones.
func applying(_ a: Arrangement, to items: [CollageItem], keep: Int? = nil) throws -> (items: [CollageItem], layout: Layout) {
    let order = a.bands.flatMap { $0.cells.map(\.item) }
    if let keep {
        guard order.count == keep, Set(order).count == keep, order.allSatisfy(items.indices.contains)
        else { throw CollageError("Claude didn't choose exactly \(keep) different photos") }
    } else {
        guard order.sorted() == Array(items.indices) else { throw CollageError("Claude's layout didn't use each photo exactly once") }
    }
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
