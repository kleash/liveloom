# Liveloom

Liveloom is an iPhone and iPad app that puts Live Photos, videos and still photos into one collage and saves it as a
single Live Photo, so apps such as Instagram treat it as a Live Photo. It can also save the collage as a plain video
or a still photo.

## Features

- Pick 2–12 Live Photos, videos or stills (up to 30 with Auto-arrange's "Keep best"). Items load four at a time while
  the collage's grid fills in, with progress and tips.
- The preview plays each video and Live Photo cell in place over its trim, with its crop and look (from small preview
  copies; still under Reduce Motion).
- Generated layout templates for the number of items, draggable dividers, and your own saved templates (2–12 cells,
  up to 4 bands of up to 4 cells).
- Free templates beyond the grid, by category: Shapes (circles, hearts, arches, honeycomb, blobs), Scrapbook (tilted
  polaroids, taped prints), Splits (diagonal bands, slanted grid, waves) and Film (film strip, photo booth), each
  generated for the number of items, over a solid or gradient background.
- Adjust mode on the preview: drag a photo to move it in its cell, pinch to zoom it, drag a caption anywhere in its
  cell; in a free template, tap a cell for handles that move it (top-left) and resize and turn it (bottom-right).
- Long-press and drag to swap two cells, or Swap in a cell's editor and tap the other cell; Replace in the editor
  puts another photo or video from Photos in that cell (same place, size and caption). Undo reverts either.
- Remove an item from its editor (Undo brings it back), or add and drop items in the picker ("Add or Change Photos"):
  the other cells keep their places, sizes and edits, and the layout closes up or grows around them.
- Text, emoji and drawn stickers (heart, star, arrow, speech bubble, sparkle, tape) over the whole collage: drag,
  pinch and twist them into place, or snap text to the header, middle or footer; four fonts, colours, background
  bars, and entrance animations (fade, slide up, pop, typewriter) that play at the start of the Live Photo and video.
  Drawn the same in the preview and every export, and saved in drafts.
- Per item: crop (pinch and drag), rotate, flip, filters, brightness, contrast and saturation; a filmstrip trimmer
  for videos and Live Photos that plays the selection and marks the cover frame; a caption (top, middle or bottom;
  S, M or L; three looks; the four fonts and any colour), drawn the same in the preview and every export, with
  optional ideas from Claude.
- Tap a text overlay or a caption on the preview to edit it in a panel under the collage, which stays fully in view
  above the panel and the keyboard and updates as you type.
- Canvas 9:16, 1:1 or 4:5; spacing, corner radius and background colour; title space (a band free of photos at the
  top, bottom or both) with an adjustable height.
- Export as a Live Photo, a video or a still photo (the Live Photo's cover frame), in HD or 4K (4K uses HEVC), 3–30
  seconds long; shorter clips loop, HDR clips are tone-mapped. The export shows its current stage, and the result
  opens full screen, playing, with Share.
- Drafts: save a collage and reopen or delete it later.
- Optional Auto-arrange and Design with Claude (see below).

## Requirements

- Xcode 27.2 (iOS SDK 27), deploying to iOS 18 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (the `.xcodeproj` is generated and not committed)

## Build, run and test

```sh
xcodegen generate
open Liveloom.xcodeproj
```

Run the `Liveloom` scheme on a simulator or device (for a device, pick your team under Signing & Capabilities).

Two test schemes:

- `Liveloom`: unit tests (layout, Claude request/response handling, export). The export tests take about 16 minutes.
- `LiveloomUI`: one end-to-end walkthrough. It picks the first four items in the simulator's photo library, then adds the fifth.

```sh
xcodebuild test -project Liveloom.xcodeproj -scheme Liveloom -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max'
xcodebuild test -project Liveloom.xcodeproj -scheme LiveloomUI -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max'
```

Some export tests use Live Photo pairs in `Fixtures/` and are skipped without them (see `Fixtures/README.md`).

The tests that read a saved collage back from Photos need full Photos access on the simulator, which `simctl` alone
does not grant fully. Install the app once (run the tests once), then:

```sh
xcrun simctl privacy <udid> grant photos com.kleash.liveloom
xcrun simctl privacy <udid> grant photos-add com.kleash.liveloom
xcrun simctl shutdown <udid>
sqlite3 ~/Library/Developer/CoreSimulator/Devices/<udid>/data/Library/TCC/TCC.db \
  "update access set auth_version=2 where service='kTCCServicePhotos' and client='com.kleash.liveloom'"
xcrun simctl boot <udid>
```

## Auto-arrange and Design with Claude (optional)

Auto-arrange asks Claude to choose a layout, the order of the items and their crops (and, with "Keep best", which
items to keep). Design with Claude goes further and designs the whole story from an optional brief ("birthday,
pastel, playful"): a grid or a free template, the order, crops, filters and colour, captions, a title, emoji and drawn
stickers with their entrance animations, and the background. Claude only answers with instructions; the app checks
them and builds the collage with its own controls, so everything stays editable. Type a change request and Refine to
adjust it (tweaks you made by hand since are taken into account), or Undo to step back through up to 10 designs. Text
and stickers you placed or edited yourself are kept; Claude's own are replaced on each new design. With more than 12
items, Design keeps the best 12 at most (the Keep best count).

Both use your own Anthropic API key: paste it in the Claude sheet (sparkles button); it is stored only in this
device's Keychain. The same key gives caption ideas: "Suggest" in the item editor sends that item's preview.

What is sent, and only when you tap Auto-arrange, Generate, Refine or Suggest: small previews (at most 512 px) of the
items, the text you typed (instruction, brief or change request), and for Design the current design as settings
(layout, crops, looks, captions, text and stickers; Generate sends only the text and stickers you placed yourself, so
Claude leaves room for them). Nothing else: no original files, no location or other metadata.

## Privacy

No accounts, no analytics, no tracking. Your photos and collages stay on the device; the only thing that leaves it
is a Claude request described above, and only when you ask for one. Liveloom asks only for permission to add to your photo library.

## Release

```sh
DEVELOPMENT_TEAM=<team id> scripts/release-ios.sh            # archive, check, export build/ios/Liveloom.ipa
DEVELOPMENT_TEAM=<team id> scripts/release-ios.sh --upload   # and upload for TestFlight
```

See the script's header for the optional `BUILD_NUMBER`, `APPSTORE_KEY_ID` and `APPSTORE_ISSUER`. The app icon is
drawn by `swift scripts/make-icon.swift Liveloom/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.

## License

MIT, see [LICENSE](LICENSE).
