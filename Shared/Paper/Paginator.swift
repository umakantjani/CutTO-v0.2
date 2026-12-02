import SwiftUI
import CoreText

// MARK: - Pagination at print measures

enum RowKind {
    case blank, sceneHeading, character, parenthetical, dialogue, transition, action
}

struct PageRow {
    let text: String      // already indented with leading spaces
    let bold: Bool
    var kind: RowKind = .action
    /// Where this row begins in the paginated text (UTF-16), for rows that
    /// come from the writer's own lines. Print ghosts have no source.
    var source: Int? = nil
    /// A row print adds at a split speech: (MORE), or NAME (CONT'D).
    var ghost = false
}

struct ScriptDocument {
    let pages: [[PageRow]]
    let hasTitlePage: Bool
}

enum Paginator {
    static let linesPerPage = 55
    static let measure = 61          // 6.1" of 10cpi Courier inside US Letter margins

    /// Element measures, in Courier cells from the left margin (1.5"):
    /// action full measure; dialogue 3.5" wide at +10; parenthetical at +16;
    /// character at +22; transitions flush right.
    ///
    /// Page breaks follow the industry's rules: a scene heading never sits
    /// orphaned at a page bottom; a speech either fits, splits with (MORE)
    /// and CHARACTER (CONT'D), or moves whole to the next page. A split
    /// keeps at least two dialogue lines on each side and never strands a
    /// parenthetical at the bottom.
    static func paginate(_ text: String) -> ScriptDocument {
        let parsed = FountainParser.parse(text)

        var titleLines: [FountainLine] = []
        var body: [FountainLine] = []
        for line in parsed {
            if line.element == .titlePage { titleLines.append(line) } else { body.append(line) }
        }

        while body.first?.element == .blank { body.removeFirst() }
        while body.last?.element == .blank { body.removeLast() }

        // Group rows into blocks: a speech (cue + parentheticals + dialogue)
        // is one object with one fate at a page boundary.
        var blocks: [Block] = []
        var speech: Block?
        func flushSpeech() {
            if let s = speech { blocks.append(s); speech = nil }
        }
        for line in body {
            if line.element == .note { continue }
            let rows = styledRows(line)
            switch line.element {
            case .character:
                flushSpeech()
                let t = line.text.trimmingCharacters(in: .whitespaces)
                let cue = (t.hasPrefix("@") ? String(t.dropFirst()) : t).uppercased()
                speech = Block(kind: .dialogue, rows: rows, cue: cue)
            case .parenthetical, .dialogue:
                if speech != nil {
                    speech?.rows.append(contentsOf: rows)
                } else {
                    blocks.append(Block(kind: .other, rows: rows))
                }
            case .blank:
                flushSpeech()
                blocks.append(Block(kind: .blank, rows: rows))
            case .sceneHeading:
                flushSpeech()
                blocks.append(Block(kind: .sceneHeading, rows: rows))
            default:
                flushSpeech()
                blocks.append(Block(kind: .other, rows: rows))
            }
        }
        flushSpeech()

        var pages: [[PageRow]] = []
        if !titleLines.isEmpty { pages.append(titlePage(from: titleLines)) }

        var current: [PageRow] = []
        for block in blocks {
            switch block.kind {
            case .blank:
                if current.isEmpty { continue }              // a page never starts with blank paper
                if current.count >= linesPerPage {           // a blank dies at the page break
                    pages.append(current); current = []
                    continue
                }
                current.append(PageRow(text: "", bold: false, kind: .blank))
            case .sceneHeading:
                // A heading needs itself plus two lines of scene under it.
                if !current.isEmpty && linesPerPage - current.count < block.rows.count + 2 {
                    pages.append(current); current = []
                }
                current.append(contentsOf: block.rows)
            case .dialogue:
                placeSpeech(block, pages: &pages, current: &current)
            case .other:
                for row in block.rows {
                    if current.count >= linesPerPage { pages.append(current); current = [] }
                    current.append(row)
                }
            }
        }
        if !current.isEmpty { pages.append(current) }

        if pages.isEmpty {
            pages.append([PageRow(text: "Nothing on the page yet.", bold: false)])
        }
        return ScriptDocument(pages: pages, hasTitlePage: !titleLines.isEmpty)
    }

    static func attributed(_ page: [PageRow], size: CGFloat = 13) -> AttributedString {
        var result = AttributedString()
        for (index, row) in page.enumerated() {
            var run = AttributedString(row.text)
            if row.bold { run.font = Font(Tokens.scriptBold(size) as CTFont) }
            result += run
            if index < page.count - 1 { result += AttributedString("\n") }
        }
        return result
    }

    // MARK: Internals

    private enum BlockKind { case blank, sceneHeading, dialogue, other }

    private struct Block {
        var kind: BlockKind
        var rows: [PageRow]
        var cue: String = ""
    }

    /// A speech at a page boundary: fit it, split it with (MORE)/(CONT'D),
    /// or move it whole — in that order of preference.
    private static func placeSpeech(_ block: Block, pages: inout [[PageRow]], current: inout [PageRow]) {
        var rows = block.rows
        let baseCue = block.cue

        while !rows.isEmpty {
            if current.count >= linesPerPage { pages.append(current); current = [] }
            let remaining = linesPerPage - current.count

            if rows.count <= remaining {
                current.append(contentsOf: rows)
                return
            }

            let cueCount = max(1, rows.prefix(while: { $0.kind == .character }).count)
            let contentCount = rows.count - cueCount

            // Try a legal split: cue + k content lines + (MORE), with at least
            // two lines kept, at least one carried, and no parenthetical
            // stranded at the bottom.
            var splitAt = -1
            var k = min(remaining - cueCount - 1, contentCount - 1)
            while k >= 2 {
                let lastIndex = cueCount + k - 1
                if rows[lastIndex].kind == .parenthetical { k -= 1; continue }
                splitAt = lastIndex
                break
            }

            if splitAt >= 0 {
                current.append(contentsOf: rows[0...splitAt])
                current.append(PageRow(text: String(repeating: " ", count: 16) + "(MORE)",
                                       bold: false, kind: .parenthetical, ghost: true))
                pages.append(current); current = []
                let contCue = baseCue.hasSuffix("(CONT'D)") ? baseCue : baseCue + " (CONT'D)"
                var tail = wrapped(contCue, indent: 22, width: measure - 22, bold: true, kind: .character)
                for index in tail.indices { tail[index].ghost = true }
                tail.append(contentsOf: rows[(splitAt + 1)...])
                rows = tail
                continue
            }

            if current.isEmpty {
                // Taller than a page with no clean split — cut and keep moving.
                current.append(contentsOf: rows.prefix(linesPerPage))
                rows = Array(rows.dropFirst(linesPerPage))
                pages.append(current); current = []
                continue
            }
            // No room for a legal split here — the whole speech moves.
            pages.append(current); current = []
        }
    }

    /// A line's rows, each knowing where in the text it begins: the first
    /// at the line's own start, a wrapped row at the word that opens it.
    private static func styledRows(_ line: FountainLine) -> [PageRow] {
        var rows = unsourcedRows(line)
        guard rows.count > 1 else {
            for index in rows.indices { rows[index].source = line.range.location }
            return rows
        }
        // Word starts in the writer's line, in UTF-16. Rows are built from
        // the same words, so the k-th word of the rows is the k-th here
        // (less any forcing mark that stood alone and was dropped).
        var starts: [Int] = []
        var offset = 0
        var inWord = false
        for unit in line.text.utf16 {
            let space = unit == 0x20
            if !space, !inWord { starts.append(offset) }
            inWord = !space
            offset += 1
        }
        let counts = rows.map { $0.text.split(separator: " ", omittingEmptySubsequences: true).count }
        let shift = starts.count - counts.reduce(0, +)
        var before = 0
        for index in rows.indices {
            let word = before + shift
            let start = index == 0 || !starts.indices.contains(word) ? 0 : starts[word]
            rows[index].source = line.range.location + (index == 0 ? 0 : start)
            before += counts[index]
        }
        return rows
    }

    private static func unsourcedRows(_ line: FountainLine) -> [PageRow] {
        let trimmed = line.text.trimmingCharacters(in: .whitespaces)

        switch line.element {
        case .blank:
            return [PageRow(text: "", bold: false, kind: .blank)]
        case .sceneHeading:
            let content = (trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed).uppercased()
            return wrapped(content, indent: 0, width: measure, bold: true, kind: .sceneHeading)
        case .character:
            let content = (trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed).uppercased()
            return wrapped(content, indent: 22, width: measure - 22, bold: true, kind: .character)
        case .parenthetical:
            return wrapped(trimmed, indent: 16, width: 25, bold: false, kind: .parenthetical)
        case .dialogue:
            return wrapped(trimmed, indent: 10, width: 35, bold: false, kind: .dialogue)
        case .transition:
            let t = (trimmed.hasPrefix(">") ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed).uppercased()
            let indent = max(0, measure - t.count)
            return [PageRow(text: String(repeating: " ", count: indent) + t, bold: false, kind: .transition)]
        default:
            return wrapped(trimmed, indent: 0, width: measure, bold: false, kind: .action)
        }
    }

    private static func wrapped(_ content: String, indent: Int, width: Int, bold: Bool, kind: RowKind = .action) -> [PageRow] {
        let pad = String(repeating: " ", count: indent)
        guard content.count > width else { return [PageRow(text: pad + content, bold: bold, kind: kind)] }
        var rows: [String] = []
        var line = ""
        for word in content.split(separator: " ", omittingEmptySubsequences: true) {
            if line.isEmpty {
                line = String(word)
            } else if line.count + 1 + word.count <= width {
                line += " " + word
            } else {
                rows.append(line)
                line = String(word)
            }
        }
        if !line.isEmpty { rows.append(line) }
        if rows.isEmpty { rows = [""] }
        return rows.map { PageRow(text: pad + $0, bold: bold, kind: kind) }
    }

    private static func titlePage(from lines: [FountainLine]) -> [PageRow] {
        func value(_ key: String) -> String? {
            for line in lines {
                let t = line.text.trimmingCharacters(in: .whitespaces)
                if t.lowercased().hasPrefix(key.lowercased() + ":") {
                    let v = t.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
                    return v.isEmpty ? nil : v
                }
            }
            return nil
        }
        func centered(_ s: String, bold: Bool = false) -> PageRow {
            let pad = max(0, (measure - s.count) / 2)
            return PageRow(text: String(repeating: " ", count: pad) + s, bold: bold)
        }

        let blank = PageRow(text: "", bold: false, kind: .blank)
        let title = (value("Title") ?? "UNTITLED").uppercased()
        let author = value("Author") ?? value("Authors") ?? ""
        let credit = value("Credit") ?? (author.isEmpty ? "" : "written by")
        let draftDate = value("Draft date") ?? value("Draft Date") ?? value("Date")
        let contact = value("Contact")
        let notes = value("Notes")

        var rows: [PageRow] = Array(repeating: blank, count: 14)
        rows.append(contentsOf: wrapped(title, indent: 0, width: measure, bold: true).map {
            centered($0.text.trimmingCharacters(in: .whitespaces), bold: true)
        })
        if !credit.isEmpty {
            rows.append(blank)
            rows.append(blank)
            rows.append(centered(credit))
        }
        if !author.isEmpty {
            rows.append(blank)
            rows.append(centered(author))
        }

        // The business block — lower left, where the industry keeps it.
        var footer: [PageRow] = []
        if let draftDate { footer.append(PageRow(text: draftDate, bold: false)) }
        if let contact { footer.append(PageRow(text: contact, bold: false)) }
        if let notes {
            if !footer.isEmpty { footer.append(blank) }
            footer.append(contentsOf: wrapped(notes, indent: 0, width: measure, bold: false))
        }
        if !footer.isEmpty {
            let fill = max(1, linesPerPage - rows.count - footer.count - 2)
            rows.append(contentsOf: Array(repeating: blank, count: fill))
            rows.append(contentsOf: footer)
        }
        return rows
    }
}
