import SwiftUI
import VitalsCore

public struct TopControlBar: View {
    @Bindable public var store: MetricsStore
    @Namespace private var tabNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: MetricsStore) {
        self.store = store
    }

    public var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if store.isShowingSettings {
                    settingsHeaderLeft
                } else {
                    tabSwitcherPill
                }

                Spacer(minLength: 4)

                utilityCluster
            }
            .frame(height: 36)
        }
    }

    private var settingsHeaderLeft: some View {
        HStack(spacing: 8) {
            Button {
                if reduceMotion {
                    store.isShowingSettings = false
                } else {
                    withAnimation(.snappy(duration: 0.25)) {
                        store.isShowingSettings = false
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Back")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(VitalsTheme.controlCircleBacking(colorScheme), in: Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Capsule())
            .overlay(
                Capsule().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
            )
            .accessibilityLabel("Back to monitor")

            Text("Settings")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(VitalsTheme.primaryText(colorScheme))
        }
    }

    private var tabSwitcherPill: some View {
        HStack(spacing: 2) {
            ForEach(PopoverTab.allCases) { tab in
                let isSelected = store.activeTab == tab
                Button {
                    if reduceMotion {
                        store.activeTab = tab
                    } else {
                        withAnimation(.snappy(duration: 0.28)) {
                            store.activeTab = tab
                        }
                    }
                } label: {
                    Text(tab.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(
                            isSelected
                                ? VitalsTheme.primaryText(colorScheme)
                                : VitalsTheme.secondaryText(colorScheme)
                        )
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .contentShape(Capsule())
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(VitalsTheme.activePillBacking(colorScheme))
                                    .glassEffect(.regular.interactive(), in: Capsule())
                                    .glassEffectID("activeTab", in: tabNamespace)
                                    .shadow(
                                        color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.08),
                                        radius: 3,
                                        y: 1
                                    )
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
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

    private var utilityCluster: some View {
        HStack(spacing: 5) {
            if !store.isShowingSettings {
                Menu {
                    Section("Refresh Interval") {
                        ForEach(RefreshInterval.allCases) { interval in
                            Button {
                                store.settings.refreshInterval = interval
                            } label: {
                                if store.settings.refreshInterval == interval {
                                    Label(interval.menuLabel, systemImage: "checkmark")
                                } else {
                                    Text(interval.menuLabel)
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        store.settings.adaptiveBackgroundRate.toggle()
                    } label: {
                        if store.settings.adaptiveBackgroundRate {
                            Label("Adaptive in background", systemImage: "checkmark")
                        } else {
                            Text("Adaptive in background")
                        }
                    }
                } label: {
                    let textLabel = store.isPaused ? "Paused" : store.settings.refreshInterval.menuLabel
                    Text("\(textLabel) \(Image(systemName: "chevron.down"))")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(
                            store.isPaused
                                ? VitalsTheme.metricAmber(colorScheme)
                                : VitalsTheme.secondaryText(colorScheme)
                        )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(VitalsTheme.controlCircleBacking(colorScheme), in: Capsule())
                .glassEffect(.regular.interactive(), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
                )
                .help("Configure sampling interval")
                .accessibilityLabel("Sampling interval, \(store.isPaused ? "Paused" : store.settings.refreshInterval.menuLabel)")
            }

            // Pause / Resume button
            Button {
                if reduceMotion {
                    store.togglePause()
                } else {
                    withAnimation(.snappy(duration: 0.2)) {
                        store.togglePause()
                    }
                }
            } label: {
                Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(
                        store.isPaused
                            ? VitalsTheme.metricAmber(colorScheme)
                            : VitalsTheme.primaryText(colorScheme)
                    )
                    .frame(width: 28, height: 28)
                    .background(VitalsTheme.controlCircleBacking(colorScheme), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .overlay(
                Circle().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
            )
            .help(store.isPaused ? "Resume monitoring" : "Pause monitoring")
            .accessibilityLabel(store.isPaused ? "Resume monitoring" : "Pause monitoring")

            // Settings toggle button
            Button {
                if reduceMotion {
                    store.isShowingSettings.toggle()
                } else {
                    withAnimation(.snappy(duration: 0.25)) {
                        store.isShowingSettings.toggle()
                    }
                }
            } label: {
                Image(systemName: store.isShowingSettings ? "gearshape.fill" : "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(
                        store.isShowingSettings
                            ? VitalsTheme.metricBlue(colorScheme)
                            : VitalsTheme.primaryText(colorScheme)
                    )
                    .frame(width: 28, height: 28)
                    .background(VitalsTheme.controlCircleBacking(colorScheme), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .overlay(
                Circle().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
            )
            .help("Settings")
            .accessibilityLabel(store.isShowingSettings ? "Close Settings" : "Open Settings")
        }
    }
}
