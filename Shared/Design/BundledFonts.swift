import Foundation
import CoreText

/// Courier Prime ships inside the app. Both targets register it the same way.
enum BundledFonts {
    /// Belt and braces: register every bundled TTF with Core Text directly,
    /// wherever the build system happened to put it — the plist never gets a vote.
    static func register() {
        var urls: [URL] = []
        for subdirectory in [nil, "Fonts"] as [String?] {
            urls += Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: subdirectory) ?? []
        }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        #if DEBUG
        let loaded = PlatformFont(name: "CourierPrime-Regular", size: 12) != nil
        print("CutTO fonts — Courier Prime registered: \(loaded) (\(urls.count) ttf in bundle)")
        #endif
    }
}
