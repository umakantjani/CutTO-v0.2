import SwiftUI
import AppKit

/// The desk with the page on it. The window is the writing surface: one
/// sheet at full measure, the desk around it, facts along the bottom.
/// Full (⌘⇧F) is the writing posture — the page alone, tools in the corners.
struct DeskView: View {
    let title: String
    @State var text: String
    @SceneStorage("CutTO.zoom") private var zoom: Double = 1
    @State private var full = false
    @State private var caret = 0
    @State private var pageCount = 1

    /// Until drafts arrive with the Shelf, every script is its first, white draft.
    private let draftName = "White draft"

    var body: some View {
        VStack(spacing: 0) {
            MacPageTextView(
                text: $text,
                zoom: CGFloat(zoom),
                isFull: full,
                onZoomChanged: { zoom = Double($0) },
                onCaretMoved: { caret = $0 },
                onLeaveFull: { setFull(false) }
            )
            .overlay(alignment: .topLeading) {
                if full {
                    GlassCluster {
                        GlassKey("books.vertical", "The Shelf") { setFull(false) }
                        GlassKey("magnifyingglass", "Find") { DeskView.showFind() }
                    }
                    .padding(12)
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if full {
                    GlassCluster { tools(glass: true) }
                        .padding(12)
                        .transition(.opacity)
                }
            }
            StatusStrip(facts: "p. \(currentPage) of \(pageCount) · \(draftName)")
        }
        .background(Color.deskColor)
        .frame(minWidth: 480, minHeight: 360)
        .navigationTitle("\(title.uppercased()) — \(draftName)")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) { tools(glass: false) }
        }
        .toolbar(full ? .hidden : .visible, for: .windowToolbar)
        .background(WindowPosture(full: full))
        .task(id: text) {
            // Count pages the way the printer will, once the keys go quiet.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let snapshot = text
            let count = await Task.detached { () -> Int in
                let document = Paginator.paginate(snapshot)
                return max(1, document.pages.count - (document.hasTitlePage ? 1 : 0))
            }.value
            if !Task.isCancelled { pageCount = count }
        }
        .focusedSceneValue(\.pageZoom, $zoom)
        .focusedSceneValue(\.pageFull, Binding(get: { full }, set: { setFull($0) }))
    }

    /// Read, AI Pen, export — each wakes when its phase lands.
    @ViewBuilder
    private func tools(glass: Bool) -> some View {
        if glass {
            GlassKey("book.pages", "Read as pages") {}.disabled(true)
            GlassKey("pencil.tip", "AI Pen") {}.disabled(true)
            GlassKey("square.and.arrow.up", "Export") {}.disabled(true)
        } else {
            Button {} label: { Image(systemName: "book.pages") }
                .help("Read as pages").disabled(true)
            Button {} label: { Image(systemName: "pencil.tip") }
                .help("AI Pen").disabled(true)
            Button {} label: { Image(systemName: "square.and.arrow.up") }
                .help("Export").disabled(true)
        }
    }

    /// Where the caret stands, as a page. An estimate from its place in the
    /// text until the Reader maps lines to pages.
    private var currentPage: Int {
        let length = max(1, (text as NSString).length)
        let fraction = Double(min(caret, length)) / Double(length)
        return min(pageCount, Int(fraction * Double(pageCount)) + 1)
    }

    private func setFull(_ value: Bool) {
        withAnimation(.easeOut(duration: 0.24)) { full = value }
    }

    private static func showFind() {
        let sender = NSMenuItem()
        sender.tag = NSTextFinder.Action.showFindInterface.rawValue
        NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: sender)
    }
}

// MARK: - Desk furniture

/// Facts, no chrome.
private struct StatusStrip: View {
    let facts: String

    var body: some View {
        Text(facts)
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(Color.chromeSoftColor)
            .frame(maxWidth: .infinity)
            .frame(height: 24)
            .background(Color.deskColor)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.hairlineDeskColor).frame(height: 1)
            }
    }
}

/// Glass: a floating tool cluster — fully round, blurred, never opaque.
private struct GlassCluster<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .padding(.horizontal, 6)
            .frame(height: 34)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
    }
}

private struct GlassKey: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ symbol: String, _ label: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.chromeColor.opacity(isEnabled ? 1 : 0.4))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// In Full the window's own bar goes quiet: no title, the desk showing through.
private struct WindowPosture: NSViewRepresentable {
    let full: Bool

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let full = full
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            window.titleVisibility = full ? .hidden : .visible
            window.titlebarAppearsTransparent = full
            window.backgroundColor = full ? Tokens.desk : .windowBackgroundColor
        }
    }
}

extension FocusedValues {
    /// The front window's zoom — physical closeness to the page, not a setting.
    @Entry var pageZoom: Binding<Double>?
    /// Whether the front window is in Full, the writing posture.
    @Entry var pageFull: Binding<Bool>?
}
