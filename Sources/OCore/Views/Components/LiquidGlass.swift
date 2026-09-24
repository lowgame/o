import SwiftUI

// MARK: - Liquid Glass View Modifiers & Styles (Monochrome Glassmorphism)

public struct LiquidGlassWindowBackground: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) var colorScheme

    public init(cornerRadius: CGFloat = 14) {
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        let isDark = (colorScheme == .dark)
        let tintOpacity: Double = isDark ? 0.78 : 0.82
        let tintColor: Color = isDark ? .black : .white

        let sheenColors: [Color] = [
            isDark ? Color.white.opacity(0.12) : Color.white.opacity(0.65),
            isDark ? Color.white.opacity(0.03) : Color.white.opacity(0.15),
            Color.clear
        ]

        let borderColors: [Color] = [
            isDark ? Color.white.opacity(0.28) : Color.white.opacity(0.85),
            isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06),
            isDark ? Color.black.opacity(0.40) : Color.black.opacity(0.12)
        ]

        return content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(.ultraThinMaterial)

                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(tintColor.opacity(tintOpacity))

                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            LinearGradient(
                                colors: sheenColors,
                                startPoint: .top,
                                endPoint: .init(x: 0.5, y: 0.35)
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(
                        LinearGradient(
                            colors: borderColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

public struct LiquidGlassCardBackground: ViewModifier {
    let isHovered: Bool
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) var colorScheme

    public init(isHovered: Bool = false, cornerRadius: CGFloat = 10) {
        self.isHovered = isHovered
        self.cornerRadius = cornerRadius
    }

    public func body(content: Content) -> some View {
        let isDark = (colorScheme == .dark)
        let fillOpacity: Double = isHovered ? (isDark ? 0.07 : 0.045) : (isDark ? 0.03 : 0.02)
        let strokeOpacity: Double = isHovered ? (isDark ? 0.20 : 0.15) : (isDark ? 0.08 : 0.06)
        let baseColor: Color = isDark ? .white : .black

        return content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(baseColor.opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(baseColor.opacity(strokeOpacity), lineWidth: 0.8)
            )
    }
}

public extension View {
    func liquidGlassWindow(cornerRadius: CGFloat = 14) -> some View {
        modifier(LiquidGlassWindowBackground(cornerRadius: cornerRadius))
    }

    func liquidGlassCard(isHovered: Bool = false, cornerRadius: CGFloat = 10) -> some View {
        modifier(LiquidGlassCardBackground(isHovered: isHovered, cornerRadius: cornerRadius))
    }
}
