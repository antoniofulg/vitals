# Vitals — v0.1 Design Specification

Native macOS 26+ Liquid Glass menu bar system monitor for effortless real-time visibility into **CPU**, **Memory (RAM)**, **Storage (Disk)**, and **Top Processes**.

---

## 1. App Name & Identity

- **Name:** **Vitals**
- **Tagline / Concept:** Zero-friction, glanceable macOS system health crafted with native Liquid Glass and ultra-low background footprint.
- **Bundle ID Convention:** `com.vitals.menubar` (LSUIElement = `true` — menu bar only, no Dock icon, no Cmd+Tab clutter).
- **Primary SF Symbol (Menu Bar & Brand):** `waveform.path.ecg` (13pt, Medium weight, hierarchical/monochrome rendering; switches to tinted accent only on Elevated/Critical state).
- **App Icon Concept (macOS 26 Liquid Glass Icon):**
  - Continuous squircle layered glass tile with a deep graphite/midnight translucent substrate (`#0E1117` in dark, frosted silver-mist in light).
  - Floating inner frosted ring + luminous dual-tone pulse waveform (Electric Blue `#3B82F6` transitioning to Warm Coral `#F97316`) with a soft top-leading specular rim.

---

## 2. Menu Bar Presentation

Implemented via SwiftUI `MenuBarExtra` with `.menuBarExtraStyle(.window)`.

### Layout & Anti-Jitter Rules
- **Font:** SF Pro `12pt`, Medium weight, `.monospacedDigit()` applied to the entire label so character widths stay fixed and neighboring menu bar icons never jump horizontally.
- **Fixed-width formatting:** Pad single-digit percentages subtly or render cleanly with `.monospacedDigit()` and concise separators (` · ` with `secondary` opacity `0.45`).
- **Tactile Status Tinting:**
  - **Normal** (CPU < 75%, Memory Pressure nominal, Disk < 85%): standard system menu bar foreground (`.primary`, adapts automatically to wallpaper light/dark menu bar).
  - **Elevated** (CPU 75–89%, Memory Pressure warning, or Disk 85–94%): leading glyph + elevated metric value tint to **Amber** (`#F59E0B`).
  - **Critical** (CPU ≥ 90%, Memory Pressure critical, or Disk ≥ 95%): leading glyph + critical metric value tint to **Coral Red** (`#EF4444`).
  - **Paused:** glyph dims to `45%` opacity with a subtle `pause.fill` badge or `Paused` tooltip.

### Display Presets & Toggles
Users configure individual metric toggles (**CPU**, **Memory**, **Storage**) plus **Label Style** in Settings:

| Label Style | Example (CPU + MEM enabled) | Example (CPU + MEM + SSD enabled) | Notes |
| :--- | :--- | :--- | :--- |
| **Detailed** *(Default)* | `􀜊 CPU 24% · MEM 62%` | `􀜊 CPU 24% · MEM 62% · 461G` | Direct match to the crisp bottom-bar rhythm of the inspiration screenshot. |
| **Compact** | `􀜊 24% · 62%` | `􀜊 24% · 62% · 461G` | Drops text labels for ultra-tight notch MacBooks. |
| **Icon Only** | `􀜊` | `􀜊` | Shows only the `waveform.path.ecg` icon (still tints on Elevated/Critical). |

*Fallback:* If all three metric toggles are turned off, the menu bar automatically shows the `waveform.path.ecg` icon so the app remains reachable.

---

## 3. Popover Architecture & Layout

- **Dimensions:** Fixed width **`368 pt`**, dynamic height constrained between `420 pt` and `660 pt` (scrolls smoothly when content exceeds available vertical space; default `Overview` fits comfortably around `580–620 pt` without cramped scrolling).
- **Window Presentation:** `.menuBarExtraStyle(.window)` with `.windowResizability(.contentSize)` and transparent/translucent system material backdrop so macOS 26 Liquid Glass refracts desktop content naturally.
- **Outer Padding:** `12 pt` horizontal and vertical padding around the root `GlassEffectContainer`, `10 pt` vertical gap between cards.

### 3.1 Top Control Bar (`height: 36 pt`)
Wrapped in a horizontal `GlassEffectContainer(spacing: 8)` with `@Namespace` for smooth Liquid Glass pill morphing (`.glassEffectID`):

- **Left — Mode Switcher Pill:** Segmented Liquid Glass pill with two options: **`Overview`** | **`Processes`**.
  - Active segment uses `.glassEffect(.regular.interactive(), in: Capsule())` with `.glassEffectID("activeTab", in: tabNamespace)` so switching tabs fluidly morphs the glass capsule.
  - Inactive segment: `12.5 pt` Medium, `.secondary` text. Active segment: `12.5 pt` Semibold, `.primary` text.
  - When inside **Settings**, the left side smoothly transitions to a `< Back` glass pill button + `Settings` title (`13 pt` Semibold) so navigation stays lightweight in-popover with zero extra floating windows.
- **Right — Utility Cluster:**
  1. **Refresh Interval Menu** (`Menu` with `.buttonStyle(.glass)`): compact capsule label `Every 2 s` (tabular, `11.5 pt` Medium, muted `.secondary`, or `Paused` in Amber when paused). Dropdown lists presets: `1 s`, `2 s`, `5 s`, `10 s`, `30 s`, `60 s`, `100 s` plus a quick divider & `Adaptive in background` checkmark.
  2. **Pause / Resume Button:** `28 × 28 pt` circular `.buttonStyle(.glass)` icon button (`pause.fill` / `play.fill`, `11 pt`). Active paused state tints subtly with Amber.
  3. **Settings Button:** `28 × 28 pt` circular `.buttonStyle(.glass)` icon button (`gearshape`, `12 pt`), toggles in-popover Settings view.

---

### 3.2 `Overview` Tab Cards

All cards share consistent anatomy:
- Surface: `.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))`
- Internal padding: `14 pt` horizontal, `12 pt` vertical.
- Specular hairline border (`0.5 pt`) for crisp definition in Light and Dark mode.

#### Card 1: CPU
Directly honors the visual hierarchy of the inspiration screenshot:
- **Header Row:**
  - Left stack: Title **`CPU`** (`13.5 pt` Semibold) + subtitle **`Apple M5 Pro · 18 cores`** (`11 pt` Regular, `.secondary` — dynamically read via `sysctl` brand string + physical/logical core count).
  - Right: Hero utilization percentage **`24%`** (`26 pt` Bold, `.monospacedDigit()`, tight tracking `-0.5`, tints Amber ≥75% / Coral ≥90%).
- **Dual-Area Sparkline (`height: 62 pt`):**
  - Renders last **60 samples** in a subtle nested well (`RoundedRectangle(cornerRadius: 10, style: .continuous)` with `.glassEffect(.clear, in: ...)` or subtle `primary.opacity(0.04)` fill + hairline baseline).
  - Stacked area chart (`0–100%` Y-axis):
    - Bottom series: **User %** — Electric Blue (`#3B82F6`) `1.5 pt` stroke + vertical gradient fill (`32% → 4%` opacity).
    - Stacked top series: **System %** — Warm Coral (`#F97316`) `1.5 pt` stroke + vertical gradient fill (`34% → 8%` opacity).
  - Rendered with SwiftUI `Canvas` (not heavy Swift Charts overhead) for sub-millisecond frame cost and 0% idle GPU churn.
- **Legend Row:**
  - Inline horizontal stack (`spacing: 14`): `[6×6 rounded swatch]` `User 18%` · `[6×6 rounded swatch]` `System 6%` (`11 pt` Regular/Medium, `.monospacedDigit()`).
- **Per-Core Bar Strip (`height: 30 pt`):**
  - Equal-width vertical bars (`spacing: 3 pt`, `cornerRadius: 3`) across all logical cores.
  - Each bar has a subtle track (`primary.opacity(0.08)`) and an Electric Blue fill proportional to core utilization (shifts toward Coral above 85%).
  - Caption directly below: `18 cores` (`10.5 pt`, `.tertiary`). Hovering a bar shows a clean `.help` tooltip (`Core 4 · 68%`).
- **Footer Row:**
  - Left: `Load 2.14 · 1.89 · 1.72` (`11 pt`, `.secondary`, `.monospacedDigit()`).
  - Right: `Up 1 d 14 h` (`11 pt`, `.secondary`, `.monospacedDigit()`).

#### Card 2: Memory
- **Header Row:**
  - Left: **`Memory`** (`13.5 pt` Semibold).
  - Right: **`38`** (`22 pt` Bold, `.monospacedDigit()`) + **`of 48 GB`** (`12.5 pt` Regular, `.secondary`, baseline-aligned).
- **Segmented Horizontal Bar (`height: 8 pt`):**
  - Capsule track (`primary.opacity(0.10)`) containing 4 rounded segments separated by `2 pt` gaps:
    1. **App** — Electric Blue (`#3B82F6`)
    2. **Wired** — Warm Coral (`#F97316`)
    3. **Compressed** — Emerald (`#10B981`)
    4. **Cached files** — Amber (`#F59E0B`)
  - Smooth `0.25s easeOut` animation on width updates.
- **2 × 2 Metric Legend Grid (`column spacing: 16 pt`, `row spacing: 6 pt`):**
  - Row 1 Left: `[Blue]` `App` (`.secondary`) — spacer — `14.4 GB` (`.primary` Semibold, `.monospacedDigit()`)
  - Row 1 Right: `[Coral]` `Wired` — spacer — `7.55 GB`
  - Row 2 Left: `[Emerald]` `Compressed` — spacer — `16.0 GB`
  - Row 2 Right: `[Amber]` `Cached files` — spacer — `7.27 GB`
- **Footer Row:**
  - Left: **Memory Pressure Badge** — compact inline status:
    - Nominal: `checkmark.circle.fill` Emerald + `Pressure nominal`
    - Elevated: `exclamationmark.triangle.fill` Amber + `Pressure elevated`
    - Critical: `exclamationmark.octagon.fill` Coral Red + `Pressure critical`
  - Right: `Swap 2.4 GB` (or `Swap 0 B` in `.tertiary` when zero), `.monospacedDigit()`.

#### Card 3: Storage
Clean, focused v0.1 Storage card that captures the Disk card's elegance without unnecessary chart bloat:
- **Header Row:**
  - Left stack: Title **`Storage`** (`13.5 pt` Semibold) + subtitle **`Macintosh HD`** (`11 pt`, `.secondary`, dynamically read from `/` volume name).
  - Right: Optional lightweight live I/O badges stacked cleanly (`11 pt`, `.monospacedDigit()`):
    - `146 MB/s` `read` (Electric Blue dot/tint when active, `.tertiary` at `0 B/s`)
    - `75.8 MB/s` `write` (Warm Coral dot/tint when active, `.tertiary` at `0 B/s`)
    - *(Hidden cleanly if I/O telemetry is unavailable in sandbox or toggled off, falling back to `50% used`.)*
- **Capacity Bar (`height: 8 pt`):**
  - Capsule track (`primary.opacity(0.10)`) with:
    - Primary used segment: Clean Slate-Silver / Accent fill (tints Amber ≥85%, Coral Red ≥95%).
    - Optional subtle translucent secondary segment immediately adjacent for **Purgeable** space (`primary.opacity(0.28)` hatched/muted tint) so the user understands macOS APFS reclaimable space at a glance.
- **Footer Row:**
  - Left: `465 of 926 GB used` (`11 pt`, `.secondary`, `.monospacedDigit()`) + optional compact sub-note `· 32 GB purgeable` (`.tertiary`, shown when purgeable > 1 GB).
  - Right: `461 GB free` (`11 pt` Medium, `.primary`, `.monospacedDigit()`).
- **Extra Mounted Volumes (Conditional):**
  - Only rendered when non-root external/local mounted volumes exist (filters out synthetic APFS snapshots, `/System/Volumes/*`, Time Machine mounts).
  - Compact collapsible disclosure row (`+2 external volumes`) expanding slim single-line rows (`Name` · mini 4pt bar · `Free / Total`).

#### Card 4: Top Processes
- **Header Row:**
  - Left: **`Top processes`** (`13.5 pt` Semibold).
  - Right: Interactive button **`All 412 ›`** (`11.5 pt` Medium, `.secondary`, hover highlights `.primary`) — switches directly to the **`Processes`** tab with glass capsule morph.
- **Table Header (`10.5 pt` Medium, `.tertiary`):**
  - `Name` (flex left) · `CPU %` (`56 pt` right-aligned) · `Memory` (`64 pt` right-aligned)
- **Top 5 Rows (`row height: 24 pt`):**
  - Process Name (`12 pt` Medium, `.primary`, single-line `.truncationMode(.tail)`, optional subtle 14pt app icon or clean text-only alignment matching the screenshot's minimalist sharpness).
  - CPU % (`12 pt` Semibold, `.primary`, `.monospacedDigit()`, tints Amber ≥80% / Coral ≥150%).
  - Memory (`12 pt` Regular, `.secondary`, `.monospacedDigit()`).
  - Hover state: subtle `primary.opacity(0.06)` rounded row highlight (`cornerRadius: 6`); clicking switches to `Processes` tab pre-filtered/focused on that process.

---

### 3.3 `Processes` Tab

Replaces the `Overview` scroll stack inside the same `368 pt` popover when **`Processes`** is active.

- **Filter & Sort Bar (`GlassEffectContainer`, `spacing: 8`):**
  - Left: Compact search field (`.glassEffect(.clear, in: Capsule())`, `magnifyingglass` icon, `Filter processes…`, clear `×` button when non-empty).
  - Right: Sort pill (`CPU` | `Memory`) using a mini Liquid Glass segmented capsule (`11.5 pt` Medium).
- **Process List Card:**
  - Wrapped in a single `.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))` card filling available popover height (`~460 pt`).
  - Sticky column header row: `Name` (with total count pill `412`), `CPU %` (active sort indicator chevron), `Memory`.
  - `LazyVStack` inside `ScrollView` showing top **50** matching processes (keeps scrolling 120fps and memory tiny; footer note `Showing top 50 of 412 processes` when unfiltered).
  - Each row (`height: 28 pt`):
    - Name (`12 pt` Medium) + subtle PID caption on hover or second tiny tag (`PID 4821` in `.help` tooltip to preserve ultra-clean single-line density).
    - CPU % (`12 pt` Semibold, `.monospacedDigit()`, `56 pt` column).
    - Memory (`12 pt` Regular, `.secondary`, `.monospacedDigit()`, `64 pt` column).

---

### 3.4 `Settings` View (In-Popover)

Toggled by the top-right gear button (replaces the tab content cleanly inside the `368 pt` popover, with `< Back` in the header). Uses compact grouped Liquid Glass cards (`.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))`).

1. **Refresh & Efficiency Card**
   - **Sampling Interval:** Segmented/wrap pill selector or clean picker covering exact presets: **`1s`**, **`2s`**, **`5s`**, **`10s`**, **`30s`**, **`60s`**, **`100s`** (Default: **`2s`**).
   - **Adaptive Background Rate** toggle *(Default: ON)*:
     - Helper micro-copy: *"Uses your selected rate while open; relaxes to every 5 s (or your rate if slower) when closed."*
     - **Performance Guidance Callout** (subtle `.clear` glass info strip): concisely answers the `100s` vs overhead question — *"Native Mach polling at 2 s uses <0.3% CPU. Choose 30–100 s for near-zero wakeups on battery."*
   - **Show Disk Read/Write I/O** toggle *(Default: ON)* — allows disabling IOKit disk throughput sampling for minimalists.

2. **Menu Bar Display Card**
   - **Style Picker:** `Detailed` | `Compact` | `Icon Only`
   - **Metric Toggles:**
     - `CPU %` *(Default: ON)*
     - `Memory %` *(Default: ON)*
     - `Storage Free` *(Default: OFF — keeps default menu bar super clean like `CPU 24% · MEM 62%`)*

3. **General Card**
   - **Launch at Login** toggle (backed by `ServiceManagement.SMAppService.mainApp` with graceful fallback notice if running unsigned from Xcode/SPM).
   - **Appearance** segmented control: `System` | `Dark` | `Light` (sets `.preferredColorScheme`).

4. **Footer — App Footprint & Quit Row**
   - Left: **App Footprint Pill** (`.glassEffect(.clear, in: Capsule())`): live self-telemetry badge `Vitals · 0.2% CPU · 28 MB` (`10.5 pt`, `.monospacedDigit()`, `.secondary`), letting the user verify the app's lightweight promise in real time.
   - Right: **`Quit Vitals`** subtle glass button (`⌘Q` shortcut).

---

## 4. Liquid Glass Material & Token System (macOS 26+)

### Glass Hierarchy Rules
Never stack two opaque/heavy glass layers directly without contrast differentiation:
1. **Popover Canvas:** Transparent/system menu bar window backdrop (`MenuBarExtra` `.window` style).
2. **Root Grouping:** Wrap sibling interactive controls and card stacks in `GlassEffectContainer(spacing: 10)` so macOS 26 renders cohesive refraction and enables `.glassEffectID(_:in:)` morphing.
3. **Level 1 — Primary Cards & Floating Controls:**
   - `.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))`
   - Interactive header pills/buttons: `.buttonStyle(.glass)` or `.glassEffect(.regular.interactive(), in: Capsule())`.
4. **Level 2 — Nested Sub-Surfaces (Inside a Card):**
   - Chart wells, search bar, App Footprint pill, status chips: `.glassEffect(.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))` (or `Capsule()`).
   - Avoid `.regular` inside `.regular` — `.clear` keeps text legibility sharp and prevents muddy double-frosting.
5. **Hairline Specular Stroke (Light & Dark Adaptive):**
   - Overlay a `0.5 pt` stroke on cards using a subtle top-leading to bottom-trailing gradient:
     - **Dark Mode:** `white.opacity(0.18)` → `white.opacity(0.05)`
     - **Light Mode:** `white.opacity(0.65)` → `black.opacity(0.08)`

### Spacing Scale
- `4 pt` — tight inline element gap (dot to label, icon to text)
- `8 pt` — control cluster spacing, bar-to-legend gap
- `10 pt` — vertical spacing between cards
- `12 pt` — popover outer margins, card vertical padding
- `14 pt` — card horizontal padding
- `16 pt` — card corner radius, 2×2 legend column gutter

### Typography Scale (SF Pro + `.monospacedDigit()`)
| Role | Size & Weight | Modifiers |
| :--- | :--- | :--- |
| Hero Metric (`92%`, `38`) | `24–26 pt` Bold | `.monospacedDigit()`, `.contentTransition(.numericText())` |
| Card Title (`CPU`, `Memory`) | `13.5 pt` Semibold | `.primary` |
| Segmented Tab / Process Row | `12 pt` Medium / Semibold | `.monospacedDigit()` on numeric columns |
| Menu Bar Item | `12 pt` Medium | `.monospacedDigit()`, fixed separators |
| Subtitles, Legends, Footers | `11 pt` Regular / Medium | `.secondary`, `.monospacedDigit()` |
| Micro Captions (`18 cores`, Footprint) | `10.5 pt` Regular | `.tertiary`, `.monospacedDigit()` |

### Semantic Color Tokens (Dark & Light Adaptive)
All chart/metric hues use high-contrast adaptive pairs so nothing washes out against bright macOS wallpapers in Light Mode or glows harshly in Dark Mode:

| Token | Usage | Dark Mode Hex | Light Mode Hex |
| :--- | :--- | :--- | :--- |
| `metricBlue` | CPU User, Memory App, Disk Read | `#3B82F6` | `#2563EB` |
| `metricCoral` | CPU System, Memory Wired, Disk Write | `#F97316` | `#EA580C` |
| `metricEmerald` | Memory Compressed, Pressure Nominal | `#10B981` | `#059669` |
| `metricAmber` | Memory Cached, Elevated Warning (75–89%) | `#F59E0B` | `#D97706` |
| `metricCritical` | Critical Alert (≥90% / Critical Pressure) | `#EF4444` | `#DC2626` |
| `storageUsed` | Primary Disk Used Bar | `#A1A1AA` | `#52525B` |
| `trackFill` | Bar & Core Strip Track | `white @ 9%` | `black @ 8%` |

---

## 5. Architecture & Swift vs. Rust Benchmarkability

To keep v0.1 pure, fast native Swift while making a future **Rust FFI** collector drop-in benchmarkable with zero UI changes, all telemetry sits behind a strict provider protocol boundary:

### Protocol Boundary (`SystemMetricsProvider`)
- **`SystemSnapshot`** *(Sendable, Equatable value struct)*:
  - `timestamp: Date`
  - `collectionDurationMs: Double` *(measures exact sample latency per provider)*
  - `cpu: CPUSnapshot` (chipName, totalPercent, userPercent, systemPercent, coreUsages: `[Double]`, loadAverage: `(Double, Double, Double)`, uptimeSeconds: `TimeInterval`)
  - `memory: MemorySnapshot` (totalBytes, usedBytes, appBytes, wiredBytes, compressedBytes, cachedBytes, swapUsedBytes, pressure: `MemoryPressure`)
  - `storage: StorageSnapshot` (primaryVolume: `VolumeSnapshot`, extraVolumes: `[VolumeSnapshot]`, readBytesPerSec: `Double?`, writeBytesPerSec: `Double?`)
  - `processes: ProcessSnapshot` (totalCount: `Int`, topProcesses: `[ProcessMetric]`)
  - `appFootprint: AppFootprint` (selfCPUPercent: `Double`, selfResidentBytes: `UInt64`)
- **`SystemMetricsProvider`** *(protocol, `Sendable`)*:
  - `var providerID: String { get }` (e.g., `"swift-darwin-v1"` vs future `"rust-ffi-v1"`)
  - `func collectSnapshot(options: CollectionOptions) async -> SystemSnapshot`
    - `CollectionOptions` includes `includeProcesses: Bool`, `includeDiskIO: Bool`, `includeStorageVolumes: Bool` so background menu-bar-only ticks can skip expensive process enumeration and volume scans!

### Efficiency & Benchmarking Rules for v0.1
1. **v0.1 Implementation (`DarwinMetricsProvider`):** Pure Swift calling Darwin/Mach APIs directly (`host_processor_info`, `host_statistics64`, `sysctl`, `statfs`/`URLResourceValues`, `IOKit` `IOBlockStorageDriver` stats, `libproc` `proc_listallpids` + `proc_pidinfo`, and `task_info` for self-footprint) — zero subprocesses (`top`/`ps`/`df` are **never** spawned).
2. **Tiered Tick Cost:**
   - **Popover closed (Menu Bar only):** skips `libproc` process enumeration completely; only collects CPU + Memory (+ Storage only if `Storage Free` menu bar toggle is enabled, cached for 15 s).
   - **Popover open (`Overview`):** collects CPU, Memory, Disk I/O, Top 5 processes, and Storage (cached every 10 s).
   - **Popover open (`Processes`):** collects full process snapshot sorted by CPU or Memory.
3. **Future Rust Swap:** Because the UI store (`MetricsStore`) consumes only `any SystemMetricsProvider` and every `SystemSnapshot` records `collectionDurationMs` + `appFootprint`, swapping in a `RustFFIMetricsProvider` (via C ABI/UniFFI) requires changing one line at app startup and immediately exposes apples-to-apples CPU%, RSS MB, and collection latency numbers.
