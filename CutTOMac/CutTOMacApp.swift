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
        // Until the Shelf arrives (Phase 3) pages live in memory only: the
        // first window holds the sample, FADE IN: lays down a fresh script.
        WindowGroup(for: UUID.self) { $id in
            if id == nil {
                DeskView(title: Fountain.sampleTitle, text: Fountain.sampleScript)
            } else {
                DeskView(title: "Untitled", text: Fountain.freshScript)
            }
        }
        .defaultSize(width: 1040, height: 900)
        .commands {
            PageCommands()
            TextEditingCommands()
        }
    }
}

struct PageCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedBinding(\.pageZoom) private var zoom: Double?
    @FocusedBinding(\.pageFull) private var full: Bool?

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("FADE IN:") {
                openWindow(value: UUID())
            }
            .keyboardShortcut("n")
        }
        CommandGroup(before: .toolbar) {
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
    }

    private func step(_ delta: Double) {
        guard let current = zoom else { return }
        let range = MacPageTextView.zoomRange
        zoom = min(Double(range.upperBound), max(Double(range.lowerBound), ((current + delta) * 10).rounded() / 10))
    }
}
