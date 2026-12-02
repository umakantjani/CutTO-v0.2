import SwiftUI

/// The desk with pages on it. Phase 1: the script as printed pages, read-only.
/// Each sheet is US Letter, scaled to the room and never wider than the
/// on-screen script size allows — the page comes closer by zoom, not by font.
struct DeskView: View {
    let title: String
    let text: String

    /// The largest the page gets on its own: 12pt print type shown at the
    /// screen script size.
    private static let fullScale = Tokens.scriptSize / PagePainter.printSize

    var body: some View {
        let document = Paginator.paginate(text)
        GeometryReader { geo in
            let scale = max(0.5, min((geo.size.width - 48) / PagePainter.sheet.width, Self.fullScale))
            ScrollView {
                LazyVStack(spacing: 26) {
                    ForEach(Array(document.pages.enumerated()), id: \.offset) { index, page in
                        let bodyNumber = index - (document.hasTitlePage ? 1 : 0) + 1
                        PaperPage(rows: page, number: bodyNumber >= 2 ? bodyNumber : nil)
                            .frame(width: PagePainter.sheet.width * scale,
                                   height: PagePainter.sheet.height * scale)
                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            }
        }
        .background(Color.deskColor)
        .frame(minWidth: 420, minHeight: 320)
        .navigationTitle(title)
    }
}
