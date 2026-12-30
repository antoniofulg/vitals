# Changelog

All notable changes to **Vitals** are documented here. This project follows Semantic Versioning (`vMAJOR.MINOR.PATCH`).

## [0.1.1] - 2026-12-30

### Added
- **Circular Menu Bar Ring Gauges** (`MenuBarRenderer`): Retina `@2x` circular progress rings with embedded micro-icons (`cpu`, `memorychip`, `internaldrive`) and 4 styles: **Rings** (default), **Rings + %**, **Compact**, and **Icon**.
- **Color-Coded Usage Scale**: Smooth Green → Amber → Orange → Red gradient for each menu bar metric ring (toggleable via **Settings → Menu Bar Display → Color-Coded Usage**).
- **Dynamic Content-Fitting Popover** (`FittingScrollView`): Popover automatically hugs card content with zero wasted bottom space and scrolls only when exceeding screen height.
- **Prebuilt GitHub Release Artifacts**: Ready-to-run `Vitals-vX.Y.Z-arm64.zip` bundles for Apple Silicon Macs without requiring full Xcode.

### Fixed
- **Dark / Light Appearance Switching in `MenuBarExtra`**: Applied `NSWindow.appearance` (`.darkAqua` / `.aqua` / `nil`) via `WindowVisibilityBridge` and explicitly propagated `\.colorScheme` plus an adaptive Liquid Glass substrate so toggling **System / Dark / Light** updates immediately.

## [0.1.0] - 2026-12-30

### Added
- Initial native **macOS 26+ Liquid Glass** menu bar system monitor built in Swift 6 + SwiftUI (`VitalsCore`, `VitalsUI`, `Vitals`).
- Pure Darwin / Mach / IOKit / `libproc` telemetry engine (`DarwinMetricsProvider`) with zero subprocess spawning, zero Mach port reference leaks, non-blocking `getfsstat(..., MNT_NOWAIT)` storage discovery, single-syscall `proc_pid_rusage(RUSAGE_INFO_V4)` process inspection, and `SystemMetricsProvider` protocol boundary for future Rust FFI benchmarking.
- **Overview**, **Processes** (full search before 50-row cap, strict weak ordering sort), and **Settings** (`1s`–`100s` intervals, Pause/Resume, Adaptive Background Rate, Launch at Login via `SMAppService.mainApp`, and live App Footprint pill).
- 19 unit, leak-regression, scheduler, and live telemetry sanity tests (`swift test`).
