import SwiftUI

@main
struct CutTOApp: App {
    @StateObject private var library = LibraryStore()

    init() {
        BundledFonts.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
        }
    }
}
