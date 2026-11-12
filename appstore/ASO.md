# App Store optimisation: reasoning, keywords and alternates

All metadata is en-US. Counts are characters as App Store Connect counts them.

| Field | Text | Chars |
|---|---|---|
| Name | `Liveloom: Live Photo Collage` | 28 / 30 |
| Subtitle | `Moving Video Grid for Stories` | 29 / 30 |
| Keywords | `maker,layout,motion,animated,montage,combine,merge,scrapbook,template,frame,editor,loop,sticker,clip` | 100 / 100 |
| Promotional text | see `promotional_text.txt` | 169 / 170 |
| Description | see `description.txt` | ~3,250 / 4,000 |

## What competitors do (researched 2026-11)

- **Collage makers own the generic terms.** The big incumbents put "Collage Maker", "Photo Grid" and "Video
  Collage" in the name or subtitle (for example *Collage Maker - LiveCollage*, *PhotoGrid: Video Collage Maker*,
  *VideoGrid: Photo Collage Maker*, *Wecol: Video Collage Maker*). Third-party ASO guides list "collage maker" among
  the top Photo & Video keywords and "video collage" as a rising feature keyword; the category's average keyword
  difficulty is high (around 70/100 on one tracker), so a new app cannot win "collage maker" alone.
- **"Live Photo collage" is a niche with few direct players.** Apps that lead with it: *PopGrid: Live Photo Collage*
  (later retitled "Photo Collage & Grid", subtitle "Merge Photos, Live & Carousels"), *LiveGrid* (1–9 items, exports
  Live Photo/MP4/GIF) and *LiveLog: Live Photo Editor*. Several "Live Photo" apps are really converters
  (video to Live Photo, Live Photo to video) rather than collage makers.
- **Nobody clearly owns "moving collage" or "motion collage".** No listing found uses them in name or subtitle, which
  makes them cheap to rank for and an honest description of what Liveloom does.
- Listings that convert open the description with the outcome ("Turn your photos, Live Photos and videos into
  scroll-stopping collages") and then use short capitalised sections. `description.txt` follows that pattern.

## Choices

**Name: "Liveloom: Live Photo Collage".** The name field is the strongest ranking signal. "Live Photo Collage" is
the exact phrase people search for this job and is the app's real differentiator: it saves a genuine Live Photo,
which most collage apps don't. It also covers the partial queries "live photo", "photo collage" and "live collage".
"Live Photo" is Apple's feature name and is used descriptively by many listed apps; it is not another app's name.

**Subtitle: "Moving Video Grid for Stories".** Adds four new indexed words without repeating the name: "moving"
(moving collage), "video" (video collage, video grid, live photo to video), "grid" (photo grid, video grid) and
"stories" (story collage, which also matches the 9:16 story canvas). Apple combines words across name, subtitle and
keywords, so "video collage", "photo grid", "moving collage", "story collage" and "live photo video" are all
covered without spending keyword characters on them.

**Keywords (100 chars).** Rules applied: no word already in the name or subtitle (Apple indexes those already), no
plural duplicates, no spaces after commas, no competitor or trademarked app names, nothing the app does not do.

| Keyword | Why |
|---|---|
| maker | "collage maker", "video collage maker", "grid maker": the highest-volume pattern in the category |
| layout | "photo layout", "collage layout" |
| motion | "motion collage", "motion photo" |
| animated | "animated collage", "animated photo" (cells move; stickers animate in) |
| montage | "photo montage", "video montage" |
| combine | "combine photos", "combine videos", "combine live photos" |
| merge | "merge photos", "merge videos", "merge live photos" |
| scrapbook | Scrapbook templates (instant-photo prints, taped stack) |
| template | "collage template", "story template" |
| frame | "photo frame", "frame collage" (layouts are frames to many searchers) |
| editor | "photo editor", "video editor", "live photo editor" (crop, trim, filters, captions) |
| loop | "loop video", "live photo loop" (shorter clips loop; the Live Photo can loop in other apps) |
| sticker | "photo stickers", "emoji sticker" |
| clip | "clip collage", "video clip" |

**Alternates** (swap in after a few weeks of App Store Connect search data): `filmstrip`, `caption`, `4k`, `pic`,
`instant`, `booth`, `memories`, `birthday`, `trip`, `picture`, `split`, `heart`,
`converter`. Subtitle alternates: `Moving Collage & Video Grid` (27; repeats "collage", so frees nothing),
`Motion Grids, Stories & Text` (28), `Video Grid & Story Maker` (24; then drop `maker` from keywords).

## Deliberately not used (guideline 2.3.7)

- Other apps and platforms: Instagram, Boomerang, TikTok, Reels, Snapchat, Facebook, Pinterest, LiveCollage, PhotoGrid,
  LiveGrid, PopGrid, Canva, CapCut. Not in name, subtitle, keywords, promotional text, description, screenshots or
  What's New. The description says "apps that support Live Photos" instead.
- `polaroid` (a trademark): the metadata says "instant-photo prints". The in-app template is named "Polaroid scatter";
  a screenshot that shows that label is fine, but don't put the word in a caption.
- `gif`: Liveloom does not export GIFs.
- `free`, `best`, `#1`, prices: not allowed or not verifiable.
- `ai`: the AI features are optional and need the user's own key; leading with them would oversell. Claude is
  named in the description only, accurately.

## Things to re-check before submitting

- After the UI redesign: the button names in `review_notes.txt` (Create Live Photo, More, the sparkles button) and the
  screenshot captions in `screenshots.md`.
- Name availability: App Store Connect rejects a name already taken; "Liveloom" alone is the fallback, with
  "Live Photo Collage" moved into the subtitle.
