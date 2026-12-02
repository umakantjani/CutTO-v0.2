import SwiftUI
import AppKit

/// What the menus can ask of the front window.
struct DeskActions {
    var newScript: () -> Void
    var pinFolder: () -> Void
    var save: (() -> Void)?
    var toggleShelf: () -> Void
    var shelfShown: Bool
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
    @State private var looseURL: URL?         // a file opened from Finder, not on the Shelf
    @State private var sealed: DraftRef?      // a sealed draft, open as pages
    @State private var model: ScriptModel?

    private var script: ScriptRef? { selection.flatMap(shelf.script(withID:)) }
    private var workingURL: URL? { script?.url ?? looseURL }
    private var draftNumber: Int { sealed?.number ?? script?.workingNumber ?? 1 }
    private var draftName: String { "\(Tokens.revisionName(draft: draftNumber)) draft" }

    private var title: String {
        if let script { return script.title }
        if let looseURL { return looseURL.deletingPathExtension().lastPathComponent }
        return "CutTO"
    }

    private var windowTitle: String {
        guard workingURL != nil else { return "CutTO" }
        return "\(title.uppercased()) — \(draftName)\(sealed == nil ? "" : ", sealed")"
    }

    var body: some View {
        HStack(spacing: 0) {
            if shelfShown && !full {
                ShelfSidebar(
                    shelf: shelf,
                    selection: script?.id,
                    openDraft: sealed?.url ?? script?.url,
                    onSelect: { open($0) },
                    onOpenDraft: { script, draft in open(script, draft: draft) },
                    onSeal: { seal($0) }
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
        .toolbar(full ? .hidden : .visible, for: .windowToolbar)
        .background(WindowPosture(full: full))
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
        .onOpenURL { openFile($0) }
        .focusedSceneValue(\.pageZoom, $zoom)
        .focusedSceneValue(\.pageFull, Binding(get: { full }, set: { setFull($0) }))
        .focusedSceneValue(\.deskActions, actions)
    }

    @ViewBuilder
    private var desk: some View {
        if let sealed, script != nil {
            SealedPages(draft: sealed, facts: "Draft \(sealed.number) · \(draftName) · sealed")
                .id(sealed.url)
        } else if let model {
            EditorDesk(
                model: model,
                draftName: draftName,
                zoom: $zoom,
                full: full,
                shelfProblem: shelf.lastError,
                setFull: setFull
            )
            .id(model.url)
        } else {
            VStack(spacing: 0) {
                Text("Nothing on the desk.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.chromeSoftColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                StatusStrip(facts: shelf.lastError ?? (shelf.desks.isEmpty ? "No folder pinned" : ""))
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
        selection = script.id
        sealed = (draft?.isWorking ?? true) ? nil : draft
    }

    /// A file from Finder: on the Shelf if a pinned desk holds it, loose otherwise.
    private func openFile(_ url: URL) {
        let file = url.standardizedFileURL
        for script in shelf.allScripts {
            if let draft = script.drafts.first(where: { $0.url.standardizedFileURL == file }) {
                open(script, draft: draft)
                return
            }
        }
        selection = nil
        sealed = nil
        looseURL = file
    }

    // MARK: - Actions

    private var actions: DeskActions {
        let scripts = shelf.allScripts
        let next = Tokens.revisionName(draft: (script?.workingNumber ?? 1) + 1)
        return DeskActions(
            newScript: newScript,
            pinFolder: { shelf.pinWithPanel() },
            save: model.map { model in { model.saveNow() } },
            toggleShelf: {
                withAnimation(.easeOut(duration: 0.24)) {
                    if full { full = false; shelfShown = true } else { shelfShown.toggle() }
                }
            },
            shelfShown: shelfShown && !full,
            seal: script.map { script in { seal(script) } },
            sealTitle: "Seal \(Tokens.revisionName(draft: script?.workingNumber ?? 1)) · Begin \(next.uppercased())",
            step: { offset in
                guard !scripts.isEmpty else { return }
                let current = scripts.firstIndex { $0.id == script?.id }
                let index = current.map { ($0 + offset + scripts.count) % scripts.count } ?? 0
                open(scripts[index])
            },
            canStep: scripts.count > (selection == nil ? 0 : 1),
            reveal: workingURL.map { url in { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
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
    @Binding var zoom: Double
    let full: Bool
    let shelfProblem: String?
    let setFull: (Bool) -> Void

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
                    GlassCluster { tools(glass: true) }
                        .padding(12)
                        .transition(.opacity)
                }
            }
            TimelineView(.periodic(from: .now, by: 20)) { context in
                StatusStrip(facts: facts(now: context.date))
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) { tools(glass: false) }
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
        if let problem = model.problem ?? shelfProblem { return problem }
        var facts = ["p. \(currentPage) of \(pageCount)", draftName]
        if let savedAt = model.savedAt {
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

/// A sealed draft: pages, never the editor. Nothing is ever lost.
private struct SealedPages: View {
    let draft: DraftRef
    let facts: String
    @State private var document: ScriptDocument?

    private static let fullScale = Tokens.scriptSize / PagePainter.printSize

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let scale = max(0.5, min((geo.size.width - 48) / PagePainter.sheet.width, Self.fullScale))
                ScrollView {
                    LazyVStack(spacing: 26) {
                        if let document {
                            ForEach(Array(document.pages.enumerated()), id: \.offset) { index, page in
                                let bodyNumber = index - (document.hasTitlePage ? 1 : 0) + 1
                                PaperPage(rows: page, number: bodyNumber >= 2 ? bodyNumber : nil)
                                    .frame(width: PagePainter.sheet.width * scale,
                                           height: PagePainter.sheet.height * scale)
                                    .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
            }
            StatusStrip(facts: facts)
        }
        .task {
            let url = draft.url
            document = await Task.detached {
                var text = ""
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { source in
                    text = (try? String(contentsOf: source, encoding: .utf8)) ?? ""
                }
                return Paginator.paginate(text)
            }.value
        }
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
