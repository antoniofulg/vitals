import SwiftUI
import VitalsCore

public struct MenuBarLabelView: View, Equatable {
    public let presentation: MenuBarPresentation
    @Environment(\.colorScheme) private var colorScheme

    public init(presentation: MenuBarPresentation) {
        self.presentation = presentation
    }

    public nonisolated static func == (lhs: MenuBarLabelView, rhs: MenuBarLabelView) -> Bool {
        lhs.presentation == rhs.presentation
    }

    public var body: some View {
        let iconTint = tintColor(for: presentation.overallHealth)

        HStack(spacing: 5) {
            Image(systemName: presentation.isPaused ? "pause.circle" : "waveform.path.ecg")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(presentation.isPaused ? Color.primary.opacity(0.45) : iconTint)
                .frame(width: 15, alignment: .center)

            if presentation.showText && !presentation.segments.isEmpty {
                Text(menuBarAttributedText())
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .opacity(presentation.isPaused ? 0.50 : 1.0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilitySummary)
    }

    private func menuBarAttributedText() -> AttributedString {
        var result = AttributedString()
        var separator = AttributedString(" · ")
        separator.foregroundColor = .secondary.opacity(0.6)

        for (index, segment) in presentation.segments.enumerated() {
            if index > 0 {
                result.append(separator)
            }
            // Pad numeric value with tabular figure spaces (U+2007) so native MenuBarExtra
            // button width stays strictly invariant across `0%`..`100%` without horizontal jitter.
            let padCount = max(0, segment.minCharacters - segment.valueText.count)
            let paddedValue = String(repeating: "\u{2007}", count: padCount) + segment.valueText
            var seg = AttributedString("\(segment.prefix)\(paddedValue)")
            if segment.health != .normal {
                seg.foregroundColor = segmentColor(for: segment.health)
            }
            result.append(seg)
        }
        return result
    }

    private func segmentColor(for health: HealthLevel) -> Color {
        switch health {
        case .normal: return .primary
        case .elevated: return VitalsTheme.metricAmber(colorScheme)
        case .critical: return VitalsTheme.metricCritical(colorScheme)
        }
    }

    private func tintColor(for health: HealthLevel) -> Color {
        switch health {
        case .normal: return .primary
        case .elevated: return VitalsTheme.metricAmber(colorScheme)
        case .critical: return VitalsTheme.metricCritical(colorScheme)
        }
    }
}
