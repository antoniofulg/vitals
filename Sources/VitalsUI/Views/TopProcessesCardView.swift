import SwiftUI
import VitalsCore

public struct TopProcessesCardView: View {
    public let rows: [ProcessMetric]
    public let totalCount: Int
    public let onSelectAll: () -> Void
    public let onSelectProcess: (ProcessMetric) -> Void
    @State private var hoveredID: ProcessKey?
    @Environment(\.colorScheme) private var colorScheme

    public init(
        rows: [ProcessMetric],
        totalCount: Int,
        onSelectAll: @escaping () -> Void,
        onSelectProcess: @escaping (ProcessMetric) -> Void
    ) {
        self.rows = rows
        self.totalCount = totalCount
        self.onSelectAll = onSelectAll
        self.onSelectProcess = onSelectProcess
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Header
            HStack {
                Text("Top processes")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(VitalsTheme.primaryText(colorScheme))

                Spacer()

                Button(action: onSelectAll) {
                    HStack(spacing: 3) {
                        Text("All \(VitalsFormatters.integerCount(totalCount))")
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View all \(totalCount) processes")
            }

            // Column headers
            HStack(spacing: 6) {
                Text("Name")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("CPU %")
                    .frame(width: 56, alignment: .trailing)
                Text("Memory")
                    .frame(width: 64, alignment: .trailing)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
            .padding(.horizontal, 6)
            .padding(.top, 2)

            // Rows
            if rows.isEmpty {
                Text("Sampling active processes…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 1) {
                    ForEach(rows) { proc in
                        Button {
                            onSelectProcess(proc)
                        } label: {
                            HStack(spacing: 6) {
                                Text(proc.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(VitalsFormatters.processCPU(proc.cpuPercent))
                                    .font(.system(size: 12, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(cpuColor(proc.cpuPercent))
                                    .frame(width: 56, alignment: .trailing)

                                Text(VitalsFormatters.processMemory(proc.memoryBytes))
                                    .font(.system(size: 12, weight: .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                                    .frame(width: 64, alignment: .trailing)
                            }
                            .padding(.horizontal, 6)
                            .frame(height: 23)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(hoveredID == proc.id ? VitalsTheme.trackFill(colorScheme) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { isHovering in
                            hoveredID = isHovering ? proc.id : (hoveredID == proc.id ? nil : hoveredID)
                        }
                        .help("PID \(proc.pid) · Click to filter in Processes")
                    }
                }
            }
        }
        .vitalsCard()
    }

    private func cpuColor(_ value: Double) -> Color {
        if value >= 150 { return VitalsTheme.metricCritical(colorScheme) }
        if value >= 80 { return VitalsTheme.metricAmber(colorScheme) }
        return VitalsTheme.primaryText(colorScheme)
    }
}
