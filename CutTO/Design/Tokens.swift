import SwiftUI
import UIKit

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
    static let revisionLadder: [UIColor] = [
        UIColor(rgb: 0xFCFCFA), UIColor(rgb: 0xCFDEED), UIColor(rgb: 0xF2D4DA),
        UIColor(rgb: 0xF5ECC0), UIColor(rgb: 0xD9E6D4), UIColor(rgb: 0xEFE0BE)
    ]

    // MARK: - Script face

    /// Courier Prime (bundled), Courier New otherwise.
    static func script(_ size: CGFloat) -> UIFont {
        UIFont(name: "CourierPrime-Regular", size: size)
            ?? UIFont(name: "Courier Prime", size: size)
            ?? UIFont(name: "CourierNewPSMT", size: size)
            ?? UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func scriptBold(_ size: CGFloat) -> UIFont {
        UIFont(name: "CourierPrime-Bold", size: size)
            ?? UIFont(name: "Courier Prime Bold", size: size)
            ?? UIFont(name: "CourierNewPS-BoldMT", size: size)
            ?? UIFont.monospacedSystemFont(ofSize: size, weight: .bold)
    }

    // MARK: - Page metrics (screen rendering)

    /// Script point size on screen. The skeleton is bold; the prose never is.
    static let scriptSize: CGFloat = 17
    /// One Courier cell at scriptSize (0.6 em).
    static var cell: CGFloat { scriptSize * 0.6 }
    /// Extra leading between lines.
    static let lineSpacing: CGFloat = 5

    // MARK: - Helpers

    private static func dynamic(day: UInt32, night: UInt32) -> UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(rgb: night) : UIColor(rgb: day)
        }
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: 1.0
        )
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
