import SwiftUI

@main
struct CutTOMacApp: App {

    init() {
        BundledFonts.register()
        #if DEBUG
        let lines = FountainParser.parse(Fountain.sampleScript)
        let scenes = FountainParser.scenes(from: lines)
        let pages = Paginator.paginate(Fountain.sampleScript).pages.count
        print("CutTO sample — \(Fountain.sampleTitle): \(lines.count) lines, \(scenes.count) scenes, \(pages) pages")
        #endif
    }

    var body: some Scene {
        WindowGroup(id: "desk") {
            DeskView()
        }
        .defaultSize(width: 1280, height: 900)
        .commands {
            DeskCommands()
            TextEditingCommands()
        }
    }
}

struct DeskCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var registry = DeskRegistry.shared
    @ObservedObject private var shelf = ShelfStore.shared

    /// The front window's actions, read fresh whenever the registry changes.
    private var desk: DeskActions? { registry.current }
    private var zoom: Double? { desk?.zoom.wrappedValue }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("FADE IN:") { desk?.newScript() }
                .keyboardShortcut("n")
                .disabled(desk == nil)
            Button("New Window") { openWindow(id: "desk") }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Open…") { desk?.openPanel() }
                .keyboardShortcut("o")
                .disabled(desk == nil)
            Menu("Open Recent") {
                // The same list as the Shelf's RECENT tab.
                ForEach(shelf.recentScripts) { recent in
                    Button(recent.title) { desk?.openFile(recent.url) }
                }
                if !shelf.recentScripts.isEmpty { Divider() }
                Button("Clear Menu") { shelf.clearRecents() }
                    .disabled(shelf.recentScripts.isEmpty)
            }
            .disabled(desk == nil)
            Button("Pin a Folder…") { desk?.pinFolder() }
                .disabled(desk == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { desk?.save?() }
                .keyboardShortcut("s")
                .disabled(desk?.save == nil)
            Button("Export…") { desk?.export?() }
                .keyboardShortcut("e")
                .disabled(desk?.export == nil)
        }
        CommandGroup(before: .toolbar) {
            Button(desk?.shelfShown == false ? "Show the Shelf" : "Hide the Shelf") { desk?.toggleShelf() }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(desk == nil)
            Button("Pinned") { desk?.showTab(.pinned) }
                .keyboardShortcut("1", modifiers: [.command, .option])
                .disabled(desk == nil)
            Button("Recent") { desk?.showTab(.recent) }
                .keyboardShortcut("2", modifiers: [.command, .option])
                .disabled(desk == nil)
            Button(desk?.companionShown == true ? "Hide the Companion" : "Show the Companion") { desk?.toggleCompanion?() }
                .disabled(desk?.toggleCompanion == nil)
            Button("Scenes") { desk?.showCompanion?(.scenes) }
                .keyboardShortcut("1")
                .disabled(desk?.showCompanion == nil)
            Button("CROW") { desk?.showCompanion?(.crow) }
                .keyboardShortcut("2")
                .disabled(desk?.showCompanion == nil)
            Button("Table Read") { desk?.showCompanion?(.table) }
                .keyboardShortcut("3")
                .disabled(desk?.showCompanion == nil)
            Divider()
            Button(desk?.isReading == true ? "Return to the Page" : "Read as Pages") { desk?.read?() }
                .keyboardShortcut("r")
                .disabled(desk?.read == nil)
            Divider()
            Button("Bring the Page Closer") { step(0.1) }
                .keyboardShortcut("+")
                .disabled(zoom == nil)
            Button("Move the Page Back") { step(-0.1) }
                .keyboardShortcut("-")
                .disabled(zoom == nil)
            // ⌘0 resets the zoom; in Full it returns the desk first.
            Button(desk?.posture == .full ? "Return the Desk" : "Actual Size") {
                if desk?.posture == .full { desk?.setPosture(.desk) } else { desk?.zoom.wrappedValue = 1 }
            }
            .keyboardShortcut("0")
            .disabled(zoom == nil)
            Divider()
            // ⌘⇧F: the desk → Full → Writersblock, and back to Full from there.
            Button(fullTitle) { desk?.cyclePosture() }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(desk == nil)
            Button(desk?.posture == .writersblock ? "Leave Writersblock" : "Writersblock") {
                desk?.toggleWritersblock()
            }
            .keyboardShortcut("w", modifiers: [.command, .shift])
            .disabled(desk == nil)
            Divider()
        }
        CommandMenu("Script") {
            Button("Ask the Table") { desk?.ask?() }
                .keyboardShortcut("k")
                .disabled(desk?.ask == nil)
            Divider()
            Button(desk?.sealTitle ?? "Seal") { desk?.seal?() }
                .disabled(desk?.seal == nil)
            Divider()
            Button("Previous Script") { desk?.step(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(desk?.canStep != true)
            Button("Next Script") { desk?.step(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(desk?.canStep != true)
            Divider()
            Button("Reveal in Finder") { desk?.reveal?() }
                .disabled(desk?.reveal == nil)
        }
    }

    private var fullTitle: String {
        switch desk?.posture {
        case .full?: return "Full, then Writersblock"
        case .writersblock?: return "Return to Full"
        default: return "Full"
        }
    }

    private func step(_ delta: Double) {
        guard let desk, let current = zoom else { return }
        let range = MacPageTextView.zoomRange
        desk.zoom.wrappedValue = min(Double(range.upperBound), max(Double(range.lowerBound), ((current + delta) * 10).rounded() / 10))
    }
}
