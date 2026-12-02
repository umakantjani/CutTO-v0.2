import Foundation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - The Maker: real exports at industry metrics

enum Maker {
    #if canImport(UIKit)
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
    #endif

    /// Final Draft (.fdx): Fountain in, industry out. Elements map one to one;
    /// Final Draft does its own pagination from there.
    static func fdx(title: String, text: String) -> URL? {
        let document = fdxDocument(title: title, text: text)
        let url = exportURL(title: title, ext: "fdx")
        do {
            try document.data(using: .utf8)?.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    /// The .fdx itself, as text — the same on every platform.
    static func fdxDocument(title: String, text: String) -> String {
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
        return document
    }

    static func exportURL(title: String, ext: String) -> URL {
        let safeName = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        return FileManager.default.temporaryDirectory
            .appendingPathComponent(safeName.isEmpty ? "Script.\(ext)" : "\(safeName).\(ext)")
    }
}
