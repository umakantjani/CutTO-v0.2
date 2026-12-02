import SwiftUI
import AppKit

/// How much of the window is given to the page.
enum Posture {
    case desk            // Shelf, toolbar, page
    case full            // the page alone on the desk, tools in the corners
    case writersblock    // full screen; the lamp follows the line
}

/// What the menus can ask of the front window.
struct DeskActions {
    var zoom: Binding<Double>
    var posture: Posture
    var setPosture: (Posture) -> Void
    var toggleWritersblock: () -> Void
    var newScript: () -> Void
    var openPanel: () -> Void
    var openFile: (URL) -> Void
    var pinFolder: () -> Void
    var save: (() -> Void)?
    var toggleShelf: () -> Void
    var showTab: (ShelfTab) -> Void
    var shelfShown: Bool
    var read: (() -> Void)?
    var isReading: Bool
    var export: (() -> Void)?
    var seal: (() -> Void)?
    var sealTitle: String
    var step: (Int) -> Void
    var canStep: Bool
    var reveal: (() -> Void)?
    /// ⌘K: the companion on Table Read, the composer taking the keys.
    var ask: (() -> Void)?
    /// ⌘1 ⌘2 ⌘3: the companion on a tab; the showing tab's own key folds it away.
    var showCompanion: ((CompanionTab) -> Void)?
    var toggleCompanion: (() -> Void)?
    var companionShown: Bool

    /// ⌘⇧F: the desk → Full → Writersblock, and back to Full from there.
    func cyclePosture() {
        switch posture {
        case .desk: setPosture(.full)
        case .full: setPosture(.writersblock)
        case .writersblock: setPosture(.full)
        }
    }
}

/// The window: the Shelf on the left, the desk with its page in the
/// middle, the companion on the right.
struct DeskView: View {
    @ObservedObject private var shelf = ShelfStore.shared
    @SceneStorage("CutTO.zoom") private var zoom: Double = 1
    @SceneStorage("CutTO.script") private var rememberedScript = ""
    @SceneStorage("CutTO.shelfShown") private var shelfShown = true
    /// The Shelf's last active tab, remembered across launches. State, not a setting.
    @AppStorage("cutto.shelfTab") private var shelfTab: ShelfTab = .pinned
    @State private var posture: Posture = .desk
    @State private var beforeWritersblock: Posture = .desk
    @SceneStorage("CutTO.readerZoom") private var readerZoom: Double = 1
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
    @SceneStorage("CutTO.companionShown") private var companionShown = false
    @SceneStorage("CutTO.companionTab") private var companionTab: CompanionTab = .scenes
    @State private var companionPeek = false  // ⌘K from Full or Writersblock
    @State private var wantsComposer = false
    @State private var bridge = PageBridge()

    private var script: ScriptRef? { selection.flatMap(shelf.script(withID:)) }
    private var workingURL: URL? { script?.url ?? looseURL }
    private var draftNumber: Int { sealed?.number ?? script?.workingNumber ?? 1 }
    private var draftName: String { "\(Tokens.revisionName(draft: draftNumber)) draft" }
    private var showsSealed: Bool { sealed != nil && script != nil }
    private var full: Bool { posture != .desk }
    /// The companion sits beside the working draft's page. Full and
    /// Writersblock fold it away until ⌘K calls it.
    private var editing: Bool { readerSource == nil && model?.isLoaded == true && !showsSealed }
    private var companionVisible: Bool { editing && (full ? companionPeek : companionShown) }
    /// The table's sidecar: Script.room in a script's folder, <name>.room beside a lone file.
    private var sidecar: (url: URL, beside: Bool)? {
        if let folder = script?.folderURL { return (folder.appendingPathComponent("Script.room"), false) }
        return workingURL.map { ($0.deletingPathExtension().appendingPathExtension("room"), true) }
    }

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
                    tab: $shelfTab,
                    openRecent: paperURL == nil ? (script?.id ?? looseURL) : nil,
                    onOpenFile: { openFile($0) },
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
            ToolbarItem(placement: .navigation) {
                Button { toggleShelf() } label: { Image(systemName: "sidebar.left") }
                    .help(shelfShown ? "Hide the Shelf" : "Show the Shelf")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { toggleReading() } label: {
                    Image(systemName: readerSource == nil ? "book.pages" : "book.pages.fill")
                }
                .help(readerSource == nil ? "Read as pages" : "Return to the page")
                .disabled(!canToggleReading)
                Button { ask() } label: { Image(systemName: "pencil.tip") }
                    .help("Ask the table").disabled(model?.isLoaded != true)
                Button { showMaker = true } label: { Image(systemName: "square.and.arrow.up") }
                    .help("Export").disabled(outgoingText == nil)
                Button { toggleCompanion() } label: { Image(systemName: "sidebar.right") }
                    .help(companionVisible ? "Hide the companion" : "Show the companion")
                    .disabled(!editing)
            }
        }
        .toolbar(full ? .hidden : .visible, for: .windowToolbar)
        .background(WindowPosture(posture: posture, actions: actions))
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
    }

    @ViewBuilder
    private var desk: some View {
        if let source = readerSource {
            ReaderDesk(
                source: source,
                index: $readerIndex,
                zoom: $readerZoom,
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
                posture: posture,
                fact: fact ?? shelf.lastError,
                setPosture: setPosture,
                onRead: toggleReading,
                onExport: { showMaker = true },
                onAsk: ask,
                title: script?.title ?? Shelf.title(of: model.url),
                sidecar: sidecar ?? (model.url.deletingPathExtension().appendingPathExtension("room"), true),
                companionShown: companionVisible,
                companionTab: $companionTab,
                wantsComposer: $wantsComposer,
                bridge: bridge,
                onLeaveCompanion: leaveCompanion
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
        shelf.noteOpened(script)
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
        shelf.noteLoose(file)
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
            posture = .desk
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
            zoom: readerSource == nil ? $zoom : $readerZoom,
            posture: posture,
            setPosture: setPosture,
            toggleWritersblock: { setPosture(posture == .writersblock ? beforeWritersblock : .writersblock) },
            newScript: newScript,
            openPanel: openWithPanel,
            openFile: openFile,
            pinFolder: { shelf.pinWithPanel() },
            save: model.map { model in { model.saveNow() } },
            toggleShelf: toggleShelf,
            showTab: showTab,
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
            reveal: (paperURL ?? workingURL).map { url in { NSWorkspace.shared.activateFileViewerSelecting([url]) } },
            ask: model?.isLoaded == true ? ask : nil,
            showCompanion: model?.isLoaded == true ? showCompanion : nil,
            toggleCompanion: editing ? toggleCompanion : nil,
            companionShown: companionVisible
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

    /// ⌥⌘S and the toolbar glyph. From Full or Writersblock the Shelf
    /// comes back with the desk.
    private func toggleShelf() {
        withAnimation(.easeOut(duration: 0.24)) {
            if full { posture = .desk; shelfShown = true } else { shelfShown.toggle() }
        }
    }

    /// ⌥⌘1 and ⌥⌘2: the tab, with the Shelf brought out if it was away.
    private func showTab(_ tab: ShelfTab) {
        shelfTab = tab
        withAnimation(.easeOut(duration: 0.24)) {
            if full { posture = .desk }
            shelfShown = true
        }
    }

    // MARK: - The companion

    /// ⌘K, the pen in the toolbar: Table Read, with the composer taking the
    /// keys — from the desk, Full or Writersblock, in the posture it found.
    private func ask() {
        guard model?.isLoaded == true else { return }
        if readerSource != nil { closeReader() }
        companionTab = .table
        wantsComposer = true
        withAnimation(.easeOut(duration: 0.24)) {
            if full { companionPeek = true } else { companionShown = true }
        }
    }

    /// ⌘1 ⌘2 ⌘3. The key of the tab already showing folds the companion away.
    private func showCompanion(_ tab: CompanionTab) {
        guard model?.isLoaded == true else { return }
        if companionVisible, companionTab == tab {
            toggleCompanion()
            return
        }
        if readerSource != nil { closeReader() }
        companionTab = tab
        withAnimation(.easeOut(duration: 0.24)) {
            if full { companionPeek = true } else { companionShown = true }
        }
    }

    private func toggleCompanion() {
        let showing = companionVisible
        withAnimation(.easeOut(duration: 0.24)) {
            if full { companionPeek = !showing } else { companionShown = !showing }
        }
        if showing { bridge.focus() }
    }

    /// esc in the composer: back to the page. Full and Writersblock fold
    /// the companion away again; on the desk it stays.
    private func leaveCompanion() {
        if full { withAnimation(.easeOut(duration: 0.24)) { companionPeek = false } }
        bridge.focus()
    }

    private func setPosture(_ new: Posture) {
        companionPeek = false
        if new == .writersblock {
            // Writersblock is for writing: it needs the working draft's page.
            guard model?.isLoaded == true else { return }
            if readerSource != nil { closeReader() }
            if posture != .writersblock { beforeWritersblock = posture }
        }
        withAnimation(.easeOut(duration: 0.24)) { posture = new }
    }
}

// MARK: - The page on the desk

/// The working draft: the editor, tools, and the facts along the bottom.
private struct EditorDesk: View {
    @ObservedObject var model: ScriptModel
    let draftName: String
    let paper: NSColor
    @Binding var zoom: Double
    let posture: Posture
    let fact: String?
    let setPosture: (Posture) -> Void
    let onRead: () -> Void
    let onExport: () -> Void
    let onAsk: () -> Void
    let title: String
    let sidecar: (url: URL, beside: Bool)
    let companionShown: Bool
    @Binding var companionTab: CompanionTab
    @Binding var wantsComposer: Bool
    let bridge: PageBridge
    let onLeaveCompanion: () -> Void

    @State private var scenes: [SceneMark] = []
    @State private var activeScene = 0
    @State private var table: Table?
    @State private var page = 1
    @State private var pageCount = 1
    @State private var glyphsAwake = false
    @State private var stillness: Task<Void, Never>?

    /// Full keeps its corner glyphs; Writersblock shows them only while the mouse moves.
    private var showsGlyphs: Bool {
        posture == .full || (posture == .writersblock && glyphsAwake)
    }

    var body: some View {
        HStack(spacing: 0) {
            pageColumn
            if companionShown, model.isLoaded {
                Rectangle().fill(Color.hairlineDeskColor).frame(width: 1)
                CompanionPane(
                    model: model,
                    title: title,
                    scenes: scenes,
                    activeScene: activeScene,
                    tab: $companionTab,
                    wantsComposer: $wantsComposer,
                    table: $table,
                    makeTable: { Table(script: model.url, sidecar: sidecar.url, beside: sidecar.beside) },
                    bridge: bridge,
                    onLeave: onLeaveCompanion
                )
                .frame(width: 300)
                .transition(.move(edge: .trailing))
            }
        }
        .onContinuousHover { phase in
            guard posture == .writersblock, case .active = phase else { return }
            wakeGlyphs()
        }
        .onChange(of: posture) { _, _ in
            stillness?.cancel()
            glyphsAwake = false
        }
        .onDisappear { model.saveNow() }
    }

    /// The scene the caret is in: the last heading at or above it.
    private func noteCaret(_ caret: Int) {
        var index = 0
        for (i, scene) in scenes.enumerated() {
            if scene.range.location <= caret { index = i } else { break }
        }
        if index != activeScene { activeScene = index }
    }

    private var pageColumn: some View {
        VStack(spacing: 0) {
            Group {
                if model.isLoaded {
                    MacPageTextView(
                        text: $model.text,
                        zoom: CGFloat(zoom),
                        lamp: posture == .writersblock,
                        paper: paper,
                        onZoomChanged: { zoom = Double($0) },
                        onScenesChanged: { marks in
                            // Styling can run inside a view update; state waits a turn.
                            DispatchQueue.main.async { scenes = marks }
                        },
                        onCaretMoved: { caret in
                            DispatchQueue.main.async { noteCaret(caret) }
                        },
                        onPageChanged: { page = $0; pageCount = $1 },
                        // esc: Writersblock → Full → the desk.
                        onEscape: posture == .desk ? nil : { setPosture(posture == .writersblock ? .full : .desk) },
                        bridge: bridge
                    )
                } else {
                    Color.deskColor
                }
            }
            .overlay(alignment: .topLeading) {
                if showsGlyphs {
                    GlassCluster {
                        GlassKey("books.vertical", "The Shelf") { setPosture(.desk) }
                        GlassKey("magnifyingglass", "Find") { EditorDesk.showFind() }
                    }
                    .padding(12)
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if showsGlyphs {
                    GlassCluster {
                        GlassKey("book.pages", "Read as pages", action: onRead)
                        GlassKey("pencil.tip", "Ask the table", action: onAsk)
                        GlassKey("square.and.arrow.up", "Export", action: onExport)
                    }
                    .padding(12)
                    .transition(.opacity)
                }
            }
            if posture != .writersblock {
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    StatusStrip(facts: facts(now: context.date))
                }
            }
        }
    }

    private func facts(now: Date) -> String {
        if let problem = model.problem ?? fact { return problem }
        // The page comes from the editor's own cuts — the printer's pages.
        var facts = ["p. \(page) of \(pageCount)", draftName]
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

    /// Mouse movement fades the corners in (160ms); two seconds of stillness fades them out.
    private func wakeGlyphs() {
        if !glyphsAwake {
            withAnimation(.easeOut(duration: 0.16)) { glyphsAwake = true }
        }
        stillness?.cancel()
        stillness = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) { glyphsAwake = false }
        }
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
    @Binding var zoom: Double
    let trailingFact: String
    let fact: String?
    let onClose: () -> Void

    @State private var content = ReaderContent()

    var body: some View {
        VStack(spacing: 0) {
            ReaderView(content: content, index: $index, zoom: $zoom, onClose: onClose)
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

/// The menus' way to the front window. Each window leaves its actions
/// here; a command asks for the key window's. (SwiftUI's focused values
/// were not reaching the menus reliably, which left ⌥⌘S and its
/// neighbours dead.)
@MainActor
final class DeskRegistry: ObservableObject {
    static let shared = DeskRegistry()

    /// Bumped when the front window or its actions change, so menus re-read.
    @Published private(set) var revision = 0
    private var actions: [ObjectIdentifier: DeskActions] = [:]
    private var windows: [ObjectIdentifier: WeakWindow] = [:]

    private struct WeakWindow { weak var window: NSWindow? }

    private init() {
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                     NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.revision += 1 }
            }
        }
        // ⌥⌘S, ⌘⇧F, ⌘⇧W and Full's ⌘0, caught at the key itself. The menu's own
        // shortcuts for these were not firing (with Option held, S types
        // "ß"); this reads the key without its modifiers and acts on the
        // front window, then swallows the event so nothing fires twice.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.capsLock, .numericPad, .function])
            let key = event.charactersIgnoringModifiers?.lowercased()
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let desk = self?.current else { return false }
                switch (modifiers, key) {
                case ([.command, .option], "s"): desk.toggleShelf()
                case ([.command, .option], "1"): desk.showTab(.pinned)
                case ([.command, .option], "2"): desk.showTab(.recent)
                case ([.command, .shift], "f"): desk.cyclePosture()
                case ([.command, .shift], "w"): desk.toggleWritersblock()
                case ([.command], "k") where desk.ask != nil: desk.ask?()
                case ([.command], "1") where desk.showCompanion != nil: desk.showCompanion?(.scenes)
                case ([.command], "2") where desk.showCompanion != nil: desk.showCompanion?(.crow)
                case ([.command], "3") where desk.showCompanion != nil: desk.showCompanion?(.table)
                case ([.command], "0") where desk.posture == .full: desk.setPosture(.desk)
                default: return false
                }
                return true
            }
            return handled ? nil : event
        }
    }

    func set(_ new: DeskActions, for window: NSWindow) {
        let id = ObjectIdentifier(window)
        actions[id] = new
        windows[id] = WeakWindow(window: window)
        for (key, value) in windows where value.window == nil {
            windows[key] = nil
            actions[key] = nil
        }
        revision += 1
    }

    /// The front desk window's actions.
    var current: DeskActions? {
        let candidates = [NSApp.keyWindow, NSApp.mainWindow] + NSApp.orderedWindows.map(Optional.some)
        for case let window? in candidates {
            if let found = actions[ObjectIdentifier(window)], windows[ObjectIdentifier(window)]?.window != nil {
                return found
            }
        }
        return nil
    }
}

/// In Full the window's own bar goes quiet: no title, the desk showing
/// through. Writersblock takes the whole screen, and gives it back.
/// Also hands the window's actions to the menus.
private struct WindowPosture: NSViewRepresentable {
    let posture: Posture
    let actions: DeskActions

    final class Coordinator {
        var tookFullScreen = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let posture = posture
        let actions = actions
        let coordinator = context.coordinator
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window else { return }
            DeskRegistry.shared.set(actions, for: window)
            let full = posture != .desk
            window.titleVisibility = full ? .hidden : .visible
            window.titlebarAppearsTransparent = full
            window.backgroundColor = full ? Tokens.desk : .windowBackgroundColor

            let isFullScreen = window.styleMask.contains(.fullScreen)
            if posture == .writersblock, !coordinator.tookFullScreen {
                // If the writer was already full screen, leave it theirs.
                if !isFullScreen {
                    coordinator.tookFullScreen = true
                    window.toggleFullScreen(nil)
                }
            } else if posture != .writersblock, coordinator.tookFullScreen {
                coordinator.tookFullScreen = false
                if isFullScreen { window.toggleFullScreen(nil) }
            }
        }
    }
}

