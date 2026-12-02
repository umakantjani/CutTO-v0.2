import SwiftUI
import AppKit
import PDFKit

/// A leaf in the Reader: one of our own printed pages, or a page of foreign paper.
enum ReaderLeaf {
    case sheet(PrintPage)
    case foreign(PDFPage)

    var size: CGSize {
        switch self {
        case .sheet: return PagePainter.sheet
        case .foreign(let page):
            let box = page.bounds(for: .mediaBox).size
            return box.width > 0 && box.height > 0 ? box : PagePainter.sheet
        }
    }
}

/// Everything the Reader shows, prepared once.
struct ReaderContent {
    var leaves: [ReaderLeaf] = []
    var hasTitlePage = false
    var stamp: String?
    var paper: NSColor = Tokens.paper
    var isForeign = false
    /// Foreign pages belong to their document; it has to stay alive with them.
    var foreignDocument: PDFDocument?

    static func script(_ document: ScriptDocument, stamp: String?, draft: Int) -> ReaderContent {
        ReaderContent(
            leaves: PrintLayout.pages(document).map { .sheet($0) },
            hasTitlePage: document.hasTitlePage,
            stamp: stamp,
            paper: Tokens.revisionPaper(draft: draft)
        )
    }

    static func pdf(_ url: URL) -> ReaderContent {
        guard let document = PDFDocument(url: url) else { return ReaderContent(isForeign: true) }
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0) }
        return ReaderContent(leaves: pages.map { .foreign($0) }, paper: .white, isForeign: true,
                             foreignDocument: document)
    }

    /// The number printed under a thumbnail; the title page has none.
    func label(for index: Int) -> String? {
        if hasTitlePage && index == 0 { return nil }
        return "\(index + (hasTitlePage ? 0 : 1))"
    }

    var numberedCount: Int { max(0, leaves.count - (hasTitlePage ? 1 : 0)) }
}

/// The Reader: the script as a printed draft, one page at a time, with the
/// flip-book rail down the left edge. Clicking a thumb turns the page —
/// discrete, 240ms, never a scroll-smear. Arrow keys rifle.
struct ReaderView: View {
    let content: ReaderContent
    @Binding var index: Int
    /// Leaning into the paper, as in the editor. At 1 the whole sheet fits.
    @Binding var zoom: Double
    var onClose: () -> Void

    @FocusState private var focused: Bool
    @State private var forward = true
    @State private var pinchStart: Double?

    var body: some View {
        HStack(spacing: 0) {
            rail
            Rectangle().fill(Color.hairlineDeskColor).frame(width: 1)
            GeometryReader { geo in
                if content.leaves.indices.contains(index) {
                    let leaf = content.leaves[index]
                    let fit = min((geo.size.height - 56) / leaf.size.height,
                                  (geo.size.width - 56) / leaf.size.width)
                    let scale = max(0.1, fit * zoom)
                    // The sheet sits in the middle of the space beside the
                    // rail — never the window's — and scrolls once zoom makes
                    // it larger than that space.
                    ScrollView([.horizontal, .vertical]) {
                        leafView(leaf)
                            .frame(width: leaf.size.width * scale, height: leaf.size.height * scale)
                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                            .padding(28)
                            .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .id(index)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .opacity
                    ))
                } else {
                    Text("Nothing on the desk.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.chromeSoftColor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipped()
            .background(Color.deskColor)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = pinchStart ?? zoom
                        pinchStart = start
                        let range = MacPageTextView.zoomRange
                        zoom = min(Double(range.upperBound), max(Double(range.lowerBound), start * value.magnification))
                    }
                    .onEnded { _ in pinchStart = nil }
            )
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.leftArrow) { turn(by: -1); return .handled }
        .onKeyPress(.upArrow) { turn(by: -1); return .handled }
        .onKeyPress(.rightArrow) { turn(by: 1); return .handled }
        .onKeyPress(.downArrow) { turn(by: 1); return .handled }
        .onKeyPress(.space) { turn(by: 1); return .handled }
        .onKeyPress(.escape) { onClose(); return .handled }
    }

    @ViewBuilder
    private func leafView(_ leaf: ReaderLeaf) -> some View {
        switch leaf {
        case .sheet(let page): PaperPage(page: page, stamp: content.stamp, paper: content.paper)
        case .foreign(let page): ForeignPage(page: page)
        }
    }

    private func turn(by offset: Int) {
        turn(to: index + offset)
    }

    private func turn(to target: Int) {
        let next = min(max(0, target), content.leaves.count - 1)
        guard next != index, next >= 0 else { return }
        forward = next > index
        withAnimation(.easeOut(duration: 0.24)) { index = next }
    }

    // MARK: The flip-book rail — desk furniture: matte, square, never glass

    private var rail: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(content.leaves.enumerated()), id: \.offset) { i, leaf in
                        thumb(leaf, at: i)
                            .id(i)
                    }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: index) { _, new in
                withAnimation(.easeOut(duration: 0.24)) { proxy.scrollTo(new, anchor: .center) }
            }
        }
        .frame(width: 124)
        .background(Color.deskRaisedColor)
    }

    private func thumb(_ leaf: ReaderLeaf, at i: Int) -> some View {
        let open = i == index
        let width: CGFloat = 78
        let height = width * leaf.size.height / leaf.size.width
        return Button {
            turn(to: i)
        } label: {
            VStack(spacing: 4) {
                leafView(leaf)
                    .frame(width: width, height: height)
                    .overlay(alignment: .topTrailing) {
                        if content.isForeign { DogEar().frame(width: 14, height: 14) }
                    }
                    .overlay(Rectangle().strokeBorder(open ? Color.accentBlue : Color.clear, lineWidth: 1.5))
                    .shadow(color: .black.opacity(open ? 0.26 : 0.12), radius: open ? 6 : 2, y: open ? 4 : 1)
                    .offset(y: open ? -2 : 0)     // the open page, lifted
                Text(content.label(for: i) ?? " ")
                    .font(Font(Tokens.script(10) as CTFont))
                    .foregroundStyle(Color.chromeSoftColor)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(content.label(for: i).map { "Page \($0)" } ?? "Title page")
    }
}

/// A folded corner: this paper came from somewhere else.
struct DogEar: View {
    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            ZStack {
                Path { p in        // the missing corner shows the desk
                    p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: s.width, y: 0))
                    p.addLine(to: CGPoint(x: s.width, y: s.height)); p.closeSubpath()
                }
                .fill(Color.deskRaisedColor)
                Path { p in        // the fold
                    p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0, y: s.height))
                    p.addLine(to: CGPoint(x: s.width, y: s.height)); p.closeSubpath()
                }
                .fill(Color(Tokens.paperHairline))
            }
        }
    }
}
