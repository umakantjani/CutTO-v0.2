import Foundation

/// The Stamp: a `Watermark:` key on the title page. Because it lives in the
/// Fountain it seals with the draft and follows the file to every device.
/// The Reader and the Maker print it across every page, beneath the text.
enum FountainStamp {
    static let key = "Watermark"

    /// The stamp on this script, or nil.
    static func value(in text: String) -> String? {
        for line in FountainParser.parse(text) {
            if line.element == .blank { continue }
            guard line.element == .titlePage else { break }
            let trimmed = line.text.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix(key.lowercased() + ":") {
                let value = trimmed.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    /// The script with its stamp written, updated, or (for an empty stamp)
    /// lifted. A script with no title page gains one, titled as given.
    static func setting(_ stamp: String, in text: String, title: String) -> String {
        let stamp = stamp.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
        let ns = text as NSString
        let titleLines = FountainParser.parse(text).filter { $0.element == .titlePage }

        if let existing = titleLines.first(where: {
            $0.text.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix(key.lowercased() + ":")
        }) {
            if stamp.isEmpty {
                // Lift the whole line, its newline with it.
                var range = existing.range
                if NSMaxRange(range) < ns.length { range.length += 1 }
                return ns.replacingCharacters(in: range, with: "")
            }
            return ns.replacingCharacters(in: existing.range, with: "\(key): \(stamp)")
        }

        guard !stamp.isEmpty else { return text }
        if let last = titleLines.last {
            return ns.replacingCharacters(in: NSRange(location: NSMaxRange(last.range), length: 0),
                                          with: "\n\(key): \(stamp)")
        }
        return "Title: \(title)\n\(key): \(stamp)\n\n" + text
    }
}
