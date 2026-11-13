import SwiftUI

/// First run: three swipeable cards with drawn, gently animated art; Skip or Start closes it (`done`).
struct Onboarding: View {
    let done: () -> Void
    @State private var page = 0

    var body: some View {
        ZStack {
            LoomBackdrop()
            VStack(spacing: 16) {
                HStack {
                    Spacer()
                    Button("Skip", action: done)
                        .font(.callout.weight(.semibold))
                        .loomButton()
                        .buttonBorderShape(.capsule)
                        .accessibilityIdentifier("onboardingSkip")
                }
                TabView(selection: $page) {
                    card(title: "Pick Live Photos & videos",
                         text: "Choose 2 to 12 Live Photos, videos or photos. The order you pick is the order they appear.") { PickArt() }
                        .tag(0)
                    card(title: "Choose a trendy layout",
                         text: "Grids, hearts, film strips and scrapbooks, ready in a tap. Add text, emoji and stickers on top.") {
                        DemoCollage(interval: 2).frame(maxWidth: 200).rotationEffect(.degrees(3))
                    }
                    .tag(1)
                    card(title: "Save as a Live Photo, video or photo",
                         text: "It lands in Photos, moving. Post it anywhere — nothing leaves your iPhone unless you share it.") { SaveArt() }
                        .tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .accessibilityIdentifier("onboardingPages")
                Button {
                    if page < 2 { withAnimation { page += 1 } } else { done() }
                } label: {
                    Text(page < 2 ? "Next" : "Start making").font(.headline).frame(maxWidth: 360).padding(.vertical, 4)
                }
                .loomProminent()
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .accessibilityIdentifier("onboardingNext")
            }
            .padding()
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    private func card(title: String, text: String, @ViewBuilder art: () -> some View) -> some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 22) {
                art().frame(maxHeight: 320).accessibilityHidden(true)
                words(title, text).fixedSize(horizontal: false, vertical: true) // the art gives way, never the words
            }
            ScrollView { words(title, text) } // very large text: the words matter more than the art
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 36) // clear of the page dots
    }

    private func words(_ title: String, _ text: String) -> some View {
        VStack(spacing: 12) {
            Text(title).loomTitle(.title).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: 480)
    }
}

/// Three picks fanning out and back: a Live Photo, a video and a photo.
private struct PickArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fanned = false

    var body: some View {
        ZStack {
            tile("photo", [.loomOrange, .yellow], angle: fanned ? 16 : 6, x: fanned ? 70 : 24)
            tile("video.fill", [.loomIndigo, .teal], angle: fanned ? -16 : -6, x: fanned ? -70 : -24)
            tile("livephoto", [.loomMagenta, .loomOrange], angle: 0, x: 0)
                .symbolEffect(.breathe, isActive: !reduceMotion)
        }
        .frame(minHeight: 200, maxHeight: 260)
        .onAppear {
            guard !reduceMotion else { fanned = true; return }
            withAnimation(.spring(duration: 1.4, bounce: 0.3).repeatForever(autoreverses: true)) { fanned = true }
        }
    }

    private func tile(_ symbol: String, _ colors: [Color], angle: Double, x: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 130, height: 180)
            .overlay { Image(systemName: symbol).font(.system(size: 46, weight: .bold)).foregroundStyle(.white) }
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.6), lineWidth: 3))
            .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
            .rotationEffect(.degrees(angle))
            .offset(x: x)
    }
}

/// A phone holding the collage, with the three ways to save breathing beside it.
private struct SaveArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 22) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(.black)
                .aspectRatio(150 / 290, contentMode: .fit)
                .frame(maxWidth: 150, minHeight: 180, maxHeight: 290) // shrinks on a short screen (iPhone Duo's cover) so the art stays
                .overlay { DemoCollage(interval: 2.4).padding(8) }
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(.white.opacity(0.5), lineWidth: 3))
            VStack(spacing: 18) {
                badge("livephoto", .loomMagenta)
                badge("video.fill", .loomIndigo)
                badge("photo.fill", .loomOrange)
            }
        }
    }

    private func badge(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 60, height: 60)
            .background(color.gradient, in: Circle())
            .symbolEffect(.breathe, isActive: !reduceMotion)
    }
}

/// Version, the open-source link, privacy and support links, a privacy summary, and Show intro.
struct AboutView: View {
    let showIntro: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showClaude = false
    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 6) {
                        Text("Liveloom").loomTitle()
                        Text("Your memories, moving.").foregroundStyle(.secondary)
                        Text("Version \(version)").font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("aboutVersion")
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
                Section("Privacy") {
                    Label("Your photos are made into collages on this iPhone. No account, no analytics, no tracking.", systemImage: "lock.shield.fill")
                    Link(destination: URL(string: "https://kleash.github.io/liveloom/privacy")!) { Label("Privacy policy", systemImage: "hand.raised.fill") }
                        .accessibilityIdentifier("aboutPrivacyLink")
                }
                Section("Open source") {
                    Link(destination: URL(string: "https://github.com/kleash/liveloom")!) { Label("Liveloom on GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                        .accessibilityIdentifier("aboutGitHubLink")
                    Link(destination: URL(string: "https://kleash.github.io/liveloom/support")!) { Label("Support", systemImage: "questionmark.circle") }
                        .accessibilityIdentifier("aboutSupportLink")
                }
                Section {
                    // The one way in to Claude when no key is saved.
                    Button { showClaude = true } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("AI extras with Claude (optional)", systemImage: "wand.and.stars")
                            Text("Lets Claude, an AI by Anthropic, design and caption collages using your own API key. Only if you add one and use these extras are small previews sent to Anthropic. Everything else works without it.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("aboutClaudeRow")
                }
                Section {
                    Button("Show intro", systemImage: "sparkles.rectangle.stack") { showIntro(); dismiss() }
                        .accessibilityIdentifier("aboutShowIntro")
                }
            }
            .scrollContentBackground(.hidden)
            .background { LoomBackdrop() }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.accessibilityIdentifier("aboutDone") }
            .sheet(isPresented: $showClaude) { ClaudeSettings() }
        }
    }
}
