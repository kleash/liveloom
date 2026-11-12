---
title: Liveloom privacy policy
---

# Privacy policy

*Effective 12 November 2026. Applies to the Liveloom app for iPhone and iPad, published by kleash.*

## In short

Liveloom does not collect any data. There is no account, no analytics, no advertising and no tracking, and the
developer runs no server. Your photos and collages are processed on your device. The only time anything leaves
your device is when you choose to use an optional Claude feature with your own Anthropic API key, as described
below.

## Your photos

- You choose photos and videos with the iOS photo picker. Liveloom sees only the items you pick, and only while you
  work on a collage.
- Liveloom asks for permission to **add** to your photo library, so it can save the collages you make. It does not
  ask to read your whole library.
- Collages, drafts and your saved templates are stored on your device, inside the app. Deleting the app deletes them.
  Collages you saved to Photos stay in your library.
- iOS may download originals from iCloud Photos when you pick an item; that is between your device and Apple.

## Optional Claude features

Auto-arrange, Design with Claude and caption Suggest use Claude, an AI model made by Anthropic. They work only if
you paste your own Anthropic API key into the app, and they send a request only when you tap **Auto-arrange**,
**Generate**, **Refine** or **Suggest**.

What is sent, directly from your device to Anthropic (`api.anthropic.com`), over an encrypted connection:

- small preview images (at most 512 pixels on the long side) of the photos in the collage, or of the one photo for
  Suggest, redrawn from the pixels, so they carry no location, dates, camera details or other metadata;
- the text you typed (an instruction, a brief or a change request);
- for Design with Claude, the current design as settings (layout, crops, looks, captions, text and stickers).

Nothing else is sent: no original files, no contacts, no device identifiers. The developer never receives this
data and has no access to it. Anthropic processes it under your own agreement with Anthropic, and it is governed by
[Anthropic's terms and privacy policy](https://www.anthropic.com/legal/privacy), including how long Anthropic keeps
it. Usage is billed to your Anthropic account.

Your API key is stored only in the iOS Keychain on your device, and is sent only to Anthropic, with these requests.
You can remove it at any time in the Claude sheet (the sparkles button) or by deleting the app.

If you never add a key, Liveloom makes no network requests of its own.

## Children

Liveloom is suitable for all ages and collects no personal information from anyone, including children.

## Changes

If this policy changes, the new version will be posted on this page with a new effective date. The history of this
page is public in the [GitHub repository](https://github.com/kleash/liveloom/commits/main/docs/privacy.md).

## Contact

Questions about privacy: open an issue at <https://github.com/kleash/liveloom/issues>.
