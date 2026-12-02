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
        WindowGroup {
            DeskView(title: Fountain.sampleTitle, text: Fountain.sampleScript)
        }
        .defaultSize(width: 1040, height: 900)
    }
}
