import AppKit
import SwiftUI
import VitalsCore

public struct SettingsTabView: View {
    @Bindable public var store: MetricsStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: MetricsStore) {
        self.store = store
    }

    public var body: some View {
        @Bindable var settings = store.settings

        VStack(spacing: 10) {
            // Card 1: Refresh & Efficiency
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader("Refresh & Efficiency", icon: "timer")

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Sampling Interval")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                        Spacer()
                        Text(settings.refreshInterval.menuLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                            .monospacedDigit()
                    }

                    // 7 presets: 1s, 2s, 5s, 10s, 30s, 60s, 100s
                    HStack(spacing: 4) {
                        ForEach(RefreshInterval.allCases) { interval in
                            let selected = settings.refreshInterval == interval
                            Button {
                                if reduceMotion {
                                    settings.refreshInterval = interval
                                } else {
                                    withAnimation(.snappy(duration: 0.2)) {
                                        settings.refreshInterval = interval
                                    }
                                }
                            } label: {
                                Text(interval.shortLabel)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(selected ? .white : VitalsTheme.secondaryText(colorScheme))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(
                                                selected
                                                    ? VitalsTheme.metricBlue(colorScheme)
                                                    : VitalsTheme.trackFill(colorScheme)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Sample every \(interval.rawValue) seconds")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 5) {
                    toggleRow("Adaptive Background Rate", isOn: $settings.adaptiveBackgroundRate)

                    Text("Uses your selected rate while open; relaxes to every 5 s (or your rate if slower) when closed and pauses process scanning.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Performance Guidance Callout
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(VitalsTheme.metricEmerald(colorScheme))
                        .padding(.top, 1)
                    Text("Native Mach polling uses minimal CPU in the background. Choose 30–100 s for near-zero wakeups on battery.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .vitalsInsetWell(cornerRadius: 10)

                Divider().opacity(0.4)

                toggleRow("Show Disk Read/Write I/O", isOn: $settings.showDiskIO)
            }
            .vitalsCard(cornerRadius: 14, verticalPadding: 12)

            // Card 2: Menu Bar Display
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader("Menu Bar Display", icon: "menubar.rectangle")

                Picker("Menu Bar Style", selection: $settings.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)

                VStack(spacing: 8) {
                    toggleRow("CPU %", isOn: $settings.showCPUInMenuBar)
                    toggleRow("Memory %", isOn: $settings.showMemoryInMenuBar)
                    toggleRow("Storage Free", isOn: $settings.showStorageInMenuBar)
                    Divider().opacity(0.4)
                    toggleRow("Color-Coded Usage", isOn: $settings.colorCodedMenuBar)
                }
            }
            .vitalsCard(cornerRadius: 14, verticalPadding: 12)

            // Card 3: General
            VStack(alignment: .leading, spacing: 10) {
                sectionHeader("General", icon: "slider.horizontal.3")

                VStack(alignment: .leading, spacing: 6) {
                    toggleRow(
                        "Launch at Login",
                        isOn: Binding(
                            get: { settings.launchAtLogin },
                            set: { settings.setLaunchAtLogin($0) }
                        )
                    )

                    if let notice = settings.launchAtLoginNotice {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(notice)
                                .font(.system(size: 10.5))
                                .foregroundStyle(VitalsTheme.metricAmber(colorScheme))
                                .fixedSize(horizontal: false, vertical: true)

                            if settings.launchAtLoginRequiresApproval {
                                Button("Open Login Items Settings") {
                                    settings.openSystemSettingsLoginItems()
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5, weight: .medium))
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                HStack {
                    Text("Appearance")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                    Spacer()
                    Picker("Appearance", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 176)
                }
            }
            .vitalsCard(cornerRadius: 14, verticalPadding: 12)

            // Footer: App Footprint pill & Quit button
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(VitalsTheme.metricEmerald(colorScheme))
                        Text(VitalsFormatters.appFootprint(store.snapshot.appFootprint))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(VitalsTheme.controlCircleBacking(colorScheme), in: Capsule())
                    .glassEffect(.clear, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
                    )

                    Spacer(minLength: 4)

                    Button {
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Text("Quit Vitals")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(VitalsTheme.primaryText(colorScheme))
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(VitalsTheme.controlCircleBacking(colorScheme), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(VitalsTheme.hairlineStroke(colorScheme), lineWidth: 0.5)
                    )
                    .keyboardShortcut("q", modifiers: .command)
                }
            }
        }
        .onAppear {
            settings.syncLaunchAtLoginStatus()
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(VitalsGlassSwitchStyle(colorScheme: colorScheme, reduceMotion: reduceMotion))
    }

    private func sectionHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(VitalsTheme.secondaryText(colorScheme))
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(VitalsTheme.primaryText(colorScheme))
        }
    }
}

private struct VitalsGlassSwitchStyle: ToggleStyle {
    let colorScheme: ColorScheme
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        Button {
            if reduceMotion {
                configuration.isOn.toggle()
            } else {
                withAnimation(.snappy(duration: 0.2)) {
                    configuration.isOn.toggle()
                }
            }
        } label: {
            HStack {
                configuration.label
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(VitalsTheme.primaryText(colorScheme))

                Spacer(minLength: 8)

                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(
                            isOn
                                ? VitalsTheme.metricBlue(colorScheme)
                                : (colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.15))
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isOn
                                    ? Color.white.opacity(0.24)
                                    : (colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)),
                                lineWidth: 0.5
                            )
                        )
                        .frame(width: 34, height: 19)

                    Circle()
                        .fill(Color.white)
                        .shadow(color: Color.black.opacity(0.24), radius: 1.5, y: 0.75)
                        .frame(width: 15, height: 15)
                        .padding(2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(true)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}
