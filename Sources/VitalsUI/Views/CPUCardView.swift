import SwiftUI
import VitalsCore

public struct CPUCardView: View {
    public let cpu: CPUSnapshot
    public let history: [CPUSamplePoint]
    @Environment(\.colorScheme) private var colorScheme

    public init(cpu: CPUSnapshot, history: [CPUSamplePoint]) {
        self.cpu = cpu
        self.history = history
    }

    public var body: some View {
        let breakdown = VitalsFormatters.cpuWholeBreakdown(
            total: cpu.totalPercent,
            user: cpu.userPercent,
            system: cpu.systemPercent
        )

        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CPU")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                    Text("\(cpu.chipName) · \(cpu.logicalCoreCount) cores")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 8)

                Text("\(breakdown.total)%")
                    .font(.system(size: 25, weight: .bold))
                    .tracking(-0.5)
                    .monospacedDigit()
                    .foregroundStyle(VitalsTheme.cpuHeroColor(cpu.totalPercent, scheme: colorScheme))
            }

            // Dual-area stacked sparkline chart (Canvas — sub-millisecond frame cost)
            CPUDualAreaSparkline(history: history, colorScheme: colorScheme)
                .frame(height: 54)
                .vitalsInsetWell(cornerRadius: 10)

            // Legend row
            HStack(spacing: 14) {
                legendItem(
                    color: VitalsTheme.metricBlue(colorScheme),
                    label: "User",
                    value: "\(breakdown.user)%"
                )
                legendItem(
                    color: VitalsTheme.metricCoral(colorScheme),
                    label: "System",
                    value: "\(breakdown.system)%"
                )
                Spacer()
            }

            // Per-core bar strip (width-aware multi-row grid for high-core Macs up to 128+ cores)
            if !cpu.coreUsages.isEmpty {
                coreBarsSection
            }

            // Footer: Load averages & uptime
            HStack {
                Text(VitalsFormatters.loadAverage(cpu.loadAverage1m, cpu.loadAverage5m, cpu.loadAverage15m))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                    .monospacedDigit()

                Spacer(minLength: 8)

                Text(VitalsFormatters.uptime(cpu.uptimeSeconds))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                    .monospacedDigit()
            }
        }
        .vitalsCard()
    }

    private var coreBarsSection: some View {
        let cores = cpu.coreUsages
        let maxPerRow = 24
        let rowCount = max(1, (cores.count + maxPerRow - 1) / maxPerRow)
        let perRow = (cores.count + rowCount - 1) / rowCount
        let rowHeight: CGFloat = rowCount == 1 ? 26 : (rowCount == 2 ? 18 : 13)
        let gap: CGFloat = perRow > 20 ? 2 : 3

        let rows: [[(index: Int, usage: Double)]] = stride(from: 0, to: cores.count, by: perRow).map { start in
            let end = min(start + perRow, cores.count)
            return (start..<end).map { ($0, cores[$0]) }
        }

        return VStack(alignment: .leading, spacing: 3) {
            VStack(spacing: 3) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .bottom, spacing: gap) {
                        ForEach(row, id: \.index) { item in
                            CoreBarView(
                                usage: item.usage,
                                coreIndex: item.index + 1,
                                colorScheme: colorScheme
                            )
                        }
                        if row.count < perRow {
                            ForEach(0..<(perRow - row.count), id: \.self) { _ in
                                Color.clear
                            }
                        }
                    }
                    .frame(height: rowHeight)
                }
            }

            Text("\(cores.count) cores")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                .monospacedDigit()
        }
    }

    private func legendItem(color: Color, label: String, value: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 7, height: 7)
            Text("\(label) \(value)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                .monospacedDigit()
        }
    }
}

private struct CoreBarView: View {
    let usage: Double
    let coreIndex: Int
    let colorScheme: ColorScheme

    var body: some View {
        let clamped = usage.isFinite ? min(100, max(0, usage)) : 0
        let fillFraction = max(0.06, clamped / 100.0)
        let fillColor = clamped >= 85
            ? VitalsTheme.metricCoral(colorScheme)
            : VitalsTheme.metricBlue(colorScheme)

        GeometryReader { geo in
            let height = max(0, geo.size.height)
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(VitalsTheme.trackFill(colorScheme))

                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [fillColor, fillColor.opacity(0.75)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: min(height, max(2, height * fillFraction)))
            }
        }
        .help("Core \(coreIndex) · \(VitalsFormatters.wholePercent(clamped))")
        .accessibilityLabel("Core \(coreIndex)")
        .accessibilityValue(VitalsFormatters.wholePercent(clamped))
    }
}

private struct CPUDualAreaSparkline: View {
    let history: [CPUSamplePoint]
    let colorScheme: ColorScheme

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            guard w > 4, h > 4 else { return }

            let insetTop: CGFloat = 5
            let insetBottom: CGFloat = 1
            let usableHeight = h - insetTop - insetBottom

            // Subtle 50% horizontal guide line
            var midLine = Path()
            let midY = insetTop + usableHeight * 0.5
            midLine.move(to: CGPoint(x: 0, y: midY))
            midLine.addLine(to: CGPoint(x: w, y: midY))
            context.stroke(
                midLine,
                with: .color(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)),
                style: StrokeStyle(lineWidth: 0.5, dash: [3, 3])
            )

            let capacity = 60
            let samples = history.isEmpty ? [CPUSamplePoint(userPercent: 0, systemPercent: 0)] : history
            let stepX = w / CGFloat(max(1, capacity - 1))
            let startX = w - CGFloat(max(0, samples.count - 1)) * stepX

            func yFor(_ percent: Double) -> CGFloat {
                let safe = percent.isFinite ? min(100, max(0, percent)) : 0
                let p = safe / 100.0
                return insetTop + usableHeight * (1.0 - CGFloat(p))
            }

            let userPoints: [CGPoint] = samples.enumerated().map { idx, pt in
                CGPoint(x: startX + CGFloat(idx) * stepX, y: yFor(pt.userPercent))
            }
            let totalPoints: [CGPoint] = samples.enumerated().map { idx, pt in
                CGPoint(x: startX + CGFloat(idx) * stepX, y: yFor(pt.totalPercent))
            }

            let blue = VitalsTheme.metricBlue(colorScheme)
            let coral = VitalsTheme.metricCoral(colorScheme)

            guard samples.count >= 2 else {
                if let pt = totalPoints.first {
                    let dot = Path(ellipseIn: CGRect(x: pt.x - 2.5, y: pt.y - 2.5, width: 5, height: 5))
                    context.fill(dot, with: .color(blue))
                }
                return
            }

            // 1. User filled area (bottom -> user line)
            var userArea = Path()
            userArea.move(to: CGPoint(x: userPoints[0].x, y: h))
            for pt in userPoints { userArea.addLine(to: pt) }
            userArea.addLine(to: CGPoint(x: userPoints.last!.x, y: h))
            userArea.closeSubpath()

            context.fill(
                userArea,
                with: .linearGradient(
                    Gradient(colors: [blue.opacity(0.32), blue.opacity(0.04)]),
                    startPoint: CGPoint(x: 0, y: insetTop),
                    endPoint: CGPoint(x: 0, y: h)
                )
            )

            // 2. System stacked filled area (user line -> total line)
            var sysArea = Path()
            sysArea.move(to: totalPoints[0])
            for pt in totalPoints.dropFirst() { sysArea.addLine(to: pt) }
            for pt in userPoints.reversed() { sysArea.addLine(to: pt) }
            sysArea.closeSubpath()

            context.fill(
                sysArea,
                with: .linearGradient(
                    Gradient(colors: [coral.opacity(0.34), coral.opacity(0.08)]),
                    startPoint: CGPoint(x: 0, y: insetTop),
                    endPoint: CGPoint(x: 0, y: h)
                )
            )

            // 3. Crisp top strokes
            var userStroke = Path()
            userStroke.move(to: userPoints[0])
            for pt in userPoints.dropFirst() { userStroke.addLine(to: pt) }
            context.stroke(
                userStroke,
                with: .color(blue),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )

            var sysStroke = Path()
            sysStroke.move(to: totalPoints[0])
            for pt in totalPoints.dropFirst() { sysStroke.addLine(to: pt) }
            context.stroke(
                sysStroke,
                with: .color(coral),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
