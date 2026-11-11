import SwiftUI
import UIKit

/// The Reader: the script as a printed draft — title page, true screenplay
/// measures, 55 lines a page, page numbers, bold skeleton. Read-only.
/// The share tools hand over real exports: a PDF at print metrics (a page is
/// a minute) and, with Pro, Final Draft (.fdx) — the day the script leaves
/// for other hands.
struct PreviewView: View {
    let text: String
    let title: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var pro = ProStore.shared
    @State private var pdfURL: URL?
    @State private var fdxURL: URL?
    @State private var showPaywall = false

    var body: some View {
        let document = Paginator.paginate(text)
        GeometryReader { geo in
            // The page IS the PDF's page: US Letter (612×792), scaled to the room.
            // The font size comes from the HEIGHT — 55 lines fill the text block
            // exactly — and 61 columns then fit the width with margin to spare.
            let pageWidth = min(geo.size.width - 24, 620)
            let s = pageWidth / 612
            let pageHeight = 792 * s
            let lineRatio = Tokens.script(100).lineHeight / 100
            let fontSize = (660 * s) / (55 * lineRatio)
            ZStack {
                Color.deskColor.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 26) {
                        ForEach(Array(document.pages.enumerated()), id: \.offset) { index, page in
                            let bodyNumber = index - (document.hasTitlePage ? 1 : 0) + 1
                            ZStack(alignment: .topLeading) {
                                Color.paperColor
                                Text(Paginator.attributed(page, size: fontSize))
                                    .font(Font(Tokens.script(fontSize)))
                                    .lineSpacing(0)
                                    .foregroundColor(.inkColor)
                                    .padding(.top, 66 * s)
                                    .padding(.leading, 108 * s)
                                if bodyNumber >= 2 {
                                    Text("\(bodyNumber).")
                                        .font(Font(Tokens.script(fontSize)))
                                        .foregroundColor(.inkSoftColor)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                        .padding(.top, 36 * s)
                                        .padding(.trailing, 72 * s)
                                }
                            }
                            .frame(width: pageWidth, height: pageHeight)
                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                if let pdfURL {
                    ShareLink(item: pdfURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.chromeColor)
                            .frame(width: 34, height: 34)
                    }
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                    .accessibilityLabel("Share as PDF")
                }
                if pro.isPro, let fdxURL {
                    ShareLink(item: fdxURL) {
                        fdxGlyph
                    }
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                    .accessibilityLabel("Share as Final Draft")
                } else if !pro.isPro {
                    Button {
                        showPaywall = true
                    } label: {
                        fdxGlyph
                    }
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                    .accessibilityLabel("Final Draft export — part of Pro")
                }
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.chromeColor)
                        .frame(width: 34, height: 34)
                }
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                .accessibilityLabel("Close the Reader")
            }
            .padding(.top, 14)
            .padding(.trailing, 14)
        }
        .onAppear {
            // Reading is paper's job — the keyboard has no business here.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            pdfURL = Maker.pdf(title: title, document: Paginator.paginate(text))
            fdxURL = Maker.fdx(title: title, text: text)
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView(engine: nil)
        }
        .statusBarHidden(true)
    }

    private var fdxGlyph: some View {
        Text("FDX")
            .font(.custom("CourierPrime-Bold", size: 9))
            .kerning(0.5)
            .foregroundColor(.chromeColor)
            .frame(width: 34, height: 34)
    }
}

// MARK: - Pagination at print measures

enum RowKind {
    case blank, sceneHeading, character, parenthetical, dialogue, transition, action
}

struct PageRow {
    let text: String      // already indented with leading spaces
    let bold: Bool
    var kind: RowKind = .action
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
            if row.bold { run.font = Font(Tokens.scriptBold(size)) }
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
                                       bold: false, kind: .parenthetical))
                pages.append(current); current = []
                let contCue = baseCue.hasSuffix("(CONT'D)") ? baseCue : baseCue + " (CONT'D)"
                var tail = wrapped(contCue, indent: 22, width: measure - 22, bold: true, kind: .character)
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

    private static func styledRows(_ line: FountainLine) -> [PageRow] {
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

// MARK: - The Maker: real exports at industry metrics

enum Maker {
    /// US Letter, 12pt Courier, 1.5" left margin, 55 lines a page.
    static func pdf(title: String, document: ScriptDocument) -> URL? {
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let regular = Tokens.script(12)
        let bold = Tokens.scriptBold(12)
        let leftMargin: CGFloat = 108
        let topMargin: CGFloat = 66
        let lineHeight: CGFloat = 12

        let url = exportURL(title: title, ext: "pdf")

        do {
            try renderer.writePDF(to: url) { context in
                for (index, page) in document.pages.enumerated() {
                    context.beginPage()
                    let bodyNumber = index - (document.hasTitlePage ? 1 : 0) + 1
                    if bodyNumber >= 2 {
                        let n = "\(bodyNumber)." as NSString
                        let attrs: [NSAttributedString.Key: Any] = [.font: regular, .foregroundColor: UIColor.black]
                        let size = n.size(withAttributes: attrs)
                        n.draw(at: CGPoint(x: bounds.width - 72 - size.width, y: 36), withAttributes: attrs)
                    }
                    var y = topMargin
                    for row in page {
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: row.bold ? bold : regular,
                            .foregroundColor: UIColor.black
                        ]
                        (row.text as NSString).draw(at: CGPoint(x: leftMargin, y: y), withAttributes: attrs)
                        y += lineHeight
                    }
                }
            }
            return url
        } catch {
            return nil
        }
    }

    /// Final Draft (.fdx): Fountain in, industry out. Elements map one to one;
    /// Final Draft does its own pagination from there.
    static func fdx(title: String, text: String) -> URL? {
        let parsed = FountainParser.parse(text)

        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }
        func clean(_ s: String) -> String {
            s.replacingOccurrences(of: "*", with: "")
                .replacingOccurrences(of: "_", with: "")
        }
        func paragraph(_ type: String, _ content: String) -> String {
            "    <Paragraph Type=\"\(type)\"><Text>\(esc(clean(content)))</Text></Paragraph>\n"
        }

        var body = ""
        var titleRows: [String] = []
        for line in parsed {
            let t = line.text.trimmingCharacters(in: .whitespaces)
            switch line.element {
            case .blank, .note:
                continue
            case .titlePage:
                titleRows.append(t)
            case .sceneHeading:
                body += paragraph("Scene Heading", (t.hasPrefix(".") ? String(t.dropFirst()) : t).uppercased())
            case .character:
                body += paragraph("Character", (t.hasPrefix("@") ? String(t.dropFirst()) : t).uppercased())
            case .parenthetical:
                body += paragraph("Parenthetical", t)
            case .dialogue:
                body += paragraph("Dialogue", t)
            case .transition:
                body += paragraph("Transition", (t.hasPrefix(">") ? String(t.dropFirst()).trimmingCharacters(in: .whitespaces) : t).uppercased())
            default:
                body += paragraph("Action", t)
            }
        }

        func titleValue(_ key: String) -> String? {
            for row in titleRows where row.lowercased().hasPrefix(key.lowercased() + ":") {
                let v = row.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
                if !v.isEmpty { return v }
            }
            return nil
        }
        var titlePage = ""
        let docTitle = (titleValue("Title") ?? title).uppercased()
        let author = titleValue("Author") ?? titleValue("Authors")
        let credit = titleValue("Credit") ?? (author == nil ? nil : "written by")
        let contact = titleValue("Contact")
        let draftDate = titleValue("Draft date") ?? titleValue("Draft Date") ?? titleValue("Date")
        func titleLine(_ content: String, center: Bool) -> String {
            "    <Paragraph Alignment=\"\(center ? "Center" : "Left")\"><Text>\(esc(clean(content)))</Text></Paragraph>\n"
        }
        titlePage += String(repeating: titleLine("", center: true), count: 14)
        titlePage += titleLine(docTitle, center: true)
        if let credit {
            titlePage += titleLine("", center: true)
            titlePage += titleLine(credit, center: true)
        }
        if let author {
            titlePage += titleLine("", center: true)
            titlePage += titleLine(author, center: true)
        }
        titlePage += String(repeating: titleLine("", center: true), count: 8)
        if let draftDate { titlePage += titleLine(draftDate, center: false) }
        if let contact { titlePage += titleLine(contact, center: false) }

        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="no" ?>
        <FinalDraft DocumentType="Script" Template="No" Version="1">
          <Content>
        \(body)  </Content>
          <TitlePage>
            <Content>
        \(titlePage)    </Content>
          </TitlePage>
        </FinalDraft>
        """

        let url = exportURL(title: title, ext: "fdx")
        do {
            try document.data(using: .utf8)?.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    private static func exportURL(title: String, ext: String) -> URL {
        let safeName = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        return FileManager.default.temporaryDirectory
            .appendingPathComponent(safeName.isEmpty ? "Script.\(ext)" : "\(safeName).\(ext)")
    }
}
