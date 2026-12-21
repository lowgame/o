import AppKit
import SwiftUI

// Katı 3 renk disiplini: siyah, gri, beyaz. Renkler bir kez oluşturulur (her çizimde yeniden üretilmez)
// ve dinamiktir: tema değişince AppKit/SwiftUI otomatik yeniden çözer.

enum ThemeMode: String, CaseIterable {
    case system, light, dark

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    var title: String {
        switch self {
        case .system: return "Sistem"
        case .light: return "Açık"
        case .dark: return "Koyu"
        }
    }

    var glyph: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "circle"
        case .dark: return "circle.fill"
        }
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

enum Ink {
    static let background = gray(dark: 0.05, light: 0.99)
    static let surface = gray(dark: 0.08, light: 0.94)
    static let field = gray(dark: 0.10, light: 0.94)
    static let hover = gray(dark: 0.12, light: 0.92)
    static let hairline = gray(dark: 0.16, light: 0.86)
    static let selection = gray(dark: 0.22, light: 0.88)
    static let faint = gray(dark: 0.28, light: 0.72)
    static let dim = gray(dark: 0.32, light: 0.70)
    static let highlight = gray(dark: 0.32, light: 0.80)
    static let neutral = gray(dark: 0.55, light: 0.46)
    static let foreground = gray(dark: 0.98, light: 0.05)

    private static func gray(dark: CGFloat, light: CGFloat) -> NSColor {
        let darkColor = NSColor(white: dark, alpha: 1)
        let lightColor = NSColor(white: light, alpha: 1)
        return NSColor(name: nil) { $0.isDark ? darkColor : lightColor }
    }
}

extension Color {
    static let oBackground = Color(nsColor: Ink.background)
    static let oSurface = Color(nsColor: Ink.surface)
    static let oField = Color(nsColor: Ink.field)
    static let oHover = Color(nsColor: Ink.hover)
    static let oHairline = Color(nsColor: Ink.hairline)
    static let oFaint = Color(nsColor: Ink.faint)
    static let oNeutral = Color(nsColor: Ink.neutral)
    static let oForeground = Color(nsColor: Ink.foreground)
}

enum Typeface {
    static func charter(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.custom("Charter", size: size).weight(weight)
    }

    static func avenir(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        switch weight {
        case .bold, .heavy, .black: return .custom("AvenirNext-Bold", size: size)
        case .semibold: return .custom("AvenirNext-DemiBold", size: size)
        case .medium: return .custom("AvenirNext-Medium", size: size)
        case .light, .ultraLight, .thin: return .custom("AvenirNext-UltraLight", size: size)
        default: return .custom("AvenirNext-Regular", size: size)
        }
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func avenirNS(_ size: CGFloat) -> NSFont {
        NSFont(name: "AvenirNext-Regular", size: size) ?? .systemFont(ofSize: size)
    }

    static func charterNS(_ size: CGFloat) -> NSFont {
        if let charter = NSFont(name: "Charter", size: size) { return charter }
        if let descriptor = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif) {
            return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
        }
        return .systemFont(ofSize: size)
    }
}

enum Motion {
    /// 150–250 ms yay: işlemin gerçekleştiğini bildiren mikro geri bildirim.
    static let spring = Animation.spring(response: 0.22, dampingFraction: 0.85)
    static let quick = Animation.easeOut(duration: 0.12)
}
