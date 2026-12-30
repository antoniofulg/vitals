import Foundation

public enum VitalsFormatters {

    private static let kib: Double = 1_024
    private static let mib: Double = 1_024 * 1_024
    private static let gib: Double = 1_024 * 1_024 * 1_024
    private static let tib: Double = 1_024 * 1_024 * 1_024 * 1_024

    private static let kbDec: Double = 1_000
    private static let mbDec: Double = 1_000_000
    private static let gbDec: Double = 1_000_000_000
    private static let tbDec: Double = 1_000_000_000_000

    /// Formats RAM bytes using binary base-1024 units labeled GB/MB/KB (matching macOS Activity Monitor).
    public static func memoryBytes(_ bytes: UInt64) -> String {
        if bytes == 0 { return "0 B" }
        let value = Double(bytes)
        if value >= gib {
            let gb = value / gib
            if gb >= 100 { return String(format: "%.0f GB", gb) }
            if gb >= 10 { return String(format: "%.1f GB", gb) }
            return String(format: "%.2f GB", gb)
        }
        if value >= mib {
            let mb = value / mib
            if mb >= 100 { return String(format: "%.0f MB", mb) }
            if mb >= 10 { return String(format: "%.1f MB", mb) }
            return String(format: "%.1f MB", mb)
        }
        if value >= kib {
            return String(format: "%.0f KB", value / kib)
        }
        return "\(bytes) B"
    }

    /// Formats RAM total/hero number cleanly: e.g. `38` or `14.4` (integer when >= 10 and close, or 1 decimal).
    public static func memoryHeroUsed(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / gib
        if gb >= 10 {
            return String(format: "%.0f", gb)
        }
        return String(format: "%.1f", gb)
    }

    public static func memoryTotalLabel(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / gib
        if abs(gb - gb.rounded()) < 0.05 {
            return String(format: "of %.0f GB", gb.rounded())
        }
        return String(format: "of %.1f GB", gb)
    }

    /// Formats storage bytes using decimal base-1000 units (matching macOS Finder & Disk Utility).
    public static func storageBytes(_ bytes: UInt64) -> String {
        if bytes == 0 { return "0 B" }
        let value = Double(bytes)
        if value >= tbDec {
            let tb = value / tbDec
            return tb >= 10 ? String(format: "%.1f TB", tb) : String(format: "%.2f TB", tb)
        }
        if value >= gbDec {
            let gb = value / gbDec
            if gb >= 100 { return String(format: "%.0f GB", gb) }
            if gb >= 10 { return String(format: "%.1f GB", gb) }
            return String(format: "%.2f GB", gb)
        }
        if value >= mbDec {
            return String(format: "%.0f MB", value / mbDec)
        }
        return String(format: "%.0f KB", value / kbDec)
    }

    /// Compact storage free label for the menu bar, e.g. `461G` or `1.2T`.
    public static func menuBarStorageFree(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= tbDec {
            return String(format: "%.1fT", value / tbDec)
        }
        if value >= gbDec {
            return String(format: "%.0fG", value / gbDec)
        }
        return String(format: "%.0fM", value / mbDec)
    }

    /// Formats disk used/total summary concisely: `465 of 995 GB used` or `1.20 of 2.00 TB used`.
    public static func storageUsedOfTotal(usedBytes: UInt64, totalBytes: UInt64) -> String {
        let total = Double(totalBytes)
        let used = Double(usedBytes)
        if total >= tbDec {
            return String(format: "%.2f of %.2f TB used", used / tbDec, total / tbDec)
        }
        return String(format: "%.0f of %.0f GB used", used / gbDec, total / gbDec)
    }

    /// Formats live disk I/O throughput: `146 MB/s`, `75.8 MB/s`, `207 KB/s`, `0 B/s`.
    public static func throughput(_ bytesPerSec: Double) -> String {
        if bytesPerSec < 1_000 {
            return "0 B/s"
        }
        if bytesPerSec >= gbDec {
            return String(format: "%.1f GB/s", bytesPerSec / gbDec)
        }
        if bytesPerSec >= mbDec {
            let mb = bytesPerSec / mbDec
            if mb >= 100 { return String(format: "%.0f MB/s", mb) }
            return String(format: "%.1f MB/s", mb)
        }
        return String(format: "%.0f KB/s", bytesPerSec / kbDec)
    }

    /// Formats integer percentage: `24%`.
    public static func wholePercent(_ value: Double) -> String {
        let clamped = min(100, max(0, value))
        return "\(Int(clamped.rounded()))%"
    }

    /// Computes consistent rounded integer percentages so `user + system == total` always.
    public static func cpuWholeBreakdown(
        total: Double,
        user: Double,
        system: Double
    ) -> (total: Int, user: Int, system: Int) {
        let clampedTotal = min(100, max(0, total))
        let totalInt = Int(clampedTotal.rounded())
        let clampedUser = min(100, max(0, user))
        let userInt = min(totalInt, Int(clampedUser.rounded()))
        let systemInt = max(0, totalInt - userInt)
        return (totalInt, userInt, systemInt)
    }

    /// Formats integer counts with consistent US comma grouping (`1,211`) matching POSIX decimal formatting.
    public static func integerCount(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    /// Formats process CPU percentage (can exceed 100%): `184.4` or `0.2`.
    public static func processCPU(_ value: Double) -> String {
        let clamped = max(0, value)
        if clamped >= 100 {
            return String(format: "%.1f", clamped)
        }
        return String(format: "%.1f", clamped)
    }

    /// Formats process memory cleanly (compact): `2.37 GB`, `285 MB`, `3.2 MB`.
    public static func processMemory(_ bytes: UInt64) -> String {
        if bytes == 0 { return "0 MB" }
        let value = Double(bytes)
        if value >= gib {
            let gb = value / gib
            return gb >= 10 ? String(format: "%.1f GB", gb) : String(format: "%.2f GB", gb)
        }
        let mb = value / mib
        if mb >= 10 {
            return String(format: "%.0f MB", mb)
        }
        if mb >= 1 {
            return String(format: "%.1f MB", mb)
        }
        return String(format: "%.0f KB", max(1, value / kib))
    }

    /// Formats uptime concisely: `Up 1 d 14 h`, `Up 4 h 12 m`, `Up 18 m`.
    public static func uptime(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int(seconds) / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            return "Up \(days) d \(hours) h"
        }
        if hours > 0 {
            return "Up \(hours) h \(minutes) m"
        }
        return "Up \(minutes) m"
    }

    /// Formats load average triple: `Load 2.14 · 1.89 · 1.72`.
    public static func loadAverage(_ l1: Double, _ l5: Double, _ l15: Double) -> String {
        String(format: "Load %.2f · %.2f · %.2f", l1, l5, l15)
    }

    /// Formats self-footprint pill: `Vitals · 0.2% CPU · 28 MB`.
    public static func appFootprint(_ footprint: AppFootprint) -> String {
        let cpu = String(format: "%.1f%%", max(0, footprint.selfCPUPercent))
        let mem = processMemory(footprint.selfResidentBytes)
        return "Vitals · \(cpu) CPU · \(mem)"
    }
}
