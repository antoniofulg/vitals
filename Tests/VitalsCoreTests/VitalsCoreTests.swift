import Darwin
import Foundation
import Testing
@testable import VitalsCore
@testable import VitalsUI

// MARK: - Test Doubles

private actor MockMetricsProvider: SystemMetricsProvider {
    nonisolated let providerID = "mock-provider"
    private(set) var collectCalls: [CollectionOptions] = []
    private(set) var resetCount = 0
    private var snapshotBuilder: @Sendable (Int, CollectionOptions) -> SystemSnapshot
    private var gateContinuation: CheckedContinuation<Void, Never>?
    private var shouldGateFirstCall = false

    init(
        gateFirstCall: Bool = false,
        snapshotBuilder: @escaping @Sendable (Int, CollectionOptions) -> SystemSnapshot = { callIdx, _ in
            SystemSnapshot(
                timestamp: .now,
                collectionDurationMs: 1.0,
                cpu: CPUSnapshot(
                    chipName: "Mock Silicon",
                    logicalCoreCount: 8,
                    totalPercent: Double(min(100, callIdx * 10)),
                    userPercent: Double(min(100, callIdx * 7)),
                    systemPercent: Double(min(100, callIdx * 3)),
                    coreUsages: Array(repeating: 15, count: 8),
                    loadAverage1m: 1.0,
                    loadAverage5m: 1.0,
                    loadAverage15m: 1.0,
                    uptimeSeconds: 3600
                ),
                memory: .placeholder,
                storage: .placeholder,
                processes: .empty,
                appFootprint: .zero
            )
        }
    ) {
        self.shouldGateFirstCall = gateFirstCall
        self.snapshotBuilder = snapshotBuilder
    }

    func collectSnapshot(options: CollectionOptions) async -> SystemSnapshot {
        collectCalls.append(options)
        let idx = collectCalls.count
        if idx == 1 && shouldGateFirstCall {
            await withCheckedContinuation { cont in
                self.gateContinuation = cont
            }
        }
        return snapshotBuilder(idx, options)
    }

    func resetVolatileBaselines() async {
        resetCount += 1
    }

    func releaseGate() {
        gateContinuation?.resume()
        gateContinuation = nil
    }

    func callCount() -> Int {
        collectCalls.count
    }

    func callsSnapshot() -> [CollectionOptions] {
        collectCalls
    }
}

@Suite("VitalsCore & VitalsUI Unit, Stability & Live Sanity Tests", .serialized)
struct VitalsCoreTests {

    // MARK: - CPU Delta Math & Wraparound

    @Test("CPU delta computes accurate total, user, system, and per-core percentages")
    func cpuDeltaMath() {
        let prev = [
            CoreTicks(user: 100, system: 50, idle: 850, nice: 0),
            CoreTicks(user: 200, system: 100, idle: 700, nice: 0)
        ]
        let curr = [
            CoreTicks(user: 150, system: 75, idle: 875, nice: 0),
            CoreTicks(user: 210, system: 115, idle: 775, nice: 0)
        ]

        let result = MetricsMath.computeCPUDelta(previous: prev, current: curr)
        #expect(abs(result.userPercent - 30.0) < 0.001)
        #expect(abs(result.systemPercent - 20.0) < 0.001)
        #expect(abs(result.totalPercent - 50.0) < 0.001)
        #expect(result.coreUsages.count == 2)
        #expect(abs(result.coreUsages[0] - 75.0) < 0.001)
        #expect(abs(result.coreUsages[1] - 25.0) < 0.001)
    }

    @Test("CPU delta handles 32-bit Mach tick counter wraparound cleanly")
    func cpuDeltaWraparound() {
        let prev = [CoreTicks(user: UInt32.max - 9, system: UInt32.max - 4, idle: UInt32.max - 84, nice: 0)]
        // +10 user, +5 system, +85 idle => total 100 ticks => 15% total (10% user, 5% system)
        let curr = [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)]
        let result = MetricsMath.computeCPUDelta(previous: prev, current: curr)
        #expect(abs(result.userPercent - 10.0) < 0.001)
        #expect(abs(result.systemPercent - 5.0) < 0.001)
        #expect(abs(result.totalPercent - 15.0) < 0.001)
    }

    @Test("CPU delta handles zero elapsed ticks safely without NaN")
    func cpuDeltaZeroTicks() {
        let ticks = [CoreTicks(user: 10, system: 20, idle: 30, nice: 0)]
        let result = MetricsMath.computeCPUDelta(previous: ticks, current: ticks)
        #expect(result.totalPercent == 0)
        #expect(result.userPercent == 0)
        #expect(result.systemPercent == 0)
        #expect(result.coreUsages == [0])
    }

    // MARK: - Per-Device Disk I/O Math

    @Test("Per-device IOKit disk I/O ignores newly mounted devices without spiking")
    func diskIOPerDeviceNoSpike() {
        let prev: [UInt64: BlockDeviceIOCounters] = [
            100: BlockDeviceIOCounters(readBytes: 1_000_000, writeBytes: 2_000_000)
        ]
        // Existing drive +500 KB read, +250 KB write; new external drive 200 appears with 99 GB lifetime counter
        let curr: [UInt64: BlockDeviceIOCounters] = [
            100: BlockDeviceIOCounters(readBytes: 1_500_000, writeBytes: 2_250_000),
            200: BlockDeviceIOCounters(readBytes: 99_000_000_000, writeBytes: 50_000_000_000)
        ]

        let rates = MetricsMath.computeDiskIORates(previous: prev, current: curr, elapsedSeconds: 1.0)
        #expect(rates != nil)
        #expect(abs((rates?.readBytesPerSec ?? 0) - 500_000) < 1.0)
        #expect(abs((rates?.writeBytesPerSec ?? 0) - 250_000) < 1.0)
    }

    // MARK: - Strict Weak Ordering Process Comparator

    @Test("Process CPU comparator satisfies strict weak ordering with no cycles")
    func processComparatorStrictWeakOrdering() {
        // Exact triple that caused a cycle with epsilon 0.05
        let a = ProcessMetric(pid: 1, startTimeAbstime: 1, name: "A", cpuPercent: 0.00, memoryBytes: 300_000_000)
        let b = ProcessMetric(pid: 2, startTimeAbstime: 2, name: "B", cpuPercent: 0.04, memoryBytes: 200_000_000)
        let c = ProcessMetric(pid: 3, startTimeAbstime: 3, name: "C", cpuPercent: 0.08, memoryBytes: 100_000_000)

        let items = [a, b, c]
        for order in ProcessSortOrder.allCases {
            // Verify irreflexivity, asymmetry, and transitivity across all triples
            for x in items {
                #expect(!MetricsMath.processShouldComeBefore(x, x, order: order))
                for y in items {
                    let xy = MetricsMath.processShouldComeBefore(x, y, order: order)
                    let yx = MetricsMath.processShouldComeBefore(y, x, order: order)
                    #expect(!(xy && yx))
                    for z in items {
                        if xy && MetricsMath.processShouldComeBefore(y, z, order: order) {
                            #expect(MetricsMath.processShouldComeBefore(x, z, order: order))
                        }
                    }
                }
            }
        }

        // With 0.1% quantization: C = 0.1% (1 tenth), A & B = 0.0% (0 tenths) => C comes before A, A before B
        let sortedCPU = MetricsMath.sortProcesses(items, by: .cpu)
        #expect(sortedCPU.map(\.name) == ["C", "A", "B"])
    }

    // MARK: - Memory Breakdown Math

    @Test("Memory breakdown matches Activity Monitor formulas")
    func memoryBreakdownMath() {
        let pageSize: UInt64 = 16_384
        let gib: UInt64 = 1_024 * 1_024 * 1_024
        let total = 48 * gib

        let pagesPerGiB = gib / pageSize
        let raw = RawVMCounts(
            pageSize: pageSize,
            totalPhysicalBytes: total,
            internalPages: 16 * pagesPerGiB,
            purgeablePages: 2 * pagesPerGiB,
            wiredPages: 8 * pagesPerGiB,
            compressorPages: 10 * pagesPerGiB,
            externalPages: 6 * pagesPerGiB,
            swapUsedBytes: 2 * gib,
            swapTotalBytes: 4 * gib,
            pressureLevelRaw: 2
        )

        let snap = MetricsMath.computeMemoryBreakdown(from: raw)
        #expect(snap.appBytes == 14 * gib)
        #expect(snap.wiredBytes == 8 * gib)
        #expect(snap.compressedBytes == 10 * gib)
        #expect(snap.cachedBytes == 8 * gib)
        #expect(snap.usedBytes == 32 * gib)
        #expect(snap.pressure == .elevated)
        #expect(abs(snap.usedPercent - (32.0 / 48.0 * 100.0)) < 0.01)
    }

    // MARK: - Storage & Process Math

    @Test("Storage breakdown calculates used, free, and purgeable accurately")
    func storageBreakdownMath() {
        let gb: UInt64 = 1_000_000_000
        let snap = MetricsMath.computeVolumeBreakdown(
            name: "Macintosh HD",
            mountPath: "/",
            totalBytes: 1_000 * gb,
            availableStrictBytes: 450 * gb,
            availableImportantBytes: 500 * gb
        )
        #expect(snap.totalBytes == 1_000 * gb)
        #expect(snap.freeBytes == 500 * gb)
        #expect(snap.purgeableBytes == 50 * gb)
        #expect(snap.usedBytes == 500 * gb)
        #expect(abs(snap.usedPercent - 50.0) < 0.001)
    }

    @Test("Process CPU percent supports multi-core values above 100%")
    func processCPUMath() {
        let pct = MetricsMath.computeProcessCPUPercent(
            previousCPUNanos: 1_000_000_000,
            currentCPUNanos: 2_500_000_000,
            elapsedWallNanos: 1_000_000_000
        )
        #expect(abs(pct - 150.0) < 0.001)
    }

    @Test("Health level evaluator honors DESIGN.md thresholds")
    func healthThresholds() {
        #expect(MetricsMath.evaluateHealthLevel(cpuPercent: 40, memoryPressure: .nominal, diskUsedPercent: 50) == .normal)
        #expect(MetricsMath.evaluateHealthLevel(cpuPercent: 78, memoryPressure: .nominal, diskUsedPercent: 50) == .elevated)
        #expect(MetricsMath.evaluateHealthLevel(cpuPercent: 20, memoryPressure: .elevated, diskUsedPercent: 50) == .elevated)
        #expect(MetricsMath.evaluateHealthLevel(cpuPercent: 20, memoryPressure: .nominal, diskUsedPercent: 88) == .elevated)
        #expect(MetricsMath.evaluateHealthLevel(cpuPercent: 92, memoryPressure: .nominal, diskUsedPercent: 50) == .critical)
        #expect(MetricsMath.evaluateHealthLevel(cpuPercent: 10, memoryPressure: .critical, diskUsedPercent: 50) == .critical)
        #expect(MetricsMath.evaluateHealthLevel(cpuPercent: 10, memoryPressure: .nominal, diskUsedPercent: 96) == .critical)
    }

    // MARK: - History Buffer

    @Test("HistoryBuffer caps at capacity and drops oldest entries")
    func historyBufferRing() {
        var buf = HistoryBuffer<Int>(capacity: 3)
        buf.append(1)
        buf.append(2)
        buf.append(3)
        buf.append(4)
        #expect(buf.elements == [2, 3, 4])
        #expect(buf.count == 3)
    }

    // MARK: - Formatters

    @Test("Formatters produce crisp, predictable strings")
    func formattersSuite() {
        let gib: UInt64 = 1_024 * 1_024 * 1_024
        #expect(VitalsFormatters.memoryBytes(0) == "0 B")
        #expect(VitalsFormatters.memoryBytes(14_400_000_000).hasSuffix("GB"))
        #expect(VitalsFormatters.memoryTotalLabel(48 * gib) == "of 48 GB")

        #expect(VitalsFormatters.storageBytes(461_000_000_000) == "461 GB")
        #expect(VitalsFormatters.menuBarStorageFree(461_000_000_000) == "461G")
        #expect(VitalsFormatters.storageUsedOfTotal(usedBytes: 465_000_000_000, totalBytes: 995_000_000_000) == "465 of 995 GB used")

        #expect(VitalsFormatters.throughput(0) == "0 B/s")
        #expect(VitalsFormatters.throughput(207_000) == "207 KB/s")
        #expect(VitalsFormatters.throughput(75_800_000) == "75.8 MB/s")
        #expect(VitalsFormatters.throughput(146_000_000) == "146 MB/s")

        #expect(VitalsFormatters.wholePercent(92.4) == "92%")
        #expect(VitalsFormatters.integerCount(1211) == "1,211")
        #expect(VitalsFormatters.integerCount(42) == "42")

        let b1 = VitalsFormatters.cpuWholeBreakdown(total: 33.4, user: 29.8, system: 3.6)
        #expect(b1.total == 33)
        #expect(b1.user + b1.system == b1.total)

        let b2 = VitalsFormatters.cpuWholeBreakdown(total: 92.0, user: 57.0, system: 35.0)
        #expect(b2.total == 92 && b2.user == 57 && b2.system == 35)

        #expect(VitalsFormatters.uptime(38 * 3600) == "Up 1 d 14 h")
        #expect(VitalsFormatters.uptime(4 * 3600 + 12 * 60) == "Up 4 h 12 m")
        #expect(VitalsFormatters.uptime(18 * 60) == "Up 18 m")
        #expect(VitalsFormatters.loadAverage(2.14, 1.89, 1.72) == "Load 2.14 · 1.89 · 1.72")
    }

    // MARK: - Mach Port Reference Leak Regression

    @Test("DarwinMetricsProvider leaks zero Mach host send-right references across 150 collections")
    func zeroMachHostPortLeak() async {
        let hostPort = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, hostPort) }

        var refsBefore: mach_port_urefs_t = 0
        #expect(mach_port_get_refs(mach_task_self_, hostPort, MACH_PORT_RIGHT_SEND, &refsBefore) == KERN_SUCCESS)

        var refsWhileAlive: mach_port_urefs_t = 0
        var refsAfter150Calls: mach_port_urefs_t = 0
        do {
            let provider = DarwinMetricsProvider()
            _ = await provider.collectSnapshot(options: .menuBarMinimal)
            #expect(mach_port_get_refs(mach_task_self_, hostPort, MACH_PORT_RIGHT_SEND, &refsWhileAlive) == KERN_SUCCESS)

            for _ in 0..<150 {
                _ = await provider.collectSnapshot(options: .menuBarMinimal)
            }
            #expect(mach_port_get_refs(mach_task_self_, hostPort, MACH_PORT_RIGHT_SEND, &refsAfter150Calls) == KERN_SUCCESS)
        }

        // Zero growth across 150 collections while alive
        #expect(refsAfter150Calls == refsWhileAlive)

        var refsAfterDeinit: mach_port_urefs_t = 0
        #expect(mach_port_get_refs(mach_task_self_, hostPort, MACH_PORT_RIGHT_SEND, &refsAfterDeinit) == KERN_SUCCESS)
        #expect(refsAfterDeinit == refsBefore)
    }

    // MARK: - MetricsStore Scheduler, Retain Cycle & Full Process Search Regressions

    @Test("MetricsStore deallocates cleanly with zero polling retain cycle")
    @MainActor
    func metricsStoreZeroRetainCycle() async throws {
        let suiteName = "com.vitals.test.retain.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        weak var weakStore: MetricsStore?
        do {
            let settings = SettingsStore(defaults: defaults)
            let store = MetricsStore(
                provider: MockMetricsProvider(),
                settings: settings,
                observeSystemWake: false
            )
            weakStore = store
            store.start()
            try await Task.sleep(for: .milliseconds(50))
        }

        // Give Swift concurrency a brief moment to unwind any suspended Task frame
        for _ in 0..<20 where weakStore != nil {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(weakStore == nil)
    }

    @Test("Opening popover during gated 100s background poll triggers immediate foreground refresh")
    @MainActor
    func metricsStorePendingRefreshNotLost() async throws {
        let suiteName = "com.vitals.test.refresh.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        settings.refreshInterval = .hundredSeconds
        let provider = MockMetricsProvider(gateFirstCall: true)
        let store = MetricsStore(provider: provider, settings: settings, observeSystemWake: false)
        defer { store.stop() }

        store.start()
        // Wait until first (gated) background poll is in flight
        for _ in 0..<40 {
            if await provider.callCount() >= 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await provider.callCount() == 1)

        // Open popover WHILE background poll is in flight (previously lost refresh & slept 100s!)
        store.isPopoverOpen = true
        await provider.releaseGate()

        // Should run foreground open-prime (includeProcesses == true) within ~1s, NOT sleep 100s
        var sawForegroundProcessPoll = false
        for _ in 0..<60 {
            let calls = await provider.callsSnapshot()
            if calls.contains(where: { $0.includeProcesses }) {
                sawForegroundProcessPoll = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(sawForegroundProcessPoll)
    }

    @Test("Stopping MetricsStore during startup prevents stale history publication")
    @MainActor
    func metricsStoreStopPreventsStalePublish() async throws {
        let suiteName = "com.vitals.test.stop.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        let provider = MockMetricsProvider(gateFirstCall: true)
        let store = MetricsStore(provider: provider, settings: settings, observeSystemWake: false)

        store.start()
        for _ in 0..<40 {
            if await provider.callCount() >= 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        store.stop()
        await provider.releaseGate()
        try await Task.sleep(for: .milliseconds(450))

        #expect(store.cpuHistory.isEmpty)
        #expect(!store.hasInitialSample)
        #expect(await provider.callCount() == 1)
    }

    @Test("Wake with popover closed runs two-step prime and publishes real CPU instead of zero")
    @MainActor
    func wakeWithClosedPopoverRunsTwoStepPrime() async throws {
        let suiteName = "com.vitals.test.wake.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        settings.refreshInterval = .hundredSeconds
        let provider = MockMetricsProvider { callIdx, _ in
            // Simulate real Darwin behavior: 1st sample after reset returns 0% CPU, 2nd returns real 42% CPU
            let pct = (callIdx % 2 == 1) ? 0.0 : 42.0
            return SystemSnapshot(
                timestamp: .now,
                collectionDurationMs: 1.0,
                cpu: CPUSnapshot(
                    chipName: "Mock Silicon",
                    logicalCoreCount: 8,
                    totalPercent: pct,
                    userPercent: pct,
                    systemPercent: 0,
                    coreUsages: Array(repeating: pct, count: 8),
                    loadAverage1m: 1,
                    loadAverage5m: 1,
                    loadAverage15m: 1,
                    uptimeSeconds: 3600
                ),
                memory: .placeholder,
                storage: .placeholder,
                processes: .empty,
                appFootprint: .zero
            )
        }
        let store = MetricsStore(provider: provider, settings: settings, observeSystemWake: false)
        defer { store.stop() }

        store.start()
        // Wait for startup prime (2 calls)
        for _ in 0..<50 {
            if store.hasInitialSample { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.hasInitialSample)
        let historyBeforeWake = store.cpuHistory.count

        // Simulate wake while popover stays closed at 100s interval
        store.handleSystemWake()

        for _ in 0..<60 {
            if store.cpuHistory.count > historyBeforeWake { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(await provider.resetCount == 1)
        #expect(store.cpuHistory.count == historyBeforeWake + 1)
        #expect(store.snapshot.cpu.totalPercent == 42.0)
    }

    @Test("Pause and resume during gated prime invalidates old generation and resets baseline before publishing")
    @MainActor
    func pauseResumeDuringPrimeResetsBaselineBeforePublish() async throws {
        let suiteName = "com.vitals.test.pauseresume.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        settings.refreshInterval = .hundredSeconds
        let provider = MockMetricsProvider(gateFirstCall: true)
        let store = MetricsStore(provider: provider, settings: settings, observeSystemWake: false)
        defer { store.stop() }

        store.start()
        for _ in 0..<40 {
            if await provider.callCount() >= 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }

        // Pause then immediately resume while call #1 is still gated
        store.isPaused = true
        store.isPaused = false
        await provider.releaseGate()

        for _ in 0..<60 {
            if store.hasInitialSample { break }
            try await Task.sleep(for: .milliseconds(25))
        }

        #expect(await provider.resetCount >= 1)
        // Old startup prime must NOT have published an extra sample — only 1 history entry from the resumed prime
        #expect(store.cpuHistory.count == 1)
    }

    @Test("Process search filters all inspectable processes before applying 50-row cap, and Overview stays CPU-ranked")
    @MainActor
    func processSearchBeforeCapAndOverviewRanking() {
        let suiteName = "com.vitals.test.search.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var allProcs: [ProcessMetric] = (1...80).map { i in
            ProcessMetric(
                pid: Int32(i),
                startTimeAbstime: UInt64(i),
                name: "worker-\(i)",
                cpuPercent: Double(100 - i),
                memoryBytes: UInt64(i) * 10_000_000
            )
        }
        // Rank #81 by CPU, well outside top 50, but should still be found by search!
        allProcs.append(
            ProcessMetric(
                pid: 9999,
                startTimeAbstime: 9999,
                name: "postgres-hidden-daemon",
                cpuPercent: 0.1,
                memoryBytes: 900_000_000
            )
        )

        let snap = SystemSnapshot(
            timestamp: .now,
            collectionDurationMs: 2.0,
            cpu: .placeholder,
            memory: .placeholder,
            storage: .placeholder,
            processes: ProcessSnapshot(totalCount: 120, topProcesses: allProcs),
            appFootprint: .zero
        )

        let store = MetricsStore(
            provider: MockMetricsProvider(),
            settings: SettingsStore(defaults: defaults),
            observeSystemWake: false
        )
        store.loadPreviewState(snapshot: snap, history: [])

        // Empty query shows top 50 of 81 inspectable
        let unfiltered = store.processQueryResult
        #expect(unfiltered.visible.count == 50)
        #expect(unfiltered.totalMatchedCount == 81)

        // Searching finds row #81 that was outside top 50
        store.processSearchQuery = "postgres-hidden"
        let filtered = store.processQueryResult
        #expect(filtered.visible.count == 1)
        #expect(filtered.visible.first?.pid == 9999)

        // Switching Processes sort to memory must NOT change Overview's top-5 CPU ranking
        store.processSearchQuery = ""
        store.processSortOrder = .memory
        #expect(store.processQueryResult.visible.first?.pid == 9999) // highest memory
        #expect(store.overviewTopProcesses.first?.pid == 1)          // highest CPU
    }

    // MARK: - Live Native Telemetry Sanity Check

    @Test("DarwinMetricsProvider returns valid live macOS telemetry")
    func liveDarwinMetricsSanity() async throws {
        let provider = DarwinMetricsProvider()
        let options = CollectionOptions(
            includeProcesses: true,
            includeDiskIO: true,
            includeStorageVolumes: true,
            maxProcesses: 0,
            processSortOrder: .cpu
        )

        _ = await provider.collectSnapshot(options: options)
        try await Task.sleep(for: .milliseconds(200))
        let snap = await provider.collectSnapshot(options: options)

        #expect(provider.providerID == "swift-darwin-v1")
        #expect(!snap.cpu.chipName.isEmpty)
        #expect(snap.cpu.logicalCoreCount > 0)
        #expect(snap.cpu.coreUsages.count == snap.cpu.logicalCoreCount)
        #expect(snap.cpu.totalPercent >= 0 && snap.cpu.totalPercent <= 100)
        #expect(snap.cpu.uptimeSeconds > 0)

        #expect(snap.memory.totalBytes > 0)
        #expect(snap.memory.usedBytes > 0)
        #expect(snap.memory.usedBytes <= snap.memory.totalBytes)
        #expect(snap.memory.wiredBytes > 0)

        #expect(snap.storage.primaryVolume.totalBytes > 0)
        #expect(snap.storage.primaryVolume.freeBytes <= snap.storage.primaryVolume.totalBytes)

        #expect(snap.processes.totalCount > 10)
        #expect(snap.processes.topProcesses.count > 10)
        #expect(snap.appFootprint.selfResidentBytes > 0)
    }
}
