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
