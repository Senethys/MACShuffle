#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="MACShuffle"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
INSTALL=false
UNIVERSAL=false

for arg in "$@"; do
    case "$arg" in
        --install)
            INSTALL=true
            ;;
        --universal)
            UNIVERSAL=true
            ;;
        -h|--help)
            echo "Usage: ./Scripts/build.sh [--install] [--universal]"
            echo "  --install    Copy MACShuffle.app to /Applications and launch it"
            echo "  --universal  Build a universal Apple Silicon + Intel binary"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

if [ "$(uname -s)" != "Darwin" ]; then
    echo "Error: MACShuffle must be built on macOS (detected $(uname -s))." >&2
    exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
    echo "Error: Swift toolchain not found. Run 'xcode-select --install' first." >&2
    exit 1
fi

echo "==> Building $APP_NAME (release)..."
cd "$ROOT_DIR"

if [ "$UNIVERSAL" = true ]; then
    swift build -c release --arch arm64 --arch x86_64
    BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
else
    swift build -c release
    BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

if [ ! -f "$BIN_PATH" ]; then
    echo "Error: Built executable not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

# Generate native multi-resolution AppIcon.icns
ICON_SRC="$ROOT_DIR/Resources/AppIcon.png"
if [ ! -f "$ICON_SRC" ]; then
    echo "==> Rendering macOS app icon..."
    mkdir -p "$ROOT_DIR/Resources" "$BUILD_DIR"
    ICON_GEN="$BUILD_DIR/make_icon.swift"
    cat << 'ICON_SWIFT' > "$ICON_GEN"
import AppKit

let size = CGSize(width: 1024, height: 1024)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: 1024,
    pixelsHigh: 1024,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let pad: CGFloat = 100
let rect = NSRect(x: pad, y: pad, width: size.width - pad * 2, height: size.height - pad * 2)
let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
let gradient = NSGradient(
    starting: NSColor(calibratedRed: 0.14, green: 0.60, blue: 1.0, alpha: 1.0),
    ending: NSColor(calibratedRed: 0.0, green: 0.36, blue: 0.88, alpha: 1.0)
)
gradient?.draw(in: path, angle: -90)

let config = NSImage.SymbolConfiguration(pointSize: 380, weight: .semibold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "network", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let symbolSize = symbol.size
    let drawRect = NSRect(
        x: (size.width - symbolSize.width) / 2,
        y: (size.height - symbolSize.height) / 2,
        width: symbolSize.width,
        height: symbolSize.height
    )
    symbol.draw(in: drawRect)
}

NSGraphicsContext.restoreGraphicsState()
if let png = rep.representation(using: .png, properties: [:]) {
    try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
ICON_SWIFT
    swift "$ICON_GEN" "$ICON_SRC" || true
    rm -f "$ICON_GEN"
fi

if [ -f "$ICON_SRC" ] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    echo "==> Generating AppIcon.icns..."
    ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
    rm -rf "$ICONSET_DIR"
    mkdir -p "$ICONSET_DIR"

    sips -z 16 16     "$ICON_SRC" --out "$ICONSET_DIR/icon_16x16.png"      >/dev/null
    sips -z 32 32     "$ICON_SRC" --out "$ICONSET_DIR/icon_16x16@2x.png"   >/dev/null
    sips -z 32 32     "$ICON_SRC" --out "$ICONSET_DIR/icon_32x32.png"      >/dev/null
    sips -z 64 64     "$ICON_SRC" --out "$ICONSET_DIR/icon_32x32@2x.png"   >/dev/null
    sips -z 128 128   "$ICON_SRC" --out "$ICONSET_DIR/icon_128x128.png"    >/dev/null
    sips -z 256 256   "$ICON_SRC" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
    sips -z 256 256   "$ICON_SRC" --out "$ICONSET_DIR/icon_256x256.png"    >/dev/null
    sips -z 512 512   "$ICON_SRC" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
    sips -z 512 512   "$ICON_SRC" --out "$ICONSET_DIR/icon_512x512.png"    >/dev/null
    cp "$ICON_SRC"                      "$ICONSET_DIR/icon_512x512@2x.png"

    iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
    rm -rf "$ICONSET_DIR"
fi

echo "==> Ad-hoc code signing bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Created: $APP_BUNDLE"

if [ "$INSTALL" = true ]; then
    echo "==> Installing to /Applications/$APP_NAME.app..."
    pkill -x "$APP_NAME" >/dev/null 2>&1 || true
    rm -rf "/Applications/$APP_NAME.app"
    ditto "$APP_BUNDLE" "/Applications/$APP_NAME.app"
    echo "==> Launching $APP_NAME..."
    open "/Applications/$APP_NAME.app"
    echo "Done! Look for the network icon in your top menu bar."
fi
