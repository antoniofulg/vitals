# Vitals

A lightweight, native **macOS 26+ Liquid Glass** menu bar system monitor built in Swift and SwiftUI. Glance at real-time **CPU**, **Memory (RAM)**, **Storage (Disk)**, and **Processes** directly from your menu bar with near-zero background overhead and zero subprocess spawning.

<p align="center">
  <img src="preview/overview-dark.png" alt="Vitals Dark Overview" width="320" />
  <img src="preview/overview-light.png" alt="Vitals Light Overview" width="320" />
</p>
<p align="center">
  <img src="preview/processes-dark.png" alt="Vitals Processes Tab" width="320" />
  <img src="preview/settings-dark.png" alt="Vitals Settings" width="320" />
</p>

---

## Requirements

- **macOS 26.0 or newer** (uses native SwiftUI Liquid Glass: `GlassEffectContainer`, `.glassEffect`, `.glassEffectID`)
- **Xcode / Swift 6.2+** to build from source (tested on Apple Silicon / arm64)

---

## Quick Start

### Option 1: Install Prebuilt Release (no Xcode required)
Download the latest `Vitals-vX.Y.Z-arm64.zip` from [GitHub Releases](https://github.com/antoniofulg/vitals/releases/latest) (see [CHANGELOG.md](CHANGELOG.md)):

```bash
TMP="$(mktemp -d)"
gh release download --repo antoniofulg/vitals --pattern 'Vitals-*-arm64.zip' --dir "$TMP"
ditto -x -k "$TMP"/Vitals-*-arm64.zip "$TMP/extract"
pkill -x Vitals || true
rm -rf /Applications/Vitals.app
cp -R "$TMP/extract/Vitals.app" /Applications/Vitals.app
xattr -dr com.apple.quarantine /Applications/Vitals.app 2>/dev/null || true
rm -rf "$TMP"
open /Applications/Vitals.app
```

### Option 2: Build from source
Requires full Xcode (for SwiftUI macro plugins) on macOS 26+.

```bash
./scripts/build-app.sh
cp -R dist/Vitals.app /Applications/
open /Applications/Vitals.app
```

> **Note on code signing:** Local builds via `./scripts/build-app.sh` use ad-hoc signing (`CODESIGN_IDENTITY="-"`). To build a distributable release signed with your Developer ID, pass `CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh`, submit a ZIP to `xcrun notarytool submit`, staple the ticket to `dist/Vitals.app` via `xcrun stapler staple dist/Vitals.app`, and then create a fresh ZIP for distribution.

### Useful CLI modes
```bash
# Run unit, leak-regression, scheduler, and live telemetry tests
swift test

# Print a live snapshot of native Mach / IOKit / libproc metrics
.build/release/Vitals --dump-metrics

# Render clean Retina preview screenshots (uses synthetic fixtures by default; pass --live for host metrics)
.build/release/Vitals --render-previews preview
```

---

## Features

- **Native Menu Bar Gauges**: Razor-sharp Retina circular progress rings with embedded micro-icons (`cpu`, `memorychip`, `internaldrive`) that adapt natively to macOS Light/Dark menu bars with zero horizontal jitter. Choose **Rings** (iconic circular gauges), **Rings + %** (circular gauges + exact tabular percentages), **Compact** (numeric readout), or **Icon**, with individual toggles for CPU %, Memory %, and Storage Free. Gently tints Amber on elevated load and Coral Red on critical load.
- **CPU Card**: Dynamic chip & core count, dual-area stacked sparkline (`User` Electric Blue + `System` Warm Coral, 60-sample rolling history rendered via SwiftUI `Canvas`), width-aware per-core bar grid (scales cleanly up to 128+ cores), load averages, and uptime.
- **Memory Card**: Activity Monitor-compatible breakdown (`App`, `Wired`, `Compressed`, `Cached files`), 4-segment capacity capsule bar, macOS Memory Pressure status badge, and Swap usage.
- **Storage Card**: Non-blocking local mount discovery (`getfsstat(..., MNT_NOWAIT)` — unresponsive SMB/network mounts never stall telemetry), primary APFS volume capacity + purgeable space bar, live per-device IOKit `IOBlockStorageDriver` Read/Write MB/s throughput badges (toggleable), and collapsible extra local volumes.
- **Top Processes & Full Processes Tab**: Compact Top 5 CPU card with one-click jump to the searchable, sortable (`CPU` | `Memory`) Processes tab. Search filters all inspectable processes before applying the 50-row display cap.
- **Simple Settings & Long-Running Efficiency**:
  - Refresh interval presets: **`1s`**, **`2s`**, **`5s`**, **`10s`**, **`30s`**, **`60s`**, **`100s`**, plus instant **Pause / Resume**.
  - **Adaptive Background Rate**: Relaxes polling when the popover is closed and suspends `libproc` process scanning until reopened.
  - **Launch at Login** (`SMAppService.mainApp` with approval-pending handling), **Appearance** (`System` | `Dark` | `Light`), and a live **App Footprint** pill showing Vitals' own CPU% and RAM usage.

---

## Architecture & Future Rust FFI Swap

All telemetry is collected purely via native Darwin/Mach/IOKit/`libproc` APIs inside `VitalsCore.DarwinMetricsProvider` — **zero subprocesses** (`ps`, `top`, `df`, `vm_stat` are never spawned), zero Mach port leaks, single-syscall `proc_pid_rusage(RUSAGE_INFO_V4)` per process with `(pid, startTime)` reuse immunity, and non-blocking storage sampling.

Because `VitalsUI.MetricsStore` depends only on the `SystemMetricsProvider` protocol:

```swift
public protocol SystemMetricsProvider: Sendable {
    var providerID: String { get }
    func collectSnapshot(options: CollectionOptions) async -> SystemSnapshot
    func resetVolatileBaselines() async
}
```

Every `SystemSnapshot` records `collectionDurationMs` and `appFootprint`, making it straightforward to swap in an alternative Rust FFI collector (via C ABI or UniFFI) and benchmark CPU %, memory footprint, and collection latency side-by-side without changing a single SwiftUI view.

---

## License

MIT — see [LICENSE](LICENSE).
