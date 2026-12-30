import AppKit
import SwiftUI
import VitalsCore

/// Renders crisp Retina PNG previews of Vitals views over realistic macOS wallpapers
/// and a simulated macOS menu bar so Liquid Glass refraction & contrast are verifiable.
/// Defaults to clean synthetic fixtures (no private host processes leaked into public screenshots);
/// pass `useLiveTelemetry: true` (`--live`) to capture local machine metrics instead.
@MainActor
public enum PreviewRenderer {

    public static func renderAll(to outputDirectory: String, useLiveTelemetry: Bool = false) async throws {
        let outURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let (latestSnapshot, history): (SystemSnapshot, [CPUSamplePoint])
        if useLiveTelemetry {
            (latestSnapshot, history) = await collectLivePreviewData()
        } else {
            (latestSnapshot, history) = Self.syntheticFixtureData()
        }

        // Render all 4 canonical previews
        try await renderCardScene(
            snapshot: latestSnapshot,
            history: history,
            tab: .overview,
            showingSettings: false,
            scheme: .dark,
            outputURL: outURL.appendingPathComponent("overview-dark.png")
        )

        try await renderCardScene(
            snapshot: latestSnapshot,
            history: history,
            tab: .overview,
            showingSettings: false,
            scheme: .light,
            outputURL: outURL.appendingPathComponent("overview-light.png")
        )

        try await renderCardScene(
            snapshot: latestSnapshot,
            history: history,
            tab: .processes,
            showingSettings: false,
            scheme: .dark,
            outputURL: outURL.appendingPathComponent("processes-dark.png")
        )

        try await renderCardScene(
            snapshot: latestSnapshot,
            history: history,
            tab: .overview,
            showingSettings: true,
            scheme: .dark,
            outputURL: outURL.appendingPathComponent("settings-dark.png")
        )
    }

    private static func collectLivePreviewData() async -> (SystemSnapshot, [CPUSamplePoint]) {
        let provider = DarwinMetricsProvider()
        let sparklineOptions = CollectionOptions(
            includeProcesses: false,
            includeDiskIO: false,
            includeStorageVolumes: false,
            maxProcesses: 0,
            processSortOrder: .cpu
        )
        let fullOptions = CollectionOptions(
            includeProcesses: true,
            includeDiskIO: true,
            includeStorageVolumes: true,
            maxProcesses: 0,
            processSortOrder: .cpu
        )

        _ = await provider.collectSnapshot(options: sparklineOptions)

        var history: [CPUSamplePoint] = []
        for _ in 0..<47 {
            try? await Task.sleep(for: .milliseconds(55))
            let snap = await provider.collectSnapshot(options: sparklineOptions)
            history.append(CPUSamplePoint(userPercent: snap.cpu.userPercent, systemPercent: snap.cpu.systemPercent))
        }

        _ = await provider.collectSnapshot(options: fullOptions)
        try? await Task.sleep(for: .milliseconds(1200))
        let latest = await provider.collectSnapshot(options: fullOptions)
        history.append(CPUSamplePoint(userPercent: latest.cpu.userPercent, systemPercent: latest.cpu.systemPercent))
        return (latest, history)
    }

    /// Clean, realistic synthetic fixtures safe for public repositories and documentation.
    private static func syntheticFixtureData() -> (SystemSnapshot, [CPUSamplePoint]) {
        let gib: UInt64 = 1_024 * 1_024 * 1_024
        let mib: UInt64 = 1_024 * 1_024
        let gb: UInt64 = 1_000_000_000

        let historyPairs: [(Double, Double)] = [
            (22, 8), (25, 9), (28, 10), (31, 11), (26, 9), (24, 8), (29, 12), (38, 14),
            (42, 15), (39, 13), (35, 11), (32, 10), (28, 9), (24, 8), (27, 9), (33, 12),
            (37, 13), (44, 16), (48, 15), (41, 12), (36, 11), (30, 9), (26, 8), (23, 7),
            (21, 7), (25, 9), (32, 11), (36, 12), (34, 11), (29, 9), (27, 8), (31, 10),
            (35, 11), (39, 13), (43, 14), (40, 12), (34, 10), (31, 9), (28, 8), (26, 8),
            (29, 9), (33, 11), (37, 12), (34, 11), (30, 10), (27, 9), (25, 8), (24, 8)
        ]
        let history = historyPairs.map { CPUSamplePoint(userPercent: $0.0, systemPercent: $0.1) }

        let cpu = CPUSnapshot(
            chipName: "Apple M5 Pro",
            logicalCoreCount: 16,
            totalPercent: 32.0,
            userPercent: 24.0,
            systemPercent: 8.0,
            coreUsages: [14, 18, 22, 16, 48, 54, 42, 38, 35, 31, 44, 39, 29, 26, 33, 24],
            loadAverage1m: 4.82,
            loadAverage5m: 4.21,
            loadAverage15m: 3.94,
            uptimeSeconds: 3 * 86_400 + 7 * 3_600 + 20 * 60
        )

        let memory = MemorySnapshot(
            totalBytes: 48 * gib,
            usedBytes: 31 * gib + 420 * mib,
            appBytes: 14 * gib + 640 * mib,
            wiredBytes: 6 * gib + 520 * mib,
            compressedBytes: 10 * gib + 260 * mib,
            cachedBytes: 8 * gib + 410 * mib,
            swapUsedBytes: 1 * gib + 280 * mib,
            swapTotalBytes: 2 * gib,
            pressure: .nominal
        )

        let primaryVol = VolumeSnapshot(
            name: "Macintosh HD",
            mountPath: "/",
            totalBytes: 995 * gb,
            usedBytes: 465 * gb,
            freeBytes: 530 * gb,
            purgeableBytes: 18_400_000_000
        )

        let storage = StorageSnapshot(
            primaryVolume: primaryVol,
            extraVolumes: [],
            readBytesPerSec: 42_600_000,
            writeBytesPerSec: 18_400_000
        )

        let sampleProcesses: [ProcessMetric] = [
            ProcessMetric(pid: 4120, startTimeAbstime: 1001, name: "swift-frontend", cpuPercent: 94.2, memoryBytes: 1_820 * mib),
            ProcessMetric(pid: 1842, startTimeAbstime: 1002, name: "Xcode", cpuPercent: 38.6, memoryBytes: 3_420 * mib),
            ProcessMetric(pid: 3104, startTimeAbstime: 1003, name: "node", cpuPercent: 24.8, memoryBytes: 612 * mib),
            ProcessMetric(pid: 382, startTimeAbstime: 1004, name: "WindowServer", cpuPercent: 16.4, memoryBytes: 748 * mib),
            ProcessMetric(pid: 2610, startTimeAbstime: 1005, name: "Safari", cpuPercent: 11.2, memoryBytes: 1_240 * mib),
            ProcessMetric(pid: 5102, startTimeAbstime: 1006, name: "SourceKitService", cpuPercent: 9.8, memoryBytes: 892 * mib),
            ProcessMetric(pid: 2990, startTimeAbstime: 1007, name: "Docker", cpuPercent: 8.5, memoryBytes: 2_180 * mib),
            ProcessMetric(pid: 890, startTimeAbstime: 1008, name: "Spotlight", cpuPercent: 6.1, memoryBytes: 214 * mib),
            ProcessMetric(pid: 1120, startTimeAbstime: 1009, name: "Terminal", cpuPercent: 4.4, memoryBytes: 118 * mib),
            ProcessMetric(pid: 1405, startTimeAbstime: 1010, name: "Finder", cpuPercent: 3.2, memoryBytes: 196 * mib),
            ProcessMetric(pid: 2048, startTimeAbstime: 1011, name: "Music", cpuPercent: 2.7, memoryBytes: 340 * mib),
            ProcessMetric(pid: 1750, startTimeAbstime: 1012, name: "Mail", cpuPercent: 2.1, memoryBytes: 264 * mib),
            ProcessMetric(pid: 620, startTimeAbstime: 1013, name: "mds_stores", cpuPercent: 1.9, memoryBytes: 312 * mib),
            ProcessMetric(pid: 490, startTimeAbstime: 1014, name: "coreaudiod", cpuPercent: 1.4, memoryBytes: 42 * mib),
            ProcessMetric(pid: 312, startTimeAbstime: 1015, name: "ControlCenter", cpuPercent: 1.1, memoryBytes: 94 * mib)
        ]

        let snapshot = SystemSnapshot(
            timestamp: .now,
            collectionDurationMs: 2.4,
            cpu: cpu,
            memory: memory,
            storage: storage,
            processes: ProcessSnapshot(totalCount: 642, topProcesses: sampleProcesses),
            appFootprint: AppFootprint(selfCPUPercent: 0.2, selfResidentBytes: 24 * mib)
        )
        return (snapshot, history)
    }

    private static func renderCardScene(
        snapshot: SystemSnapshot,
        history: [CPUSamplePoint],
        tab: PopoverTab,
        showingSettings: Bool,
        scheme: ColorScheme,
        outputURL: URL
    ) async throws {
        let suiteName = "com.vitals.preview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        settings.appearance = (scheme == .dark) ? .dark : .light
        settings.refreshInterval = .twoSeconds
        settings.menuBarStyle = .rings
        settings.showCPUInMenuBar = true
        settings.showMemoryInMenuBar = true
        settings.showStorageInMenuBar = true
        settings.colorCodedMenuBar = true
        settings.showDiskIO = true

        let store = MetricsStore(provider: DarwinMetricsProvider(), settings: settings, observeSystemWake: false)
        store.loadPreviewState(
            snapshot: snapshot,
            history: history,
            tab: tab,
            showingSettings: showingSettings
        )

        let stageHeight: CGFloat = showingSettings ? 780 : (tab == .overview ? 790 : 720)
        let scene = PreviewDesktopStage(store: store, scheme: scheme)
            .environment(\.colorScheme, scheme)
        let size = CGSize(width: 448, height: stageHeight)

        let previousAppearance = NSApplication.shared.appearance
        let targetAppearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        NSApplication.shared.appearance = targetAppearance
        defer { NSApplication.shared.appearance = previousAppearance }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }

        window.appearance = targetAppearance
        window.isOpaque = true
        window.backgroundColor = .clear

        let hostingView = NSHostingView(rootView: scene.frame(width: size.width, height: size.height))
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.appearance = targetAppearance
        window.contentView = hostingView

        // Lay out and allow macOS 26 Liquid Glass compositing to settle
        hostingView.layoutSubtreeIfNeeded()
        window.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(250))
        hostingView.layoutSubtreeIfNeeded()

        // Capture Retina @2x bitmap directly from the composited view hierarchy
        let scale: CGFloat = 2.0
        let pixelW = Int(size.width * scale)
        let pixelH = Int(size.height * scale)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "VitalsPreview", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate bitmap rep"])
        }
        rep.size = size
        if let targetAppearance {
            targetAppearance.performAsCurrentDrawingAppearance {
                hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
            }
        } else {
            hostingView.cacheDisplay(in: hostingView.bounds, to: rep)
        }

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "VitalsPreview", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
        }
        try pngData.write(to: outputURL)
    }
}

private struct PreviewDesktopStage: View {
    let store: MetricsStore
    let scheme: ColorScheme

    var body: some View {
        ZStack(alignment: .top) {
            wallpaperBackdrop

            VStack(spacing: 12) {
                // Simulated macOS top menu bar showing Vitals menu bar readout
                HStack(spacing: 10) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                    Text("Finder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                    Spacer()

                    MenuBarLabelView(presentation: store.menuBarPresentation)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill(
                                scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.10)
                            )
                        )

                    Image(systemName: "wifi")
                        .font(.system(size: 11))
                        .foregroundStyle(.primary.opacity(0.8))
                    Text("Tue 9:41")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.85))
                }
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(
                    scheme == .dark ? Color.black.opacity(0.36) : Color.white.opacity(0.45)
                )
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                        .frame(height: 0.5)
                }

                // Floating Liquid Glass popover window container
                PopoverRootView(store: store, trackPopoverLifecycle: false)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(
                                scheme == .dark
                                    ? Color(hex: 0x0C1018, alpha: 0.62)
                                    : Color(hex: 0xF4F7FB, alpha: 0.66)
                            )
                    )
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(VitalsTheme.hairlineStroke(scheme), lineWidth: 0.75)
                    )
                    .shadow(
                        color: Color.black.opacity(scheme == .dark ? 0.55 : 0.18),
                        radius: 26,
                        x: 0,
                        y: 14
                    )

                Spacer(minLength: 0)
            }
        }
        .preferredColorScheme(scheme)
    }

    private var wallpaperBackdrop: some View {
        ZStack {
            if scheme == .dark {
                LinearGradient(
                    colors: [
                        Color(hex: 0x0A1024),
                        Color(hex: 0x132247),
                        Color(hex: 0x1A1838),
                        Color(hex: 0x0C1420)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0x3B82F6, alpha: 0.45), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 200
                    ))
                    .frame(width: 380, height: 380)
                    .offset(x: -110, y: -180)

                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0xF97316, alpha: 0.32), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 180
                    ))
                    .frame(width: 340, height: 340)
                    .offset(x: 130, y: -40)

                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0x10B981, alpha: 0.28), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 200
                    ))
                    .frame(width: 360, height: 360)
                    .offset(x: -80, y: 210)
            } else {
                LinearGradient(
                    colors: [
                        Color(hex: 0xC9E1FF),
                        Color(hex: 0xDCE8FF),
                        Color(hex: 0xEEDDF8),
                        Color(hex: 0xD6ECE7)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0x3B82F6, alpha: 0.32), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 210
                    ))
                    .frame(width: 380, height: 380)
                    .offset(x: -100, y: -160)

                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0xF97316, alpha: 0.22), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 190
                    ))
                    .frame(width: 350, height: 350)
                    .offset(x: 130, y: 40)

                Circle()
                    .fill(RadialGradient(
                        colors: [Color(hex: 0x10B981, alpha: 0.22), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 200
                    ))
                    .frame(width: 360, height: 360)
                    .offset(x: -90, y: 230)
            }
        }
        .ignoresSafeArea()
    }
}
