import SwiftUI
import AppKit

/// Print metrics, drawn once and scaled: US Letter, 12pt Courier, 1.5" left
/// margin, 55 rows at a 12pt pitch. The same numbers the Maker prints with,
/// so what is on the desk is what comes out of the printer.
enum PagePainter {
    static let sheet = CGSize(width: 612, height: 792)
    static let printSize: CGFloat = 12
    static let leftMargin: CGFloat = 108
    static let topMargin: CGFloat = 66
    static let linePitch: CGFloat = 12
    static let numberTop: CGFloat = 36
    static let numberRight: CGFloat = 72

    /// Draws one page in sheet coordinates (origin top-left, y down).
    static func draw(rows: [PageRow], number: Int?, ink: NSColor, numberInk: NSColor) {
        let regular = Tokens.script(printSize)
        let bold = Tokens.scriptBold(printSize)

        if let number {
            let n = "\(number)." as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: regular, .foregroundColor: numberInk]
            let size = n.size(withAttributes: attrs)
            n.draw(at: CGPoint(x: sheet.width - numberRight - size.width, y: numberTop), withAttributes: attrs)
        }
        var y = topMargin
        for row in rows {
            if !row.text.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: row.bold ? bold : regular,
                    .foregroundColor: ink
                ]
                (row.text as NSString).draw(at: CGPoint(x: leftMargin, y: y), withAttributes: attrs)
            }
            y += linePitch
        }
    }
}

/// One sheet of paper. Opaque, square corners, ink only.
struct PaperPage: NSViewRepresentable {
    let rows: [PageRow]
    let number: Int?

    func makeNSView(context: Context) -> PaperPageView {
        PaperPageView()
    }

    func updateNSView(_ view: PaperPageView, context: Context) {
        view.rows = rows
        view.number = number
        view.needsDisplay = true
    }
}

final class PaperPageView: NSView {
    var rows: [PageRow] = []
    var number: Int?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        Tokens.paper.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = bounds.width / PagePainter.sheet.width
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        PagePainter.draw(rows: rows, number: number, ink: Tokens.ink, numberInk: Tokens.inkSoft)
        context.restoreGState()
    }
}
