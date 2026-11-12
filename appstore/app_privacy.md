# App Privacy ("nutrition label") answers

**Decided (2026-11-12): answer A, "Data Not Collected".** The developer receives nothing; the optional Claude features run under the user's own Anthropic key. The analysis below is kept for reference; if App Review asks, switch to answer B and update PrivacyInfo.xcprivacy to match.

Source for the definitions quoted here: Apple, *App privacy details on the App Store*,
https://developer.apple.com/app-store/app-privacy-details/ (read 2026-11-12), and App Review Guidelines 5.1.1 and
5.1.2, https://developer.apple.com/app-store/review/guidelines/.

## What the app actually does (from the code)

- No account, no analytics or crash SDK, no ads, no tracking, no server run by the developer. `PrivacyInfo.xcprivacy`
  declares no collected data types and no tracking domains (only the UserDefaults required-reason API).
- Photos are read through the system photo picker and processed on the device. The app asks only for add-only
  photo library access, to save collages.
- The one network request is to `https://api.anthropic.com/v1/messages`, made only when the user taps
  Auto-arrange, Generate, Refine or Suggest, and only after the user has pasted their own Anthropic API key (stored
  in the Keychain). It carries JPEG previews of at most 512 px redrawn from pixels (no EXIF, location or dates), the
  text the user typed (instruction, brief, change request) and, for Design, the current design as settings. The
  Claude sheet tells the user this before a key is saved.
- The request is billed to, and stored under, the **user's** Anthropic account. The developer has no access to it.
  Anthropic keeps API inputs and outputs for a limited time under its own policy (at the time of writing it says
  they are deleted within 30 days, longer if flagged by its safety systems).

## The questionnaire

**1. Do you or your third-party partners collect data from this app?** This is the only question that differs.

Apple's definitions:

> "Collect" refers to transmitting data off the device in a way that allows you and/or your third-party partners
> to access it for a period longer than what is necessary to service the transmitted request in real time.

> "Third-party partners" refers to analytics tools, advertising networks, third-party SDKs, or other external
> vendors whose code you've added to your app.

### Answer A: "No, we do not collect data from this app" (label: Data Not Collected)

Reasoning:
- The developer never receives anything, so "you" collect nothing.
- Anthropic is not a "third-party partner" in Apple's sense: no Anthropic code or SDK is added to the app (it is a
  plain HTTPS request), and Anthropic is not the developer's vendor here. The user brings their own account and
  key; Anthropic serves the user under the user's own contract, much like a browser or mail client sending what the
  user asked it to send to a service the user signed up for.
- Apple: "You are not responsible for disclosing all possible data that users may manually enter in the app
  through free-form fields."

Weakness: the app itself transmits the user's photos (previews) to an AI company that keeps them for days, and
Apple's own wording ("other external vendors") is broad. Guideline 5.1.2(i) singles out sharing personal data
"with third-party AI". A reviewer who reads the Claude sheet could see "Data Not Collected" as inaccurate, and an
inaccurate label is grounds for rejection or removal.

### Answer B: declare two data types (label: Data Not Linked to You)

| Data type | Apple's definition | Purpose | Linked to user? | Tracking? |
|---|---|---|---|---|
| **Photos or Videos** | "The user's photos or videos" | App Functionality | No | No |
| **Other User Content** | "Any other user-generated content" (free-form text: the brief, change request, captions sent for refinement) | App Functionality | No | No |

Answers per data type in App Store Connect:
- *Used for:* App Functionality only ("enable features"). Not Analytics, not Product Personalization, not
  Developer's Advertising, not Third-Party Advertising, not Other Purposes.
- *Linked to the user's identity:* **No.** Nothing identifying is sent with the previews (no user ID, name,
  device ID or metadata), and the developer never links the data to anything. Apple's test: data is not linked
  when direct identifiers are stripped before collection and you "must not attempt to link the data back to the
  user's identity". (Anthropic does associate the request with the user's own API account; that is the user's
  relationship with Anthropic, not linkage by the developer. If you want to be maximally conservative, answer Yes;
  the label then reads "Data Linked to You", which looks worse and overstates it.)
- *Used to track:* **No.** Nothing is combined with other companies' data for advertising, and nothing goes to a
  data broker.

Why the optional-disclosure exemption does not cover it: Apple lets you omit a data type only if it meets **all**
four criteria, including "the user's name or account name is prominently displayed in the submission form", which
the Claude sheet does not do. So if the data counts as collected, it must be declared.

### Recommendation: B

- It is the reading that survives the strictest reviewer: the app does transmit photo previews and text off the
  device to an external AI provider that retains them beyond the real-time request, and 5.1.2(i) puts that kind of
  sharing under extra scrutiny. Under-declaring risks rejection or later removal; over-declaring costs only a
  slightly longer label.
- "Data Not Linked to You", App Functionality only, no tracking, is still a strong, honest label, and it matches
  what the privacy policy and the in-app sheet already say.
- Answer A is defensible (no developer access, no partner code, user's own key) and gives the cleaner "Data Not
  Collected" badge. If you prefer A, keep the privacy policy as written (it explains the Claude requests in detail)
  and be ready to explain the bring-your-own-key model in Review Notes, which `review_notes.txt` already does.

## Related compliance notes

- **5.1.2(i) explicit permission for third-party AI.** The Claude sheet explains what is sent before the user saves
  a key, and each request is started by a tap on a clearly Claude-labelled button. That is a reasonable case for
  explicit, informed consent. A one-time confirmation the first time a request is sent ("Send previews of N photos
  to Anthropic?") would make it unambiguous; that is an app change, out of scope for this release-prep branch.
- **5.1.1(i) privacy policy link inside the app.** Apple requires the policy to be reachable "within the app in an
  easily accessible manner". The current code has no link to it. Add a "Privacy Policy" link
  (https://kleash.github.io/liveloom/privacy) in the Claude sheet or an About screen as part of the redesign.
- **Privacy manifest** (`Liveloom/PrivacyInfo.xcprivacy`): it declares no collected data types. If you choose B,
  add `NSPrivacyCollectedDataTypePhotosorVideos` and `NSPrivacyCollectedDataTypeOtherUserContent` (not linked, not
  tracking, purpose `NSPrivacyCollectedDataTypePurposeAppFunctionality`) so the manifest and the label agree. Left
  unchanged here because it is part of the app target.
