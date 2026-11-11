import SwiftUI
import UIKit
import CoreText

@main
struct CutTOApp: App {
    @StateObject private var library = LibraryStore()

    init() {
        Self.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
        }
    }

    /// Belt and braces: register every bundled TTF with Core Text directly,
    /// wherever the build system happened to put it — the plist never gets a vote.
    private static func registerBundledFonts() {
        var urls: [URL] = []
        for subdirectory in [nil, "Fonts"] as [String?] {
            urls += Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: subdirectory) ?? []
        }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        #if DEBUG
        let loaded = UIFont(name: "CourierPrime-Regular", size: 12) != nil
        print("CutTO fonts — Courier Prime registered: \(loaded) (\(urls.count) ttf in bundle)")
        #endif
    }
}
