import AppKit
import Foundation
import Observation
import VitalsCore

public enum PopoverTab: String, CaseIterable, Sendable, Identifiable {
    case overview
    case processes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overview: return "Overview"
        case .processes: return "Processes"
        }
    }
}

/// Small Equatable presentation snapshot for the macOS menu bar item.
/// Mutating `MetricsStore.menuBarPresentation` only when this struct actually changes
/// prevents SwiftUI from invalidating `MenuBarLabelView` on ticks where visible text & tint are unchanged.
public struct MenuBarPresentation: Sendable, Equatable {
    public enum MetricKind: String, Sendable, Equatable {
        case cpu
        case memory
        case storage
    }

    public struct Segment: Sendable, Equatable {
        public let kind: MetricKind
        public let progress: Double
        public let valueText: String
        public let health: HealthLevel

        public init(kind: MetricKind, progress: Double, valueText: String, health: HealthLevel) {
            self.kind = kind
            self.progress = progress
            self.valueText = valueText
            self.health = health
        }
    }

    public let style: MenuBarStyle
    public let colorCoded: Bool
    public let isPaused: Bool
    public let overallHealth: HealthLevel
    public let segments: [Segment]
    public let accessibilitySummary: String

    public init(
        style: MenuBarStyle,
        colorCoded: Bool = true,
        isPaused: Bool,
        overallHealth: HealthLevel,
        segments: [Segment],
        accessibilitySummary: String
    ) {
        self.style = style
        self.colorCoded = colorCoded
        self.isPaused = isPaused
        self.overallHealth = overallHealth
        self.segments = segments
        self.accessibilitySummary = accessibilitySummary
    }

    public static let placeholder = MenuBarPresentation(
        style: .rings,
        colorCoded: true,
        isPaused: false,
        overallHealth: .normal,
        segments: [],
        accessibilitySummary: "Vitals System Monitor"
    )
}

public struct ProcessQueryResult: Sendable, Equatable {
    public let visible: [ProcessMetric]
    public let totalMatchedCount: Int
    public let totalSystemCount: Int

    public init(visible: [ProcessMetric], totalMatchedCount: Int, totalSystemCount: Int) {
        self.visible = visible
        self.totalMatchedCount = totalMatchedCount
        self.totalSystemCount = totalSystemCount
    }
}

/// Thread-safe teardown holder so `MetricsStore.deinit` can cancel tasks and remove observers
/// cleanly under Swift 6 strict concurrency without retaining `MetricsStore`.
private final class StoreCancellationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var pollingTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    func setPollingTask(_ task: Task<Void, Never>?) {
        lock.lock()
        let previous = pollingTask
        pollingTask = task
        lock.unlock()
        previous?.cancel()
    }

    func setSleepTask(_ task: Task<Void, Never>?) {
        lock.lock()
        let previous = sleepTask
        sleepTask = task
        lock.unlock()
        previous?.cancel()
    }

    func clearSleepTaskIfMatching(_ task: Task<Void, Never>) {
        lock.lock()
        if sleepTask == task {
            sleepTask = nil
        }
        lock.unlock()
    }

    func cancelSleep() {
        lock.lock()
        let current = sleepTask
        sleepTask = nil
        lock.unlock()
        current?.cancel()
    }

    func setWakeObserver(_ observer: NSObjectProtocol?) {
        lock.lock()
        let previous = wakeObserver
        wakeObserver = observer
        lock.unlock()
        if let previous {
            NSWorkspace.shared.notificationCenter.removeObserver(previous)
        }
    }

    func cancelAll() {
        lock.lock()
        let poll = pollingTask
        let sleep = sleepTask
        pollingTask = nil
        sleepTask = nil
        lock.unlock()
        sleep?.cancel()
        poll?.cancel()
    }

    deinit {
        cancelAll()
        setWakeObserver(nil)
    }
}

@Observable
@MainActor
public final class MetricsStore {
    public static let maxVisibleProcesses = 50

    private let provider: any SystemMetricsProvider
    public let settings: SettingsStore
    private let lifecycleBox = StoreCancellationBox()

    public private(set) var snapshot: SystemSnapshot = .placeholder
    public private(set) var cpuHistory: [CPUSamplePoint] = []
    public private(set) var hasInitialSample: Bool = false
    public private(set) var menuBarPresentation: MenuBarPresentation = .placeholder

    public var isPaused: Bool = false {
        didSet {
            guard oldValue != isPaused else { return }
            generation &+= 1
            if isPaused {
                pendingRefresh = false
                needsTwoStepPrime = false
                lifecycleBox.cancelSleep()
            } else {
                needsBaselineReset = true
                needsTwoStepPrime = true
                requestRefresh(invalidateInFlight: true)
            }
            updateMenuBarPresentation()
        }
    }

    public var isPopoverOpen: Bool = false {
        didSet {
            guard oldValue != isPopoverOpen else { return }
            if isPopoverOpen && !isPaused {
                needsTwoStepPrime = true
                requestRefresh(invalidateInFlight: true)
            }
        }
    }

    public var activeTab: PopoverTab = .overview {
        didSet {
            guard oldValue != activeTab else { return }
            if activeTab == .processes && !isPaused {
                requestRefresh(invalidateInFlight: false)
            }
        }
    }

    public var isShowingSettings: Bool = false {
        didSet {
            if isShowingSettings && !oldValue {
                settings.syncLaunchAtLoginStatus()
            }
        }
    }

    public var processSearchQuery: String = ""
    public var processSortOrder: ProcessSortOrder = .cpu

    private var historyBuffer = HistoryBuffer<CPUSamplePoint>(capacity: 60)
    private var isRunning: Bool = false
    private var generation: UInt64 = 0
    private var pendingRefresh: Bool = false
    private var needsTwoStepPrime: Bool = false
    private var needsBaselineReset: Bool = false

    public var providerID: String { provider.providerID }

    public init(
        provider: any SystemMetricsProvider = DarwinMetricsProvider(),
        settings: SettingsStore = SettingsStore(),
        observeSystemWake: Bool = true
    ) {
        self.provider = provider
        self.settings = settings

        self.settings.onSamplingPreferencesChanged = { [weak self] in
            self?.handleSamplingPreferencesChanged()
        }
        self.settings.onMenuBarDisplayChanged = { [weak self] in
            self?.updateMenuBarPresentation()
        }

        if observeSystemWake {
            let observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleSystemWake()
                }
            }
            lifecycleBox.setWakeObserver(observer)
        }

        updateMenuBarPresentation()
    }

    deinit {
        lifecycleBox.cancelAll()
        lifecycleBox.setWakeObserver(nil)
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        generation &+= 1
        let startGeneration = generation
        let box = lifecycleBox

        // IMPORTANT: Never promote `weak self` to a strong `self` across the infinite loop.
        // Every finite step re-acquires `[weak self]` so `MetricsStore` can deallocate cleanly with zero retain cycle.
        let task = Task { [weak self] in
            await Self.runPollingLoop(storeRef: { [weak self] in self }, box: box, initialGeneration: startGeneration)
        }
        lifecycleBox.setPollingTask(task)
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        generation &+= 1
        pendingRefresh = false
        needsTwoStepPrime = false
        needsBaselineReset = false
        lifecycleBox.cancelAll()
    }

    public func triggerImmediateRefresh() {
        requestRefresh(invalidateInFlight: false)
    }

    public func togglePause() {
        isPaused.toggle()
    }

    public func jumpToProcesses(filter: String? = nil) {
        isShowingSettings = false
        if let filter {
            processSearchQuery = filter
        }
        activeTab = .processes
    }

    public func handleSystemWake() {
        guard isRunning else { return }
        needsBaselineReset = true
        needsTwoStepPrime = true
        if !isPaused {
            requestRefresh(invalidateInFlight: true)
        }
    }

    /// Injects a snapshot & history directly (used by `--render-previews` and previews).
    public func loadPreviewState(
        snapshot: SystemSnapshot,
        history: [CPUSamplePoint],
        tab: PopoverTab = .overview,
        showingSettings: Bool = false
    ) {
        self.snapshot = snapshot
        self.historyBuffer.reset()
        for point in history {
            self.historyBuffer.append(point)
        }
        self.cpuHistory = self.historyBuffer.elements
        self.hasInitialSample = true
        self.activeTab = tab
        self.isShowingSettings = showingSettings
        self.updateMenuBarPresentation()
    }

    /// Explicit Top 5 processes for the Overview card — always ranked by CPU% regardless of Processes tab sort.
    public var overviewTopProcesses: [ProcessMetric] {
        Array(MetricsMath.sortProcesses(snapshot.processes.topProcesses, by: .cpu).prefix(5))
    }

    /// Filters ALL inspectable processes first, sorts strictly, then caps visible rows to `maxVisibleProcesses`.
    public var processQueryResult: ProcessQueryResult {
        let query = processSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = snapshot.processes.topProcesses
        let matched: [ProcessMetric]
        if query.isEmpty {
            matched = all
        } else {
            matched = all.filter {
                $0.name.localizedCaseInsensitiveContains(query) || String($0.pid).contains(query)
            }
        }
        let sorted = MetricsMath.sortProcesses(matched, by: processSortOrder)
        let visible = Array(sorted.prefix(Self.maxVisibleProcesses))
        return ProcessQueryResult(
            visible: visible,
            totalMatchedCount: matched.count,
            totalSystemCount: snapshot.processes.totalCount
        )
    }

    public var overallHealthLevel: HealthLevel {
        MetricsMath.evaluateHealthLevel(
            cpuPercent: snapshot.cpu.totalPercent,
            memoryPressure: snapshot.memory.pressure,
            diskUsedPercent: snapshot.storage.primaryVolume.usedPercent
        )
    }

    // MARK: - Private Polling Scheduler

    private func handleSamplingPreferencesChanged() {
        guard isRunning, !isPaused else { return }
        requestRefresh(invalidateInFlight: true)
    }

    private func requestRefresh(invalidateInFlight: Bool) {
        if invalidateInFlight {
            generation &+= 1
        }
        pendingRefresh = true
        lifecycleBox.cancelSleep()
    }

    private static func runPollingLoop(
        storeRef: @escaping @MainActor () -> MetricsStore?,
        box: StoreCancellationBox,
        initialGeneration: UInt64
    ) async {
        // Initial two-step prime so CPU % is populated right away
        if await performStartupPrime(storeRef: storeRef, box: box, expectedGeneration: initialGeneration) == false {
            return
        }

        while !Task.isCancelled {
            guard var step = nextLoopStep(storeRef: storeRef) else {
                return
            }

            while step.shouldResetBaselines {
                await step.provider.resetVolatileBaselines()
                if Task.isCancelled { return }
                // Re-read store state after awaiting baseline reset so a resume/wake during reset is drained cleanly
                guard let refreshed = nextLoopStep(storeRef: storeRef) else {
                    return
                }
                step = refreshed
            }

            if step.isPaused {
                await interruptibleSleep(seconds: 60, box: box)
                continue
            }

            if step.hasPendingRefresh {
                if step.needsTwoStepPrime {
                    await performTwoStepPrime(
                        storeRef: storeRef,
                        box: box,
                        provider: step.provider,
                        expectedGeneration: step.generation
                    )
                } else {
                    await collectAndPublish(
                        storeRef: storeRef,
                        provider: step.provider,
                        recordHistory: true,
                        expectedGeneration: step.generation
                    )
                }
                continue
            }

            await interruptibleSleep(seconds: step.intervalSeconds, box: box)
            if Task.isCancelled { return }

            // Re-check state after waking from sleep
            guard var afterSleep = nextLoopStep(storeRef: storeRef) else {
                return
            }
            while afterSleep.shouldResetBaselines {
                await afterSleep.provider.resetVolatileBaselines()
                if Task.isCancelled { return }
                guard let refreshed = nextLoopStep(storeRef: storeRef) else {
                    return
                }
                afterSleep = refreshed
            }
            if afterSleep.isPaused {
                continue
            }

            if afterSleep.needsTwoStepPrime {
                await performTwoStepPrime(
                    storeRef: storeRef,
                    box: box,
                    provider: afterSleep.provider,
                    expectedGeneration: afterSleep.generation
                )
            } else {
                await collectAndPublish(
                    storeRef: storeRef,
                    provider: afterSleep.provider,
                    recordHistory: true,
                    expectedGeneration: afterSleep.generation
                )
            }
        }
    }

    private struct LoopStep {
        let provider: any SystemMetricsProvider
        let generation: UInt64
        let isPaused: Bool
        let intervalSeconds: TimeInterval
        let hasPendingRefresh: Bool
        let needsTwoStepPrime: Bool
        let shouldResetBaselines: Bool
    }

    @MainActor
    private static func nextLoopStep(storeRef: () -> MetricsStore?) -> LoopStep? {
        guard let store = storeRef(), store.isRunning else { return nil }
        let hasPending = store.pendingRefresh
        let needsPrime = store.needsTwoStepPrime
        let shouldReset = store.needsBaselineReset

        // If a baseline reset is pending, consume ONLY `needsBaselineReset` on this pass so
        // `pendingRefresh` and `needsTwoStepPrime` remain preserved for the post-reset re-read!
        if shouldReset {
            store.needsBaselineReset = false
        } else if !store.isPaused {
            if hasPending {
                store.pendingRefresh = false
            }
            if needsPrime {
                store.needsTwoStepPrime = false
            }
        }

        return LoopStep(
            provider: store.provider,
            generation: store.generation,
            isPaused: store.isPaused,
            intervalSeconds: store.effectiveIntervalSeconds(),
            hasPendingRefresh: hasPending,
            needsTwoStepPrime: needsPrime,
            shouldResetBaselines: shouldReset
        )
    }

    private static func performStartupPrime(
        storeRef: @escaping @MainActor () -> MetricsStore?,
        box: StoreCancellationBox,
        expectedGeneration: UInt64
    ) async -> Bool {
        guard let initial = await MainActor.run(body: { () -> (any SystemMetricsProvider, UInt64)? in
            guard let store = storeRef(), store.isRunning, !store.isPaused else { return nil }
            return (store.provider, store.generation)
        }) else {
            return await MainActor.run(body: { storeRef()?.isRunning ?? false })
        }

        guard initial.1 == expectedGeneration else { return true }
        await performTwoStepPrime(
            storeRef: storeRef,
            box: box,
            provider: initial.0,
            expectedGeneration: expectedGeneration,
            delaySeconds: 0.35
        )
        return await MainActor.run(body: { storeRef()?.isRunning ?? false })
    }

    private static func performTwoStepPrime(
        storeRef: @escaping @MainActor () -> MetricsStore?,
        box: StoreCancellationBox,
        provider: any SystemMetricsProvider,
        expectedGeneration: UInt64,
        delaySeconds: TimeInterval = 0.30
    ) async {
        // Step 1: prime baseline counters without recording a 0% spike into history
        let step1Valid = await collectAndPublish(
            storeRef: storeRef,
            provider: provider,
            recordHistory: false,
            expectedGeneration: expectedGeneration
        )
        guard step1Valid, !Task.isCancelled else { return }

        await interruptibleSleep(seconds: delaySeconds, box: box)
        if Task.isCancelled { return }

        // Verify generation is STILL unchanged after sleeping (no pause/resume/wake/option change happened!)
        let stillValid = await MainActor.run(body: { () -> Bool in
            guard let store = storeRef(),
                  store.isRunning,
                  !store.isPaused,
                  store.generation == expectedGeneration else {
                return false
            }
            return true
        })
        guard stillValid else { return }

        // Step 2: publish real CPU%, process CPU%, and Disk Read/Write MB/s immediately
        _ = await collectAndPublish(
            storeRef: storeRef,
            provider: provider,
            recordHistory: true,
            expectedGeneration: expectedGeneration
        )
    }

    @discardableResult
    private static func collectAndPublish(
        storeRef: @escaping @MainActor () -> MetricsStore?,
        provider: any SystemMetricsProvider,
        recordHistory: Bool,
        expectedGeneration: UInt64
    ) async -> Bool {
        guard let options = await MainActor.run(body: { () -> CollectionOptions? in
            guard let store = storeRef(),
                  store.isRunning,
                  !store.isPaused,
                  store.generation == expectedGeneration else {
                return nil
            }
            return store.currentCollectionOptions()
        }) else {
            return false
        }

        let result = await provider.collectSnapshot(options: options)
        if Task.isCancelled { return false }

        return await MainActor.run {
            guard let store = storeRef(),
                  store.isRunning,
                  !store.isPaused,
                  store.generation == expectedGeneration else {
                return false
            }

            store.snapshot = result
            if recordHistory {
                store.historyBuffer.append(
                    CPUSamplePoint(
                        userPercent: result.cpu.userPercent,
                        systemPercent: result.cpu.systemPercent
                    )
                )
                store.cpuHistory = store.historyBuffer.elements
                store.hasInitialSample = true
            }
            store.updateMenuBarPresentation()
            return true
        }
    }

    private static func interruptibleSleep(seconds: TimeInterval, box: StoreCancellationBox) async {
        let clamped = max(0.01, seconds)
        let sleeper = Task<Void, Never> {
            _ = try? await Task.sleep(for: .seconds(clamped))
        }
        box.setSleepTask(sleeper)
        await sleeper.value
        box.clearSleepTaskIfMatching(sleeper)
    }

    private func effectiveIntervalSeconds() -> TimeInterval {
        let selected = settings.refreshInterval.seconds
        if isPopoverOpen {
            return selected
        }
        if settings.adaptiveBackgroundRate {
            return max(selected, 5.0)
        }
        return selected
    }

    private func currentCollectionOptions() -> CollectionOptions {
        if isPopoverOpen {
            return CollectionOptions(
                includeProcesses: true,
                includeDiskIO: settings.showDiskIO,
                includeStorageVolumes: true,
                maxProcesses: 0, // Return all inspectable rows so Processes search covers everything
                processSortOrder: processSortOrder
            )
        } else {
            return CollectionOptions(
                includeProcesses: false,
                includeDiskIO: false,
                includeStorageVolumes: false, // Primary volume still refreshes on 30s monotonic cadence inside sampler
                maxProcesses: 0,
                processSortOrder: .cpu
            )
        }
    }

    private func updateMenuBarPresentation() {
        let health = overallHealthLevel

        var segments: [MenuBarPresentation.Segment] = []
        var spokenParts: [String] = []

        if settings.showCPUInMenuBar {
            let cpu = snapshot.cpu.totalPercent
            let cpuInt = Int(min(100, max(0, cpu)).rounded())
            let cpuHealth: HealthLevel = cpu >= 90 ? .critical : (cpu >= 75 ? .elevated : .normal)
            let val = "\(cpuInt)%"
            segments.append(.init(
                kind: .cpu,
                progress: Double(cpuInt) / 100.0,
                valueText: val,
                health: cpuHealth
            ))
            spokenParts.append("CPU \(val)")
        }

        if settings.showMemoryInMenuBar {
            let memPct = snapshot.memory.usedPercent
            let memInt = Int(min(100, max(0, memPct)).rounded())
            let memHealth: HealthLevel
            switch snapshot.memory.pressure {
            case .critical: memHealth = .critical
            case .elevated: memHealth = .elevated
            case .nominal: memHealth = .normal
            }
            let val = "\(memInt)%"
            segments.append(.init(
                kind: .memory,
                progress: Double(memInt) / 100.0,
                valueText: val,
                health: memHealth
            ))
            spokenParts.append("Memory \(val)")
        }

        if settings.showStorageInMenuBar {
            let vol = snapshot.storage.primaryVolume
            let usedInt = Int(min(100, max(0, vol.usedPercent)).rounded())
            let diskHealth: HealthLevel = vol.usedPercent >= 95 ? .critical : (vol.usedPercent >= 85 ? .elevated : .normal)
            let val = VitalsFormatters.menuBarStorageFree(vol.freeBytes)
            segments.append(.init(
                kind: .storage,
                progress: Double(usedInt) / 100.0,
                valueText: val,
                health: diskHealth
            ))
            spokenParts.append("Storage \(usedInt)% used, \(val) free")
        }

        let summary: String
        if isPaused {
            summary = "Vitals System Monitor, paused"
        } else if spokenParts.isEmpty {
            summary = "Vitals System Monitor, CPU \(VitalsFormatters.wholePercent(snapshot.cpu.totalPercent)), Memory \(VitalsFormatters.wholePercent(snapshot.memory.usedPercent))"
        } else {
            summary = "Vitals System Monitor, \(spokenParts.joined(separator: ", "))"
        }

        let next = MenuBarPresentation(
            style: settings.menuBarStyle,
            colorCoded: settings.colorCodedMenuBar,
            isPaused: isPaused,
            overallHealth: health,
            segments: segments,
            accessibilitySummary: summary
        )
        if next != menuBarPresentation {
            menuBarPresentation = next
        }
    }
}
