import SwiftUI
import VitalsCore

public enum VitalsTheme {

    // MARK: - Semantic Adaptive Color Tokens (DESIGN.md Section 4)

    public static func metricBlue(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x3B82F6) : Color(hex: 0x2563EB)
    }

    public static func metricCoral(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF97316) : Color(hex: 0xEA580C)
    }

    public static func metricEmerald(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x10B981) : Color(hex: 0x059669)
    }

    public static func metricAmber(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF59E0B) : Color(hex: 0xD97706)
    }

    public static func metricCritical(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xEF4444) : Color(hex: 0xDC2626)
    }

    public static func storageUsed(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xA1A1AA) : Color(hex: 0x52525B)
    }

    public static func trackFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.08)
    }

    public static func hairlineStroke(_ scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(
                colors: [Color.white.opacity(0.20), Color.white.opacity(0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                colors: [Color.white.opacity(0.70), Color.black.opacity(0.09)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    public static func subtleCardBacking(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.42)
    }

    public static func activePillBacking(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.85)
    }

    public static func controlCircleBacking(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.55)
    }

    // MARK: - Explicit Contrast-Safe Text & Icon Tokens (Immune to Glass Luminance Inversion)

    public static func primaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.94) : Color(hex: 0x0F172A, alpha: 0.94)
    }

    public static func secondaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.64) : Color(hex: 0x0F172A, alpha: 0.62)
    }

    public static func tertiaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.42) : Color(hex: 0x0F172A, alpha: 0.42)
    }

    public static func cpuHeroColor(_ percent: Double, scheme: ColorScheme) -> Color {
        if percent >= 90 { return metricCritical(scheme) }
        if percent >= 75 { return metricAmber(scheme) }
        return primaryText(scheme)
    }

    public static func storageBarColor(_ usedPercent: Double, scheme: ColorScheme) -> Color {
        if usedPercent >= 95 { return metricCritical(scheme) }
        if usedPercent >= 85 { return metricAmber(scheme) }
        return storageUsed(scheme)
    }

    public static func healthAccent(_ level: HealthLevel, scheme: ColorScheme) -> Color {
        switch level {
        case .normal: return .primary
        case .elevated: return metricAmber(scheme)
        case .critical: return metricCritical(scheme)
        }
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Liquid Glass Card & Nested Well Modifiers

public struct VitalsCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 16
    var horizontalPadding: CGFloat = 14
    var verticalPadding: CGFloat = 10

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(VitalsTheme.subtleCardBacking(colorScheme), in: shape)
            .glassEffect(.regular, in: shape)
            .overlay(
                shape.strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
            )
    }
}

public struct VitalsInsetWellModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 10

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                colorScheme == .dark ? Color.black.opacity(0.26) : Color.black.opacity(0.045),
                in: shape
            )
            .glassEffect(.clear, in: shape)
            .overlay(
                shape.strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07),
                    lineWidth: 0.5
                )
            )
    }
}

public extension View {
    func vitalsCard(
        cornerRadius: CGFloat = 16,
        horizontalPadding: CGFloat = 14,
        verticalPadding: CGFloat = 10
    ) -> some View {
        modifier(VitalsCardModifier(
            cornerRadius: cornerRadius,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        ))
    }

    func vitalsInsetWell(cornerRadius: CGFloat = 10) -> some View {
        modifier(VitalsInsetWellModifier(cornerRadius: cornerRadius))
    }
}
