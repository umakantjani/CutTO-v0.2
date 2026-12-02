import SwiftUI
import AppKit

/// What the menus can ask of the front window.
struct DeskActions {
    var newScript: () -> Void
    var openPanel: () -> Void
    var openFile: (URL) -> Void
    var pinFolder: () -> Void
    var save: (() -> Void)?
    var toggleShelf: () -> Void
    var shelfShown: Bool
    var read: (() -> Void)?
    var isReading: Bool
    var export: (() -> Void)?
    var seal: (() -> Void)?
    var sealTitle: String
    var step: (Int) -> Void
    var canStep: Bool
    var reveal: (() -> Void)?
}

/// The window: the Shelf on the left, the desk with its page in the middle.
/// (The companion joins on the right in a later phase.)
struct DeskView: View {
    @ObservedObject private var shelf = ShelfStore.shared
    @SceneStorage("CutTO.zoom") private var zoom: Double = 1
    @SceneStorage("CutTO.script") private var rememberedScript = ""
    @SceneStorage("CutTO.shelfShown") private var shelfShown = true
    @State private var full = false
    @State private var selection: URL?        // the open script's id on the Shelf
    @State private var looseURL: URL?         // a file opened from outside the Shelf
    @State private var sealed: DraftRef?      // a sealed draft, open as pages
    @State private var paperURL: URL?         // foreign paper: a PDF in the Reader
    @State private var model: ScriptModel?
    @State private var reading = false        // the working draft, read as pages
    @State private var readerIndex = 0
    @State private var sealedText = ""
    @State private var showMaker = false
    @State private var fact: String?          // a passing fact for the status strip

    private var script: ScriptRef? { selection.flatMap(shelf.script(withID:)) }
    private var workingURL: URL? { script?.url ?? looseURL }
    private var draftNumber: Int { sealed?.number ?? script?.workingNumber ?? 1 }
    private var draftName: String { "\(Tokens.revisionName(draft: draftNumber)) draft" }
    private var showsSealed: Bool { sealed != nil && script != nil }

    private var title: String {
        if let paperURL { return paperURL.deletingPathExtension().lastPathComponent }
        if let script { return script.title }
        if let looseURL { return looseURL.deletingPathExtension().lastPathComponent }
        return "CutTO"
    }

    private var windowTitle: String {
        if paperURL != nil { return "\(title.uppercased()) — PDF" }
        guard workingURL != nil else { return "CutTO" }
        return "\(title.uppercased()) — \(draftName)\(showsSealed ? ", sealed" : "")"
    }

    /// What the Reader is showing, if it is showing.
    private var readerSource: ReaderSource? {
        if let paperURL { return .pdf(paperURL) }
        if showsSealed { return .script(text: sealedText, draft: draftNumber) }
        if reading, let model, model.isLoaded { return .script(text: model.text, draft: draftNumber) }
        return nil
    }

    /// The text the Maker sends out: the sealed draft showing, else the working draft.
    private var outgoingText: String? {
        if paperURL != nil { return nil }
        if showsSealed { return sealedText }
        return model?.isLoaded == true ? model?.text : nil
    }

    var body: some View {
        HStack(spacing: 0) {
            if shelfShown && !full {
                ShelfSidebar(
                    shelf: shelf,
                    selection: paperURL == nil ? script?.id : nil,
                    openDraft: sealed?.url ?? script?.url,
                    onSelect: { open($0) },
                    onOpenDraft: { script, draft in open(script, draft: draft) },
                    onSeal: { seal($0) },
                    openPaper: paperURL,
                    onOpenPaper: { openPaper($0) }
                )
                .frame(width: 244)
                .transition(.move(edge: .leading))
                Rectangle().fill(Color.hairlineDeskColor).frame(width: 1)
            }
            desk
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.deskColor)
        .frame(minWidth: 560, minHeight: 360)
        .navigationTitle(windowTitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { toggleReading() } label: {
                    Image(systemName: readerSource == nil ? "book.pages" : "book.pages.fill")
                }
                .help(readerSource == nil ? "Read as pages" : "Return to the page")
                .disabled(!canToggleReading)
                Button {} label: { Image(systemName: "pencil.tip") }
                    .help("AI Pen").disabled(true)
                Button { showMaker = true } label: { Image(systemName: "square.and.arrow.up") }
                    .help("Export").disabled(outgoingText == nil)
            }
        }
        .toolbar(full ? .hidden : .visible, for: .windowToolbar)
        .background(WindowPosture(full: full))
        .sheet(isPresented: $showMaker) {
            if let text = outgoingText {
                MakerSheet(
                    title: title,
                    text: text,
                    onStamp: showsSealed ? nil : { stamp in
                        guard let model else { return }
                        model.text = FountainStamp.setting(stamp, in: model.text, title: title)
                    },
                    onFact: { fact = $0 }
                )
            }
        }
        .onAppear {
            if selection == nil, !rememberedScript.isEmpty {
                selection = URL(fileURLWithPath: rememberedScript)
            }
            syncModel()
        }
        .onChange(of: selection) { _, new in
            rememberedScript = new?.path ?? ""
        }
        .onChange(of: workingURL) { _, _ in syncModel() }
        .task(id: sealed?.url) {
            guard let url = sealed?.url else { sealedText = ""; return }
            sealedText = await Task.detached {
                var text = ""
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { source in
                    text = (try? String(contentsOf: source, encoding: .utf8)) ?? ""
                }
                return text
            }.value
        }
        .task(id: fact) {
            // A fact is stated, then the strip goes back to the standing ones.
            guard fact != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { fact = nil }
        }
        .onOpenURL { openFile($0) }
        .focusedSceneValue(\.pageZoom, $zoom)
        .focusedSceneValue(\.pageFull, Binding(get: { full }, set: { setFull($0) }))
        .focusedSceneValue(\.deskActions, actions)
    }

    @ViewBuilder
    private var desk: some View {
        if let source = readerSource {
            ReaderDesk(
                source: source,
                index: $readerIndex,
                trailingFact: paperURL != nil ? "PDF" : draftName + (showsSealed ? ", sealed" : ""),
                fact: fact,
                onClose: closeReader
            )
        } else if let model, !showsSealed {
            EditorDesk(
                model: model,
                draftName: draftName,
                paper: Tokens.revisionPaper(draft: draftNumber),
                zoom: $zoom,
                full: full,
                fact: fact ?? shelf.lastError,
                setFull: setFull,
                onRead: toggleReading,
                onExport: { showMaker = true }
            )
            .id(model.url)
        } else {
            VStack(spacing: 0) {
                Text(showsSealed ? "" : "Nothing on the desk.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.chromeSoftColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                StatusStrip(facts: fact ?? shelf.lastError ?? (shelf.desks.isEmpty ? "No folder pinned" : ""))
            }
        }
    }

    // MARK: - Opening

    /// The model follows the working draft: a new selection, or the same
    /// script after a seal here or on the Duo.
    private func syncModel() {
        guard model?.url != workingURL else { return }
        model?.saveNow()
        model = workingURL.map { shelf.model(for: $0) }
    }

    private func open(_ script: ScriptRef, draft: DraftRef? = nil) {
        looseURL = nil
        paperURL = nil
        reading = false
        readerIndex = 0
        selection = script.id
        sealed = (draft?.isWorking ?? true) ? nil : draft
    }

    private func openPaper(_ url: URL) {
        readerIndex = 0
        reading = false
        sealed = nil
        paperURL = url
    }

    /// ⌘O: a .fountain or a PDF from anywhere.
    private func openWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.fountain, .pdf]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFile(url)
    }

    /// A file from Finder, the open panel, or Open Recent: on the Shelf if a
    /// pinned desk holds it, loose otherwise. PDFs open in the Reader.
    private func openFile(_ url: URL) {
        let file = url.standardizedFileURL
        shelf.noteRecent(file)
        if file.pathExtension.lowercased() == "pdf" {
            openPaper(file)
            return
        }
        for script in shelf.allScripts {
            if let draft = script.drafts.first(where: { $0.url.standardizedFileURL.path == file.path }) {
                open(script, draft: draft)
                return
            }
        }
        paperURL = nil
        reading = false
        selection = nil
        sealed = nil
        looseURL = file
    }

    // MARK: - Reading

    private var canToggleReading: Bool {
        readerSource != nil || model?.isLoaded == true
    }

    /// ⌘R: the working draft as pages, and back. From a sealed draft or a
    /// PDF, "back" means back to the page being written.
    private func toggleReading() {
        if readerSource != nil {
            closeReader()
        } else if model?.isLoaded == true {
            model?.saveNow()
            readerIndex = 0
            if full { full = false }
            reading = true
        }
    }

    private func closeReader() {
        reading = false
        paperURL = nil
        sealed = nil
    }

    // MARK: - Actions

    private var actions: DeskActions {
        let scripts = shelf.allScripts
        let next = Tokens.revisionName(draft: (script?.workingNumber ?? 1) + 1)
        return DeskActions(
            newScript: newScript,
            openPanel: openWithPanel,
            openFile: openFile,
            pinFolder: { shelf.pinWithPanel() },
            save: model.map { model in { model.saveNow() } },
            toggleShelf: {
                withAnimation(.easeOut(duration: 0.24)) {
                    if full { full = false; shelfShown = true } else { shelfShown.toggle() }
                }
            },
            shelfShown: shelfShown && !full,
            read: canToggleReading ? toggleReading : nil,
            isReading: readerSource != nil,
            export: outgoingText == nil ? nil : { showMaker = true },
            seal: script.map { script in { seal(script) } },
            sealTitle: "Seal \(Tokens.revisionName(draft: script?.workingNumber ?? 1)) · Begin \(next.uppercased())",
            step: { offset in
                guard !scripts.isEmpty else { return }
                let current = scripts.firstIndex { $0.id == script?.id }
                let index = current.map { ($0 + offset + scripts.count) % scripts.count } ?? 0
                open(scripts[index])
            },
            canStep: scripts.count > (selection == nil ? 0 : 1),
            reveal: (paperURL ?? workingURL).map { url in { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
        )
    }

    /// FADE IN: — a new script on the open script's desk, or the first one.
    private func newScript() {
        if shelf.desks.isEmpty { shelf.pinWithPanel() }
        guard let desk = script.flatMap(shelf.desk(holding:)) ?? shelf.desks.first else { return }
        if let created = shelf.createScript(in: desk) { open(created) }
    }

    private func seal(_ script: ScriptRef) {
        if script.url == model?.url { model?.saveNow() }
        if let next = shelf.seal(script) { open(next) }
    }

    private func setFull(_ value: Bool) {
        withAnimation(.easeOut(duration: 0.24)) { full = value }
    }
}

// MARK: - The page on the desk

/// The working draft: the editor, tools, and the facts along the bottom.
private struct EditorDesk: View {
    @ObservedObject var model: ScriptModel
    let draftName: String
    let paper: NSColor
    @Binding var zoom: Double
    let full: Bool
    let fact: String?
    let setFull: (Bool) -> Void
    let onRead: () -> Void
    let onExport: () -> Void

    @State private var caret = 0
    @State private var pageCount = 1

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if model.isLoaded {
                    MacPageTextView(
                        text: $model.text,
                        zoom: CGFloat(zoom),
                        isFull: full,
                        paper: paper,
                        onZoomChanged: { zoom = Double($0) },
                        onCaretMoved: { caret = $0 },
                        onLeaveFull: { setFull(false) }
                    )
                } else {
                    Color.deskColor
                }
            }
            .overlay(alignment: .topLeading) {
                if full {
                    GlassCluster {
                        GlassKey("books.vertical", "The Shelf") { setFull(false) }
                        GlassKey("magnifyingglass", "Find") { EditorDesk.showFind() }
                    }
                    .padding(12)
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if full {
                    GlassCluster {
                        GlassKey("book.pages", "Read as pages", action: onRead)
                        GlassKey("pencil.tip", "AI Pen") {}.disabled(true)
                        GlassKey("square.and.arrow.up", "Export", action: onExport)
                    }
                    .padding(12)
                    .transition(.opacity)
                }
            }
            TimelineView(.periodic(from: .now, by: 20)) { context in
                StatusStrip(facts: facts(now: context.date))
            }
        }
        .task(id: model.text) {
            // Count pages the way the printer will, once the keys go quiet.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let snapshot = model.text
            let count = await Task.detached { () -> Int in
                let document = Paginator.paginate(snapshot)
                return max(1, document.pages.count - (document.hasTitlePage ? 1 : 0))
            }.value
            if !Task.isCancelled { pageCount = count }
        }
        .onDisappear { model.saveNow() }
    }

    private func facts(now: Date) -> String {
        if let problem = model.problem ?? fact { return problem }
        var facts = ["p. \(currentPage) of \(pageCount)", draftName]
        if model.contested {
            facts.append("changed elsewhere — this page wins on save.")
        } else if let savedAt = model.savedAt {
            let seconds = now.timeIntervalSince(savedAt)
            if seconds < 60 {
                facts.append("saved just now")
            } else if seconds < 3600 {
                facts.append("saved \(Int(seconds / 60)) min ago")
            } else {
                facts.append("saved \(savedAt.formatted(date: .omitted, time: .shortened))")
            }
        }
        return facts.joined(separator: " · ")
    }

    /// Where the caret stands, as a page. An estimate from its place in the text.
    private var currentPage: Int {
        let length = max(1, (model.text as NSString).length)
        let fraction = Double(min(caret, length)) / Double(length)
        return min(pageCount, Int(fraction * Double(pageCount)) + 1)
    }

    private static func showFind() {
        let sender = NSMenuItem()
        sender.tag = NSTextFinder.Action.showFindInterface.rawValue
        NSApp.sendAction(#selector(NSTextView.performTextFinderAction(_:)), to: nil, from: sender)
    }
}

/// What the Reader was asked to show.
enum ReaderSource: Equatable {
    case script(text: String, draft: Int)
    case pdf(URL)
}

/// The Reader on the desk: pages prepared off the main thread, the rail,
/// and the facts along the bottom.
private struct ReaderDesk: View {
    let source: ReaderSource
    @Binding var index: Int
    let trailingFact: String
    let fact: String?
    let onClose: () -> Void

    @State private var content = ReaderContent()

    var body: some View {
        VStack(spacing: 0) {
            ReaderView(content: content, index: $index, onClose: onClose)
            StatusStrip(facts: fact ?? facts)
        }
        .task(id: source) {
            switch source {
            case .script(let text, let draft):
                let document = await Task.detached { Paginator.paginate(text) }.value
                guard !Task.isCancelled else { return }
                content = ReaderContent.script(document, stamp: FountainStamp.value(in: text), draft: draft)
            case .pdf(let url):
                content = ReaderContent.pdf(url)
            }
            index = min(index, max(0, content.leaves.count - 1))
        }
    }

    private var facts: String {
        guard !content.leaves.isEmpty else { return trailingFact }
        let place = content.label(for: index).map { "p. \($0) of \(content.numberedCount)" } ?? "title page"
        return "\(place) · \(trailingFact)"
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
            .lineLimit(1)
            .foregroundStyle(Color.chromeSoftColor)
            .padding(.horizontal, 12)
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
    /// What the front window can do for the menus.
    @Entry var deskActions: DeskActions?
}
