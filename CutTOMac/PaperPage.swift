import SwiftUI
import AppKit
import PDFKit

/// One printed page, ready for the painter: its rows, its page number, and
/// the production scene number beside each slugline.
struct PrintPage {
    let rows: [PageRow]
    let number: Int?                 // nil on the title page and page one
    let sceneNumbers: [Int: Int]     // row index → scene number
}

enum PrintLayout {
    /// The Paginator's pages, numbered the way they print. Scene numbers
    /// always print; a slugline that wraps is numbered once.
    static func pages(_ document: ScriptDocument) -> [PrintPage] {
        var scene = 0
        return document.pages.enumerated().map { index, rows in
            let isTitle = document.hasTitlePage && index == 0
            let bodyNumber = index - (document.hasTitlePage ? 1 : 0) + 1
            var numbers: [Int: Int] = [:]
            if !isTitle {
                for (row, line) in rows.enumerated() where line.kind == .sceneHeading {
                    if row > 0, rows[row - 1].kind == .sceneHeading { continue }
                    scene += 1
                    numbers[row] = scene
                }
            }
            return PrintPage(rows: rows, number: bodyNumber >= 2 ? bodyNumber : nil, sceneNumbers: numbers)
        }
    }
}

/// Print metrics, drawn once and scaled: US Letter, 12pt Courier, 1.5" left
/// margin, 55 rows at a 12pt pitch. The Reader and the Maker share this
/// painter, so what is on the desk is what comes out of the printer.
enum PagePainter {
    static let sheet = CGSize(width: 612, height: 792)
    static let printSize: CGFloat = 12
    static let cell: CGFloat = 7.2
    static let leftMargin: CGFloat = 108
    static let topMargin: CGFloat = 66
    static let linePitch: CGFloat = 12
    static let numberTop: CGFloat = 36
    static let numberRight: CGFloat = 72

    /// Draws one page in sheet coordinates (origin top-left, y down).
    static func draw(_ page: PrintPage, stamp: String?, ink: NSColor, soft: NSColor) {
        let regular = Tokens.script(printSize)
        let bold = Tokens.scriptBold(printSize)

        if let stamp { drawStamp(stamp, ink: ink) }

        if let number = page.number {
            let n = "\(number)." as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: regular, .foregroundColor: soft]
            let size = n.size(withAttributes: attrs)
            n.draw(at: CGPoint(x: sheet.width - numberRight - size.width, y: numberTop), withAttributes: attrs)
        }
        var y = topMargin
        for (index, row) in page.rows.enumerated() {
            if !row.text.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: row.bold ? bold : regular,
                    .foregroundColor: ink
                ]
                (row.text as NSString).draw(at: CGPoint(x: leftMargin, y: y), withAttributes: attrs)
            }
            if let scene = page.sceneNumbers[index] {
                // Bare number left, "N." right — in the sheet's own margins.
                let attrs: [NSAttributedString.Key: Any] = [.font: regular, .foregroundColor: soft]
                let left = "\(scene)" as NSString
                let width = left.size(withAttributes: attrs).width
                left.draw(at: CGPoint(x: leftMargin - 3 * cell - width, y: y), withAttributes: attrs)
                ("\(scene)." as NSString).draw(
                    at: CGPoint(x: leftMargin + CGFloat(Paginator.measure + 2) * cell, y: y), withAttributes: attrs)
            }
            y += linePitch
        }
    }

    /// The Stamp: diagonal, about −28°, ink at 15%, beneath the text.
    private static func drawStamp(_ stamp: String, ink: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let text = stamp.uppercased() as NSString
        let size = min(96, 520 / (0.6 * CGFloat(max(1, text.length))))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Tokens.scriptBold(size),
            .foregroundColor: ink.withAlphaComponent(0.15)
        ]
        let bounds = text.size(withAttributes: attrs)
        context.saveGState()
        context.translateBy(x: sheet.width / 2, y: sheet.height / 2)
        context.rotate(by: -28 * .pi / 180)
        text.draw(at: CGPoint(x: -bounds.width / 2, y: -bounds.height / 2), withAttributes: attrs)
        context.restoreGState()
    }
}

/// One sheet of paper. Opaque, square corners, ink only. It wears its
/// draft's colour on the whole page.
struct PaperPage: NSViewRepresentable {
    let page: PrintPage
    var stamp: String? = nil
    var paper: NSColor = Tokens.paper

    func makeNSView(context: Context) -> PaperPageView {
        PaperPageView()
    }

    func updateNSView(_ view: PaperPageView, context: Context) {
        view.page = page
        view.stamp = stamp
        view.paper = paper
        view.needsDisplay = true
    }
}

final class PaperPageView: NSView {
    var page = PrintPage(rows: [], number: nil, sceneNumbers: [:])
    var stamp: String?
    var paper: NSColor = Tokens.paper

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        paper.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = bounds.width / PagePainter.sheet.width
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        PagePainter.draw(page, stamp: stamp, ink: Tokens.ink, soft: Tokens.inkSoft)
        context.restoreGState()
    }
}

/// Foreign paper: a page of someone else's PDF, rendered as it is.
struct ForeignPage: NSViewRepresentable {
    let page: PDFPage

    func makeNSView(context: Context) -> ForeignPageView { ForeignPageView() }

    func updateNSView(_ view: ForeignPageView, context: Context) {
        view.page = page
        view.needsDisplay = true
    }
}

final class ForeignPageView: NSView {
    var page: PDFPage?

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
        guard let page, let context = NSGraphicsContext.current?.cgContext else { return }
        let media = page.bounds(for: .mediaBox)
        guard media.width > 0, media.height > 0 else { return }
        context.saveGState()
        context.scaleBy(x: bounds.width / media.width, y: bounds.height / media.height)
        context.translateBy(x: -media.minX, y: -media.minY)
        page.draw(with: .mediaBox, to: context)
        context.restoreGState()
    }
}

// MARK: - The Maker's PDF on the Mac

extension Maker {
    /// US Letter, 12pt Courier, 1.5" left margin, 55 lines a page — the same
    /// Paginator pages as the Duo, with scene numbers and the Stamp.
    static func pdfData(document: ScriptDocument, stamp: String?) -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: PagePainter.sheet)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }

        for page in PrintLayout.pages(document) {
            context.beginPDFPage(nil)
            // PDF space has its origin bottom-left; the painter draws top-down.
            context.translateBy(x: 0, y: PagePainter.sheet.height)
            context.scaleBy(x: 1, y: -1)
            let graphics = NSGraphicsContext(cgContext: context, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            PagePainter.draw(page, stamp: stamp, ink: .black, soft: .black)
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }
}
