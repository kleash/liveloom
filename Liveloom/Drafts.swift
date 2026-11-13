import SwiftUI

/// A saved collage: `Application Support/Drafts/<id>/` holds the media copies, `thumb.jpg` and this as `draft.json`.
/// File names are relative to that folder, because the app container's path changes between installs.
struct Draft: Codable {
    struct Item: Codable {
        var file: String
        var isVideo, isLivePhoto: Bool
        var zoom: CGFloat
        var offset: CGPoint
        var trimStart, trimEnd: Double
        var filter: String?
        var brightness, contrast, saturation: Double
        var quarterTurns: Int
        var flipped: Bool
        var caption: Caption? // absent in drafts saved before captions
    }
    var id: UUID
    var saved: Date
    var items: [Item]
    var layout: Layout
    var aspect: CanvasAspect
    var spacing, cornerRadius: CGFloat
    var background: [CGFloat] // sRGB components
    var quality: ExportQuality
    var length: Double
    var overlays: [Overlay]? // absent in drafts saved before overlays
    var template: FreeTemplate? // a free template drawn instead of `layout`; absent for grids and in older drafts
    var titleSpace: TitleSpace? // absent in drafts saved before title space
    var titleSpaceSize: CGFloat? // absent in drafts saved before its size could be set (they had 14%)
    var mark: Bool? // absent in drafts saved before the mark (off)
    var start: CollageStyle.Start? // absent in drafts saved before One by one (together)
    var motion: Motion? // absent for a still collage and in older drafts
    var motionDuration: Double?, motionDelay: Double? // absent in drafts saved before they could be set (1.2 s, 0)
    var motionSpeed: MotionSpeed? // likewise (normal)

    var folder: URL { draftsFolder.appendingPathComponent(id.uuidString) }
    var style: CollageStyle {
        CollageStyle(spacing: spacing, cornerRadius: cornerRadius,
                     background: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: background) ?? UIColor.black.cgColor,
                     titleSpace: titleSpace ?? .none, titleSpaceSize: titleSpaceSize ?? TitleSpace.oldSize, mark: mark ?? false, start: start ?? .together, motion: motion,
                     motionDuration: motionDuration ?? settleTime, motionSpeed: motionSpeed ?? .normal, motionDelay: motionDelay ?? 0)
    }
}

let draftsFolder = URL.applicationSupportDirectory.appendingPathComponent("Drafts")

/// Saves the collage as draft `id` (a new draft when nil) and returns its id. Media is copied in (an APFS clone, so cheap);
/// files from an earlier save of the same draft are removed only after the new `draft.json` is in place.
@discardableResult
func saveDraft(id: UUID? = nil, items: [CollageItem], layout: Layout, aspect: CanvasAspect, style: CollageStyle,
               quality: ExportQuality, length: Double, overlays: [Overlay] = [], template: FreeTemplate? = nil) throws -> UUID {
    let fm = FileManager.default
    let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    var draft = Draft(id: id ?? UUID(), saved: Date(), items: [], layout: layout, aspect: aspect, spacing: style.spacing,
                      cornerRadius: style.cornerRadius,
                      background: style.background.converted(to: sRGB, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1],
                      quality: quality, length: length, overlays: overlays, template: template, titleSpace: style.titleSpace,
                      titleSpaceSize: style.titleSpaceSize, mark: style.mark, start: style.start, motion: style.motion,
                      motionDuration: style.motionDuration, motionDelay: style.motionDelay, motionSpeed: style.motionSpeed)
    let folder = draft.folder
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    do {
        for item in items {
            guard let source = item.video ?? item.still else { throw CollageError("An item has no media.") }
            let name = UUID().uuidString + "." + source.pathExtension
            try fm.copyItem(at: source, to: folder.appendingPathComponent(name))
            draft.items.append(Draft.Item(file: name, isVideo: item.video != nil, isLivePhoto: item.isLivePhoto, zoom: item.zoom,
                                          offset: item.offset, trimStart: item.trimStart, trimEnd: item.trimEnd, filter: item.filter,
                                          brightness: item.brightness, contrast: item.contrast, saturation: item.saturation,
                                          quarterTurns: item.quarterTurns, flipped: item.flipped, caption: item.caption))
        }
        if let thumb = items.first?.shown {
            let size = CGSize(width: 160, height: 160 * thumb.size.height / max(thumb.size.width, 1))
            try? UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { _ in thumb.draw(in: CGRect(origin: .zero, size: size)) }
                .write(to: folder.appendingPathComponent("thumb.jpg"))
        }
        try JSONEncoder().encode(draft).write(to: folder.appendingPathComponent("draft.json"), options: .atomic)
    } catch {
        // Keep the previous save intact: drop only what this attempt copied (or the whole folder if it was new).
        if id == nil { try? fm.removeItem(at: folder) } else { for item in draft.items { try? fm.removeItem(at: folder.appendingPathComponent(item.file)) } }
        throw error
    }
    let keep = Set(draft.items.map(\.file) + ["draft.json", "thumb.jpg"])
    for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where !keep.contains(url.lastPathComponent) {
        try? fm.removeItem(at: url)
    }
    return draft.id
}

/// Every readable draft, newest first.
// shortcut: a folder whose draft.json can't be read isn't listed (so it can't be deleted in the app); list it as damaged if that's ever seen.
func loadDrafts() -> [Draft] {
    let folders = (try? FileManager.default.contentsOfDirectory(at: draftsFolder, includingPropertiesForKeys: nil)) ?? []
    return folders.compactMap { try? JSONDecoder().decode(Draft.self, from: Data(contentsOf: $0.appendingPathComponent("draft.json"))) }
        .sorted { $0.saved > $1.saved }
}

func deleteDraft(_ id: UUID) {
    try? FileManager.default.removeItem(at: draftsFolder.appendingPathComponent(id.uuidString))
}

/// The draft's items, backed by fresh temporary copies of its media (so the collage's own cleanup never touches the draft).
func openDraft(_ draft: Draft) async throws -> [CollageItem] {
    guard draft.layout.cellCount == draft.items.count, draft.template.map({ $0.cells.count == draft.items.count }) ?? true
    else { throw CollageError("This draft is damaged: its layout doesn't match its items.") }
    let fm = FileManager.default
    var items: [CollageItem] = [], copies: [URL] = []
    do {
        for (k, d) in draft.items.enumerated() {
            let source = draft.folder.appendingPathComponent(d.file)
            guard fm.fileExists(atPath: source.path) else { throw CollageError("Item \(k + 1)'s media is missing from this draft.") }
            let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + source.pathExtension)
            try fm.copyItem(at: source, to: url)
            copies.append(url)
            var item: CollageItem
            do {
                item = d.isVideo ? try await CollageItem(video: url) : try CollageItem(still: url)
            } catch {
                throw CollageError("Item \(k + 1) of this draft couldn't be read: \(error.localizedDescription)")
            }
            item.isLivePhoto = d.isLivePhoto
            item.zoom = d.zoom; item.offset = d.offset; item.filter = d.filter
            item.brightness = d.brightness; item.contrast = d.contrast; item.saturation = d.saturation
            item.quarterTurns = d.quarterTurns; item.flipped = d.flipped
            item.caption = d.caption ?? Caption()
            if d.isVideo {
                item.trimStart = min(d.trimStart, item.duration); item.trimEnd = min(d.trimEnd, item.duration)
                if item.trimStart > 0 { item.thumb = try await CollageItem.frame(of: url, at: item.trimStart) } // as the editor leaves it
            }
            item.refreshPreview()
            items.append(item)
        }
    } catch {
        for url in copies { try? fm.removeItem(at: url) }
        throw error
    }
    return items
}

/// Deletes the temporary copies behind `items`.
func removeFiles(_ items: [CollageItem]) {
    for url in items.flatMap({ [$0.still, $0.video] }).compactMap({ $0 }) { try? FileManager.default.removeItem(at: url) }
}

/// Lists the drafts; tap opens one (asking first when the collage on screen has unsaved changes), swipe deletes it.
struct DraftsSheet: View {
    var unsaved = false
    let open: (Draft) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var drafts = loadDrafts()
    @State private var asking: Draft?

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(drafts.enumerated()), id: \.element.id) { i, draft in
                    Button {
                        if unsaved { asking = draft } else { dismiss(); open(draft) }
                    } label: {
                        HStack {
                            Image(uiImage: UIImage(contentsOfFile: draft.folder.appendingPathComponent("thumb.jpg").path) ?? UIImage())
                                .resizable().scaledToFill().frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 6))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text("\(draft.items.count) items")
                                Text(draft.saved.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("draft-\(i)")
                }
                .onDelete { offsets in
                    for i in offsets { deleteDraft(drafts[i].id) }
                    drafts.remove(atOffsets: offsets)
                }
            }
            .overlay {
                if drafts.isEmpty {
                    ContentUnavailableView("No Drafts", systemImage: "tray", description: Text("Save Draft, in the ••• menu, keeps a collage here to finish later."))
                }
            }
            .confirmationDialog("Open this draft?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                                titleVisibility: .visible, presenting: asking) { draft in
                Button("Discard changes and open", role: .destructive) { dismiss(); open(draft) }.accessibilityIdentifier("draftOpenDiscard")
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("The collage on screen has changes that aren't saved. Cancel, then Save Draft from the ••• menu to keep them.") }
            .navigationTitle("Drafts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
