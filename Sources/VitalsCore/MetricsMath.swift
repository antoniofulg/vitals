import Foundation

// MARK: - Raw Tick Structures for Pure Unit-Testable Math

public struct CoreTicks: Sendable, Equatable {
    public let user: UInt32
    public let system: UInt32
    public let idle: UInt32
    public let nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

public struct CPUDeltaResult: Sendable, Equatable {
    public let totalPercent: Double
    public let userPercent: Double
    public let systemPercent: Double
    public let coreUsages: [Double]

    public init(totalPercent: Double, userPercent: Double, systemPercent: Double, coreUsages: [Double]) {
        self.totalPercent = totalPercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
        self.coreUsages = coreUsages
    }
}

public struct RawVMCounts: Sendable, Equatable {
    public let pageSize: UInt64
    public let totalPhysicalBytes: UInt64
    public let internalPages: UInt64
    public let purgeablePages: UInt64
    public let wiredPages: UInt64
    public let compressorPages: UInt64
    public let externalPages: UInt64
    public let swapUsedBytes: UInt64
    public let swapTotalBytes: UInt64
    public let pressureLevelRaw: Int32

    public init(
        pageSize: UInt64,
        totalPhysicalBytes: UInt64,
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        externalPages: UInt64,
        swapUsedBytes: UInt64,
        swapTotalBytes: UInt64,
        pressureLevelRaw: Int32
    ) {
        self.pageSize = pageSize
        self.totalPhysicalBytes = totalPhysicalBytes
        self.internalPages = internalPages
        self.purgeablePages = purgeablePages
        self.wiredPages = wiredPages
        self.compressorPages = compressorPages
        self.externalPages = externalPages
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.pressureLevelRaw = pressureLevelRaw
    }
}

public struct BlockDeviceIOCounters: Sendable, Equatable {
    public let readBytes: UInt64
    public let writeBytes: UInt64

    public init(readBytes: UInt64, writeBytes: UInt64) {
        self.readBytes = readBytes
        self.writeBytes = writeBytes
    }
}

// MARK: - Pure Metrics Math

public enum MetricsMath {

    /// Computes total, user, system, and per-core utilization percentages from two consecutive CPU tick snapshots.
    /// Uses 32-bit wrapping subtraction (`&-`) to handle Mach `natural_t` tick counter wraparound across weeks of uptime.
    public static func computeCPUDelta(previous: [CoreTicks], current: [CoreTicks]) -> CPUDeltaResult {
        guard !current.isEmpty, previous.count == current.count else {
            return CPUDeltaResult(
                totalPercent: 0,
                userPercent: 0,
                systemPercent: 0,
                coreUsages: Array(repeating: 0, count: current.count)
            )
        }

        var sumUser: UInt64 = 0
        var sumSystem: UInt64 = 0
        var sumIdle: UInt64 = 0
        var perCore: [Double] = []
        perCore.reserveCapacity(current.count)

        for idx in 0..<current.count {
            let prev = previous[idx]
            let curr = current[idx]

            let dUser = UInt64(curr.user &- prev.user)
            let dNice = UInt64(curr.nice &- prev.nice)
            let dSystem = UInt64(curr.system &- prev.system)
            let dIdle = UInt64(curr.idle &- prev.idle)

            let coreUser = dUser + dNice
            let coreActive = coreUser + dSystem
            let coreTotal = coreActive + dIdle

            sumUser += coreUser
            sumSystem += dSystem
            sumIdle += dIdle

            if coreTotal > 0 {
                perCore.append(min(100, max(0, (Double(coreActive) / Double(coreTotal)) * 100.0)))
            } else {
                perCore.append(0)
            }
        }

        let totalTicks = sumUser + sumSystem + sumIdle
        guard totalTicks > 0 else {
            return CPUDeltaResult(
                totalPercent: 0,
                userPercent: 0,
                systemPercent: 0,
                coreUsages: perCore
            )
        }

        let userPct = min(100, max(0, (Double(sumUser) / Double(totalTicks)) * 100.0))
        let sysPct = min(100, max(0, (Double(sumSystem) / Double(totalTicks)) * 100.0))
        let totalPct = min(100, max(0, userPct + sysPct))

        return CPUDeltaResult(
            totalPercent: totalPct,
            userPercent: userPct,
            systemPercent: sysPct,
            coreUsages: perCore
        )
    }

    /// Computes per-device IOKit disk read/write rates in bytes/sec.
    /// Computing deltas per `IORegistryEntryID` prevents bogus throughput spikes when external drives connect or disconnect.
    public static func computeDiskIORates(
        previous: [UInt64: BlockDeviceIOCounters],
        current: [UInt64: BlockDeviceIOCounters],
        elapsedSeconds: Double
    ) -> (readBytesPerSec: Double, writeBytesPerSec: Double)? {
        guard elapsedSeconds > 0.05, !previous.isEmpty, !current.isEmpty else {
            return nil
        }

        var deltaRead: UInt64 = 0
        var deltaWrite: UInt64 = 0
        var matchedDevices = 0

        for (entryID, curr) in current {
            guard let prev = previous[entryID] else { continue }
            matchedDevices += 1
            if curr.readBytes >= prev.readBytes {
                deltaRead &+= (curr.readBytes - prev.readBytes)
            }
            if curr.writeBytes >= prev.writeBytes {
                deltaWrite &+= (curr.writeBytes - prev.writeBytes)
            }
        }

        guard matchedDevices > 0 else { return nil }
        return (
            readBytesPerSec: Double(deltaRead) / elapsedSeconds,
            writeBytesPerSec: Double(deltaWrite) / elapsedSeconds
        )
    }

    /// Computes Activity Monitor-compatible memory breakdown from Mach VM page counts.
    /// - App Memory = (internal - purgeable) * pageSize
    /// - Wired = wired * pageSize
    /// - Compressed = compressor * pageSize
    /// - Cached Files = (external + purgeable) * pageSize
    /// - Memory Used = App + Wired + Compressed
    public static func computeMemoryBreakdown(from raw: RawVMCounts) -> MemorySnapshot {
        let appPages = raw.internalPages >= raw.purgeablePages ? (raw.internalPages - raw.purgeablePages) : 0
        let appBytes = appPages * raw.pageSize
        let wiredBytes = raw.wiredPages * raw.pageSize
        let compressedBytes = raw.compressorPages * raw.pageSize
        let cachedBytes = (raw.externalPages + raw.purgeablePages) * raw.pageSize
        let usedBytes = min(raw.totalPhysicalBytes, appBytes + wiredBytes + compressedBytes)

        let pressure: MemoryPressure
        switch raw.pressureLevelRaw {
        case 4...:
            pressure = .critical
        case 2..<4:
            pressure = .elevated
        default:
            pressure = .nominal
        }

        return MemorySnapshot(
            totalBytes: raw.totalPhysicalBytes,
            usedBytes: usedBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            cachedBytes: cachedBytes,
            swapUsedBytes: raw.swapUsedBytes,
            swapTotalBytes: raw.swapTotalBytes,
            pressure: pressure
        )
    }

    /// Computes storage capacity breakdown from macOS URLResourceValues capacities.
    /// Matches Finder's "Available" (`availableForImportantUsage`) while exposing APFS purgeable space.
    public static func computeVolumeBreakdown(
        name: String,
        mountPath: String,
        totalBytes: UInt64,
        availableStrictBytes: UInt64,
        availableImportantBytes: UInt64?
    ) -> VolumeSnapshot {
        let clampedStrict = min(totalBytes, availableStrictBytes)
        let effectiveImportant = min(totalBytes, availableImportantBytes ?? clampedStrict)
        let purgeable = effectiveImportant > clampedStrict ? (effectiveImportant - clampedStrict) : 0
        let free = max(effectiveImportant, clampedStrict)
        let used = totalBytes > free ? (totalBytes - free) : 0

        return VolumeSnapshot(
            name: name,
            mountPath: mountPath,
            totalBytes: totalBytes,
            usedBytes: used,
            freeBytes: free,
            purgeableBytes: purgeable
        )
    }

    /// Computes per-process CPU% across a wall-clock interval (can exceed 100% for multi-core processes, matching Activity Monitor).
    public static func computeProcessCPUPercent(
        previousCPUNanos: UInt64,
        currentCPUNanos: UInt64,
        elapsedWallNanos: UInt64
    ) -> Double {
        guard elapsedWallNanos > 0, currentCPUNanos >= previousCPUNanos else { return 0 }
        let deltaCPU = currentCPUNanos - previousCPUNanos
        return (Double(deltaCPU) / Double(elapsedWallNanos)) * 100.0
    }

    /// Strict weak ordering comparator for processes — mathematically transitive & irreflexive.
    /// Quantizes CPU% to tenths (`0.1%`, matching display precision) so ties break cleanly by memory, PID, and start time.
    public static func processShouldComeBefore(
        _ lhs: ProcessMetric,
        _ rhs: ProcessMetric,
        order: ProcessSortOrder
    ) -> Bool {
        let lhsCPUTenths = quantizedCPUTenths(lhs.cpuPercent)
        let rhsCPUTenths = quantizedCPUTenths(rhs.cpuPercent)

        switch order {
        case .cpu:
            if lhsCPUTenths != rhsCPUTenths { return lhsCPUTenths > rhsCPUTenths }
            if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
        case .memory:
            if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
            if lhsCPUTenths != rhsCPUTenths { return lhsCPUTenths > rhsCPUTenths }
        }

        if lhs.pid != rhs.pid { return lhs.pid < rhs.pid }
        return lhs.startTimeAbstime < rhs.startTimeAbstime
    }

    public static func sortProcesses(
        _ processes: [ProcessMetric],
        by order: ProcessSortOrder
    ) -> [ProcessMetric] {
        processes.sorted { processShouldComeBefore($0, $1, order: order) }
    }

    private static func quantizedCPUTenths(_ value: Double) -> Int64 {
        guard value.isFinite, value > 0 else { return 0 }
        let scaled = (value * 10.0).rounded()
        if scaled >= Double(Int64.max) { return Int64.max }
        return Int64(scaled)
    }

    /// Evaluates overall system health level for menu bar tinting rules in DESIGN.md.
    public static func evaluateHealthLevel(
        cpuPercent: Double,
        memoryPressure: MemoryPressure,
        diskUsedPercent: Double
    ) -> HealthLevel {
        if cpuPercent >= 90.0 || memoryPressure == .critical || diskUsedPercent >= 95.0 {
            return .critical
        }
        if cpuPercent >= 75.0 || memoryPressure == .elevated || diskUsedPercent >= 85.0 {
            return .elevated
        }
        return .normal
    }
}

// MARK: - Rolling History Ring Buffer

public struct HistoryBuffer<Element: Sendable>: Sendable {
    public let capacity: Int
    private var storage: [Element] = []

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
        self.storage.reserveCapacity(self.capacity)
    }

    public mutating func append(_ element: Element) {
        if storage.count >= capacity {
            storage.removeFirst(storage.count - capacity + 1)
        }
        storage.append(element)
    }

    public mutating func reset() {
        storage.removeAll(keepingCapacity: true)
    }

    public var elements: [Element] { storage }
    public var count: Int { storage.count }
    public var isEmpty: Bool { storage.isEmpty }
}
