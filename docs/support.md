---
title: Liveloom support
---

# Support and FAQ

Something not working, or an idea? [Open an issue on GitHub](https://github.com/kleash/liveloom/issues/new/choose).
Liveloom is a free, open-source project by kleash.

## Live Photos

### How do I get the Live Photo effect in other apps?

Save with **Create** (the big button at the bottom right). The collage is saved to Photos as a genuine Live Photo (a photo paired with its
motion, like one from the Camera), with the LIVE badge. Then share it from Photos, or pick it from inside the other
app. Apps that support Live Photos treat it as one: for example, Instagram offers its looping effect for it.

### Why does an app show my collage as a still photo?

- **The app does not support Live Photos.** Many apps and websites keep only the still. Save the collage with
  **Save as Video** (in the **…** menu next to Create) and share the video instead.
- **Live was turned off when sharing.** In the iOS share sheet, tap **Options** at the top and make sure Live (or
  "All Photos Data") is on. In Photos, check that the LIVE badge isn't crossed out.
- **The app's own picker chose the still.** Some apps offer the motion only when you pick the photo from their
  camera roll view, or only for recent photos. Try picking it again from inside the app.
- **It was sent through a service that converts photos** (some chat apps, email, the web). Those send a plain JPEG.

### How long can a collage be?

3, 5, 10, 15 or 30 seconds. Clips shorter than the collage loop; a still photo stays still in its cell.

### Is 4K worth it?

4K (2160 px wide, HEVC) is sharper but takes several times longer to export and uses more temporary storage: a
30-second 4K collage of 12 clips can need around 2 GB free while it is being made (it is deleted afterwards).
Memory use stays flat whatever the length. Keep Liveloom open until the export finishes; the screen won't lock on
its own while it runs. If a 4K export fails, free up storage or choose HD (1080 px wide), which looks great on a
phone.

### How many photos can I use?

2 to 12 in a collage. With Auto-arrange's **Keep best**, you can pick up to 30 and let Claude choose the strongest.

## Claude features (optional)

### How do I set up my Anthropic API key?

1. Create an account at [console.anthropic.com](https://console.anthropic.com), add credit under Billing, and create
   an API key.
2. In Liveloom, tap the **ⓘ** button at the top left to open About, then **AI extras with Claude (optional)**. Paste the
   key and tap **Save**.

Once a key is saved, a sparkles button (Claude) at the top right opens the same sheet, and a **Magic** tab joins the
toolbar. The key is stored only in your device's Keychain. To remove it, open the same sheet and tap **Remove**.

### What does it cost?

You pay Anthropic directly, per request, at their API prices (Liveloom uses Claude Opus 5.5). As a rough guide at
current prices:

- **Suggest** (caption ideas for one photo): about 1–5 US cents.
- **Auto-arrange, Generate or Refine** (previews of every photo plus the design): about 5–20 US cents, more with
  many photos.

Your actual usage and cost are shown in the Anthropic Console. Liveloom never sends a request unless you tap one of
these buttons.

### What is sent to Anthropic?

Only when you tap Auto-arrange, Generate, Refine or Suggest: small previews (at most 512 px) of the photos, the text
you typed and, for Design, the current design as settings. No original files and no location or other metadata.
See the [privacy policy](privacy).

### Claude says it couldn't answer, or the request failed

Check that the key is correct and your Anthropic account has credit, and that you're online. Try again with fewer
photos or a shorter brief. Everything else in Liveloom works without Claude.

## Reporting a bug

[Open a bug report](https://github.com/kleash/liveloom/issues/new?template=bug_report.md) with:

- your device model and iOS version,
- what you did, what you expected and what happened,
- how many items, which template, and the export settings (Live Photo, video or photo; HD or 4K; length),
- a screenshot or screen recording if you can.

Please don't attach personal photos you don't want to be public: GitHub issues are visible to everyone.
