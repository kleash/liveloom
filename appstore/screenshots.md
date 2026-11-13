# Screenshot plan

Capture after the UI redesign. Sizes: **iPhone 6.9"** 1320 × 2868 (portrait) and **iPad 13"** 2064 × 2752 (portrait).
App Store Connect scales these down for the smaller devices. Up to 10 are allowed; the first three show in search
results, so they carry the pitch.

Style: the app screen in the lower ~80 % with a headline above it on the brand gradient (indigo → magenta → orange),
headline in white, bold, 2 lines at most. Use photos you have the rights to: a trip, a
birthday, pets, food, friends. Avoid other apps' names and logos in every image (guideline 2.3.7), and avoid showing
the Apple Live Photos glyph as decoration; the LIVE badge inside the Photos app screenshot is fine.

| # | Headline (caption) | What the screen shows |
|---|---|---|
| 1 | **Live Photo collages that move** | The editor with a 6-cell grid of Live Photos and videos, mid-play (pick a frame where motion is visible: hair, water, a wave), a short title in title space. This is the hero; it must read in search results. |
| 2 | **Saved as a real Live Photo** | The result screen after Create, or the Photos app showing the saved collage with its LIVE badge. Sub-caption: "or as a video or photo". |
| 3 | **Hearts, film strips & scrapbook** | The template strip open on a free template (hearts or film strip) with the category tabs visible: Grid, Shapes, Scrapbook, Splits, Film. |
| 4 | **Drag to resize. Swap with a tap.** | A grid mid-drag on a divider, or a long-press swap in progress. |
| 5 | **Trim, crop and filter every clip** | The item editor: filmstrip trimmer with the cover frame marked, a filter row, crop in progress. |
| 6 | **Text, emoji & animated stickers** | A collage with a caption, an emoji and a drawn sticker (heart or sparkle), the text panel open with fonts and the entrance animation choice. |
| 7 | **Design it with Claude** | The Design with Claude sheet with a brief ("birthday, pastel, playful") and the generated collage behind it. Sub-caption: "Optional. Uses your own Anthropic key." |
| 8 | **4K, up to 30 seconds** | The export menu or result with HD/4K and the length choice (3–30 s) visible; or Drafts if the redesign gives them a better screen. |

iPad: the same eight, captured on the iPad layout (the collage larger, panels beside it). If the iPad layout puts
the editor and templates side by side, use that for #3 and #5.

Optional App Preview video (15–30 s, same sizes): Choose photos → Layout, Shapes, hearts → Create → the
result playing. No music needed; App Store previews autoplay muted.

## Final set (2026-11-12)

Captured from the final UI with only the face-free photos in `ScreenshotMedia/` (git-ignored). The plan's #4 (drag to
resize), #7 (Design with Claude) and #8 (4K, length) were swapped for the 2026 Recap, which shows better; the empty-state
hero went to the how-to page instead. Same captions on iPhone and iPad.

| File (in `iphone-6.9/` 1320 × 2868 and `ipad-13/` 2064 × 2752) | Headline | Screen |
|---|---|---|
| `01-collage.png` | **Live Photo collages that move** | Six Live Photos in Arches with the title "Island days" |
| `02-saved-live-photo.png` | **Saved as a real Live Photo** (sub: "or as a video or photo") | The result screen, "It moves!", Share |
| `03-templates.png` | **Hearts, film strips & scrapbook** | The Layout panel on Shapes with the category chips |
| `04-text.png` | **Text, emoji & animated stickers** | The Text panel: Marker font, yellow, entrance choice |
| `05-trim.png` | **Trim, crop and filter every clip** | The clip editor: filters, adjustments, filmstrip trimmer |
| `06-recap.png` | **Your 2026 Recap, month by month** | The tear-off calendar Recap, settled |
| `07-recap-tear-off.png` | **Watch every month tear off** | The tear-off calendar mid-tear |
| `08-recap-designs.png` | **Photo dump, film reel or tear-off** | The Recap design picker on Photo dump |

README and website media in `docs/assets/`: `hero.png` (01, 06 and 02 side by side, 1572 × 1100), `howto-1..4.png`
(raw iPhone screens at 552 × 1200: start screen, Layout panel, collage with Create, result) and `recap.gif` (the
saved Recap Live Photo's 3 s video, 360 × 640, looping).

No App Preview video: the Recap flow passes through the system photo picker, which shows the whole simulator library.

### iPhone Duo

The same eight in `iphone-duo/` at **1398 × 2034**, the Duo's outer (cover) display in portrait, the size the simulator's
screenshots come out at. Apple's [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)
list iPhone Duo as 1398 × 2034 / 2034 × 1398 (outer display) or 2007 × 2853 / 2853 × 2007 (inner display), required from
April 2027 for apps built with the iOS 27.1 SDK or later. The App Store Connect API has no display type for it yet:
[ScreenshotDisplayType](https://developer.apple.com/documentation/appstoreconnectapi/screenshotdisplaytype) still ends at
`APP_IPHONE_67`, and Apple says upload support for iPhone Duo comes later this year
([forum](https://developer.apple.com/forums/thread/845505)); upload these by hand in App Store Connect once it takes them.

The simulator (iPhone Duo, iOS 27.2) opens folded, on the 466 × 678 pt outer display, and `simctl` has no fold command
(`simctl io <udid> screenConfig --display=primary power off` only blanks that screen), so the inner display can't be shot.
Steps as below with the Duo's udid, then `swift scripts/frame-screenshots.swift /tmp/ll-raw/duo appstore/screenshots/iphone-duo 1398 2034`.
The Duo's status bar sits in a strip on the right of the screen, not along the top. Its picker shows about nine
thumbnails at a time, so the test scrolls the grid to find all twelve. On a new Duo simulator the Photos permission needs
the TCC workaround once: `xcrun simctl privacy <udid> grant photos com.kleash.liveloom` (and `photos-add`), shut down,
`sqlite3 .../data/Library/TCC/TCC.db "update access set auth_version=2 where service='kTCCServicePhotos' and client='com.kleash.liveloom'"`, boot.

### Regenerating

One simulator booted at a time (iPhone 17 Pro Max, iPad Pro 13-inch (M5), iPhone Duo); for each:

1. `xcrun simctl boot <udid>`, `xcrun simctl uninstall <udid> com.kleash.liveloom` (a fresh install; the Photos
   permission survives it), and the clean status bar:
   `xcrun simctl status_bar <udid> override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3`.
2. Once per simulator, add the media dated 1 December so they're the newest items and the test can find them by label
   (the order sets the months, January first; the last six are the main collage):
   `cd ScreenshotMedia && swift ../scripts/redate-media.swift /tmp/ll-media "2026:12:01 09:00:00" shot01.jpeg shot05.jpeg
   shot02.jpeg shot06.jpeg shot10.jpeg shot09.jpeg shot03.jpeg shot08.jpeg shot11.jpeg shot07.jpeg shot12.jpeg shot04.jpeg`,
   then `xcrun simctl addmedia <udid>` with each `/tmp/ll-media/shotNN.jpeg shotNN.mov` pair in the same order.
3. `TEST_RUNNER_LL_SCREENSHOTS=1 TEST_RUNNER_LL_SHOTS_DIR=/tmp/ll-raw/iphone xcodebuild -scheme LiveloomUI
   -destination id=<udid> test -only-testing:LiveloomUITests/WalkthroughUITests/testScreenshots` (skipped without the
   flag, so normal UI test runs don't take screenshots).
4. The Recap preview replays its tear now and then: copy the best mid-tear `recap-tearing-N.png` to `recap-tearing.png`
   (and a settled one over `recap-tearoff.png` if it caught a tear), then
   `swift scripts/frame-screenshots.swift /tmp/ll-raw/iphone appstore/screenshots/iphone-6.9 1320 2868` (iPad: `ipad-13 2064 2752`;
   iPhone Duo: `iphone-duo 1398 2034`).
5. `xcrun simctl status_bar <udid> clear`, `xcrun simctl shutdown <udid>`.

Docs: `swift scripts/make-hero.swift docs/assets/hero.png 1100 <iphone 01, 06, 02>`; `sips -Z 1200` of the raw `hero`,
`layout`, `collage` and `result` PNGs for `howto-1..4.png`; `swift scripts/make-gif.swift <the Recap's .MOV from the
simulator's DCIM> docs/assets/recap.gif 360 3 12`.
