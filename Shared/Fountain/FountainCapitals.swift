import Foundation

/// The editor finishes the capitals. Sluglines, forced cues and transitions
/// print uppercase — and Fountain *recognizes* them by it — so the caret's
/// line arrives uppercase as typed. The file stays plain Fountain: real
/// capitals, not a display trick.
enum FountainCapitals {

    /// Whether a line is one the editor capitalizes: a slugline, a cue
    /// forced with "@", or a transition.
    static func applies(to line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()

        let isHeading = lower.hasPrefix("int.") || lower.hasPrefix("ext.")
            || lower.hasPrefix("est.") || lower.hasPrefix("i/e.")
            || lower.hasPrefix("int/ext")
        let isForcedCue = trimmed.hasPrefix("@")
        let isTransition = lower.hasSuffix(" to:")
            || (trimmed.hasPrefix(">") && !trimmed.hasSuffix("<"))
        return isHeading || isForcedCue || isTransition
    }

    /// The whole line in capitals, or nil when there is nothing to finish —
    /// the line is not one of those, is already uppercase, or would change
    /// length (which would move the caret).
    static func finished(_ line: String) -> String? {
        guard applies(to: line) else { return nil }
        let upper = line.uppercased()
        guard upper != line, upper.count == line.count else { return nil }
        return upper
    }
}
