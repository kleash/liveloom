# App Store optimisation: reasoning, keywords and alternates

Three localizations: en-US (primary, in `appstore/`), en-GB (`appstore/en-GB/`) and es-MX (`appstore/es-MX/`).
Counts are Unicode characters (not bytes), measured with a script on 2026-11-12; see "Character counts" below.
The en-US tables and reasoning that follow are unchanged unless noted.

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

## Lock Screen wallpaper: tested, not used

Considered: en-US subtitle `Moving Video Grid & Wallpaper` (29). **Tested 2026-11-12 on a real iPhone: a Liveloom
collage set as the Lock Screen wallpaper does not animate** (no motion on touch-and-hold or on wake). So no locale
claims wallpaper or Lock Screen use, and `wallpaper`, `lockscreen`, `fondo de pantalla` and similar are not used in
any name, subtitle, keyword field, promotional text, description or What's New. The en-US subtitle stays
`Moving Video Grid for Stories`, and each locale has a single `keywords.txt`.

## Localizations and per-locale keyword strategy

### Which storefronts index which locales

Apple's App Store Connect reference ("Localizations by storefront",
https://developer.apple.com/help/app-store-connect/reference/app-store-localizations, read 2026-11-12) lists a
default language and the additional languages each storefront supports. It does **not** say which of them are
searched. That localizations other than the default are also indexed for search in a storefront ("cross-localization")
is ASO-vendor practice and observation (AppTweak, MobileAction, AppFollow, aso.dev and others), not
Apple-documented. Relevant rows of Apple's table:

| Storefront | Default | Also supported (reported as also indexed) |
|---|---|---|
| United States | English (U.S.) | Spanish (Mexico), plus Arabic, Chinese (Simplified/Traditional), French, Korean, Portuguese (Brazil), Russian, Vietnamese |
| United Kingdom | English (U.K.) | none |
| India | English (U.K.) | Indian languages only (Hindi, Bangla, Tamil, ...) |
| Mexico | Spanish (Mexico) | English (U.K.) |
| Australia | English (Australia) | English (U.K.) |
| Canada | English (Canada) | French (Canada) |

Consequences, if the vendor reading is right:
- **es-MX is the locale that adds keyword room in the US**, not en-GB. Its Spanish words are searched in the US
  alongside en-US; they don't repeat any en-US word, so nothing is wasted.
- **en-GB is not listed for the US.** It is the default for the UK and India, and an additional locale for Mexico
  and Australia. In the UK and India, en-GB becomes what is shown and searched instead of en-US, so its keyword
  field replaces en-US's there; it does not add to it.
- The en-GB keyword list below follows the decision to use only words not in en-US (extra room in Mexico and
  Australia). The cost: in the UK and India the en-US keyword words (maker, layout, template, ...) are no longer
  indexed; the name and subtitle, which carry most weight, are the same, so "live photo collage", "video grid" and
  "moving collage" still rank there. If UK/India search data looks weak after launch, put the en-US keyword list in
  en-GB instead (it has no US-only spellings).

### en-US (unchanged)

Name, subtitle and keywords as in the tables above. Only change: "any colour" in the description corrected to US
spelling "any color".

### en-GB

Same name, subtitle, promotional text and What's New (no US-only spellings in them). Description: "colour",
"licence" (the en-US text has no other US/UK spelling differences). Keyword field: only words not used anywhere in
en-US's name, subtitle or keywords, all describing real features:

| Keyword | Why |
|---|---|
| filmstrip | Film strip template; filmstrip trimmer |
| caption | Captions on every cell; caption ideas |
| text | "add text to photo", text with entrance animations |
| emoji | Emoji stickers |
| filter | Per-cell filters |
| trim | Trim videos and Live Photos |
| crop | Crop, rotate, flip |
| heart | Hearts template, heart sticker ("heart collage") |
| shapes | Shapes templates (circles, hearts, arches, honeycomb, blobs) |
| split | Splits templates ("split screen", "split photo") |
| booth | Photo booth template |
| instant | Instant-photo prints (Scrapbook) |
| memories | Occasion term: "memories collage" |
| holiday | UK word for vacation: "holiday collage", "holiday video" |
| 4k | 4K export |

Dropped for length: `pic`, `birthday`, `trip`, `picture`.

### es-MX

Research (App Store Mexico, 2026-11): Spanish listings lead with "Collage de Fotos", "Collage de video", "Editor de
Fotos" and "fotos en movimiento" (for example *Sway Motion Collage de fotos*, *Collage de Fotos - Collageable*,
*Mix Collage*); the Mexican listings use "video" (no accent), "stickers" and "historias". Apple's Spanish support
pages keep "Live Photo(s)" untranslated ("una Live Photo", album "Live Photos"), so the name uses it as is.

- **Name: `Liveloom: Collage Live Photo`.** Keeps the brand and Apple's term; "collage" is the same word in Spanish.
- **Subtitle: `Fotos en movimiento y video`.** Adds "fotos" (the Spanish search word; "Photo" in the name is
  English), "movimiento" ("fotos en movimiento", "collage en movimiento") and "video" ("collage de video",
  "video collage"). "en" and "y" are stop words.
- **Keywords:** none repeat a word of the es-MX name or subtitle; in the US they also add to en-US because they are
  Spanish.

| Keyword | Why |
|---|---|
| historias | Story canvas 9:16: "collage para historias" |
| plantilla | "plantilla de collage", "plantillas" |
| cuadrícula | "cuadrícula de fotos" (photo grid) |
| montaje | "montaje de fotos", "montaje de video" |
| animado | "collage animado", "fotos animadas" |
| marco | "marco de fotos" (frame) |
| unir | "unir fotos", "unir videos" (very common Spanish query) |
| juntar | "juntar fotos" (Mexican usage of the same intent) |
| stickers | Stickers (the word used in Mexico) |
| texto | "poner texto a fotos" |
| filtros | Per-cell filters |
| recuerdos | Occasion term: "collage de recuerdos" |

Dropped for length: `editor` (also in en-US, so it adds nothing in the US), `crear`, `bucle`, `cumpleaños`.
Accented forms are written correctly; ASO vendors report App Store search ignores accents, which is not
Apple-documented.

- **Description, promotional text, What's New:** written in Mexican Spanish (tú, "video", "agregar", "mantener
  presionada", "fototeca", "llavero"), with the same facts as en-US. Button names (Auto-arrange, Keep best, Design
  with Claude, Generate, Refine, Suggest) stay in English because the app's interface is English only; the promo
  text drops "film strips" to fit 170.

## Character counts (all fields, all locales)

Counted as Unicode characters without the trailing newline (Python `len`), 2026-11-12.

| Field (limit) | en-US | en-GB | es-MX |
|---|---|---|---|
| Name (30) | 28 | 28 | 28 |
| Subtitle (30) | 29 | 29 | 27 |
| Keywords (100) | 100 | 98 | 97 |
| Promotional text (170) | 169 | 169 | 170 |
| Description (4000) | 3247 | 3248 | 3767 |
| What's New (4000) | 250 | 250 | 268 |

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


## Decision 2026-11-12: en-GB uses the en-US keyword list

Apple's storefront table makes English (U.K.) the default listing in the UK and India, so it replaces en-US there rather than adding to it. To keep the core terms in those storefronts, en-GB/keywords.txt now repeats the en-US list. The extra-terms list it had (filmstrip, caption, text, emoji, filter, trim, crop, heart, shapes, split, booth, instant, memories, holiday, 4k) is kept here as the first candidate for a later keyword test.
