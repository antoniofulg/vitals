import Foundation

// MARK: - Collection Options & Provider Protocol

public struct CollectionOptions: Sendable, Equatable {
    public var includeProcesses: Bool
    public var includeDiskIO: Bool
    public var includeStorageVolumes: Bool
    public var maxProcesses: Int
    public var processSortOrder: ProcessSortOrder

    public init(
        includeProcesses: Bool = true,
        includeDiskIO: Bool = true,
        includeStorageVolumes: Bool = true,
        maxProcesses: Int = 0,
        processSortOrder: ProcessSortOrder = .cpu
    ) {
        self.includeProcesses = includeProcesses
        self.includeDiskIO = includeDiskIO
        self.includeStorageVolumes = includeStorageVolumes
        self.maxProcesses = maxProcesses
        self.processSortOrder = processSortOrder
    }

    public static let menuBarMinimal = CollectionOptions(
        includeProcesses: false,
        includeDiskIO: false,
        includeStorageVolumes: false,
        maxProcesses: 0
    )

    public static let menuBarWithStorage = CollectionOptions(
        includeProcesses: false,
        includeDiskIO: false,
        includeStorageVolumes: true,
        maxProcesses: 0
    )
}

/// Clean protocol boundary for telemetry collection.
/// Ships with native Swift Mach/Darwin (`DarwinMetricsProvider`) in v0.1,
/// and allows swapping in a future Rust FFI collector with zero UI changes.
public protocol SystemMetricsProvider: Sendable {
    var providerID: String { get }
    func collectSnapshot(options: CollectionOptions) async -> SystemSnapshot
    func resetVolatileBaselines() async
}

public extension SystemMetricsProvider {
    func resetVolatileBaselines() async {}
}

// MARK: - Snapshot Models

public struct SystemSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let collectionDurationMs: Double
    public let cpu: CPUSnapshot
    public let memory: MemorySnapshot
    public let storage: StorageSnapshot
    public let processes: ProcessSnapshot
    public let appFootprint: AppFootprint

    public init(
        timestamp: Date,
        collectionDurationMs: Double,
        cpu: CPUSnapshot,
        memory: MemorySnapshot,
        storage: StorageSnapshot,
        processes: ProcessSnapshot,
        appFootprint: AppFootprint
    ) {
        self.timestamp = timestamp
        self.collectionDurationMs = collectionDurationMs
        self.cpu = cpu
        self.memory = memory
        self.storage = storage
        self.processes = processes
        self.appFootprint = appFootprint
    }

    public static let placeholder = SystemSnapshot(
        timestamp: .now,
        collectionDurationMs: 0,
        cpu: .placeholder,
        memory: .placeholder,
        storage: .placeholder,
        processes: .empty,
        appFootprint: .zero
    )
}

public struct CPUSamplePoint: Sendable, Equatable {
    public let userPercent: Double
    public let systemPercent: Double

    public var totalPercent: Double {
        min(100, max(0, userPercent + systemPercent))
    }

    public init(userPercent: Double, systemPercent: Double) {
        self.userPercent = min(100, max(0, userPercent))
        self.systemPercent = min(100, max(0, systemPercent))
    }
}

public struct CPUSnapshot: Sendable, Equatable {
    public let chipName: String
    public let logicalCoreCount: Int
    public let totalPercent: Double
    public let userPercent: Double
    public let systemPercent: Double
    public let coreUsages: [Double]
    public let loadAverage1m: Double
    public let loadAverage5m: Double
    public let loadAverage15m: Double
    public let uptimeSeconds: TimeInterval

    public init(
        chipName: String,
        logicalCoreCount: Int,
        totalPercent: Double,
        userPercent: Double,
        systemPercent: Double,
        coreUsages: [Double],
        loadAverage1m: Double,
        loadAverage5m: Double,
        loadAverage15m: Double,
        uptimeSeconds: TimeInterval
    ) {
        self.chipName = chipName
        self.logicalCoreCount = logicalCoreCount
        self.totalPercent = totalPercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
        self.coreUsages = coreUsages
        self.loadAverage1m = loadAverage1m
        self.loadAverage5m = loadAverage5m
        self.loadAverage15m = loadAverage15m
        self.uptimeSeconds = uptimeSeconds
    }

    public static let placeholder = CPUSnapshot(
        chipName: "Apple Silicon",
        logicalCoreCount: 0,
        totalPercent: 0,
        userPercent: 0,
        systemPercent: 0,
        coreUsages: [],
        loadAverage1m: 0,
        loadAverage5m: 0,
        loadAverage15m: 0,
        uptimeSeconds: 0
    )
}

public enum MemoryPressure: String, Sendable, Equatable, CaseIterable {
    case nominal
    case elevated
    case critical

    public var label: String {
        switch self {
        case .nominal: return "Pressure nominal"
        case .elevated: return "Pressure elevated"
        case .critical: return "Pressure critical"
        }
    }
}

public struct MemorySnapshot: Sendable, Equatable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let appBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let cachedBytes: UInt64
    public let swapUsedBytes: UInt64
    public let swapTotalBytes: UInt64
    public let pressure: MemoryPressure

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100.0))
    }

    public init(
        totalBytes: UInt64,
        usedBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        cachedBytes: UInt64,
        swapUsedBytes: UInt64,
        swapTotalBytes: UInt64,
        pressure: MemoryPressure
    ) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.pressure = pressure
    }

    public static let placeholder = MemorySnapshot(
        totalBytes: 0,
        usedBytes: 0,
        appBytes: 0,
        wiredBytes: 0,
        compressedBytes: 0,
        cachedBytes: 0,
        swapUsedBytes: 0,
        swapTotalBytes: 0,
        pressure: .nominal
    )
}

public struct VolumeSnapshot: Sendable, Equatable, Identifiable {
    public var id: String { mountPath }
    public let name: String
    public let mountPath: String
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let freeBytes: UInt64
    public let purgeableBytes: UInt64

    public var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100.0))
    }

    public var purgeablePercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100 - usedPercent, max(0, (Double(purgeableBytes) / Double(totalBytes)) * 100.0))
    }

    public init(
        name: String,
        mountPath: String,
        totalBytes: UInt64,
        usedBytes: UInt64,
        freeBytes: UInt64,
        purgeableBytes: UInt64
    ) {
        self.name = name
        self.mountPath = mountPath
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.freeBytes = freeBytes
        self.purgeableBytes = purgeableBytes
    }

    public static let placeholder = VolumeSnapshot(
        name: "Macintosh HD",
        mountPath: "/",
        totalBytes: 0,
        usedBytes: 0,
        freeBytes: 0,
        purgeableBytes: 0
    )
}

public struct StorageSnapshot: Sendable, Equatable {
    public let primaryVolume: VolumeSnapshot
    public let extraVolumes: [VolumeSnapshot]
    public let readBytesPerSec: Double?
    public let writeBytesPerSec: Double?

    public init(
        primaryVolume: VolumeSnapshot,
        extraVolumes: [VolumeSnapshot],
        readBytesPerSec: Double?,
        writeBytesPerSec: Double?
    ) {
        self.primaryVolume = primaryVolume
        self.extraVolumes = extraVolumes
        self.readBytesPerSec = readBytesPerSec
        self.writeBytesPerSec = writeBytesPerSec
    }

    public static let placeholder = StorageSnapshot(
        primaryVolume: .placeholder,
        extraVolumes: [],
        readBytesPerSec: nil,
        writeBytesPerSec: nil
    )
}

/// Unique process instance identity immune to macOS PID reuse.
public struct ProcessKey: Sendable, Hashable {
    public let pid: Int32
    public let startTimeAbstime: UInt64

    public init(pid: Int32, startTimeAbstime: UInt64) {
        self.pid = pid
        self.startTimeAbstime = startTimeAbstime
    }
}

public struct ProcessMetric: Sendable, Equatable, Identifiable {
    public var id: ProcessKey { ProcessKey(pid: pid, startTimeAbstime: startTimeAbstime) }
    public let pid: Int32
    public let startTimeAbstime: UInt64
    public let name: String
    public let cpuPercent: Double
    public let memoryBytes: UInt64

    public init(
        pid: Int32,
        startTimeAbstime: UInt64 = 0,
        name: String,
        cpuPercent: Double,
        memoryBytes: UInt64
    ) {
        self.pid = pid
        self.startTimeAbstime = startTimeAbstime
        self.name = name
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
    }
}

public struct ProcessSnapshot: Sendable, Equatable {
    public let totalCount: Int
    public let topProcesses: [ProcessMetric]

    public init(totalCount: Int, topProcesses: [ProcessMetric]) {
        self.totalCount = totalCount
        self.topProcesses = topProcesses
    }

    public static let empty = ProcessSnapshot(totalCount: 0, topProcesses: [])
}

public struct AppFootprint: Sendable, Equatable {
    public let selfCPUPercent: Double
    public let selfResidentBytes: UInt64

    public init(selfCPUPercent: Double, selfResidentBytes: UInt64) {
        self.selfCPUPercent = selfCPUPercent
        self.selfResidentBytes = selfResidentBytes
    }

    public static let zero = AppFootprint(selfCPUPercent: 0, selfResidentBytes: 0)
}

// MARK: - User Preferences Enums

public enum RefreshInterval: Int, CaseIterable, Sendable, Identifiable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30
    case sixtySeconds = 60
    case hundredSeconds = 100

    public var id: Int { rawValue }
    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var shortLabel: String {
        "\(rawValue)s"
    }

    public var menuLabel: String {
        "Every \(rawValue) s"
    }
}

public enum MenuBarStyle: String, CaseIterable, Sendable, Identifiable {
    case rings
    case detailed
    case compact
    case iconOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .rings: return "Rings"
        case .detailed: return "Rings + %"
        case .compact: return "Compact"
        case .iconOnly: return "Icon"
        }
    }
}

public enum AppAppearance: String, CaseIterable, Sendable, Identifiable {
    case system
    case dark
    case light

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .system: return "System"
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }
}

public enum ProcessSortOrder: String, CaseIterable, Sendable, Identifiable {
    case cpu
    case memory

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "Memory"
        }
    }
}

public enum HealthLevel: Sendable, Equatable, Comparable {
    case normal
    case elevated
    case critical
}
