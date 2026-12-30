import Darwin
import Foundation
import IOKit

/// Isolated non-blocking storage sampler running on a dedicated serial queue with at-most-one in-flight refresh.
/// Uses `getfsstat(..., MNT_NOWAIT)` to filter local, browsable mounts BEFORE querying capacities,
/// preventing dead SMB shares or unresponsive external drives from ever stalling CPU/Memory/Process telemetry.
private final class NonBlockingStorageSampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.vitals.storage-sampler", qos: .utility)
    private let lock = NSLock()

    private var cachedPrimary: VolumeSnapshot = .placeholder
    private var cachedExtras: [VolumeSnapshot] = []
    private var lastPrimaryFetchNanos: UInt64 = 0
    private var lastFullFetchNanos: UInt64 = 0
    private var isRefreshInFlight = false
    private var pendingFullRefresh = false

    init() {
        // Eagerly seed the root volume synchronously once (always local APFS) so startup never shows 0 GB
        if let root = Self.readVolumeSnapshot(atPath: "/") {
            cachedPrimary = root
            lastPrimaryFetchNanos = DispatchTime.now().uptimeNanoseconds
        }
    }

    func snapshot(includeExtraVolumes: Bool) -> (primary: VolumeSnapshot, extras: [VolumeSnapshot]) {
        let nowNanos = DispatchTime.now().uptimeNanoseconds
        let fullStaleNanos: UInt64 = 10_000_000_000     // 10s when popover / storage view needs volumes
        let primaryStaleNanos: UInt64 = 30_000_000_000  // 30s monotonic refresh for menu bar health

        var shouldDispatch = false
        var dispatchFull = false
        var currentPrimary: VolumeSnapshot
        var currentExtras: [VolumeSnapshot]

        lock.lock()
        currentPrimary = cachedPrimary
        currentExtras = includeExtraVolumes ? cachedExtras : []

        let needsFull = includeExtraVolumes && (lastFullFetchNanos == 0 || nowNanos &- lastFullFetchNanos >= fullStaleNanos)
        let needsPrimary = (lastPrimaryFetchNanos == 0 || nowNanos &- lastPrimaryFetchNanos >= primaryStaleNanos)

        if needsFull || needsPrimary {
            if isRefreshInFlight {
                if needsFull {
                    pendingFullRefresh = true
                }
            } else {
                isRefreshInFlight = true
                shouldDispatch = true
                dispatchFull = needsFull
            }
        }
        lock.unlock()

        if shouldDispatch {
            scheduleRefresh(includeExtras: dispatchFull)
        }

        return (currentPrimary, currentExtras)
    }

    /// Performs a synchronous refresh for deterministic one-shot callers (e.g. `--dump-metrics` / tests).
    func refreshSynchronously(includeExtraVolumes: Bool) -> (primary: VolumeSnapshot, extras: [VolumeSnapshot]) {
        let result = autoreleasepool {
            Self.readLocalVolumes(includeExtras: includeExtraVolumes)
        }
        let nowNanos = DispatchTime.now().uptimeNanoseconds
        lock.lock()
        cachedPrimary = result.primary
        lastPrimaryFetchNanos = nowNanos
        if includeExtraVolumes {
            cachedExtras = result.extras
            lastFullFetchNanos = nowNanos
        }
        lock.unlock()
        return (result.primary, includeExtraVolumes ? result.extras : [])
    }

    private func scheduleRefresh(includeExtras: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            let result = autoreleasepool {
                Self.readLocalVolumes(includeExtras: includeExtras)
            }
            let nowNanos = DispatchTime.now().uptimeNanoseconds

            var runFollowUpFull = false
            self.lock.lock()
            self.cachedPrimary = result.primary
            self.lastPrimaryFetchNanos = nowNanos
            if includeExtras {
                self.cachedExtras = result.extras
                self.lastFullFetchNanos = nowNanos
            }
            if self.pendingFullRefresh && !includeExtras {
                self.pendingFullRefresh = false
                runFollowUpFull = true
            } else {
                self.pendingFullRefresh = false
                self.isRefreshInFlight = false
            }
            self.lock.unlock()

            if runFollowUpFull {
                self.scheduleRefresh(includeExtras: true)
            }
        }
    }

    private static func readLocalVolumes(includeExtras: Bool) -> (primary: VolumeSnapshot, extras: [VolumeSnapshot]) {
        let primary = readVolumeSnapshot(atPath: "/") ?? .placeholder
        guard includeExtras else {
            return (primary, [])
        }

        let mountCount = getfsstat(nil, 0, MNT_NOWAIT)
        guard mountCount > 0 else {
            return (primary, [])
        }

        let capacity = Int(mountCount) + 16
        var stats = Array<statfs>(repeating: .init(), count: capacity)
        let byteSize = Int32(capacity * MemoryLayout<statfs>.stride)
        let actualCount = getfsstat(&stats, byteSize, MNT_NOWAIT)
        guard actualCount > 0 else {
            return (primary, [])
        }

        var seenPaths: Set<String> = ["/"]
        var extras: [VolumeSnapshot] = []

        for idx in 0..<Int(actualCount) {
            let fs = stats[idx]
            let flags = fs.f_flags
            // Strictly local & browsable mounts only — never touch SMB/NFS/hidden mounts
            guard (flags & UInt32(MNT_LOCAL)) != 0 else { continue }
            guard (flags & UInt32(MNT_DONTBROWSE)) == 0 else { continue }

            let rawPath = withUnsafePointer(to: fs.f_mntonname) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { cStr in
                    String(cString: cStr)
                }
            }
            let standardized = URL(fileURLWithPath: rawPath).standardizedFileURL.path
            guard !standardized.isEmpty,
                  !seenPaths.contains(standardized),
                  !standardized.hasPrefix("/System/Volumes/"),
                  !standardized.hasPrefix("/dev") else {
                continue
            }

            // Skip read-only mounts outside /Volumes (e.g. sealed system snapshots)
            let isReadOnly = (flags & UInt32(MNT_RDONLY)) != 0
            if isReadOnly && !standardized.hasPrefix("/Volumes/") {
                continue
            }

            seenPaths.insert(standardized)
            if let snap = readVolumeSnapshot(atPath: standardized), snap.totalBytes > 0 {
                extras.append(snap)
            }
        }

        extras.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return (primary, extras)
    }

    private static func readVolumeSnapshot(atPath path: String) -> VolumeSnapshot? {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsLocalKey,
            .volumeIsBrowsableKey
        ]

        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              total > 0 else {
            return nil
        }

        if path != "/" {
            if values.volumeIsLocal == false || values.volumeIsBrowsable == false {
                return nil
            }
        }

        let name = values.volumeName ?? (path == "/" ? "Macintosh HD" : url.lastPathComponent)
        let strictAvail = UInt64(max(0, values.volumeAvailableCapacity ?? 0))
        let importantAvail: UInt64? = values.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }

        return MetricsMath.computeVolumeBreakdown(
            name: name,
            mountPath: path,
            totalBytes: UInt64(total),
            availableStrictBytes: strictAvail,
            availableImportantBytes: importantAvail
        )
    }
}

/// Pure native Swift Mach / Darwin / IOKit / libproc metrics collector.
/// Performs ZERO subprocess calls (`ps`/`top`/`df`/`vm_stat` are never spawned).
public actor DarwinMetricsProvider: SystemMetricsProvider {
    public nonisolated let providerID = "swift-darwin-v1"

    // Owned Mach host send-right — acquired once and released in `deinit` (zero Mach port ref leak)
    private nonisolated let hostPort: mach_port_t

    // Static hardware info cached once
    private let chipName: String
    private let totalPhysicalMemory: UInt64
    private let pageSize: UInt64
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64

    // Non-blocking storage sampler
    private let storageSampler = NonBlockingStorageSampler()

    // Stateful deltas across ticks
    private var previousCoreTicks: [CoreTicks] = []
    private var previousDiskByEntryID: [UInt64: BlockDeviceIOCounters] = [:]
    private var previousDiskTimestampNanos: UInt64?
    private var previousProcessTimes: [ProcessKey: UInt64] = [:]
    private var cachedProcessNames: [ProcessKey: (name: String, tick: UInt64)] = [:]
    private var processCollectTick: UInt64 = 0
    private var previousProcessTimestampNanos: UInt64?
    private var previousSelfCPUNanos: UInt64?
    private var previousSelfTimestampNanos: UInt64?

    // Reusable libproc scratch buffers to minimize heap churn across ticks
    private var pidScratchBuffer: [Int32] = []
    private var pathScratchBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    private var nameScratchBuffer = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2)

    private var cachedProcesses: ProcessSnapshot = .empty

    public init() {
        let port = mach_host_self()
        self.hostPort = port
        self.chipName = Self.readChipName()
        self.totalPhysicalMemory = Self.readSysctlUInt64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory

        var hostPageSize: vm_size_t = 0
        if host_page_size(port, &hostPageSize) == KERN_SUCCESS, hostPageSize > 0 {
            self.pageSize = UInt64(hostPageSize)
        } else {
            self.pageSize = UInt64(max(4096, sysconf(_SC_PAGESIZE)))
        }

        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        self.timebaseNumer = UInt64(info.numer == 0 ? 1 : info.numer)
        self.timebaseDenom = UInt64(info.denom == 0 ? 1 : info.denom)
    }

    deinit {
        if hostPort != MACH_PORT_NULL {
            mach_port_deallocate(mach_task_self_, hostPort)
        }
    }

    public func resetVolatileBaselines() async {
        previousCoreTicks.removeAll(keepingCapacity: true)
        previousDiskByEntryID.removeAll(keepingCapacity: true)
        previousDiskTimestampNanos = nil
        previousProcessTimes.removeAll(keepingCapacity: true)
        cachedProcessNames.removeAll(keepingCapacity: true)
        previousProcessTimestampNanos = nil
        previousSelfCPUNanos = nil
        previousSelfTimestampNanos = nil
    }

    public func collectSnapshot(options: CollectionOptions) async -> SystemSnapshot {
        let startNanos = DispatchTime.now().uptimeNanoseconds

        let cpu = collectCPU()
        let memory = collectMemory()
        let storage = collectStorage(
            includeVolumes: options.includeStorageVolumes,
            includeDiskIO: options.includeDiskIO
        )
        let processes: ProcessSnapshot
        if options.includeProcesses {
            processes = collectProcesses(
                limit: options.maxProcesses,
                sortOrder: options.processSortOrder
            )
            cachedProcesses = processes
        } else {
            // Clear process delta baseline while process scanning is suspended so PID reuse
            // or long closed-popover windows never produce stale spikes when reopened.
            if !previousProcessTimes.isEmpty {
                previousProcessTimes.removeAll(keepingCapacity: true)
                cachedProcessNames.removeAll(keepingCapacity: true)
                previousProcessTimestampNanos = nil
            }
            processes = cachedProcesses
        }

        let footprint = collectSelfFootprint()
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds &- startNanos) / 1_000_000.0

        return SystemSnapshot(
            timestamp: .now,
            collectionDurationMs: elapsedMs,
            cpu: cpu,
            memory: memory,
            storage: storage,
            processes: processes,
            appFootprint: footprint
        )
    }

    // MARK: - CPU (Mach host_processor_info + sysctl + getloadavg)

    private func collectCPU() -> CPUSnapshot {
        let currentTicks = readCoreTicks()
        let delta: CPUDeltaResult
        if previousCoreTicks.count == currentTicks.count && !previousCoreTicks.isEmpty {
            delta = MetricsMath.computeCPUDelta(previous: previousCoreTicks, current: currentTicks)
        } else {
            delta = CPUDeltaResult(
                totalPercent: 0,
                userPercent: 0,
                systemPercent: 0,
                coreUsages: Array(repeating: 0, count: currentTicks.count)
            )
        }
        previousCoreTicks = currentTicks

        var loads = [Double](repeating: 0, count: 3)
        _ = getloadavg(&loads, 3)

        let uptime = readUptimeSeconds()

        return CPUSnapshot(
            chipName: chipName,
            logicalCoreCount: currentTicks.count,
            totalPercent: delta.totalPercent,
            userPercent: delta.userPercent,
            systemPercent: delta.systemPercent,
            coreUsages: delta.coreUsages,
            loadAverage1m: loads[0],
            loadAverage5m: loads[1],
            loadAverage15m: loads[2],
            uptimeSeconds: uptime
        )
    }

    private func readCoreTicks() -> [CoreTicks] {
        var numCPUs: natural_t = 0
        var cpuInfoPtr: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            hostPort,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfoPtr,
            &numCPUInfo
        )

        guard kr == KERN_SUCCESS, let info = cpuInfoPtr else {
            return []
        }

        defer {
            let byteSize = vm_size_t(Int(numCPUInfo) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), byteSize)
        }

        let stride = Int(CPU_STATE_MAX)
        var ticks: [CoreTicks] = []
        ticks.reserveCapacity(Int(numCPUs))

        for core in 0..<Int(numCPUs) {
            let base = core * stride
            let user = UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
            let system = UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
            let idle = UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
            let nice = UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            ticks.append(CoreTicks(user: user, system: system, idle: idle, nice: nice))
        }

        return ticks
    }

    private func readUptimeSeconds() -> TimeInterval {
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.stride
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &bootTime, &size, nil, 0) == 0 else {
            return ProcessInfo.processInfo.systemUptime
        }
        let now = Date().timeIntervalSince1970
        let boot = TimeInterval(bootTime.tv_sec) + TimeInterval(bootTime.tv_usec) / 1_000_000.0
        return max(0, now - boot)
    }

    // MARK: - Memory (Mach host_statistics64 + sysctl swap/pressure)

    private func collectMemory() -> MemorySnapshot {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)

        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else {
            return .placeholder
        }

        let swap = readSwapUsage()
        let pressureRaw = Self.readSysctlInt32("kern.memorystatus_vm_pressure_level") ?? 1

        let raw = RawVMCounts(
            pageSize: pageSize,
            totalPhysicalBytes: totalPhysicalMemory,
            internalPages: UInt64(vmStats.internal_page_count),
            purgeablePages: UInt64(vmStats.purgeable_count),
            wiredPages: UInt64(vmStats.wire_count),
            compressorPages: UInt64(vmStats.compressor_page_count),
            externalPages: UInt64(vmStats.external_page_count),
            swapUsedBytes: swap.used,
            swapTotalBytes: swap.total,
            pressureLevelRaw: pressureRaw
        )

        return MetricsMath.computeMemoryBreakdown(from: raw)
    }

    private func readSwapUsage() -> (used: UInt64, total: UInt64) {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.stride
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else {
            return (0, 0)
        }
        return (swap.xsu_used, swap.xsu_total)
    }

    // MARK: - Storage (Non-blocking getfsstat + Per-Device IOKit IOBlockStorageDriver)

    private func collectStorage(includeVolumes: Bool, includeDiskIO: Bool) -> StorageSnapshot {
        let volumes = storageSampler.snapshot(includeExtraVolumes: includeVolumes)

        var readRate: Double?
        var writeRate: Double?

        if includeDiskIO {
            let currentDevices = autoreleasepool {
                readIOKitBlockStorageByEntryID()
            }
            let nowNanos = DispatchTime.now().uptimeNanoseconds

            if !currentDevices.isEmpty {
                if let prevTime = previousDiskTimestampNanos, nowNanos > prevTime {
                    let elapsedSec = Double(nowNanos - prevTime) / 1_000_000_000.0
                    if let rates = MetricsMath.computeDiskIORates(
                        previous: previousDiskByEntryID,
                        current: currentDevices,
                        elapsedSeconds: elapsedSec
                    ) {
                        readRate = rates.readBytesPerSec
                        writeRate = rates.writeBytesPerSec
                    }
                }
                previousDiskByEntryID = currentDevices
                previousDiskTimestampNanos = nowNanos
            }
        } else if !previousDiskByEntryID.isEmpty || previousDiskTimestampNanos != nil {
            previousDiskByEntryID.removeAll(keepingCapacity: true)
            previousDiskTimestampNanos = nil
        }

        return StorageSnapshot(
            primaryVolume: volumes.primary,
            extraVolumes: volumes.extras,
            readBytesPerSec: readRate,
            writeBytesPerSec: writeRate
        )
    }

    private func readIOKitBlockStorageByEntryID() -> [UInt64: BlockDeviceIOCounters] {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            return [:]
        }
        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else {
            return [:]
        }
        defer { IOObjectRelease(iterator) }

        var devices: [UInt64: BlockDeviceIOCounters] = [:]

        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }

            var entryID: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS else {
                continue
            }

            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any],
                  let stats = dict["Statistics"] as? [String: Any] else {
                continue
            }

            let readBytes = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            let writeBytes = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            if stats["Bytes (Read)"] != nil || stats["Bytes (Write)"] != nil {
                devices[entryID] = BlockDeviceIOCounters(readBytes: readBytes, writeBytes: writeBytes)
            }
        }

        return devices
    }

    // MARK: - Processes (libproc: single-syscall rusage_info_v4 + PID-startTime name cache)

    private func collectProcesses(limit: Int, sortOrder: ProcessSortOrder) -> ProcessSnapshot {
        let nowNanos = DispatchTime.now().uptimeNanoseconds
        let elapsedWallNanos: UInt64
        if let prevTime = previousProcessTimestampNanos, nowNanos > prevTime {
            elapsedWallNanos = nowNanos - prevTime
        } else {
            elapsedWallNanos = 0
        }

        let pidCount = readAllPIDsIntoScratchBuffer()
        guard pidCount > 0 else {
            return .empty
        }

        processCollectTick &+= 1
        let currentTick = processCollectTick

        var currentTimes: [ProcessKey: UInt64] = [:]
        currentTimes.reserveCapacity(pidCount)

        var nextNameCache: [ProcessKey: (name: String, tick: UInt64)] = [:]
        nextNameCache.reserveCapacity(pidCount)

        var metrics: [ProcessMetric] = []
        metrics.reserveCapacity(pidCount)

        let taskAllInfoSize = Int32(MemoryLayout<proc_taskallinfo>.stride)
        var activeProcessCount = 0

        autoreleasepool {
            for i in 0..<pidCount {
                let pid = pidScratchBuffer[i]
                if pid <= 0 { continue }

                var rusage = rusage_info_v4()
                let rusageStatus = withUnsafeMutablePointer(to: &rusage) { ptr in
                    ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                        proc_pid_rusage(pid, RUSAGE_INFO_V4, rusagePtr)
                    }
                }

                let cpuTicks: UInt64
                let memBytes: UInt64
                let startTime: UInt64

                if rusageStatus == 0 {
                    activeProcessCount += 1
                    cpuTicks = rusage.ri_user_time &+ rusage.ri_system_time
                    memBytes = rusage.ri_phys_footprint > 0 ? rusage.ri_phys_footprint : rusage.ri_resident_size
                    startTime = rusage.ri_proc_start_abstime
                } else {
                    var allInfo = proc_taskallinfo()
                    let gotAll = proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &allInfo, taskAllInfoSize)
                    activeProcessCount += 1
                    guard gotAll == taskAllInfoSize else {
                        continue
                    }
                    cpuTicks = allInfo.ptinfo.pti_total_user &+ allInfo.ptinfo.pti_total_system
                    memBytes = allInfo.ptinfo.pti_resident_size
                    // Combine start sec + usec into a distinct non-zero start identity (tagged with high bit)
                    let startMicros = UInt64(max(0, allInfo.pbsd.pbi_start_tvsec)) &* 1_000_000 &+ UInt64(max(0, allInfo.pbsd.pbi_start_tvusec))
                    startTime = startMicros > 0 ? (startMicros | (UInt64(1) << 63)) : 0
                }

                let hasValidIdentity = startTime != 0
                let key = ProcessKey(pid: pid, startTimeAbstime: startTime)
                let cpuNanos = machTicksToNanos(cpuTicks)

                let cpuPct: Double
                if hasValidIdentity {
                    currentTimes[key] = cpuNanos
                    if let prevCPU = previousProcessTimes[key], elapsedWallNanos > 0 {
                        cpuPct = MetricsMath.computeProcessCPUPercent(
                            previousCPUNanos: prevCPU,
                            currentCPUNanos: cpuNanos,
                            elapsedWallNanos: elapsedWallNanos
                        )
                    } else {
                        cpuPct = 0
                    }
                } else {
                    // Never reuse delta baselines without a valid start-time identity
                    cpuPct = 0
                }

                let name: String
                // Staggered refresh (20% of processes per tick) detects `exec()` name changes cleanly
                // while eliminating 80% of `proc_pidpath` syscalls on steady-state ticks.
                let shouldRefreshName = !hasValidIdentity || (UInt64(pid) % 5 == currentTick % 5)
                if !shouldRefreshName, let cached = cachedProcessNames[key], currentTick &- cached.tick < 5 {
                    name = cached.name
                    nextNameCache[key] = cached
                } else {
                    name = readProcessName(pid: pid)
                    if hasValidIdentity {
                        nextNameCache[key] = (name, currentTick)
                    }
                }

                metrics.append(ProcessMetric(
                    pid: pid,
                    startTimeAbstime: startTime,
                    name: name,
                    cpuPercent: cpuPct,
                    memoryBytes: memBytes
                ))
            }
        }

        previousProcessTimes = currentTimes
        cachedProcessNames = nextNameCache
        previousProcessTimestampNanos = nowNanos

        let sorted = MetricsMath.sortProcesses(metrics, by: sortOrder)
        let finalRows = limit > 0 ? Array(sorted.prefix(limit)) : sorted
        return ProcessSnapshot(totalCount: activeProcessCount, topProcesses: finalRows)
    }

    /// Reads all active PIDs into `pidScratchBuffer`, retrying with a larger buffer if the PID table grew between sizing and fill.
    private func readAllPIDsIntoScratchBuffer() -> Int {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return 0 }

        var capacity = max(pidScratchBuffer.count, Int(estimatedCount) + 128)
        for _ in 0..<3 {
            if pidScratchBuffer.count < capacity {
                pidScratchBuffer = [Int32](repeating: 0, count: capacity)
            }
            let byteSize = Int32(pidScratchBuffer.count * MemoryLayout<Int32>.stride)
            let count = Int(proc_listallpids(&pidScratchBuffer, byteSize))
            if count <= 0 { return 0 }
            if count < pidScratchBuffer.count {
                return count
            }
            capacity = pidScratchBuffer.count * 2
        }
        return pidScratchBuffer.count
    }

    private func readProcessName(pid: Int32) -> String {
        // Try proc_pidpath first to avoid 16-char truncation in proc_name
        let pathLen = proc_pidpath(pid, &pathScratchBuffer, UInt32(pathScratchBuffer.count))
        if pathLen > 0 {
            let path = Self.cStringToString(pathScratchBuffer, maxLength: Int(pathLen))
            if !path.isEmpty {
                if let slashIdx = path.lastIndex(of: "/") {
                    let tail = String(path[path.index(after: slashIdx)...])
                    if !tail.isEmpty { return tail }
                } else {
                    return path
                }
            }
        }

        // Apple libproc requires >= 2 * MAXCOMLEN (32 bytes) to avoid ENOMEM
        let nameLen = proc_name(pid, &nameScratchBuffer, UInt32(nameScratchBuffer.count))
        if nameLen > 0 {
            let name = Self.cStringToString(nameScratchBuffer, maxLength: Int(nameLen))
            if !name.isEmpty {
                return name
            }
        }

        return "PID \(pid)"
    }

    // MARK: - Self Footprint (Vitals own CPU % & Physical Memory)

    private func collectSelfFootprint() -> AppFootprint {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let nowNanos = DispatchTime.now().uptimeNanoseconds

        var rusage = rusage_info_v4()
        let rusageStatus = withUnsafeMutablePointer(to: &rusage) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                proc_pid_rusage(selfPID, RUSAGE_INFO_V4, rusagePtr)
            }
        }

        var selfCPU = 0.0
        var memBytes: UInt64 = 0

        if rusageStatus == 0 {
            memBytes = rusage.ri_phys_footprint > 0 ? rusage.ri_phys_footprint : rusage.ri_resident_size
            let cpuNanos = machTicksToNanos(rusage.ri_user_time &+ rusage.ri_system_time)
            if let prevCPU = previousSelfCPUNanos,
               let prevTime = previousSelfTimestampNanos,
               nowNanos > prevTime {
                selfCPU = MetricsMath.computeProcessCPUPercent(
                    previousCPUNanos: prevCPU,
                    currentCPUNanos: cpuNanos,
                    elapsedWallNanos: nowNanos - prevTime
                )
            }
            previousSelfCPUNanos = cpuNanos
            previousSelfTimestampNanos = nowNanos
        } else {
            var taskInfo = proc_taskinfo()
            let taskInfoSize = Int32(MemoryLayout<proc_taskinfo>.stride)
            if proc_pidinfo(selfPID, PROC_PIDTASKINFO, 0, &taskInfo, taskInfoSize) == taskInfoSize {
                memBytes = taskInfo.pti_resident_size
                let cpuNanos = machTicksToNanos(taskInfo.pti_total_user &+ taskInfo.pti_total_system)
                if let prevCPU = previousSelfCPUNanos,
                   let prevTime = previousSelfTimestampNanos,
                   nowNanos > prevTime {
                    selfCPU = MetricsMath.computeProcessCPUPercent(
                        previousCPUNanos: prevCPU,
                        currentCPUNanos: cpuNanos,
                        elapsedWallNanos: nowNanos - prevTime
                    )
                }
                previousSelfCPUNanos = cpuNanos
                previousSelfTimestampNanos = nowNanos
            }
        }

        return AppFootprint(selfCPUPercent: selfCPU, selfResidentBytes: memBytes)
    }

    // MARK: - Helpers

    private func machTicksToNanos(_ ticks: UInt64) -> UInt64 {
        if timebaseNumer == timebaseDenom {
            return ticks
        }
        return (ticks / timebaseDenom) * timebaseNumer + ((ticks % timebaseDenom) * timebaseNumer) / timebaseDenom
    }

    private static func readChipName() -> String {
        if let brand = readSysctlString("machdep.cpu.brand_string"), !brand.isEmpty {
            return brand.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let model = readSysctlString("hw.model"), !model.isEmpty {
            return model
        }
        return "Apple Silicon"
    }

    private static func readSysctlString(_ name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        return cStringToString(buffer, maxLength: size)
    }

    private static func readSysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.stride
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return nil
        }
        return value
    }

    private static func readSysctlInt32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return nil
        }
        return value
    }

    private static func cStringToString(_ buffer: [CChar], maxLength: Int) -> String {
        let bounded = buffer.prefix(max(0, min(maxLength, buffer.count)))
        let bytes = bounded.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
