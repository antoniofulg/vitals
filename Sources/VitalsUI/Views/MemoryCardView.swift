import SwiftUI
import VitalsCore

private enum MemorySegmentKind: String, Identifiable {
    case app
    case wired
    case compressed
    case cached

    var id: String { rawValue }
}

private struct MemoryBarSegment: Identifiable {
    let kind: MemorySegmentKind
    let bytes: UInt64
    let color: Color
    var id: MemorySegmentKind { kind }
}

public struct MemoryCardView: View {
    public let memory: MemorySnapshot
    @Environment(\.colorScheme) private var colorScheme

    public init(memory: MemorySnapshot) {
        self.memory = memory
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                Text("Memory")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(VitalsTheme.primaryText(colorScheme))

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(VitalsFormatters.memoryHeroUsed(memory.usedBytes))
                        .font(.system(size: 22, weight: .bold))
                        .tracking(-0.4)
                        .monospacedDigit()
                        .foregroundStyle(VitalsTheme.primaryText(colorScheme))

                    Text(VitalsFormatters.memoryTotalLabel(memory.totalBytes))
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        .monospacedDigit()
                }
            }

            // 4-segment horizontal bar with exact width budgeting (never clips last segment)
            segmentedBar
                .frame(height: 8)

            // 2x2 Metric Legend Grid
            Grid(horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    metricCell(
                        color: VitalsTheme.metricBlue(colorScheme),
                        title: "App",
                        value: VitalsFormatters.memoryBytes(memory.appBytes)
                    )
                    metricCell(
                        color: VitalsTheme.metricCoral(colorScheme),
                        title: "Wired",
                        value: VitalsFormatters.memoryBytes(memory.wiredBytes)
                    )
                }
                GridRow {
                    metricCell(
                        color: VitalsTheme.metricEmerald(colorScheme),
                        title: "Compressed",
                        value: VitalsFormatters.memoryBytes(memory.compressedBytes)
                    )
                    metricCell(
                        color: VitalsTheme.metricAmber(colorScheme),
                        title: "Cached files",
                        value: VitalsFormatters.memoryBytes(memory.cachedBytes)
                    )
                }
            }

            // Footer: Pressure badge + Swap
            HStack {
                pressureBadge
                Spacer(minLength: 8)
                Text("Swap \(VitalsFormatters.memoryBytes(memory.swapUsedBytes))")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(
                        memory.swapUsedBytes > 0
                            ? VitalsTheme.secondaryText(colorScheme)
                            : VitalsTheme.tertiaryText(colorScheme)
                    )
                    .monospacedDigit()
            }
        }
        .vitalsCard()
    }

    private var segmentedBar: some View {
        GeometryReader { geo in
            let totalWidth = max(0, geo.size.width)
            let totalBytes = Double(max(1, memory.totalBytes))
            let segments: [MemoryBarSegment] = [
                MemoryBarSegment(kind: .app, bytes: memory.appBytes, color: VitalsTheme.metricBlue(colorScheme)),
                MemoryBarSegment(kind: .wired, bytes: memory.wiredBytes, color: VitalsTheme.metricCoral(colorScheme)),
                MemoryBarSegment(kind: .compressed, bytes: memory.compressedBytes, color: VitalsTheme.metricEmerald(colorScheme)),
                MemoryBarSegment(kind: .cached, bytes: memory.cachedBytes, color: VitalsTheme.metricAmber(colorScheme))
            ].filter { $0.bytes > 0 }

            let gap: CGFloat = 2
            let widths = budgetedSegmentWidths(
                segments: segments,
                totalBytes: totalBytes,
                totalWidth: totalWidth,
                gap: gap,
                minSegmentWidth: 2
            )

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(VitalsTheme.trackFill(colorScheme))

                HStack(spacing: gap) {
                    ForEach(Array(zip(segments, widths)), id: \.0.id) { seg, width in
                        if width > 0 {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(seg.color)
                                .frame(width: width)
                        }
                    }
                }
            }
            .clipShape(Capsule())
        }
    }

    /// Allocates exact pixel widths within `totalWidth` so gaps + minima never overflow or clip the trailing segment.
    private func budgetedSegmentWidths(
        segments: [MemoryBarSegment],
        totalBytes: Double,
        totalWidth: CGFloat,
        gap: CGFloat,
        minSegmentWidth: CGFloat
    ) -> [CGFloat] {
        guard !segments.isEmpty, totalWidth > 0 else { return [] }
        let totalGaps = CGFloat(max(0, segments.count - 1)) * gap
        let available = max(0, totalWidth - totalGaps)
        guard available > 0 else { return Array(repeating: 0, count: segments.count) }

        let rawSum = Double(segments.reduce(0) { $0 + $1.bytes })
        let usedFraction = min(1.0, rawSum / totalBytes)
        let targetTotal = available * CGFloat(usedFraction)
        let effectiveMin = min(minSegmentWidth, targetTotal / CGFloat(segments.count))
        let baseBudget = effectiveMin * CGFloat(segments.count)
        let flexBudget = max(0, targetTotal - baseBudget)

        return segments.map { seg in
            let share = rawSum > 0 ? CGFloat(Double(seg.bytes) / rawSum) : 0
            return effectiveMin + flexBudget * share
        }
    }

    private func metricCell(color: Color, title: String, value: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 7, height: 7)
            Text(title)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private var pressureBadge: some View {
        let icon: String
        let tint: Color
        switch memory.pressure {
        case .nominal:
            icon = "checkmark.circle.fill"
            tint = VitalsTheme.metricEmerald(colorScheme)
        case .elevated:
            icon = "exclamationmark.triangle.fill"
            tint = VitalsTheme.metricAmber(colorScheme)
        case .critical:
            icon = "exclamationmark.octagon.fill"
            tint = VitalsTheme.metricCritical(colorScheme)
        }

        return HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(memory.pressure.label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
        }
    }
}
