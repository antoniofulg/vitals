#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Vitals"
BUNDLE_ID="com.vitals.menubar"
VERSION="${VERSION:-$(tr -d '[:space:]' < "$ROOT_DIR/VERSION" 2>/dev/null || echo "0.1.1")}"
BUILD_NUM="${BUILD_NUM:-2}"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"

mkdir -p "$DIST_DIR"
STAGING_ROOT="$(mktemp -d "$DIST_DIR/.staging.XXXXXX")"
BACKUP_BUNDLE="$DIST_DIR/.$APP_NAME.backup.$$.app"
cleanup() {
  rm -rf "$STAGING_ROOT"
}
trap cleanup EXIT

STAGED_BUNDLE="$STAGING_ROOT/$APP_NAME.app"
CONTENTS="$STAGED_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

echo "==> Building $APP_NAME ($VERSION) in release configuration..."
cd "$ROOT_DIR"
swift build -c release \
  -Xswiftc -file-prefix-map -Xswiftc "$ROOT_DIR/Sources=Sources"

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: Release binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Staging $APP_NAME.app..."
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
strip -x "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate crisp native Liquid Glass style AppIcon.icns using Swift + AppKit + iconutil
ICONSET_DIR="$STAGING_ROOT/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT_EOF'
import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func drawIcon(pixelSize: Int) -> Data? {
    let s = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Deep graphite/midnight Liquid Glass substrate
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        NSColor(calibratedRed: 0.09, green: 0.13, blue: 0.22, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.11, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
    }

    // Top-leading specular glass sheen
    let sheenColors = [
        NSColor(white: 1.0, alpha: 0.24).cgColor,
        NSColor(white: 1.0, alpha: 0.0).cgColor
    ] as CFArray
    if let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sheenColors, locations: [0, 1]) {
        ctx.drawRadialGradient(
            sheen,
            startCenter: CGPoint(x: rect.minX + rect.width * 0.25, y: rect.maxY - rect.height * 0.18),
            startRadius: 0,
            endCenter: CGPoint(x: rect.minX + rect.width * 0.25, y: rect.maxY - rect.height * 0.18),
            endRadius: rect.width * 0.72,
            options: []
        )
    }

    // Floating inner frosted ring
    let ringInset = rect.width * 0.15
    let ringRect = rect.insetBy(dx: ringInset, dy: ringInset)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.018))
    ctx.strokeEllipse(in: ringRect)

    // Luminous dual-tone ECG pulse waveform (Electric Blue -> Warm Coral)
    let wave = CGMutablePath()
    let cy = rect.midY
    let x0 = rect.minX + rect.width * 0.16
    let w = rect.width * 0.68
    let amp = rect.height * 0.24

    wave.move(to: CGPoint(x: x0, y: cy))
    wave.addLine(to: CGPoint(x: x0 + w * 0.24, y: cy))
    wave.addLine(to: CGPoint(x: x0 + w * 0.34, y: cy - amp * 0.36))
    wave.addLine(to: CGPoint(x: x0 + w * 0.45, y: cy + amp * 1.0))
    wave.addLine(to: CGPoint(x: x0 + w * 0.57, y: cy - amp * 0.72))
    wave.addLine(to: CGPoint(x: x0 + w * 0.68, y: cy + amp * 0.28))
    wave.addLine(to: CGPoint(x: x0 + w * 0.77, y: cy))
    wave.addLine(to: CGPoint(x: x0 + w, y: cy))

    let strokedWave = wave.copy(
        strokingWithWidth: max(1.5, s * 0.062),
        lineCap: .round,
        lineJoin: .round,
        miterLimit: 4
    )
    ctx.saveGState()
    ctx.addPath(strokedWave)
    ctx.clip()
    let waveColors = [
        NSColor(calibratedRed: 0.23, green: 0.51, blue: 0.96, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.98, green: 0.45, blue: 0.09, alpha: 1.0).cgColor
    ] as CFArray
    if let waveGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: waveColors, locations: [0.15, 0.85]) {
        ctx.drawLinearGradient(waveGrad, start: CGPoint(x: x0, y: cy), end: CGPoint(x: x0 + w, y: cy), options: [])
    }
    ctx.restoreGState()
    ctx.restoreGState()

    // Specular rim stroke
    ctx.addPath(squircle)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.26).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (px, filename) in sizes {
    if let data = drawIcon(pixelSize: px) {
        let out = URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename)
        try? data.write(to: out)
    }
}
SWIFT_EOF

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUM</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "==> Signing staged bundle (identity: $SIGN_IDENTITY)..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$STAGED_BUNDLE"
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$STAGED_BUNDLE"
fi
codesign --verify --deep --strict --verbose=2 "$STAGED_BUNDLE"

echo "==> Safely promoting $APP_BUNDLE..."
if [[ -e "$APP_BUNDLE" ]]; then
  mv "$APP_BUNDLE" "$BACKUP_BUNDLE"
fi
if ! mv "$STAGED_BUNDLE" "$APP_BUNDLE"; then
  if [[ -e "$BACKUP_BUNDLE" ]]; then
    if ! mv "$BACKUP_BUNDLE" "$APP_BUNDLE"; then
      echo "Error: Rollback failed; previous bundle preserved at $BACKUP_BUNDLE" >&2
    fi
  fi
  echo "Error: Failed to promote staged bundle" >&2
  exit 1
fi
rm -rf "$BACKUP_BUNDLE"

echo "==> Done! App bundle ready at: $APP_BUNDLE"
echo "    Run with: open \"$APP_BUNDLE\""
