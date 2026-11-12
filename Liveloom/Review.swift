import Foundation

/// Whether to ask for an App Store rating after a save: once the user has made at least 2 saves, at most once per version.
func shouldAskForReview(saves: Int, lastVersionAsked: String, version: String) -> Bool {
    saves >= 2 && lastVersionAsked != version
}
