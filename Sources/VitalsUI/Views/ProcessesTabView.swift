import SwiftUI
import VitalsCore

public struct ProcessesTabView: View {
    @Bindable public var store: MetricsStore
    public var listHeight: CGFloat
    @Namespace private var sortNamespace
    @State private var hoveredID: ProcessKey?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: MetricsStore, listHeight: CGFloat = 620) {
        self.store = store
        self.listHeight = listHeight
    }

    public var body: some View {
        let queryResult = store.processQueryResult
        let processes = queryResult.visible
        let hasQuery = !store.processSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        VStack(spacing: 10) {
            // Search & Sort Bar
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Search capsule
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(VitalsTheme.secondaryText(colorScheme))

                        TextField("Filter processes…", text: $store.processSearchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                            .accessibilityLabel("Filter processes")

                        if !store.processSearchQuery.isEmpty {
                            Button {
                                store.processSearchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear process filter")
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(
                        colorScheme == .dark ? Color.black.opacity(0.24) : Color.white.opacity(0.45),
                        in: Capsule()
                    )
                    .glassEffect(.clear, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
                    )

                    // Sort segmented glass pill
                    HStack(spacing: 2) {
                        ForEach(ProcessSortOrder.allCases) { order in
                            let selected = store.processSortOrder == order
                            Button {
                                if reduceMotion {
                                    store.processSortOrder = order
                                } else {
                                    withAnimation(.snappy(duration: 0.24)) {
                                        store.processSortOrder = order
                                    }
                                }
                            } label: {
                                Text(order.label)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(
                                        selected
                                            ? VitalsTheme.primaryText(colorScheme)
                                            : VitalsTheme.secondaryText(colorScheme)
                                    )
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 9)
                                    .frame(height: 24)
                                    .contentShape(Capsule())
                                    .background {
                                        if selected {
                                            Capsule()
                                                .fill(VitalsTheme.activePillBacking(colorScheme))
                                                .glassEffect(.regular.interactive(), in: Capsule())
                                                .glassEffectID("sortOrder", in: sortNamespace)
                                                .shadow(
                                                    color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.07),
                                                    radius: 2,
                                                    y: 1
                                                )
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Sort by \(order.label)")
                        }
                    }
                    .padding(3)
                    .background(
                        colorScheme == .dark ? Color.black.opacity(0.24) : Color.black.opacity(0.05),
                        in: Capsule()
                    )
                    .glassEffect(.clear, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
                    )
                }
            }

            // Process list card
            VStack(spacing: 0) {
                // Sticky column header
                HStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Text("Name")
                        Text(VitalsFormatters.integerCount(queryResult.totalSystemCount))
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(VitalsTheme.trackFill(colorScheme), in: Capsule())
                            .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    sortColumnHeader(title: "CPU %", order: .cpu, width: 58)
                    sortColumnHeader(title: "Memory", order: .memory, width: 66)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)

                Divider().opacity(0.45)

                if processes.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 18))
                            .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                        Text(hasQuery ? "No matching processes" : "Collecting processes…")
                            .font(.system(size: 12))
                            .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 36)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(processes) { proc in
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
                                        .frame(width: 58, alignment: .trailing)

                                    Text(VitalsFormatters.processMemory(proc.memoryBytes))
                                        .font(.system(size: 12, weight: .regular))
                                        .monospacedDigit()
                                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                                        .frame(width: 66, alignment: .trailing)
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(hoveredID == proc.id ? VitalsTheme.trackFill(colorScheme) : Color.clear)
                                )
                                .onHover { hovering in
                                    hoveredID = hovering ? proc.id : (hoveredID == proc.id ? nil : hoveredID)
                                }
                                .help("PID \(proc.pid) · \(proc.name)")
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                    }
                }

                Divider().opacity(0.45)

                // Footer count
                HStack {
                    Text(footerCountText(queryResult: queryResult, hasQuery: hasQuery))
                    Spacer()
                    Text(String(format: "%.1f ms", store.snapshot.collectionDurationMs))
                        .monospacedDigit()
                }
                .font(.system(size: 10.5))
                .foregroundStyle(VitalsTheme.tertiaryText(colorScheme))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
            }
            .frame(height: listHeight)
            .vitalsCard(cornerRadius: 16, horizontalPadding: 0, verticalPadding: 0)
        }
    }

    private func footerCountText(queryResult: ProcessQueryResult, hasQuery: Bool) -> String {
        let visibleStr = VitalsFormatters.integerCount(queryResult.visible.count)
        let matchedStr = VitalsFormatters.integerCount(queryResult.totalMatchedCount)
        let totalStr = VitalsFormatters.integerCount(queryResult.totalSystemCount)

        if !hasQuery {
            return "Showing top \(visibleStr) of \(totalStr) processes"
        }
        if queryResult.totalMatchedCount > queryResult.visible.count {
            return "Showing \(visibleStr) of \(matchedStr) matching"
        }
        return "\(matchedStr) matching \(queryResult.totalMatchedCount == 1 ? "process" : "processes")"
    }

    private func sortColumnHeader(title: String, order: ProcessSortOrder, width: CGFloat) -> some View {
        let active = store.processSortOrder == order
        return Button {
            if reduceMotion {
                store.processSortOrder = order
            } else {
                withAnimation(.snappy(duration: 0.2)) {
                    store.processSortOrder = order
                }
            }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                    .foregroundStyle(active ? VitalsTheme.primaryText(colorScheme) : VitalsTheme.tertiaryText(colorScheme))
                if active {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(VitalsTheme.metricBlue(colorScheme))
                }
            }
            .frame(width: width, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(title)")
    }

    private func cpuColor(_ value: Double) -> Color {
        if value >= 150 { return VitalsTheme.metricCritical(colorScheme) }
        if value >= 80 { return VitalsTheme.metricAmber(colorScheme) }
        return VitalsTheme.primaryText(colorScheme)
    }
}
