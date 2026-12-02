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
    @FocusedBinding(\.pageZoom) private var zoom: Double?
    @FocusedBinding(\.pageFull) private var full: Bool?
    @FocusedValue(\.deskActions) private var desk: DeskActions?

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("FADE IN:") { desk?.newScript() }
                .keyboardShortcut("n")
                .disabled(desk == nil)
            Button("New Window") { openWindow(id: "desk") }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Pin a Folder…") { desk?.pinFolder() }
                .disabled(desk == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { desk?.save?() }
                .keyboardShortcut("s")
                .disabled(desk?.save == nil)
        }
        CommandGroup(before: .toolbar) {
            Button(desk?.shelfShown == false ? "Show the Shelf" : "Hide the Shelf") { desk?.toggleShelf() }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(desk == nil)
            Divider()
            Button("Bring the Page Closer") { step(0.1) }
                .keyboardShortcut("+")
                .disabled(zoom == nil)
            Button("Move the Page Back") { step(-0.1) }
                .keyboardShortcut("-")
                .disabled(zoom == nil)
            // ⌘0 resets the zoom; in Full it returns the desk first.
            Button(full == true ? "Return the Desk" : "Actual Size") {
                if full == true { full = false } else { zoom = 1 }
            }
            .keyboardShortcut("0")
            .disabled(zoom == nil)
            Divider()
            Button(full == true ? "Leave Full" : "Full") {
                full = !(full ?? false)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(full == nil)
            Divider()
        }
        CommandMenu("Script") {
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

    private func step(_ delta: Double) {
        guard let current = zoom else { return }
        let range = MacPageTextView.zoomRange
        zoom = min(Double(range.upperBound), max(Double(range.lowerBound), ((current + delta) * 10).rounded() / 10))
    }
}
