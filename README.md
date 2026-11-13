# Liveloom

**Live Photo collages that move.** Liveloom is an open-source iPhone and iPad app that turns Live Photos, videos and
still photos into one moving collage and saves it as a genuine Live Photo, so apps that support Live Photos treat it
as one (Instagram, for example, offers its looping effect for it). It can also save the collage as a video or a
still photo. No account, no ads, no tracking.

<p align="center"><img src="docs/assets/hero.png" alt="Liveloom: a moving Live Photo collage on iPhone" width="800"></p>

<p align="center"><img src="docs/assets/recap.gif" alt="A 2026 Recap tear-off calendar: the pages tear off and land month by month" width="360"></p>

<!-- TODO: App Store badge. Once the app is live, replace "#" with its App Store URL and use Apple's official
     "Download on the App Store" badge artwork (https://developer.apple.com/app-store/marketing/guidelines/). -->
[**Download on the App Store**](#) (coming soon) · [Website](https://kleash.github.io/liveloom/) ·
[Support](https://kleash.github.io/liveloom/support) · [Privacy](https://kleash.github.io/liveloom/privacy) · [How to make a Live Photo collage](https://kleash.github.io/liveloom/how-to-make-a-live-photo-collage)

## Features

**Pick and lay out**
- 2–12 Live Photos, videos or stills (up to 30 with Auto-arrange's "Keep best"). Items load four at a time while the
  collage's grid fills in, with progress and tips.
- Generated grid layouts for the number of items, draggable dividers, and your own saved templates (2–12 cells, up to
  4 bands of up to 4 cells).
- Free templates beyond the grid: Shapes (circles, hearts, arches, honeycomb, blobs), Scrapbook (tilted polaroids,
  taped prints), Splits (diagonal bands, slanted grid, waves) and Film (film strip, photo booth), each generated for
  the number of items, over a solid or gradient background.
- Canvas 9:16, 1:1 or 4:5; spacing, corner radius and background colour; title space (a band free of photos at the
  top, bottom or both) with an adjustable height.

**Edit**
- A moving preview: each video and Live Photo cell plays in place over its trim, with its crop and look (from small
  preview copies; still under Reduce Motion).
- Adjust mode on the preview: drag a photo to move it in its cell, pinch to zoom it, drag a caption anywhere in its
  cell; in a free template, tap a cell for handles that move it (top-left) and resize and turn it (bottom-right).
- Long-press and drag to swap two cells, or Swap in a cell's editor and tap the other cell; Replace puts another photo
  or video from Photos in that cell (same place, size and caption). Remove an item (Undo brings it back), or add and
  drop items in the picker ("Add or Change Photos"): the other cells keep their places, sizes and edits.
- Per item: crop (pinch and drag), rotate, flip, six filters, brightness, contrast and saturation; a filmstrip trimmer
  for videos and Live Photos that plays the selection and marks the cover frame; a caption (top, middle or bottom;
  S, M or L; three looks; four fonts and any colour), with optional ideas from Claude.
- Text, emoji and drawn stickers (heart, star, arrow, speech bubble, sparkle, tape) over the whole collage: drag,
  pinch and twist them into place, or snap text to the header, middle or footer; ten fonts, seven text styles,
  colours, alignment, and entrance animations (fade, slide up, pop, typewriter) that play at the start of the Live
  Photo and video.
- Animation for any collage (Style tab): the photos Pop in, Toss, Slide in or Flip in at the start, with duration,
  start delay and speed, and Replay on the preview.
- 2026 Recap: twelve months in one animated collage, in four designs (month-by-month reveal, photo dump, film reel,
  tear-off calendar), plus a Recap Reel and a highlight cover.
- Tap a text overlay or a caption on the preview to edit it in a panel under the collage, which stays in view above
  the panel and the keyboard and updates as you type.

**Save**
- Export as a Live Photo, a video or a still photo (the Live Photo's cover frame), in HD or 4K (4K uses HEVC), 3–30
  seconds long; shorter clips loop, HDR clips are tone-mapped. The export shows its current stage, and the result
  opens full screen, playing, with Share.
- Drafts: save a collage and reopen or delete it later.
- Optional Auto-arrange and Design with Claude (see below).

## How it works: making a real Live Photo

A Live Photo is not a special file. It is two files saved together as one Photos asset: a still image (the key
photo) and a short QuickTime movie, tied by a shared **content identifier**. Liveloom renders the collage frame by
frame with Core Image at 30 fps, then:

1. writes the movie with AVFoundation (H.264, or HEVC for 4K) and stamps it with the
   `com.apple.quicktime.content.identifier` metadata and a timed `com.apple.quicktime.still-image-time` marker at the
   cover frame;
2. writes the cover frame as a JPEG key photo carrying the same identifier (Apple maker note key 17);
3. saves both in one `PHAssetCreationRequest`, the photo as `.photo` and the movie as `.pairedVideo`.

Photos then shows it with the LIVE badge, and any app that reads Live Photos gets the motion. See
`exportLivePhoto`, `renderCollage` and `saveLivePhoto` in [`Liveloom/Collage.swift`](Liveloom/Collage.swift).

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
Requests go straight from the device to the Anthropic API (model `claude-opus-5-5`, structured JSON output) and are
billed to your Anthropic account; see the [support page](https://kleash.github.io/liveloom/support) for a cost
estimate.

What is sent, and only when you tap Auto-arrange, Generate, Refine or Suggest: small previews (at most 512 px) of the
items, the text you typed (instruction, brief or change request), and for Design the current design as settings
(layout, crops, looks, captions, text and stickers; Generate sends only the text and stickers you placed yourself, so
Claude leaves room for them). Nothing else: no original files, no location or other metadata.

## Privacy

No accounts, no analytics, no tracking. Your photos and collages stay on the device; the only thing that leaves it
is a Claude request described above, and only when you ask for one. Liveloom asks only for permission to add to your
photo library. Full policy: [kleash.github.io/liveloom/privacy](https://kleash.github.io/liveloom/privacy).

## Requirements

- Xcode 27.2 (iOS SDK 27), deploying to iOS 18 or later, iPhone and iPad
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

## Release

```sh
DEVELOPMENT_TEAM=<team id> scripts/release-ios.sh            # archive, check, export build/ios/Liveloom.ipa
DEVELOPMENT_TEAM=<team id> scripts/release-ios.sh --upload   # and upload for TestFlight
```

See the script's header for the optional `BUILD_NUMBER`, `APPSTORE_KEY_ID` and `APPSTORE_ISSUER`. The app icon (a
2 × 2 basket weave of white bands on an indigo-to-magenta-to-orange gradient) is drawn by
`swift scripts/make-icon.swift Liveloom/Assets.xcassets/AppIcon.appiconset/AppIcon.png`. App Store listing text,
privacy answers and the screenshot plan are in [`appstore/`](appstore); the website is [`docs/`](docs) on GitHub Pages.

## Contributing

Bug reports and ideas are welcome: [open an issue](https://github.com/kleash/liveloom/issues/new/choose). For a pull
request, keep it small and focused, run the `Liveloom` unit tests, and describe how you checked the change on a
simulator or device. Please don't attach personal photos you don't want to be public.

## License

MIT, see [LICENSE](LICENSE).
