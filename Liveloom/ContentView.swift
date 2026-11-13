import Photos
import StoreKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@main
struct LiveloomApp: App {
    init() { removeStaleExportFrames() } // nothing is exporting yet, so any intermediates are a killed export's
    var body: some Scene { WindowGroup { ContentView().preferredColorScheme(.dark).tint(.loomMagenta) } } // dark flatters the photos
}

struct ContentView: View {
    static let prompt = "Choose 2 to 12 photos, Live Photos or videos."
    static let hint = "Tap a photo to edit it. Hold and drag it onto another to swap. Drag the white bars to resize."
    static let freeHint = "Tap a photo to edit it. Hold and drag it onto another to swap." // templates have no bars
    @State private var selection: [PhotosPickerItem] = []
    @State private var items: [CollageItem] = []
    @State private var templates: [Layout] = [] // saved, then generated, for the current item count
    @State private var saved = Layout.saved()
    @State private var layout: Layout? // the grid; kept for the item count while a free template is shown
    @State private var free: FreeTemplate? // a free (non-grid) template, drawn instead of `layout` when set
    @State private var category = TemplateCategory.grid
    @State private var adjustOn = false // drags and pinches on the preview adjust crops, captions and free-template cells
    @State private var selectedFrame: Int? // Adjust on a free template: the cell showing its move and resize handles
    @GestureState private var cropStart: (zoom: CGFloat, offset: CGPoint)? // the crop as the current Adjust gesture found it
    @GestureState private var captionStart: CGRect? // the caption's bar as the current drag found it
    @State private var aspect = CanvasAspect.story
    @State private var style = CollageStyle()
    @State private var editing: Int?
    @State private var swapFrom: Int? // Swap from the editor: the cell waiting for the user to tap the one to swap with
    @State private var showCreator = false
    @State private var progress: Double?
    @State private var status = ContentView.prompt
    @State private var savedAs: String? // "Live Photo" or "Video" while the result screen shows `exported`
    @State private var showClaudeSettings = false
    @State private var hasKey = APIKeyStore.load() != nil
    @State private var instruction = ""
    @State private var keepBest = false
    @State private var keep = 6
    @State private var arranging = false
    @State private var claudeNote = ""
    @State private var undo: (items: [CollageItem], layout: Layout?, selection: [PhotosPickerItem], free: FreeTemplate?)?
    @State private var loadedSelection: [PhotosPickerItem] = [] // the picks the items already reflect, so setting `selection` to it doesn't reload
    @State private var pickOf: [UUID: PhotosPickerItem] = [:] // each loaded item's pick, by item id
    @State private var exported: [URL] = [] // the last export's files, kept while the result screen shows them
    @State private var tab: EditorTab? // the open panel above the toolbar
    @State private var panelHeight: CGFloat = 0 // the open panel's content, so a short one takes only its height
    @State private var quality = ExportQuality.hd
    @State private var length = 3.0
    @State private var draftID: UUID? // the open draft; Save Draft updates it
    @State private var showDrafts = false
    @State private var exportTask: Task<Void, Never>?
    @State private var loading: [(kind: String, item: CollageItem?)] = [] // the picks being loaded, each item set once ready
    @State private var loadingAdds = false // `loading` holds only picks being added; the collage stays on screen
    @State private var stage = "" // the export stage, from the exporter
    @State private var overlays: [Overlay] = [] // text and stickers over the whole collage
    @State private var selectedOverlay: UUID?
    @State private var editingOverlay: UUID? // a sticker in its editor sheet
    @State private var editingText: TextTarget? // text or a caption in the text panel, under the preview
    @State private var overlayPlay: Date? // when the editor's Play started the entrance animations on the preview
    @State private var proxies: [UUID: URL] = [:] // small upright copies of clips, by item id, for the moving preview
    @State private var showDesign = false
    @State private var designing = false // `arranging` is also set, so the same waiting state and locks apply
    @State private var brief = ""
    @State private var changeRequest = ""
    @State private var designNote = "" // Claude's explanation of the design on screen
    @State private var designs = DesignHistory<(state: DesignState, selection: [PhotosPickerItem], note: String)>()
    @State private var haptic = Haptic()
    @AppStorage("seenIntro") private var seenIntro = false
    @State private var showAbout = false
    @AppStorage("saveCount") private var saveCount = 0 // successful saves, for the rating prompt
    @AppStorage("reviewAskedVersion") private var reviewAskedVersion = ""
    @Environment(\.requestReview) private var requestReview
    @State private var recapPicking = false // the picker opened by the Recap preset
    @State private var recapPending: Recap.Design? // the next full load becomes this recap
    @State private var recap: Recap.Design? // the Recap design on screen: its picker and the highlight cover show
    @State private var recapPlaced: [UUID] = [] // the overlays it put down, its title first
    @State private var replayIntro = false // Show intro, once the About sheet has gone
    @State private var confirmNew = false // New collage with unsaved changes asks first
    @State private var cleanPrint: String? // `fingerprint` at the last export, draft save or draft open
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motionStart = Date.now // the preview's choreography plays from here; Replay resets it

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let wide = geo.size.width > geo.size.height // landscape and iPad landscape: the panel sits beside the preview
                Group {
                    if let layout, editable {
                        if wide {
                            HStack(spacing: 14) {
                                stage(layout)
                                VStack(spacing: 10) {
                                    Spacer(minLength: 0)
                                    panel(maxHeight: geo.size.height - 90)
                                    mainToolbar
                                }
                                .frame(width: min(400, max(360, geo.size.width * 0.42))) // the toolbar needs ~360 pt (small iPad windows, iPhone SE)
                            }
                        } else {
                            VStack(spacing: 10) {
                                stage(layout)
                                // A short window (iPhone Duo's cover screen, iPhone SE) keeps ~400 pt for the preview and toolbar; a
                                // tall one (iPad) gives the panel no more than 380 pt, so the collage stays large.
                                panel(maxHeight: max(120, min(geo.size.height * 0.42, geo.size.height - 400, 380)))
                                mainToolbar
                            }
                            .frame(maxWidth: 720)
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        startView(wide: wide)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
            .accessibilityHidden(editingText != nil)
            .overlay { if let target = editingText, let layout { textEditor(target, layout) } }
            .toolbar(editingText == nil ? .automatic : .hidden, for: .navigationBar)
            .background { LoomBackdrop(paused: progress != nil || savedAs != nil || editingText != nil) }
            .navigationTitle("Liveloom")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("Liveloom").loomTitle(.title2).accessibilityAddTraits(.isHeader) }
                ToolbarItem(placement: .topBarLeading) { Button { showAbout = true } label: { Label("About", systemImage: "info.circle") }
                    .accessibilityIdentifier("aboutButton") }
                if hasKey { // without a key Claude stays out of sight; About is the way in
                    ToolbarItem { Button { showClaudeSettings = true } label: { Label("Claude", systemImage: "sparkles") }
                        .accessibilityIdentifier("claudeSettingsButton") }
                }
            }
            .fullScreenCover(isPresented: Binding(get: { savedAs != nil }, set: { if !$0 { savedAs = nil } }), onDismiss: { removeExported(); askForReviewSoon() }) {
                ResultView(kind: savedAs ?? "", files: exported, aspect: status.hasPrefix("Recap Reel") ? 9 / 16 : aspect.size.width / aspect.size.height, status: status, makeAnother: startOver)
            }
            // Closing a sticker's sheet deselects it too, so the next tap on a photo opens that photo.
            .sheet(isPresented: Binding(get: { editingOverlay != nil }, set: { if !$0 { editingOverlay = nil; selectedOverlay = nil } })) {
                if let k = overlays.firstIndex(where: { $0.id == editingOverlay }) {
                    // An edit by hand makes it the user's, so the next design keeps it.
                    OverlayEditor(overlay: Binding(get: { overlays[k] }, set: { overlays[k] = $0; overlays[k].byClaude = nil }), play: { overlayPlay = Date() }) {
                        overlays.remove(at: k)
                        editingOverlay = nil
                        selectedOverlay = nil
                    }
                }
            }
            .sheet(isPresented: $showDesign) {
                DesignSheet(brief: $brief, change: $changeRequest, explanation: designNote, designed: !designs.isEmpty,
                            generate: { showDesign = false; Task { await design(refine: false) } },
                            refine: { showDesign = false; Task { await design(refine: true) } },
                            undo: undoDesign)
            }
            .sheet(isPresented: $showAbout, onDismiss: {
                hasKey = APIKeyStore.load() != nil // a key may have been added from About
                if replayIntro { replayIntro = false; seenIntro = false }
            }) {
                AboutView { replayIntro = true }
            }
            .sheet(isPresented: $showDrafts) {
                DraftsSheet(unsaved: !items.isEmpty && fingerprint != cleanPrint) { draft in Task { await open(draft) } }
            }
            .sheet(isPresented: $showClaudeSettings, onDismiss: { hasKey = APIKeyStore.load() != nil }) { ClaudeSettings() }
            .onChange(of: hasKey) { if !hasKey, tab == .magic { tab = nil } }
            .sheet(isPresented: $showCreator) {
                TemplateCreator(draft: layout ?? Layout(bandsAreRows: true, bands: [.init(weight: 1, cells: [1, 1])]),
                                aspect: aspect.size.width / aspect.size.height) { new in
                    saved.append(new)
                    Layout.setSaved(saved)
                    if new.cellCount == items.count { layout = new; free = nil }
                    status = "Template saved."
                }
            }
        }
        .confirmationDialog("Start a new collage?", isPresented: $confirmNew, titleVisibility: .visible) {
            Button("Save as Draft and start new") { if let layout, saveCurrentDraft(layout) { newCollage() } }
                .accessibilityIdentifier("newCollageSave")
            Button("Discard", role: .destructive) { newCollage() }.accessibilityIdentifier("newCollageDiscard")
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: Binding(get: { !seenIntro }, set: { if !$0 { seenIntro = true } })) { Onboarding { seenIntro = true } }
        .sensoryFeedback(trigger: haptic) { _, new in new.kind }
        .task(id: selection) { await load(selection) }
        .task(id: items.map(\.id)) { await makeProxies() }
        .onChange(of: scenePhase) { if scenePhase == .background { exportTask?.cancel() } } // GPU work isn't allowed in the background
        .onChange(of: saved) { templates = Layout.templates(count: items.count, saved: saved) }
        // shortcut: a new aspect regenerates the free template, dropping Arrange moves; scale them across if users mind.
        .onChange(of: aspect) {
            if let f = free, f.aspect != aspect { free = f.regenerated(count: f.cells.count, aspect: aspect) }
            if let recap { applyRecap(recap) } // its title is sized for the canvas
        }
        .onChange(of: style.titleSpace) { fitTitleSpace() }
        .onChange(of: style.titleSpaceSize) { fitTitleSpace() } // live while the slider is dragged
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let i = editing, i < items.count, let cell = placedCells(collage, in: aspect.size, style: style).first(where: { $0.item == i })?.photo {
                ItemEditor(item: $items[i], cellAspect: cell.width / cell.height, maxSpan: length, proxy: proxies[items[i].id], instruction: instruction,
                           onRemove: items.count > 2 ? { remove(i) } : nil,
                           onTextStyle: { editing = nil; editingText = .caption(items[i].id) },
                           onSwap: { editing = nil; swapFrom = i },
                           onReplace: { pick in
                               editing = nil
                               let id = items[i].id
                               Task { await replace(id, with: pick) }
                           })
                .presentationSizing(.page) // iPad: a page, not a small form sheet, so the crop and trimmer have room
            }
        }
    }

    /// Removes item `i`; its cell's neighbours close the gap, and Undo brings back the item, layout and picker selection.
    private func remove(_ i: Int) {
        guard let layout, items.count > 2 else { return }
        let item = items[i]
        setUndo((items, layout, selection, free))
        if let pick = pickOf[item.id] { selection.removeAll { $0 == pick } }
        loadedSelection = selection
        var rest = items
        rest.remove(at: i)
        withAnimation(reduceMotion ? .easeInOut : .spring(duration: 0.6)) { setItems(rest, layout: layout.removing(cell: i)) }
        haptic.play(.impact(weight: .heavy))
        claudeNote = "Removed 1 \(item.video == nil ? "photo" : "clip")."
    }

    /// Regenerates the free template in the style's title space (a grid follows the style by itself).
    private func fitTitleSpace() {
        if let f = free, f.space != style.titleSpace || (f.space != .none && f.spaceSize != style.titleSpaceSize) {
            free = f.regenerated(count: f.cells.count, titleSpace: style.titleSpace, titleSpaceSize: style.titleSpaceSize)
        }
    }

    /// Swaps cells `i` and `j` (edits travel with the items); Undo swaps them back.
    private func swap(_ i: Int, _ j: Int) -> Bool {
        guard let new = swapped(items, i, j) else { return false }
        setUndo((items, layout, selection, free))
        items = new
        haptic.play(.impact(weight: .medium))
        return true
    }

    /// Puts a newly picked item in place of item `id`: same cell and caption, fresh crop, trim and look; the picker
    /// selection swaps the old pick for the new one. Undo brings the old item back (its files stay while Undo holds it).
    private func replace(_ id: UUID, with pick: PhotosPickerItem) async {
        status = "Loading…"
        do {
            let new = try await loadItem(pick)
            guard let i = items.firstIndex(where: { $0.id == id }) else { removeFiles([new]); return }
            setUndo((items, layout, selection, free))
            var picks = selection.filter { $0 != pick }
            if let old = pickOf[id], let k = picks.firstIndex(of: old) { picks[k] = pick } else { picks.append(pick) }
            pickOf[new.id] = pick
            selection = picks
            loadedSelection = picks
            items = replacing(items, at: i, with: new)
            claudeNote = "Replaced item \(i + 1)."
            status = ContentView.hint
        } catch {
            status = "Couldn't load that item: \(error.localizedDescription)"
        }
    }

    /// Items that Undo or a design snapshot can still bring back, so their files and proxies stay.
    private var heldItems: [CollageItem] { (undo?.items ?? []) + designs.entries.flatMap(\.state.items) }

    /// Replaces the Undo snapshot, deleting the files of items that neither it, the collage nor a design snapshot still holds.
    private func setUndo(_ new: (items: [CollageItem], layout: Layout?, selection: [PhotosPickerItem], free: FreeTemplate?)) {
        let kept = Set((items + new.items + designs.entries.flatMap(\.state.items)).map(\.id))
        removeFiles((undo?.items ?? []).filter { !kept.contains($0.id) })
        undo = new
    }

    private func addOverlay(_ o: Overlay) {
        overlays.append(o)
        edit(o.id)
    }

    /// Text opens the text panel; a sticker is selected and opens its editor sheet.
    private func edit(_ overlay: UUID) {
        if overlays.first(where: { $0.id == overlay })?.kind == .text {
            selectedOverlay = nil
            editingText = .overlay(overlay)
        } else {
            selectedOverlay = overlay
            editingOverlay = overlay
        }
    }

    /// The text panel under a preview that shrinks to fit above it and the keyboard, so the whole collage stays in view.
    private func textEditor(_ target: TextTarget, _ layout: Layout) -> some View {
        GeometryReader { geo in
            let compact = geo.size.height < 450 // above the keyboard on iPhone Duo's cover screen, iPhone SE or in landscape
            VStack(spacing: 0) {
                preview(layout).allowsHitTesting(false).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity)
                switch target {
                case .overlay(let id):
                    // By id, not index: a deleted overlay's binding may still be read once. An edit by hand makes it the user's.
                    TextPanel(target: .overlay(Binding(get: { overlays.first { $0.id == id } ?? Overlay() }, set: { o in
                        if let k = overlays.firstIndex(where: { $0.id == id }) { overlays[k] = o; overlays[k].byClaude = nil }
                    })), centerY: { Overlay.centerY($0, titleSpace: style.titleSpace, size: style.titleSpaceSize) }, play: { overlayPlay = Date() },
                              delete: { overlays.removeAll { $0.id == id }; editingText = nil },
                              done: { overlays.removeAll { $0.id == id && $0.isBlank }; editingText = nil }, compact: compact) // nothing typed: no stray text
                case .caption(let id):
                    TextPanel(target: .caption(Binding(get: { items.first { $0.id == id }?.caption ?? Caption() }, set: { c in
                        if let k = items.firstIndex(where: { $0.id == id }) { items[k].caption = c }
                    })), delete: { if let k = items.firstIndex(where: { $0.id == id }) { items[k].caption.text = "" }; editingText = nil },
                              done: { editingText = nil }, compact: compact)
                }
            }
        }
        .background { LoomBackdrop() }
    }

    private func setItems(_ new: [CollageItem], layout newLayout: Layout?) {
        editing = nil // the editor is bound to an index
        swapFrom = nil
        selectedFrame = nil
        items = new
        templates = (2...12).contains(new.count) ? Layout.templates(count: new.count, saved: saved) : []
        layout = newLayout ?? templates.first
        keep = min(keep, max(2, min(12, new.count)))
        // A free template is regenerated for the new count, in its family; each item keeps its own edits.
        if let f = free, f.cells.count != new.count { free = (2...12).contains(new.count) ? f.regenerated(count: new.count) : nil }
    }

    /// What the preview and the exports draw.
    private var collage: CollageLayout {
        if let free, free.cells.count == items.count { .free(free) } else { .grid(layout?.rects ?? []) }
    }

    /// A new length refits every clip's span to it (from the clip's trim start), so the change is visible at once.
    private func setLength(_ new: Double) {
        length = new
        for i in items.indices where items[i].video != nil {
            items[i].setTrimEnd(min(items[i].trimStart + new, items[i].duration), maxSpan: new)
        }
    }

    /// Apple's rating prompt, a moment after the result screen closes (never on a tap), once 2 saves are done and at most
    /// once per version; never during UI tests.
    private func askForReviewSoon() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard !ProcessInfo.processInfo.arguments.contains("-UITesting"),
              shouldAskForReview(saves: saveCount, lastVersionAsked: reviewAskedVersion, version: version) else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            reviewAskedVersion = version
            requestReview()
        }
    }

    private func removeExported() {
        for url in exported { try? FileManager.default.removeItem(at: url) }
        exported = []
    }

    @discardableResult
    private func saveCurrentDraft(_ layout: Layout) -> Bool {
        do {
            draftID = try saveDraft(id: draftID, items: items, layout: layout, aspect: aspect, style: style, quality: quality, length: length, overlays: overlays,
                                    template: free)
            status = "Draft saved."
            cleanPrint = fingerprint
            return true
        } catch {
            status = "Couldn't save the draft: \(error.localizedDescription)"
            return false
        }
    }

    /// Everything a draft keeps except the media files: equal to `cleanPrint` while nothing has changed since the last
    /// export, draft save or draft open.
    private var fingerprint: String {
        String(describing: (items.map { ($0.id, $0.zoom, $0.offset, $0.trimStart, $0.trimEnd, $0.filter, $0.brightness, $0.contrast, $0.saturation,
                                         $0.quarterTurns, $0.flipped, $0.caption) },
                            layout, free, overlays, style.spacing, style.cornerRadius, Overlay.hex(style.background), style.titleSpace, style.titleSpaceSize,
                            style.mark, aspect))
    }

    /// New collage: at once when nothing is unsaved, otherwise after asking.
    private func requestNewCollage() {
        if items.isEmpty || fingerprint == cleanPrint { newCollage() } else { confirmNew = true }
    }

    /// Back to the empty hero with a fresh look; drafts, saved templates, settings, quality and length stay.
    private func newCollage() {
        startOver()
        style = CollageStyle()
        editingText = nil
        editingOverlay = nil
        recapPending = nil
        cleanPrint = nil
        haptic.play(.impact(weight: .light))
    }

    private func open(_ draft: Draft) async {
        status = "Opening draft…"
        do {
            let loaded = try await openDraft(draft)
            removeFiles(items + heldItems)
            aspect = draft.aspect
            style = draft.style
            quality = draft.quality
            length = draft.length
            overlays = draft.overlays ?? []
            selectedOverlay = nil
            setItems(loaded, layout: draft.layout)
            free = draft.template
            category = draft.template?.family.category ?? .grid
            undo = nil
            designs = DesignHistory()
            designNote = ""
            claudeNote = ""
            draftID = draft.id
            recap = nil
            status = "Draft opened."
            cleanPrint = fingerprint
        } catch {
            status = "Couldn't open the draft: \(error.localizedDescription)"
        }
    }

    private var styleControls: some View {
        VStack(spacing: 4) {
            if let f = free { // spacing and corners are the grid's; a free template's background can be a gradient
                ColorPicker("Background", selection: Binding(get: { f.backdrop.top }, set: { free?.background[0] = Overlay.hex($0) }), supportsOpacity: false)
                    .accessibilityIdentifier("backgroundPicker")
                ColorPicker("Gradient to", selection: Binding(get: { f.backdrop.bottom ?? f.backdrop.top },
                                                             set: { free?.background = [f.background[0], Overlay.hex($0)] }), supportsOpacity: false)
                    .accessibilityIdentifier("gradientPicker")
            } else {
                LabeledContent("Spacing") {
                    Slider(value: $style.spacing, in: 0...24).accessibilityLabel("Spacing").accessibilityIdentifier("spacingSlider")
                }
                LabeledContent("Corners") {
                    Slider(value: $style.cornerRadius, in: 0...40).accessibilityLabel("Corner radius").accessibilityIdentifier("cornerSlider")
                }
                ColorPicker("Background", selection: $style.background, supportsOpacity: false).accessibilityIdentifier("backgroundPicker")
            }
            LabeledContent("Title space") {
                Picker("Title space", selection: $style.titleSpace) {
                    ForEach(TitleSpace.allCases, id: \.self) { Text($0.rawValue.capitalized) }
                }
                .accessibilityHint("Keeps a band at the top or bottom free of photos for a title.")
                .accessibilityIdentifier("titleSpacePicker")
            }
            if style.titleSpace != .none {
                LabeledContent("Title space size") {
                    Slider(value: $style.titleSpaceSize, in: TitleSpace.sizes).accessibilityLabel("Title space size").accessibilityIdentifier("titleSpaceSize")
                }
            }
            LabeledContent("Animation") {
                Picker("Animation", selection: $style.motion) {
                    Text("None").tag(Motion?.none)
                    // A Recap design's own choreography shows while it is chosen.
                    ForEach(Motion.forAnyCollage + [style.motion].compactMap { $0 }.filter { !Motion.forAnyCollage.contains($0) }, id: \.self) {
                        Text($0.title).tag(Motion?.some($0))
                    }
                }
                .accessibilityHint("How the photos come in when the collage starts.")
                .accessibilityIdentifier("animationPicker")
            }
            if style.motion != nil {
                LabeledContent("Duration \(style.motionDuration, format: .number.precision(.fractionLength(1))) s") {
                    Slider(value: $style.motionDuration, in: 0.5...4, step: 0.1).accessibilityLabel("Animation duration").accessibilityIdentifier("animationDuration")
                }
                LabeledContent("Start delay \(style.motionDelay, format: .number.precision(.fractionLength(1))) s") {
                    Slider(value: $style.motionDelay, in: 0...1, step: 0.1).accessibilityLabel("Animation start delay").accessibilityIdentifier("animationDelay")
                }
                LabeledContent("Speed") {
                    Picker("Speed", selection: $style.motionSpeed) {
                        ForEach(MotionSpeed.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityHint("How fast the photos drift and sway once they are in.")
                    .accessibilityIdentifier("animationSpeed")
                }
                if style.motionEnd + 1 > length {
                    Text("Length extended to \(style.motionEnd + 1, format: .number.precision(.fractionLength(0...1))) s to fit the animation")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("lengthExtendedNote")
                }
            }
        }
        .font(.callout)
    }

    /// Whether the collage editor shows: a grid for the items is ready and no full reload is replacing them.
    private var editable: Bool {
        (loading.isEmpty || loadingAdds) && items.count >= 2 && layout?.cellCount == items.count
    }

    private func photosPicker(@ViewBuilder label: () -> some View) -> some View {
        // The shared library only gives picks their asset identifiers; reading assets still needs no permission.
        // Over 12 only Claude can use (it keeps the best), so without a key the picker stops at 12.
        PhotosPicker(selection: $selection, maxSelectionCount: hasKey ? 30 : 12, selectionBehavior: .ordered,
                     matching: .any(of: [.images, .videos, .livePhotos]), photoLibrary: .shared(), label: label)
            .accessibilityLabel(items.isEmpty ? "Choose Photos" : "Add or Change Photos")
            .accessibilityHint(hasKey ? "Pick 2 to 12 items, or up to 30 for Claude to choose from; the pick order is the cell order."
                : "Pick 2 to 12 items; the pick order is the cell order.")
            .accessibilityIdentifier("pickButton")
            .disabled(arranging || progress != nil)
    }

    /// No collage yet (or more than 12 items, or a full reload): the picker, the loading view or Claude's controls.
    private func startView(wide: Bool) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                if items.isEmpty && loading.isEmpty {
                    EmptyHero(wide: wide) {
                        photosPicker {
                            Label("Choose photos", systemImage: "photo.on.rectangle.angled")
                                .font(.title3.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .loomProminent()
                        .buttonBorderShape(.capsule)
                    }
                    Button { recapPending = .reveal; recapPicking = true } label: {
                        VStack(spacing: 2) {
                            Label("\(String(Recap.year())) Recap", systemImage: "calendar")
                            Text("Pick up to 12, January first").font(.caption).foregroundStyle(.secondary) // what the picker that opens wants
                        }
                    }
                    .loomButton()
                    .buttonBorderShape(.capsule)
                    .accessibilityHint("Pick 12 photos, one for each month in order; they get month captions and the year as a title.")
                    .accessibilityIdentifier("recapButton")
                    .photosPicker(isPresented: $recapPicking, selection: $selection, maxSelectionCount: 12, selectionBehavior: .ordered,
                                  matching: .any(of: [.images, .videos, .livePhotos]), photoLibrary: .shared())
                    .onChange(of: recapPicking) { if !recapPicking && selection.isEmpty { recapPending = nil } } // cancelled
                    if (try? FileManager.default.contentsOfDirectory(atPath: draftsFolder.path))?.isEmpty == false { // a way back to saved work
                        Button { showDrafts = true } label: { Label("Drafts", systemImage: "tray.full") }
                            .loomButton()
                            .buttonBorderShape(.capsule)
                            .accessibilityIdentifier("draftsButton")
                    }
                    if status != Self.prompt {
                        Text(status).font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary).accessibilityIdentifier("statusLabel")
                    }
                } else if !loading.isEmpty {
                    LoadingView(kinds: loading.map(\.kind), items: loading.map(\.item), layout: loadingLayout,
                                aspect: aspect.size.width / aspect.size.height, style: style)
                        .frame(maxHeight: 520)
                        .padding()
                        .loomGlass()
                } else if items.count > 12 {
                    Text(hasKey ? "Tap Auto-arrange to keep the best \(keep) of \(items.count)." : "Choose up to 12.")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    if hasKey { magicControls.padding().loomGlass() }
                }
                if !items.isEmpty || !loading.isEmpty {
                    photosPicker {
                        Label(items.isEmpty ? "Choose Photos" : "Add or Change Photos", systemImage: "photo.on.rectangle.angled")
                            .font(.headline)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    }
                    .loomProminent()
                    if loading.isEmpty { // the loading view says it all
                        Text(status).font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary).accessibilityIdentifier("statusLabel")
                    }
                }
            }
            .padding(.vertical, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment) // centred in a tall window (iPad) rather than at the top
    }

    /// The preview as large as fits, with its small buttons above and the status under it.
    private func stage(_ layout: Layout) -> some View {
        VStack(spacing: 8) {
            // Swap and Adjust take the top row's place with what to do and a way out, so the preview never moves.
            let mode = swapFrom != nil || adjustOn
            ViewThatFits(in: .horizontal) { topRow(labels: 2); topRow(labels: 1); topRow(labels: 0) }
                .opacity(mode ? 0 : 1).allowsHitTesting(!mode).accessibilityHidden(mode)
                .overlay { // exactly the top row's size
                    if swapFrom != nil {
                        modeBanner("Tap the photo to swap with", tint: .yellow, button: "Cancel", id: "swap") { swapFrom = nil }
                    } else if adjustOn {
                        modeBanner(free == nil ? "Drag a photo to move it, pinch to zoom" : "Drag to move, pinch to zoom, tap a frame to resize",
                                   tint: .loomOrange, button: "Done", id: "adjust") { adjustOn = false; selectedFrame = nil }
                    }
                }
            if let recap { RecapDesignPicker(selected: recap) { d in applyRecap(d); haptic.play(.selection) }.disabled(arranging || progress != nil) }
            preview(layout)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(arranging || !loading.isEmpty || progress != nil)
                .overlay(alignment: .top) { // picks being added, over the collage so it doesn't shrink
                    if !loading.isEmpty {
                        LoadingView(kinds: loading.map(\.kind), items: loading.map(\.item), layout: loadingLayout,
                                    aspect: aspect.size.width / aspect.size.height, style: style)
                            .frame(maxHeight: 160)
                            .padding(8)
                            .loomGlass()
                    }
                }
            statusArea
        }
    }

    /// What a mode asks for, with the button that leaves it (`id`Banner, `id`Cancel or `id`Done).
    private func modeBanner(_ text: String, tint: Color, button: String, id: String, leave: @escaping () -> Void) -> some View {
        HStack {
            Text(text).font(.callout.bold()).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 4)
            Button(action: leave) { Text(button).bold().padding(.horizontal, 6).frame(maxHeight: .infinity).contentShape(Rectangle()) }
                .accessibilityIdentifier(id + button)
        }
        .padding(.leading, 14).padding(.trailing, 8)
        .loomGlass(Capsule(), tint: tint.opacity(0.3))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id + "Banner")
    }

    /// Photos, Drafts, Undo and Adjust, labelled; Undo gives up its label first when space is short, then the rest.
    private func topRow(labels: Int) -> some View {
        HStack(spacing: 8) {
            photosPicker { Label("Photos", systemImage: "photo.on.rectangle.angled") }
                .symbolEffect(.bounce, value: items.count)
            Button { showDrafts = true } label: { Label("Drafts", systemImage: "tray.full") }
                .symbolEffect(.bounce, value: draftID)
                .disabled(progress != nil || arranging)
                .accessibilityIdentifier("draftsButton")
            Spacer(minLength: 0)
            if undo != nil, !arranging {
                Button("Undo", systemImage: "arrow.uturn.backward", action: undoLast)
                    .labelStyle(FitLabel(iconOnly: labels < 2))
                    .transition(.scale.combined(with: .opacity))
                    .disabled(progress != nil)
                    .accessibilityIdentifier("autoArrangeUndo")
            }
            Toggle("Adjust", systemImage: "hand.draw", isOn: Binding(get: { adjustOn }, set: { adjustOn = $0; selectedFrame = nil }))
                .toggleStyle(.button)
                .tint(.loomOrange)
                .symbolEffect(.bounce, value: adjustOn)
                .accessibilityHint(free == nil ? "While on, drag a photo to move it in its cell, pinch to zoom, and drag a caption to place it."
                    : "While on, drag a photo to move it in its cell, pinch to zoom, drag a caption to place it, and tap a cell for handles that move, resize and turn it.")
                .accessibilityIdentifier("adjustToggle")
        }
        .labelStyle(FitLabel(iconOnly: labels < 1))
        .font(.callout.weight(.semibold))
        .lineLimit(1)
        .loomButton()
        .buttonBorderShape(.capsule)
    }

    /// Export progress, Claude at work, then the status line and Claude's last note.
    private var statusArea: some View {
        VStack(spacing: 4) {
            if let progress {
                ProgressView(value: progress).tint(.loomOrange).accessibilityLabel("Creating")
                Text(stage).font(.callout.weight(.semibold)).accessibilityIdentifier("exportStage")
                TipLine()
            } else if arranging {
                Text(designing ? "Claude is designing your story" : "Claude is arranging your collage").font(.headline)
                    .accessibilityIdentifier("arrangingHeadline")
                TipLine(statuses: designing ? ["Sending \(items.count) previews and your brief to Claude…", "Waiting for Claude's design…"]
                    : ["Sending \(items.count) previews to Claude…", "Waiting for Claude's layout…"])
            }
            Text(status == Self.hint && free != nil ? Self.freeHint : status).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
                .accessibilityIdentifier("statusLabel")
            if !claudeNote.isEmpty {
                Text(claudeNote).font(.footnote).multilineTextAlignment(.center).lineLimit(3).accessibilityIdentifier("claudeNote")
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The open tab's panel, as tall as its content up to `maxHeight`, scrolling past that.
    @ViewBuilder private func panel(maxHeight: CGFloat) -> some View {
        if let tab {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { panelContent(tab) }
                    .padding(14)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("panelScroll")
            .frame(height: min(panelHeight, maxHeight))
            .loomGlass()
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder private func panelContent(_ tab: EditorTab) -> some View {
        switch tab {
        case .layout:
            TemplateChips(category: $category)
            if category == .grid { templateStrip } else { freeTemplateStrip }
            HStack {
                Button("New Template", systemImage: "square.grid.3x3.square") { showCreator = true }
                    .accessibilityIdentifier("newTemplateButton")
                if free == nil, let layout { // saved templates are grids only
                    Spacer()
                    Button("Save as Template", systemImage: "square.and.arrow.down") {
                        if !saved.contains(layout) { saved.append(layout); Layout.setSaved(saved) }
                        status = "Layout saved as a template."
                    }
                    .accessibilityIdentifier("saveCurrentTemplateButton")
                }
            }
            .font(.callout)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            PanelLabel("Aspect")
            Picker("Aspect ratio", selection: $aspect) {
                ForEach(CanvasAspect.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("aspectPicker")
        case .style:
            styleControls
            Toggle("Liveloom mark", isOn: $style.mark)
                .font(.callout)
                .accessibilityHint("Adds a small liveloom wordmark in the bottom-right corner of the collage.")
                .accessibilityIdentifier("markToggle")
            PanelLabel("Quality")
            Picker("Quality", selection: $quality) {
                ForEach(ExportQuality.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("qualityPicker")
            PanelLabel("Length")
            Picker("Length", selection: Binding(get: { length }, set: { setLength($0) })) {
                ForEach(collageLengths, id: \.self) { Text("\(Int($0)) s") }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("lengthPicker")
            PanelLabel("Clips start")
            Picker("Start", selection: $style.start) {
                ForEach(CollageStyle.Start.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .accessibilityHint("One by one: in the saved collage the photos come alive one after another. The preview plays them together.")
            .accessibilityIdentifier("startPicker")
            if max(length, style.motion == nil ? 0 : style.motionEnd + 1) > 3 {
                Text("Longer than 3 s may not play in full as a Live Photo in other apps. Save as Video keeps the full length.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .text:
            HStack(spacing: 10) {
                addTile("Text", "textformat") { addOverlay(Overlay(kind: .text, size: 0.08)) }
                addTile("Emoji", "face.smiling") { addOverlay(Overlay(kind: .emoji, text: "😍", size: 0.15)) }
                addTile("Sticker", "heart", id: "Shape") { addOverlay(Overlay(kind: .shape, color: "#FF375F", size: 0.2)) } // its sheet is "Sticker"
            }
            Text("Tap a photo to give it a caption; tap text or a sticker on the collage to edit it.").font(.caption).foregroundStyle(.secondary)
        case .magic:
            magicControls
        }
    }

    private func addTile(_ title: String, _ symbol: String, id: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title2)
                Text(title).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
        }
        .loomButton()
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .accessibilityLabel("Add \(title.lowercased())")
        .accessibilityIdentifier("addOverlay-\(id ?? title)")
    }

    /// The tabs, then Create (a Live Photo) and More (video, photo, draft), always in reach.
    private var mainToolbar: some View {
        HStack(spacing: 4) {
            ForEach(EditorTab.allCases.filter { hasKey || $0 != .magic }, id: \.self) { t in
                TabButton(tab: t, selected: tab == t) { withAnimation(cellSpring) { tab = tab == t ? nil : t } }
            }
            Button { exportTask = Task { await export(as: "Live Photo") } } label: {
                Label("Create", systemImage: "livephoto").font(.headline).lineLimit(1).padding(.vertical, 4)
                    .symbolEffect(.pulse, isActive: progress != nil)
            }
            .loomProminent()
            .buttonBorderShape(.capsule)
            .disabled(progress != nil)
            .accessibilityLabel("Create Live Photo")
            .accessibilityIdentifier("createButton")
            .layoutPriority(1)
            Menu {
                Button("New collage", systemImage: "plus.square.on.square", action: requestNewCollage)
                    .accessibilityIdentifier("newCollageButton")
                if let recap {
                    Button("Save Recap Reel", systemImage: "film.stack") { exportTask = Task { await export(as: "Recap Reel") } }
                        .accessibilityHint("Saves a silent 9:16 video: the year, each month full screen with page tears between, then the collage.")
                        .accessibilityIdentifier("recapReelButton")
                    Button("Save highlight cover", systemImage: "circle.circle") { Task { await saveHighlightCover(recap) } }
                        .accessibilityHint("Saves a square image of the year in this design's style, for a story highlight.")
                        .accessibilityIdentifier("highlightCoverButton")
                }
                Divider()
                Button("Save as Video", systemImage: "video") { exportTask = Task { await export(as: "Video") } }
                    .accessibilityIdentifier("saveVideoButton")
                Button("Save as Photo", systemImage: "photo") { exportTask = Task { await export(as: "Photo") } }
                    .accessibilityIdentifier("savePhotoButton")
                Divider()
                if let layout {
                    Button("Save Draft", systemImage: "square.and.arrow.down.on.square") { saveCurrentDraft(layout) }
                        .accessibilityIdentifier("saveDraftButton")
                }
            } label: {
                Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44).contentShape(Circle())
            }
            .disabled(progress != nil)
            .accessibilityLabel("More")
            .accessibilityHint("Start a new collage, save as video or photo, or save a draft.")
            .accessibilityIdentifier("moreExportsButton")
        }
        .padding(6)
        .loomGlass(Capsule())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // a tab bar's labels stop growing, as the system's do
    }

    /// Claude's optional extras (only shown with a key): Design (with its brief), Auto-arrange with an instruction and
    /// Keep best, and the way to caption ideas.
    private var magicControls: some View {
        let off = items.count < 2 || arranging || !loading.isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Claude extras").font(.headline)
                Spacer(minLength: 4)
                OptionalTag()
            }
            Button { showDesign = true } label: {
                Label("Design with Claude", systemImage: "wand.and.stars").font(.headline).frame(maxWidth: .infinity)
            }
            .loomProminent(.loomIndigo)
            .disabled(off)
            .accessibilityHint("Claude designs the layout, looks, captions, title and stickers.")
            .accessibilityIdentifier("designButton")
            TextField("Optional instruction, e.g. make the beach video the biggest", text: $instruction)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("autoArrangePrompt")
            HStack {
                Toggle("Keep best", isOn: Binding(get: { keepBest || items.count > 12 }, set: { keepBest = $0 }))
                    .disabled(items.count > 12)
                    .fixedSize()
                if keepBest || items.count > 12 {
                    Stepper("\(keep)", value: $keep, in: 2...max(2, min(12, items.count)))
                        .accessibilityLabel("Keep best \(keep)")
                        .accessibilityIdentifier("keepBestStepper")
                }
            }
            .font(.callout)
            HStack {
                Button { Task { await autoArrange() } } label: { Label("Auto-arrange", systemImage: "sparkles") }
                    .loomButton()
                    .disabled(off)
                    .accessibilityHint("Claude picks the layout, order and crops.")
                    .accessibilityIdentifier("autoArrangeButton")
                if arranging { ProgressView().accessibilityLabel("Waiting for Claude") }
                Spacer(minLength: 0)
                if editable {
                    Button("Caption ideas", systemImage: "text.bubble") { editing = 0 }
                        .loomButton()
                        .disabled(off)
                        .accessibilityHint("Opens the first photo's editor, where Suggest writes caption ideas.")
                        .accessibilityIdentifier("captionIdeasButton")
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    /// A Recap design, on freshly loaded items or in place of the one on screen (keeping the caption and title text).
    private func applyRecap(_ design: Recap.Design) {
        let out = Recap.apply(design, to: DesignState(items: items, layout: layout, free: free, style: style, overlays: overlays), aspect: aspect,
                              year: Recap.year(), placed: recap == nil ? [] : recapPlaced)
        withAnimation(cellSpring) {
            items = out.state.items
            layout = out.state.layout
            free = out.state.free
        }
        style = out.state.style
        overlays = out.state.overlays
        recap = design
        recapPlaced = out.placed
        category = free?.family.category ?? .grid
        selectedOverlay = nil
    }

    /// The Recap's highlight cover, saved to Photos as a plain image.
    private func saveHighlightCover(_ design: Recap.Design) async {
        do {
            let url = try Recap.cover(design, year: Recap.year())
            defer { try? FileManager.default.removeItem(at: url) }
            _ = try await savePhoto(url)
            status = "Highlight cover saved to Photos."
            haptic.play(.success)
        } catch {
            status = "Couldn't save the cover: \(error.localizedDescription)"
            haptic.play(.error)
        }
    }

    /// Make another: a fresh start (the collage is saved in Photos). Look and export settings stay.
    private func startOver() {
        removeFiles(items + heldItems)
        recap = nil
        style.motion = nil // the Recap's choreography goes with it
        undo = nil
        designs = DesignHistory()
        designNote = ""
        claudeNote = ""
        overlays = []
        selectedOverlay = nil
        draftID = nil
        tab = nil
        adjustOn = false
        setItems([], layout: nil)
        free = nil
        category = .grid
        loadedSelection = [] // first, so clearing the selection doesn't load anything
        selection = []
        pickOf = [:]
        status = Self.prompt
    }

    /// Back to before the last swap, removal, replacement, pick change or Auto-arrange.
    private func undoLast() {
        guard let undo else { return }
        let back = Set((undo.items + designs.entries.flatMap(\.state.items)).map(\.id))
        removeFiles(items.filter { !back.contains($0.id) }) // items added since
        withAnimation(cellSpring) { setItems(undo.items, layout: undo.layout) }
        free = undo.free
        selection = undo.selection
        loadedSelection = undo.selection
        self.undo = nil
        claudeNote = ""
    }

    /// Springs for changes that move the preview's cells; none under Reduce Motion or with many clips playing.
    private var cellSpring: Animation? {
        // shortcut: past 4 playing clips the cells jump, so a dozen players aren't re-laid out every frame; tune on device.
        reduceMotion || (playing && items.filter { proxies[$0.id] != nil }.count > 4) ? nil : .spring(duration: 0.45, bounce: 0.2)
    }

    private func autoArrange() async {
        guard let key = APIKeyStore.load() else { hasKey = false; return }
        arranging = true
        defer { arranging = false }
        let snapshot = (items: items, layout: layout, selection: selection, free: free) // what Claude sees; the picker and preview are disabled meanwhile
        let keepCount = keepBest || items.count > 12 ? min(keep, items.count) : nil
        do {
            let request = try arrangeRequest(items: snapshot.items, aspect: aspect, instruction: instruction, keep: keepCount, apiKey: key)
            let arrangement = try await requestArrangement(request)
            let arranged = try applying(arrangement, to: snapshot.items, keep: keepCount)
            setUndo(snapshot)
            withAnimation(reduceMotion ? .easeInOut : .spring(duration: 0.6)) {
                setItems(arranged.items, layout: arranged.layout)
                free = nil // Claude arranges grids
            }
            category = .grid
            claudeNote = arrangement.reason
            haptic.play(.success)
        } catch {
            claudeNote = error.localizedDescription
            haptic.play(.error)
        }
    }

    /// Generate (or, with `refine`, Refine) a whole design with Claude and apply it in one step; nothing changes on failure.
    private func design(refine: Bool) async {
        guard let key = APIKeyStore.load() else { hasKey = false; return }
        arranging = true
        designing = true
        defer { arranging = false; designing = false }
        let before = DesignState(items: items, layout: layout, free: free, style: style, overlays: overlays), picks = selection
        let keepCount = items.count > 12 ? min(12, keep) : nil
        do {
            let request = try designRequest(before, aspect: aspect, brief: brief, change: refine ? changeRequest : nil, keep: keepCount, apiKey: key)
            let d = try await requestDesign(request)
            let after = try applying(d, to: before, aspect: aspect, keep: keepCount)
            if let dropped = designs.push((before, picks, designNote)) {
                let held = Set((items + heldItems).map(\.id))
                removeFiles(dropped.state.items.filter { !held.contains($0.id) })
            }
            show(after)
            designNote = d.explanation
            claudeNote = d.explanation
            if refine { changeRequest = "" }
            haptic.play(.success)
        } catch {
            claudeNote = error.localizedDescription
            haptic.play(.error)
        }
    }

    /// Back to the state before the last design, its picker selection and explanation included.
    private func undoDesign() {
        guard let last = designs.pop() else { return }
        let back = Set((last.state.items + heldItems).map(\.id))
        removeFiles(items.filter { !back.contains($0.id) }) // items added since
        show(last.state)
        selection = last.selection
        loadedSelection = last.selection
        designNote = last.note
        claudeNote = last.note
    }

    private func show(_ s: DesignState) {
        withAnimation(reduceMotion ? .easeInOut : .spring(duration: 0.6)) {
            setItems(s.items, layout: s.layout)
            free = s.free
        }
        style = s.style
        overlays = s.overlays
        if !overlays.contains(where: { $0.id == selectedOverlay }) { selectedOverlay = nil }
        category = s.free?.family.category ?? .grid
    }

    private var templateStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(templates.enumerated()), id: \.offset) { i, template in
                    let isSaved = saved.contains(template)
                    Button { withAnimation(cellSpring) { layout = template; free = nil }; haptic.play(.selection) } label: {
                        LayoutOutline(rects: template.rects)
                            .frame(width: 44 * min(1, aspect.size.width / aspect.size.height), height: 44)
                            .padding(4)
                            .background(layout == template && free == nil ? Color.loomMagenta.opacity(0.45) : .clear, in: .rect(cornerRadius: 6))
                            .overlay(alignment: .topTrailing) { if isSaved { Image(systemName: "star.fill").font(.system(size: 8)) } }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if isSaved {
                            Button("Delete Template", systemImage: "trash", role: .destructive) {
                                saved.removeAll { $0 == template }
                                Layout.setSaved(saved)
                            }
                        }
                    }
                    .accessibilityLabel("\(isSaved ? "Saved layout" : "Layout") \(i + 1) of \(templates.count)")
                    .accessibilityAddTraits(layout == template && free == nil ? .isSelected : [])
                }
            }
        }
        .accessibilityIdentifier("templateStrip")
    }

    /// The selected category's free templates, each generated for the current count and canvas.
    private var freeTemplateStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(category.families, id: \.self) { family in
                    let selected = free?.family == family && free?.recap == nil
                    Button {
                        withAnimation(cellSpring) {
                            free = FreeTemplate(family, count: items.count, aspect: aspect, titleSpace: style.titleSpace, titleSpaceSize: style.titleSpaceSize)
                        }
                        selectedFrame = nil
                        haptic.play(.selection)
                    } label: {
                        FreeOutline(template: FreeTemplate(family, count: items.count, aspect: aspect, titleSpace: style.titleSpace, titleSpaceSize: style.titleSpaceSize))
                            .frame(width: 44 * min(1, aspect.size.width / aspect.size.height), height: 44)
                            .padding(4)
                            .background(selected ? Color.loomMagenta.opacity(0.45) : .clear, in: .rect(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(family.title) template")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("freeTemplate-\(family.rawValue)")
                }
            }
        }
        .accessibilityIdentifier("freeTemplateStrip")
    }

    private func preview(_ layout: Layout) -> some View {
        GeometryReader { geo in
            let size = geo.size, collage = collage
            let placed = placedCells(collage, in: size, style: style) // as the exports place them
            let backdrop: Backdrop = if case .free(let t) = collage { t.backdrop } else { Backdrop(top: style.background) }
            // The choreography on the exporter's clock, looped; settled while editing and under Reduce Motion.
            let moving = style.motion != nil && playing, duration = collageDuration(items, length: length, style: style)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving)) { tl in
            let cover = style.motionTime(coverTime(duration, style: style))
            let t = style.motionTime(previewTime(elapsed: tl.date.timeIntervalSince(motionStart), duration: duration, cover: coverTime(duration, style: style),
                                                 reduceMotion: !moving)) // on the choreography's clock, as the exporter's
            let frames = motionFrames(placed, count: items.count, canvas: size)
            let pose = poses(style.motion, cells: frames, overlays: overlays, t: t, cover: cover)
            ZStack(alignment: .topLeading) {
                BackdropView(top: backdrop.top, bottom: backdrop.bottom, size: size)
                if style.motion != nil { motionCanvas(over: false, cells: frames, t: t, cover: cover) }
                ForEach(placed.filter { items.indices.contains($0.item) }.map { (id: items[$0.item].id, cell: $0) }, id: \.id) { entry in
                    let p = entry.cell, i = p.item, cell = p.photo
                    let item = items[i], cellPose = pose.cells.indices.contains(i) ? pose.cells[i] : .rest
                    let image = CroppedImage(image: item.shown, zoom: item.zoom, offset: item.offset, size: cell.size) {
                        if playing, let proxy = proxies[item.id] {
                            LoopingPlayer(url: proxy, range: item.trimRange, look: item, fill: true).id(item.playbackKey)
                        }
                    }
                        .scaleEffect(cellPose.zoom)
                        .opacity(cellPose.contentOpacity)
                        .overlay {
                            if item.caption.onFrame != true {
                                CaptionOverlay(caption: clearOfMark(item.caption, area: cell, canvas: size, mark: style.mark), size: cell.size, reveal: cellPose.reveal)
                            }
                        }
                        .overlay {
                            if arranging { // dimmed, with a band sweeping across the collage while Claude works
                                Color.black.opacity(0.35)
                                Shimmer(width: cell.width, delay: (cell.minX / size.width + cell.minY / size.height) / 3)
                            }
                        }
                        .clipShape(CellMask(path: p.mask, origin: cell.origin))
                        .overlay {
                            if let from = swapFrom { // every cell numbered, the one being swapped outlined
                                if from == i { Rectangle().strokeBorder(.yellow, lineWidth: 4) }
                                Text("\(i + 1)").font(.headline.monospacedDigit()).foregroundStyle(.black)
                                    .frame(minWidth: 30, minHeight: 30).background(from == i ? .yellow : .white, in: Circle())
                            }
                        }
                    PlacedCellView(cell: p, caption: item.caption.onFrame == true ? clearOfMark(item.caption, area: p.frame, canvas: size, mark: style.mark) : nil,
                                   pose: cellPose, canvas: size) { image }
                        .zIndex(cellPose.z)
                        .onTapGesture {
                            if let from = swapFrom {
                                _ = swap(from, i)
                                swapFrom = nil
                            } else if selectedOverlay != nil {
                                selectedOverlay = nil
                            } else if adjustOn, free != nil {
                                selectedFrame = selectedFrame == i ? nil : i
                            } else {
                                editing = i
                            }
                        }
                        .gesture(cropGesture(i, cell: cell.size), including: adjustOn ? .all : .subviews)
                        // Long-press and drag onto another cell to swap; edits travel with the item.
                        .modifier(SwapDrag(enabled: !adjustOn, index: i, preview: image.frame(width: min(cell.width, 120), height: min(cell.height, 120))) { j in
                            swap(i, j)
                        })
                        .accessibilityElement()
                        .accessibilityLabel("Item \(i + 1), \(items[i].video == nil ? "photo" : "video")")
                        .accessibilityValue(String(format: "Zoom %.2fx, offset %.2f, %.2f", item.zoom, item.offset.x, item.offset.y))
                        .accessibilityHint("Opens the editor. Long-press and drag onto another cell to swap.")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { editing = i }
                        .accessibilityAction(named: "Swap with next cell") { _ = swap(i, (i + 1) % items.count) }
                        .accessibilityIdentifier("cell-\(i)")
                }
                if style.motion != nil { motionCanvas(over: true, cells: frames, t: t, cover: cover).zIndex(1000) }
                if free == nil { // the grid lies in what the title space leaves
                    let ts = style.titleSpace, top = ts.top(style.titleSpaceSize)
                    let band = CGSize(width: size.width, height: size.height * (1 - top - ts.bottom(style.titleSpaceSize)))
                    ZStack(alignment: .topLeading) { LayoutDividers(layout: Binding(get: { layout }, set: { self.layout = $0 }), size: band) }
                        .frame(width: band.width, height: band.height, alignment: .topLeading)
                        .offset(y: size.height * top)
                }
                // Captions: tap to edit in the text panel. Their own layer, over the cells, so each is its own accessibility element.
                ForEach(placed.filter { items.indices.contains($0.item) }, id: \.item) { p in
                    let area = p.captionArea(items[p.item].caption)
                    if let box = captionBox(clearOfMark(items[p.item].caption, area: area, canvas: size, mark: style.mark), size: area.size) {
                        let id = items[p.item].id, c = CGPoint(x: area.minX + box.midX - p.frame.midX, y: area.minY + box.midY - p.frame.midY)
                        Color.clear.contentShape(Rectangle())
                            .frame(width: box.width, height: box.height)
                            .rotationEffect(.radians(p.rotation))
                            .position(x: p.frame.midX + c.x * cos(p.rotation) - c.y * sin(p.rotation), y: p.frame.midY + c.x * sin(p.rotation) + c.y * cos(p.rotation))
                            .onTapGesture { selectedOverlay = nil; editingText = .caption(id) }
                            .gesture(captionDrag(id, box: box, cell: area.size), including: adjustOn ? .all : .subviews)
                            .allowsHitTesting(swapFrom == nil)
                            .accessibilityElement()
                            .accessibilityLabel("Caption: \(items[p.item].caption.text)")
                            .accessibilityHint("Edits the caption's text, font and colour.")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("caption-\(p.item)")
                    }
                }
                if style.mark { // as the exports draw it; not editable
                    OverlayLayer(overlays: .constant([liveloomMark(canvas: aspect.size)]), selected: .constant(nil), size: size) { _ in }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(2000)
                }
                OverlayLayer(overlays: $overlays, selected: $selectedOverlay, size: size, playStart: overlayPlay,
                             motion: style.motion == nil ? nil : (pose.overlays, moving ? t : nil)) { edit($0) }
                    .zIndex(2000) // over the cells, whatever order the choreography draws them in
                    .task(id: overlayPlay) { // back to the finished state once every entrance is done
                        guard overlayPlay != nil else { return }
                        try? await Task.sleep(for: .seconds((overlays.map(\.animationLength).max() ?? 0) + 0.4))
                        if !Task.isCancelled { overlayPlay = nil }
                    }
                if adjustOn, let k = selectedFrame, let f = free, f.cells.indices.contains(k), let p = placed.first(where: { $0.item == k }) {
                    FrameHandles(cell: Binding(get: { free?.cells[k] ?? f.cells[k] }, set: { if free?.cells.indices.contains(k) == true { free?.cells[k] = $0 } }),
                                 placed: p, canvas: size)
                }
            }
            }
        }
        .aspectRatio(aspect.size.width / aspect.size.height, contentMode: .fit)
        .overlay(alignment: .bottomTrailing) { // once settled the choreography is easy to miss
            if style.motion != nil, playing {
                Button("Replay", systemImage: "play.fill") { motionStart = .now }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(.black.opacity(0.55))
                    .padding(8)
                    .accessibilityHint("Plays the animation again from the start.")
                    .accessibilityIdentifier("replayMotion")
            }
        }
    }

    /// The choreography's own layer (confetti, light leaks, the calendar block), drawn as the exporter draws it.
    private func motionCanvas(over: Bool, cells: [CGRect], t: Double, cover: Double) -> some View {
        Canvas { ctx, size in
            ctx.withCGContext { drawMotionLayer(style.motion, over: over, cells: cells, t: t, cover: cover, size: size, in: $0) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Adjust mode on a cell: a drag pans the photo in its cell and a pinch zooms it, as the editor's crop does.
    private func cropGesture(_ i: Int, cell: CGSize) -> some Gesture {
        let begin = { (s: inout (zoom: CGFloat, offset: CGPoint)?) in if s == nil, items.indices.contains(i) { s = (items[i].zoom, items[i].offset) } }
        return DragGesture(minimumDistance: 2)
            .updating($cropStart) { _, s, _ in begin(&s) }
            .onChanged { v in
                guard items.indices.contains(i) else { return }
                items[i].offset = pannedOffset(cropStart?.offset ?? items[i].offset, by: v.translation, media: items[i].shown.size, cell: cell, zoom: items[i].zoom)
            }
            .simultaneously(with: MagnifyGesture()
                .updating($cropStart) { _, s, _ in begin(&s) }
                .onChanged { v in if items.indices.contains(i) { items[i].zoom = pinchedZoom(cropStart?.zoom ?? items[i].zoom, by: v.magnification) } })
    }

    /// Adjust mode on a caption: a drag places it anywhere in its cell.
    private func captionDrag(_ id: UUID, box: CGRect, cell: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($captionStart) { _, s, _ in if s == nil { s = box } }
            .onChanged { v in
                guard let k = items.firstIndex(where: { $0.id == id }) else { return }
                items[k].caption.center = draggedCaption(from: captionStart ?? box, by: v.translation, in: cell)
            }
    }

    /// The grid the loading view fills in: the default template for the pick count (as setItems picks it), else rows of 5.
    private var loadingLayout: Layout {
        let n = loading.count
        return (2...12).contains(n) ? Layout.templates(count: n, saved: saved)[0]
            : Layout(bandsAreRows: true, bands: stride(from: 0, to: n, by: 5).map { .init(weight: 1, cells: Array(repeating: 1, count: min(5, n - $0))) })
    }

    /// Clips play in the preview only while nothing else needs the screen or the decoders.
    private var playing: Bool {
        scenePhase == .active && !reduceMotion && progress == nil && editing == nil && !arranging && savedAs == nil && loading.isEmpty && editingText == nil
    }

    /// Makes missing proxies one at a time and deletes those of items that are gone (Undo still holds its items).
    private func makeProxies() async {
        let live = Set((items + heldItems).map(\.id))
        for (id, url) in proxies where !live.contains(id) {
            try? FileManager.default.removeItem(at: url)
            proxies[id] = nil
        }
        // shortcut: a clip whose proxy fails stays still and is retried on the next change of items; remember failures if that's costly.
        for item in items where proxies[item.id] == nil {
            guard let video = item.video, !Task.isCancelled, let proxy = try? await makeProxy(video) else { continue }
            if (items + heldItems).contains(where: { $0.id == item.id }) {
                proxies[item.id] = proxy
            } else {
                try? FileManager.default.removeItem(at: proxy)
            }
        }
    }

    private func load(_ picks: [PhotosPickerItem]) async {
        // Matched by asset identifier, items still picked stay as they are (edits, place) and only new picks are loaded.
        let change = items.isEmpty ? nil : selectionChange(current: items.map { pickOf[$0.id]?.itemIdentifier }, picks: picks.map(\.itemIdentifier))
        let toLoad = change.map { $0.added.map { picks[$0] } } ?? picks
        let keptIDs = Set((change?.kept ?? []).map { items[$0].id })
        loadingAdds = change != nil
        loading = toLoad.map { p in
            (p.supportedContentTypes.contains { $0.conforms(to: .livePhoto) } ? "Live Photo"
                : p.supportedContentTypes.contains { $0.conforms(to: .movie) } ? "Video" : "Photo", nil)
        }
        defer { if !Task.isCancelled { loading = [] } } // a cancelled load was replaced; the new one owns `loading`
        guard picks != loadedSelection, !picks.isEmpty || !items.isEmpty else { return }
        status = "Loading…"
        let loaded: [CollageItem]
        do {
            loaded = try await loadInOrder(toLoad.count, load: { try await loadItem(toLoad[$0]) },
                                           ready: { i, item in if !Task.isCancelled { loading[i].item = item } },
                                           discard: { removeFiles([$0]) })
        } catch {
            if !Task.isCancelled { status = "Couldn't load an item: \(error.localizedDescription)" }
            return
        }
        for (item, pick) in zip(loaded, toLoad) { pickOf[item.id] = pick }
        let kept = items.filter { keptIDs.contains($0.id) }
        if change != nil, loaded.isEmpty, kept.count == items.count {
            // only the pick order changed; the collage keeps its own order
        } else if change != nil {
            // Dropped cells close up as with Remove and new ones join the emptiest bands; Undo goes back to before.
            let total = kept.count + loaded.count
            var next = kept + loaded, nextLayout: Layout?
            if let layout, layout.cellCount == items.count, !kept.isEmpty, total <= 12 {
                var l = layout
                for i in items.indices.reversed() where !keptIDs.contains(items[i].id) { l = l.removing(cell: i) }
                let grown = l.adding(cells: loaded.count)
                next = kept
                for (k, at) in grown.at.enumerated().sorted(by: { $0.1 < $1.1 }) { next.insert(loaded[k], at: at) }
                nextLayout = grown.layout
            }
            claudeNote = "\(loaded.count) added, \(items.count - kept.count) removed."
            setUndo((items, layout, loadedSelection, free))
            withAnimation(reduceMotion ? .easeInOut : .spring(duration: 0.6)) { setItems(next, layout: nextLayout) }
        } else {
            // shortcut: without asset identifiers (e.g. items opened from a draft) the selection reloads every item and drops its edits.
            removeFiles(items + heldItems)
            keep = min(6, loaded.count)
            setItems(loaded, layout: nil)
            undo = nil
            designs = DesignHistory()
            designNote = ""
            claudeNote = ""
            recap = nil
            style.motion = nil
            if let recapPending { applyRecap(recapPending) }
        }
        recapPending = nil
        loadedSelection = picks
        haptic.play(.impact(weight: .light))
        let stillIDs = Set(toLoad.indices.filter { toLoad[$0].supportedContentTypes.contains { $0.conforms(to: .livePhoto) } && !loaded[$0].isLivePhoto }.map { loaded[$0].id })
        let stills = items.indices.filter { stillIDs.contains(items[$0].id) }
        status = !stills.isEmpty ? "Couldn't read the video of Live Photo \(stills.map { "\($0 + 1)" }.joined(separator: ", ")), so it's used as a still."
            : items.count < 2 ? "Choose at least 2 items." : ContentView.hint
    }

    private func loadItem(_ pick: PhotosPickerItem) async throws -> CollageItem {
        // A Live Photo is used through its paired video; writing the resource needs no library read access.
        if let live = try? await pick.loadTransferable(type: PHLivePhoto.self),
           let resource = PHAssetResource.assetResources(for: live).first(where: { $0.type == .pairedVideo }) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
            var item = try await CollageItem(video: url, length: length)
            item.isLivePhoto = true
            return item
        }
        guard let file = try await pick.loadTransferable(type: PickedFile.self) else { throw CollageError("Unsupported item.") }
        return UTType(filenameExtension: file.url.pathExtension)?.conforms(to: .movie) == true
            ? try await CollageItem(video: file.url, length: length) : try CollageItem(still: file.url)
    }

    /// Renders the collage once; saves it as a Live Photo, or as a plain video.
    /// `kind` is "Live Photo", "Video" or "Photo".
    private func export(as kind: String) async {
        progress = 0
        stage = ""
        status = "Creating…"
        haptic.play(.impact(weight: .medium))
        let idle = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true // a long 4K export must not be cut short by auto-lock
        defer { UIApplication.shared.isIdleTimerDisabled = idle }
        removeExported()
        let report = { (p: Double, s: String) in Task { @MainActor in if progress != nil { progress = p; stage = s } } }
        let canvas = quality.canvas(aspect)
        do {
            if kind == "Recap Reel", let recap {
                let reel = try await exportRecapReel(items: items, design: recap, year: Recap.year(), layout: collage, style: style, overlays: overlays,
                                                     quality: quality) { report($0, $1) }
                exported = [reel]
                stage = "Saving to Photos"
                _ = try await saveVideo(reel)
                status = "Recap Reel saved to Photos"
            } else if kind == "Photo" {
                let photo = try await exportPhoto(items: items, layout: collage, canvas: canvas, style: style, length: length, overlays: overlays) { report($0, $1) }
                exported = [photo] // Photos copies it; the result screen still reads it
                stage = "Saving to Photos"
                _ = try await savePhoto(photo)
                status = "Photo saved to Photos"
            } else {
                let out = try await exportLivePhoto(items: items, layout: collage, canvas: canvas, style: style, length: length, overlays: overlays) { report($0, $1) }
                stage = "Saving to Photos"
                if kind == "Video" {
                    try? FileManager.default.removeItem(at: out.photo)
                    exported = [out.video]
                    _ = try await saveVideo(out.video)
                    status = "Video saved to Photos"
                } else {
                    exported = [out.photo, out.video]
                    _ = try await saveLivePhoto(photo: out.photo, video: out.video)
                    status = "Saved to Photos"
                }
            }
            saveCount += 1
            cleanPrint = fingerprint
            savedAs = kind == "Recap Reel" ? "Video" : kind // the result screen celebrates, with its own success haptic
        } catch {
            haptic.play(.error)
            status = Task.isCancelled ? "Error: export stopped because Liveloom left the screen. Keep the app open until it finishes."
                : "Error: \(error.localizedDescription)"
        }
        progress = nil
    }
}

/// What the text panel edits: an overlay's text, or an item's caption (by id, so it follows the item).
enum TextTarget: Equatable { case overlay(UUID), caption(UUID) }

/// Runs `load(0..<count)` at most `width` at a time; `ready` gets each result as it lands, the return keeps index order.
/// On failure or cancellation every result made so far, or landing after, goes to `discard`, then the error is rethrown.
@MainActor
func loadInOrder<T: Sendable>(_ count: Int, width: Int = 4, load: @escaping @Sendable (Int) async throws -> T,
                              ready: (Int, T) -> Void, discard: (T) -> Void) async throws -> [T] {
    var results = [T?](repeating: nil, count: count)
    do {
        try await withThrowingTaskGroup(of: (Int, T).self) { group in
            var next = 0
            func start() {
                guard next < count else { return }
                let i = next
                next += 1
                _ = group.addTaskUnlessCancelled { (i, try await load(i)) }
            }
            for _ in 0..<width { start() }
            do {
                while let (i, value) = try await group.next() {
                    results[i] = value
                    ready(i, value)
                    start()
                }
            } catch {
                group.cancelAll()
                while let late = await group.nextResult() { if case .success((_, let value)) = late { discard(value) } }
                throw error
            }
        }
        try Task.checkCancellation() // a cancelled group may have left items unstarted
    } catch {
        results.compactMap { $0 }.forEach(discard)
        throw error
    }
    return results.map { $0! }
}

/// A picked video or image file, copied out of the picker's temporary location (never decoded here).
struct PickedFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie, importing: copy)
        FileRepresentation(importedContentType: .image, importing: copy)
    }

    private static func copy(_ received: ReceivedTransferredFile) throws -> PickedFile {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + received.file.pathExtension)
        try FileManager.default.copyItem(at: received.file, to: url)
        return PickedFile(url: url)
    }
}

/// Paste, save or remove the Anthropic API key used by Auto-arrange.
struct ClaudeSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var saved = APIKeyStore.load() != nil
    @State private var message = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(saved ? "A key is saved — paste to replace" : "Anthropic API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("apiKeyField")
                    Button("Save") {
                        do {
                            try APIKeyStore.save(key.trimmingCharacters(in: .whitespacesAndNewlines))
                            key = ""
                            saved = true
                            message = "Key saved on this device."
                        } catch { message = error.localizedDescription }
                    }
                    .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("apiKeySave")
                    if saved {
                        Button("Remove", role: .destructive) {
                            APIKeyStore.delete()
                            saved = false
                            message = "Key removed."
                        }
                    }
                } footer: {
                    Text("Optional: Liveloom works fully without a key. When you tap Auto-arrange, Design with Claude or Suggest, small previews of the selected photos, the text you typed and, for Refine, the current design are sent to Anthropic using your API key. Usage is billed to your Anthropic account.")
                }
                Section {
                    Link("Privacy policy", destination: URL(string: "https://kleash.github.io/liveloom/privacy")!)
                        .accessibilityIdentifier("claudePrivacyLink")
                }
                if !message.isEmpty { Text(message) }
            }
            .navigationTitle("Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// "Optional" on a Claude section's header.
struct OptionalTag: View {
    var body: some View {
        Text("Optional · uses your own Claude key")
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.white.opacity(0.12), in: Capsule())
    }
}

/// Design with Claude: an optional brief and Generate; once a design is on screen, Claude's explanation, a change request
/// with Refine, and Undo back through the designs.
struct DesignSheet: View {
    @Binding var brief: String
    @Binding var change: String
    let explanation: String
    let designed: Bool // a design is on screen, so Refine and Undo apply
    let generate: () -> Void
    let refine: () -> Void
    let undo: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What's the vibe? e.g. birthday, pastel, playful", text: $brief, axis: .vertical)
                        .lineLimit(1...3)
                        .accessibilityIdentifier("designBrief")
                    Button("Generate", systemImage: "sparkles", action: generate).accessibilityIdentifier("designGenerate")
                } footer: {
                    Text("Claude chooses the layout, crops, looks, captions, a title and stickers. Text and stickers you placed yourself stay.")
                }
                if designed {
                    Section("Claude's design") {
                        if !explanation.isEmpty { Text(explanation).accessibilityIdentifier("designExplanation") }
                        TextField("Change request, e.g. more pastel, fewer stickers, bigger title", text: $change, axis: .vertical)
                            .lineLimit(1...3)
                            .accessibilityIdentifier("designChange")
                        Button("Refine", systemImage: "wand.and.stars", action: refine)
                            .disabled(change.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("designRefine")
                        Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
                            .accessibilityHint("Goes back to before the last design.")
                            .accessibilityIdentifier("designUndo")
                    }
                }
            }
            .navigationTitle("Design with Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.accessibilityIdentifier("designDone") }
        }
        .presentationDetents([.medium, .large])
        .accessibilityIdentifier("designSheet")
    }
}

/// Plays the Live Photo in a loop, aspect-fit.
struct LivePhotoView: UIViewRepresentable {
    let livePhoto: PHLivePhoto

    final class Loop: NSObject, PHLivePhotoViewDelegate {
        func livePhotoView(_ view: PHLivePhotoView, didEndPlaybackWith playbackStyle: PHLivePhotoViewPlaybackStyle) {
            view.startPlayback(with: .full)
        }
    }

    func makeCoordinator() -> Loop { Loop() }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        guard view.livePhoto !== livePhoto else { return }
        view.livePhoto = livePhoto
        view.startPlayback(with: .full)
    }

    // Without this SwiftUI sizes the view to its intrinsic size, which is the Live Photo's pixel size (1080 or 2160 pt wide).
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PHLivePhotoView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
