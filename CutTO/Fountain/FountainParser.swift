import Foundation

enum FountainElement {
    case titlePage
    case sceneHeading
    case action
    case character
    case parenthetical
    case dialogue
    case transition
    case note
    case blank
}

struct FountainLine {
    let element: FountainElement
    let text: String
    let range: NSRange
}

struct SceneMark: Identifiable {
    let id: Int
    let number: Int
    let title: String
    let range: NSRange
}

enum FountainParser {

    static let sceneHeadPrefixes = [
        "INT.", "EXT.", "EST.", "INT./EXT.", "INT/EXT.", "EXT./INT.", "I/E.",
        "INT ", "EXT ", "EST ", "INT/EXT ", "I/E "
    ]

    static func parse(_ text: String) -> [FountainLine] {
        let ns = text as NSString
        var rawLines: [(String, NSRange)] = []
        var location = 0
        for line in text.components(separatedBy: "\n") {
            let len = (line as NSString).length
            rawLines.append((line, NSRange(location: location, length: len)))
            location += len + 1
        }

        var result: [FountainLine] = []
        result.reserveCapacity(rawLines.count)

        var inTitlePage = false
        var titlePageDone = false
        var lastNonBlank: FountainElement = .blank

        for (index, (line, range)) in rawLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let prevBlank = index == 0 || rawLines[index - 1].0.trimmingCharacters(in: .whitespaces).isEmpty
            let nextNonEmpty: Bool = {
                guard index + 1 < rawLines.count else { return false }
                return !rawLines[index + 1].0.trimmingCharacters(in: .whitespaces).isEmpty
            }()

            // Title page block: key/value lines at the very top of the file.
            if !titlePageDone {
                if trimmed.isEmpty {
                    if inTitlePage { titlePageDone = true }
                    if index == 0 { titlePageDone = true }
                    result.append(FountainLine(element: .blank, text: line, range: range))
                    continue
                }
                let isKeyLine = isTitlePageKey(trimmed)
                let isContinuation = inTitlePage && (line.hasPrefix("\t") || line.hasPrefix("   "))
                if index == 0 && !isKeyLine { titlePageDone = true }
                if !titlePageDone && (isKeyLine || isContinuation) {
                    inTitlePage = true
                    result.append(FountainLine(element: .titlePage, text: line, range: range))
                    lastNonBlank = .titlePage
                    continue
                }
                titlePageDone = true
            }

            var element: FountainElement

            if trimmed.isEmpty {
                element = .blank
            } else if trimmed.hasPrefix("[[") {
                element = .note
            } else if isSceneHeading(trimmed) {
                element = .sceneHeading
            } else if isTransition(trimmed) {
                element = .transition
            } else if trimmed.hasPrefix("(") && trimmed.hasSuffix(")")
                        && (lastNonBlank == .character || lastNonBlank == .dialogue || lastNonBlank == .parenthetical) {
                element = .parenthetical
            } else if isCharacter(trimmed, prevBlank: prevBlank, hasNext: nextNonEmpty) {
                element = .character
            } else if !prevBlank && (lastNonBlank == .character || lastNonBlank == .parenthetical || lastNonBlank == .dialogue) {
                element = .dialogue
            } else {
                element = .action
            }

            if element != .blank { lastNonBlank = element }
            result.append(FountainLine(element: element, text: line, range: range))
        }

        _ = ns
        return result
    }

    static func scenes(from lines: [FountainLine]) -> [SceneMark] {
        var marks: [SceneMark] = []
        var n = 0
        for line in lines where line.element == .sceneHeading {
            n += 1
            var title = line.text.trimmingCharacters(in: .whitespaces)
            if title.hasPrefix(".") { title = String(title.dropFirst()) }
            marks.append(SceneMark(id: n, number: n, title: title.uppercased(), range: line.range))
        }
        return marks
    }

    // MARK: - Classifiers

    private static func isTitlePageKey(_ trimmed: String) -> Bool {
        guard let colon = trimmed.firstIndex(of: ":") else { return false }
        let key = trimmed[trimmed.startIndex..<colon]
        guard !key.isEmpty, key.count <= 24 else { return false }
        return key.allSatisfy { $0.isLetter || $0 == " " }
    }

    private static func isSceneHeading(_ trimmed: String) -> Bool {
        if trimmed.hasPrefix(".") && !trimmed.hasPrefix("..") { return true }
        let upper = trimmed.uppercased()
        return sceneHeadPrefixes.contains { upper.hasPrefix($0) }
    }

    private static func isTransition(_ trimmed: String) -> Bool {
        if trimmed.hasPrefix(">") && !trimmed.hasSuffix("<") { return true }
        guard trimmed == trimmed.uppercased() else { return false }
        return trimmed.hasSuffix("TO:")
    }

    private static func isCharacter(_ trimmed: String, prevBlank: Bool, hasNext: Bool) -> Bool {
        if trimmed.hasPrefix("@") { return prevBlank && hasNext }
        guard prevBlank, hasNext, trimmed.count < 60 else { return false }
        // A cue may carry an extension in parens, any case:
        // JAMES (V.O.), SARAH (on the radio). Judge the name, not the extension.
        var core = trimmed
        if core.hasSuffix(")"), let open = core.lastIndex(of: "(") {
            core = String(core[core.startIndex..<open]).trimmingCharacters(in: .whitespaces)
        }
        guard !core.isEmpty else { return false }
        guard core == core.uppercased() else { return false }
        guard core.rangeOfCharacter(from: .letters) != nil else { return false }
        if isSceneHeading(trimmed) || isTransition(trimmed) { return false }
        return true
    }
}
