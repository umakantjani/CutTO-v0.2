import Foundation

/// The CROW card — Character, Relationship, Objective, Where — stored as a
/// Fountain note on the line after its scene heading:
/// [[CROW | C: ... | R: ... | O: ... | W: ...]]
/// Plain text, round-trips through any editor, never prints.
struct CrowFields: Equatable {
    var character = ""
    var relationship = ""
    var objective = ""
    var place = ""

    var isEmpty: Bool {
        character.isEmpty && relationship.isEmpty && objective.isEmpty && place.isEmpty
    }
}

enum FountainCrow {

    static let marker = "[[CROW"

    /// Reads the CROW note for the scene whose heading range is given.
    static func fields(in text: String, afterHeading heading: NSRange) -> CrowFields {
        guard let noteRange = noteLineRange(in: text, afterHeading: heading) else {
            return CrowFields()
        }
        let ns = text as NSString
        return parse(ns.substring(with: noteRange))
    }

    /// Writes (or removes, when empty) the CROW note for the given scene heading.
    static func apply(_ fields: CrowFields, in text: String, afterHeading heading: NSRange) -> String {
        let ns = text as NSString
        let existing = noteLineRange(in: text, afterHeading: heading)

        if fields.isEmpty {
            guard let existing else { return text }
            // Remove the note line plus its leading newline.
            var cut = existing
            if cut.location > 0, ns.substring(with: NSRange(location: cut.location - 1, length: 1)) == "\n" {
                cut = NSRange(location: cut.location - 1, length: cut.length + 1)
            }
            return ns.replacingCharacters(in: cut, with: "")
        }

        let line = serialize(fields)
        if let existing {
            return ns.replacingCharacters(in: existing, with: line)
        }
        let insertAt = heading.location + heading.length
        guard insertAt <= ns.length else { return text }
        return ns.replacingCharacters(in: NSRange(location: insertAt, length: 0), with: "\n" + line)
    }

    // MARK: - Internals

    private static func serialize(_ f: CrowFields) -> String {
        func clean(_ s: String) -> String {
            s.replacingOccurrences(of: "|", with: "/")
             .replacingOccurrences(of: "]]", with: ")")
             .trimmingCharacters(in: .whitespaces)
        }
        return "[[CROW | C: \(clean(f.character)) | R: \(clean(f.relationship)) | O: \(clean(f.objective)) | W: \(clean(f.place))]]"
    }

    private static func parse(_ line: String) -> CrowFields {
        var f = CrowFields()
        var body = line.trimmingCharacters(in: .whitespaces)
        if body.hasPrefix("[[") { body = String(body.dropFirst(2)) }
        if body.hasSuffix("]]") { body = String(body.dropLast(2)) }
        for part in body.components(separatedBy: "|") {
            let p = part.trimmingCharacters(in: .whitespaces)
            if p.hasPrefix("C:") { f.character = String(p.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            else if p.hasPrefix("R:") { f.relationship = String(p.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            else if p.hasPrefix("O:") { f.objective = String(p.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            else if p.hasPrefix("W:") { f.place = String(p.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
        }
        return f
    }

    /// The NSRange of the CROW note line immediately following the heading, if present.
    private static func noteLineRange(in text: String, afterHeading heading: NSRange) -> NSRange? {
        let ns = text as NSString
        var start = heading.location + heading.length
        guard start < ns.length else { return nil }
        // Skip the newline that ends the heading line.
        if ns.substring(with: NSRange(location: start, length: 1)) == "\n" { start += 1 }
        guard start < ns.length else { return nil }
        let lineRange = ns.lineRange(for: NSRange(location: start, length: 0))
        var line = ns.substring(with: lineRange)
        if line.hasSuffix("\n") { line = String(line.dropLast()) }
        guard line.trimmingCharacters(in: .whitespaces).hasPrefix(marker) else { return nil }
        var r = lineRange
        if r.length > 0, ns.substring(with: NSRange(location: r.location + r.length - 1, length: 1)) == "\n" {
            r.length -= 1
        }
        return r
    }
}
