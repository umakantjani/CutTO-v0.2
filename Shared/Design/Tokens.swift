import SwiftUI
#if canImport(UIKit)
import UIKit
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#else
import AppKit
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#endif

/// CutTO design tokens — mirrors the CutTO Design System.
/// Paper never inverts: at night the desk goes dark and paper dims like a page under a lamp.
enum Tokens {

    // MARK: - Colors (day / night follow the system appearance)

    static let paper = dynamic(day: 0xFCFCFA, night: 0xEAE7DD)
    static let paperHairline = dynamic(day: 0xE2E0D8, night: 0xD3CFC1)
    static let ink = dynamic(day: 0x1D1C19, night: 0x1D1C19)
    static let inkSoft = dynamic(day: 0x63615A, night: 0x63615A)
    static let desk = dynamic(day: 0xE8E6E1, night: 0x141210)
    static let deskRaised = dynamic(day: 0xEFEDE8, night: 0x1D1A15)
    static let hairlineDesk = dynamic(day: 0xD4D1C9, night: 0x2B2820)
    static let chrome = dynamic(day: 0x44423A, night: 0xC7C2B2)
    static let chromeSoft = dynamic(day: 0x6E6B60, night: 0x938F81)
    static let accent = dynamic(day: 0x2A5F8F, night: 0x2A5F8F)
    static let revBluePaper = dynamic(day: 0xCFDEED, night: 0xBCCADB)

    /// The revision ladder — draft paper colors, in production order:
    /// white, blue, pink, yellow, green, goldenrod.
    static let revisionLadder: [PlatformColor] = [
        PlatformColor(rgb: 0xFCFCFA), PlatformColor(rgb: 0xCFDEED), PlatformColor(rgb: 0xF2D4DA),
        PlatformColor(rgb: 0xF5ECC0), PlatformColor(rgb: 0xD9E6D4), PlatformColor(rgb: 0xEFE0BE)
    ]

    /// The ladder at night: each tint dimmed with the paper, never darkened
    /// past it — still paper under a lamp, the colour felt more than named.
    static let revisionLadderNight: [PlatformColor] = [
        PlatformColor(rgb: 0xEAE7DD), PlatformColor(rgb: 0xBCCADB), PlatformColor(rgb: 0xE1C2C1),
        PlatformColor(rgb: 0xE4D8AA), PlatformColor(rgb: 0xCAD3BB), PlatformColor(rgb: 0xDECDA8)
    ]

    /// A draft's paper: its ladder colour by day, the dimmed one by night.
    static func revisionPaper(draft number: Int) -> PlatformColor {
        let index = (max(1, number) - 1) % revisionLadder.count
        let day = revisionLadder[index], night = revisionLadderNight[index]
        #if canImport(UIKit)
        return UIColor { $0.userInterfaceStyle == .dark ? night : day }
        #else
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day }
        #endif
    }

    // MARK: - Script face

    /// Courier Prime (bundled), Courier New otherwise.
    static func script(_ size: CGFloat) -> PlatformFont {
        PlatformFont(name: "CourierPrime-Regular", size: size)
            ?? PlatformFont(name: "Courier Prime", size: size)
            ?? PlatformFont(name: "CourierNewPSMT", size: size)
            ?? PlatformFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func scriptBold(_ size: CGFloat) -> PlatformFont {
        PlatformFont(name: "CourierPrime-Bold", size: size)
            ?? PlatformFont(name: "Courier Prime Bold", size: size)
            ?? PlatformFont(name: "CourierNewPS-BoldMT", size: size)
            ?? PlatformFont.monospacedSystemFont(ofSize: size, weight: .bold)
    }

    // MARK: - Page metrics (screen rendering)

    /// Script point size on screen. The skeleton is bold; the prose never is.
    static let scriptSize: CGFloat = 17
    /// One Courier cell at scriptSize (0.6 em).
    static var cell: CGFloat { scriptSize * 0.6 }
    /// Extra leading between lines.
    static let lineSpacing: CGFloat = 5

    // MARK: - Helpers

    private static func dynamic(day: UInt32, night: UInt32) -> PlatformColor {
        #if canImport(UIKit)
        return UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(rgb: night) : UIColor(rgb: day)
        }
        #else
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(rgb: night) : NSColor(rgb: day)
        }
        #endif
    }
}

extension PlatformColor {
    convenience init(rgb: UInt32) {
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        #if canImport(UIKit)
        self.init(red: r, green: g, blue: b, alpha: 1.0)
        #else
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
        #endif
    }
}

extension Color {
    static let deskColor = Color(Tokens.desk)
    static let deskRaisedColor = Color(Tokens.deskRaised)
    static let paperColor = Color(Tokens.paper)
    static let inkColor = Color(Tokens.ink)
    static let inkSoftColor = Color(Tokens.inkSoft)
    static let chromeColor = Color(Tokens.chrome)
    static let chromeSoftColor = Color(Tokens.chromeSoft)
    static let hairlineDeskColor = Color(Tokens.hairlineDesk)
    static let accentBlue = Color(Tokens.accent)
}
