import AppKit
import CoreGraphics
import SwiftUI
import VitalsCore

/// Renders a crisp Retina `@2x` composite `NSImage` for the macOS `MenuBarExtra` status item.
/// Rendering into a single `NSImage` guarantees 100% faithful rendering of multiple circular progress
/// gauges (with embedded micro-icons and optional tabular percentages) inside `NSStatusBarButton`,
/// with native Light/Dark template vibrancy when nominal and semantic Amber/Coral tinting when alerted.
@MainActor
public enum MenuBarRenderer {
    private struct CacheKey: Equatable {
        let presentation: MenuBarPresentation
        let isDark: Bool
    }

    private static var lastKey: CacheKey?
    private static var lastImage: NSImage?

    public static func renderImage(
        for presentation: MenuBarPresentation,
        colorScheme: ColorScheme
    ) -> NSImage {
        let isDark = (colorScheme == .dark)
        let key = CacheKey(presentation: presentation, isDark: isDark)
        if key == lastKey, let cached = lastImage {
            return cached
        }

        let image = buildImage(for: presentation, isDark: isDark)
        lastKey = key
        lastImage = image
        return image
    }

    private static func buildImage(
        for presentation: MenuBarPresentation,
        isDark: Bool
    ) -> NSImage {
        let height: CGFloat = 22
        let scale: CGFloat = 2.0

        // Use native macOS template rendering when everything is nominal (adapts automatically to menu bar wallpaper);
        // switch to full-color rendering only when an alert tint (Amber/Red) is active.
        let hasAlertTint = !presentation.isPaused && (
            presentation.overallHealth != .normal ||
            presentation.segments.contains { $0.health != .normal }
        )
        let useTemplate = !hasAlertTint

        let baseColor: NSColor
        if useTemplate {
            baseColor = NSColor.black
        } else {
            baseColor = isDark ? NSColor.white : NSColor.black
        }
        let globalAlpha: CGFloat = presentation.isPaused ? 0.45 : 1.0

        // Determine layout mode
        let useRings = (presentation.style == .rings || presentation.style == .detailed) && !presentation.segments.isEmpty
        let showRingValue = (presentation.style == .detailed)

        let width: CGFloat
        if useRings {
            width = measureRingsWidth(
                segments: presentation.segments,
                showValue: showRingValue,
                isPaused: presentation.isPaused
            )
        } else if presentation.style == .compact && !presentation.segments.isEmpty {
            width = measureCompactTextWidth(segments: presentation.segments)
        } else {
            width = 20
        }

        let pixelW = max(1, Int(ceil(width * scale)))
        let pixelH = Int(height * scale)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return NSImage(size: NSSize(width: width, height: height))
        }
        rep.size = NSSize(width: width, height: height)

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current = nsCtx
        if let cg = nsCtx?.cgContext {
            cg.setAllowsAntialiasing(true)
            cg.setShouldAntialias(true)
            cg.setShouldSmoothFonts(true)

            if useRings {
                drawRingsStrip(
                    in: cg,
                    height: height,
                    segments: presentation.segments,
                    showValue: showRingValue,
                    isPaused: presentation.isPaused,
                    baseColor: baseColor,
                    isDark: isDark,
                    useTemplate: useTemplate,
                    globalAlpha: globalAlpha
                )
            } else if presentation.style == .compact && !presentation.segments.isEmpty {
                drawCompactStrip(
                    in: cg,
                    height: height,
                    presentation: presentation,
                    baseColor: baseColor,
                    isDark: isDark,
                    useTemplate: useTemplate,
                    globalAlpha: globalAlpha
                )
            } else {
                let symbolName = presentation.isPaused ? "pause.circle" : "waveform.path.ecg"
                let tint = colorForHealth(presentation.overallHealth, baseColor: baseColor, isDark: isDark, useTemplate: useTemplate)
                drawSymbol(
                    named: symbolName,
                    pointSize: 13.5,
                    weight: .medium,
                    centeredAt: CGPoint(x: width / 2, y: height / 2),
                    color: tint.withAlphaComponent(globalAlpha)
                )
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: NSSize(width: width, height: height))
        img.addRepresentation(rep)
        img.isTemplate = useTemplate
        return img
    }

    // MARK: - Circular Ring Gauges Layout & Drawing

    private static let ringDiameter: CGFloat = 17.0
    private static let ringGap: CGFloat = 6.0
    private static let ringToValueGap: CGFloat = 4.0
    private static let valueSlotWidth: CGFloat = 30.0
    private static let detailedSegmentGap: CGFloat = 8.0
    private static let pausedBadgeWidth: CGFloat = 12.0

    private static func measureRingsWidth(
        segments: [MenuBarPresentation.Segment],
        showValue: Bool,
        isPaused: Bool
    ) -> CGFloat {
        let count = CGFloat(segments.count)
        let padX: CGFloat = 2.0
        let pauseExtra: CGFloat = isPaused ? (pausedBadgeWidth + 4.0) : 0.0
        if showValue {
            let itemW = ringDiameter + ringToValueGap + valueSlotWidth
            return padX * 2 + pauseExtra + count * itemW + max(0, count - 1) * detailedSegmentGap
        } else {
            return padX * 2 + pauseExtra + count * ringDiameter + max(0, count - 1) * ringGap
        }
    }

    private static func drawRingsStrip(
        in cg: CGContext,
        height: CGFloat,
        segments: [MenuBarPresentation.Segment],
        showValue: Bool,
        isPaused: Bool,
        baseColor: NSColor,
        isDark: Bool,
        useTemplate: Bool,
        globalAlpha: CGFloat
    ) {
        var cursorX: CGFloat = 2.0
        let centerY = height / 2.0

        if isPaused {
            drawSymbol(
                named: "pause.fill",
                pointSize: 8.5,
                weight: .bold,
                centeredAt: CGPoint(x: cursorX + pausedBadgeWidth / 2.0, y: centerY),
                color: baseColor.withAlphaComponent(0.75)
            )
            cursorX += pausedBadgeWidth + 4.0
        }

        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

        for (index, segment) in segments.enumerated() {
            let center = CGPoint(x: cursorX + ringDiameter / 2.0, y: centerY)
            let activeColor = colorForHealth(
                segment.health,
                baseColor: baseColor,
                isDark: isDark,
                useTemplate: useTemplate
            )

            drawCircularGauge(
                in: cg,
                center: center,
                diameter: ringDiameter,
                progress: segment.progress,
                symbolName: symbolName(for: segment.kind),
                accentColor: activeColor,
                trackColor: baseColor,
                alpha: globalAlpha
            )

            cursorX += ringDiameter

            if showValue {
                cursorX += ringToValueGap
                let valueRect = CGRect(x: cursorX, y: (height - 15.0) / 2.0, width: valueSlotWidth, height: 15.0)
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .right
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: valueFont,
                    .foregroundColor: activeColor.withAlphaComponent(globalAlpha),
                    .paragraphStyle: paragraph
                ]
                NSString(string: segment.valueText).draw(in: valueRect, withAttributes: attrs)
                cursorX += valueSlotWidth
                if index < segments.count - 1 {
                    cursorX += detailedSegmentGap
                }
            } else if index < segments.count - 1 {
                cursorX += ringGap
            }
        }
    }

    private static func drawCircularGauge(
        in cg: CGContext,
        center: CGPoint,
        diameter: CGFloat,
        progress: Double,
        symbolName: String,
        accentColor: NSColor,
        trackColor: NSColor,
        alpha: CGFloat
    ) {
        let trackWidth: CGFloat = 1.85
        let arcWidth: CGFloat = 2.05
        let radius = (diameter - arcWidth) / 2.0

        // 1. Subtle 360° background track
        cg.saveGState()
        cg.setStrokeColor(trackColor.withAlphaComponent(0.24 * alpha).cgColor)
        cg.setLineWidth(trackWidth)
        cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.strokePath()
        cg.restoreGState()

        // 2. Crisp rounded-cap clockwise progress arc from 12 o'clock
        // In macOS NSGraphicsContext (non-flipped, +Y is up), 12 o'clock is +pi/2 and clockwise decreases angle.
        let clamped = progress.isFinite ? min(1.0, max(0.0, progress)) : 0.0
        if clamped > 0.005 {
            let sweep = max(0.04, clamped) * (.pi * 2.0)
            let startAngle = CGFloat.pi / 2.0
            let endAngle = startAngle - CGFloat(sweep)

            cg.saveGState()
            cg.setStrokeColor(accentColor.withAlphaComponent(alpha).cgColor)
            cg.setLineWidth(arcWidth)
            cg.setLineCap(.round)
            cg.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
            cg.strokePath()
            cg.restoreGState()
        }

        // 3. Crisp micro-icon centered inside the ring
        drawSymbol(
            named: symbolName,
            pointSize: 7.4,
            weight: .bold,
            centeredAt: center,
            color: accentColor.withAlphaComponent(0.92 * alpha)
        )
    }

    // MARK: - Compact Text Mode Layout & Drawing

    private static func measureCompactTextWidth(segments: [MenuBarPresentation.Segment]) -> CGFloat {
        let iconW: CGFloat = 18.0
        let count = CGFloat(segments.count)
        let sepW: CGFloat = 11.0
        return 2.0 + iconW + 4.0 + count * valueSlotWidth + max(0, count - 1) * sepW + 2.0
    }

    private static func drawCompactStrip(
        in cg: CGContext,
        height: CGFloat,
        presentation: MenuBarPresentation,
        baseColor: NSColor,
        isDark: Bool,
        useTemplate: Bool,
        globalAlpha: CGFloat
    ) {
        let centerY = height / 2.0
        var cursorX: CGFloat = 2.0
        let iconTint = colorForHealth(presentation.overallHealth, baseColor: baseColor, isDark: isDark, useTemplate: useTemplate)
        let iconName = presentation.isPaused ? "pause.circle" : "waveform.path.ecg"
        drawSymbol(
            named: iconName,
            pointSize: 12.5,
            weight: .medium,
            centeredAt: CGPoint(x: cursorX + 9.0, y: centerY),
            color: iconTint.withAlphaComponent(globalAlpha)
        )
        cursorX += 22.0

        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        let sepAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: baseColor.withAlphaComponent(0.45 * globalAlpha)
        ]

        for (index, segment) in presentation.segments.enumerated() {
            if index > 0 {
                let sepRect = CGRect(x: cursorX, y: (height - 15.0) / 2.0, width: 11.0, height: 15.0)
                NSString(string: " · ").draw(in: sepRect, withAttributes: sepAttrs)
                cursorX += 11.0
            }
            let segColor = colorForHealth(segment.health, baseColor: baseColor, isDark: isDark, useTemplate: useTemplate)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: segColor.withAlphaComponent(globalAlpha),
                .paragraphStyle: paragraph
            ]
            let valueRect = CGRect(x: cursorX, y: (height - 15.0) / 2.0, width: valueSlotWidth, height: 15.0)
            NSString(string: segment.valueText).draw(in: valueRect, withAttributes: attrs)
            cursorX += valueSlotWidth
        }
    }

    // MARK: - Helpers

    private static func symbolName(for kind: MenuBarPresentation.MetricKind) -> String {
        switch kind {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .storage: return "internaldrive"
        }
    }

    private static func colorForHealth(
        _ health: HealthLevel,
        baseColor: NSColor,
        isDark: Bool,
        useTemplate: Bool
    ) -> NSColor {
        if useTemplate { return baseColor }
        switch health {
        case .normal:
            return baseColor
        case .elevated:
            return isDark
                ? NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 1.0)
                : NSColor(srgbRed: 0.85, green: 0.47, blue: 0.02, alpha: 1.0)
        case .critical:
            return isDark
                ? NSColor(srgbRed: 0.94, green: 0.27, blue: 0.27, alpha: 1.0)
                : NSColor(srgbRed: 0.86, green: 0.15, blue: 0.15, alpha: 1.0)
        }
    }

    private static func drawSymbol(
        named name: String,
        pointSize: CGFloat,
        weight: NSFont.Weight,
        centeredAt center: CGPoint,
        color: NSColor
    ) {
        let baseConfig = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        let colorConfig = NSImage.SymbolConfiguration(paletteColors: [color])
        let config = baseConfig.applying(colorConfig)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else {
            return
        }
        let sz = symbol.size
        let rect = NSRect(
            x: center.x - sz.width / 2.0,
            y: center.y - sz.height / 2.0,
            width: sz.width,
            height: sz.height
        )
        symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }
}
