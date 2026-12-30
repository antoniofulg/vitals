import AppKit
import Foundation
import SwiftUI
import VitalsCore
import VitalsUI

struct VitalsApp: App {
    @State private var store: MetricsStore

    init() {
        let settings = SettingsStore()
        let metricsStore = MetricsStore(
            provider: DarwinMetricsProvider(),
            settings: settings
        )
        metricsStore.start()
        _store = State(initialValue: metricsStore)
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView(store: store)
        } label: {
            MenuBarLabelView(presentation: store.menuBarPresentation)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - CLI & App Entry Point

let args = CommandLine.arguments

if let renderIdx = args.firstIndex(of: "--render-previews") {
    let outputDir = (renderIdx + 1 < args.count && !args[renderIdx + 1].hasPrefix("--"))
        ? args[renderIdx + 1]
        : "preview"
    let useLiveTelemetry = args.contains("--live")
    let semaphore = DispatchSemaphore(value: 0)
    var renderError: Error?

    Task { @MainActor in
        do {
            try await PreviewRenderer.renderAll(to: outputDir, useLiveTelemetry: useLiveTelemetry)
        } catch {
            renderError = error
        }
        semaphore.signal()
    }

    // Pump main RunLoop so @MainActor tasks and AppKit rendering execute
    while semaphore.wait(timeout: .now() + .milliseconds(10)) == .timedOut {
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
    }

    if let renderError {
        fputs("Preview rendering failed: \(renderError.localizedDescription)\n", stderr)
        exit(1)
    }
    print("Rendered \(useLiveTelemetry ? "live" : "synthetic") previews to \(outputDir)")
    exit(0)
}

if args.contains("--dump-metrics") {
    let semaphore = DispatchSemaphore(value: 0)
    Task.detached {
        let provider = DarwinMetricsProvider()
        let options = CollectionOptions(
            includeProcesses: true,
            includeDiskIO: true,
            includeStorageVolumes: true,
            maxProcesses: 0,
            processSortOrder: .cpu
        )
        _ = await provider.collectSnapshot(options: options)
        try? await Task.sleep(for: .milliseconds(500))
        let snap = await provider.collectSnapshot(options: options)

        print("Provider: \(provider.providerID)")
        print(String(format: "Collection Latency: %.2f ms", snap.collectionDurationMs))
        print("CPU: \(snap.cpu.chipName) (\(snap.cpu.logicalCoreCount) cores)")
        print(String(format: "  Total: %.1f%% (User %.1f%%, System %.1f%%)", snap.cpu.totalPercent, snap.cpu.userPercent, snap.cpu.systemPercent))
        print("  Load: \(VitalsFormatters.loadAverage(snap.cpu.loadAverage1m, snap.cpu.loadAverage5m, snap.cpu.loadAverage15m))")
        print("  Uptime: \(VitalsFormatters.uptime(snap.cpu.uptimeSeconds))")
        print("Memory: \(VitalsFormatters.memoryBytes(snap.memory.usedBytes)) / \(VitalsFormatters.memoryBytes(snap.memory.totalBytes)) (\(String(format: "%.1f%%", snap.memory.usedPercent)))")
        print("  App: \(VitalsFormatters.memoryBytes(snap.memory.appBytes)) | Wired: \(VitalsFormatters.memoryBytes(snap.memory.wiredBytes)) | Compressed: \(VitalsFormatters.memoryBytes(snap.memory.compressedBytes)) | Cached: \(VitalsFormatters.memoryBytes(snap.memory.cachedBytes))")
        print("  Swap: \(VitalsFormatters.memoryBytes(snap.memory.swapUsedBytes)) / \(VitalsFormatters.memoryBytes(snap.memory.swapTotalBytes)) | Pressure: \(snap.memory.pressure.rawValue)")
        let v = snap.storage.primaryVolume
        print("Storage (\(v.name)): \(VitalsFormatters.storageBytes(v.usedBytes)) used / \(VitalsFormatters.storageBytes(v.totalBytes)) total | \(VitalsFormatters.storageBytes(v.freeBytes)) free | \(VitalsFormatters.storageBytes(v.purgeableBytes)) purgeable")
        if let r = snap.storage.readBytesPerSec, let w = snap.storage.writeBytesPerSec {
            print("  Disk I/O: read \(VitalsFormatters.throughput(r)), write \(VitalsFormatters.throughput(w))")
        }
        print("Processes: \(snap.processes.totalCount) total (\(snap.processes.topProcesses.count) inspectable)")
        for p in snap.processes.topProcesses.prefix(5) {
            print("  [\(p.pid)] \(p.name): \(VitalsFormatters.processCPU(p.cpuPercent))% CPU, \(VitalsFormatters.processMemory(p.memoryBytes))")
        }
        print("Self Footprint: \(VitalsFormatters.appFootprint(snap.appFootprint))")
        semaphore.signal()
    }
    semaphore.wait()
    exit(0)
}

VitalsApp.main()
