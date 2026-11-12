# App information

## Category

- **Primary: Photo & Video.** Liveloom makes and saves photos and videos; this is where people searching for
  collage, video collage and Live Photo apps browse, and where every competing collage app sits.
- **Secondary: Lifestyle** (recommended over Entertainment). Collages are made for birthdays, trips, weddings and
  everyday moments, which is Lifestyle territory, and the Lifestyle charts are less crowded with collage makers than
  Photo & Video, so a secondary listing there has a better chance of being seen. Entertainment is for apps whose
  main purpose is to entertain (video, games-adjacent, fun content); a creation tool fits it less well.

## Age rating

Answer **None** to every content question (cartoon or realistic violence, sexual content or nudity, profanity or
crude humour, drugs, alcohol or tobacco, horror or fear themes, mature or suggestive themes, simulated gambling,
medical or treatment information, contests). Answer **No** to:

- **Unrestricted web access:** No. The app opens no web views; the only network use is the optional Anthropic API
  request, which returns layout settings, not browsable content.
- **User-generated content / messaging or chat:** No. Nothing is shared with other users; collages are saved to the
  user's own photo library.
- **Gambling, contests, loot boxes:** No.
- **Age assurance / parental controls / in-app controls:** None needed.

Result: **4+**. Liveloom shows only the user's own photos and the text they type; it has no feed, no social features
and no content from other people.

Note on the Claude features: the generated captions and design text come from an AI model. They are suggestions
the user can edit or ignore, and Anthropic's API applies its own usage policies, so this does not change the rating;
if App Store Connect asks whether the app generates content with AI, answer Yes and describe it as optional,
user-initiated caption and layout suggestions.

## Other fields

- **Copyright:** 2026 kleash (see `copyright.txt`)
- **Price:** Free (assumption; no in-app purchases in the code)
- **Bundle ID:** com.kleash.liveloom, version 1.0.0, iOS 18 or later, iPhone and iPad
- **Encryption:** the app declares `ITSAppUsesNonExemptEncryption = NO` (it uses only HTTPS through the system).
- **URLs:** see `urls.txt`
- **Localizations (store metadata only; the app's interface is English):** English (U.S.) as the primary language,
  files in `appstore/`; English (U.K.) in `appstore/en-GB/`; Spanish (Mexico) in `appstore/es-MX/`. Each folder has
  name, subtitle, keywords, promotional text, description and What's New. Strategy and counts are in `ASO.md`.

## Listing languages (decided 2026-11-12)

Ship all three listings that are written: English (U.S.), English (U.K.) and Spanish (Mexico). No other listing languages (no Chinese, Japanese or Korean). The app itself is English only.
