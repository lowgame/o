import SwiftUI
import AppKit

public enum OTheme {
    // MARK: - Strict 3-Color Discipline (Achromatic: R == G == B)
    // Level 1: Zemin (Negatif Alan)
    public static var background: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0.05, alpha: 1.0)
                : NSColor(white: 0.99, alpha: 1.0)
        })
    }

    public static var cardBackground: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0.08, alpha: 1.0)
                : NSColor(white: 0.95, alpha: 1.0)
        })
    }

    // Level 2: Ön Plan (Aktif Durum, Odak, Yüksek Kontrast)
    public static var foreground: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0.98, alpha: 1.0)
                : NSColor(white: 0.05, alpha: 1.0)
        })
    }

    // Level 3: Nötr Ton (Meta, İkincil, Pasif Durum)
    public static var neutral: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0.55, alpha: 1.0)
                : NSColor(white: 0.46, alpha: 1.0)
        })
    }

    // Nötr Mikro-Kontur
    public static var microBorder: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(white: 0.16, alpha: 1.0)
                : NSColor(white: 0.86, alpha: 1.0)
        })
    }

    // MARK: - Metrics
    public static let unit: CGFloat = 4
    public static let spacingXS: CGFloat = unit * 1 // 4
    public static let spacingS: CGFloat = unit * 2  // 8
    public static let spacingM: CGFloat = unit * 3  // 12
    public static let spacingL: CGFloat = unit * 4  // 16
    public static let spacingXL: CGFloat = unit * 6 // 24

    // MARK: - Physical Spring Dynamics (150ms - 250ms)
    public static let spring: Animation = .spring(response: 0.22, dampingFraction: 0.85)

    // MARK: - Typography
    public static func charterFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if NSFont(name: "Charter", size: size) != nil {
            return Font.custom("Charter", size: size)
        } else {
            return Font.system(size: size, weight: weight, design: .serif)
        }
    }

    public static let fontTitle = Font.system(size: 17, weight: .semibold, design: .default)
    public static let fontBody = Font.system(size: 13, weight: .regular, design: .default)
    public static let fontBodyBold = Font.system(size: 13, weight: .medium, design: .default)
    public static let fontMeta = Font.system(size: 11, weight: .regular, design: .monospaced)
    public static let fontMono = Font.system(size: 12, weight: .medium, design: .monospaced)
}
