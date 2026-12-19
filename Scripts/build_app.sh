#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "Building HydraNotch (release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/HydraNotch"
APP_DIR="$ROOT_DIR/dist/HydraNotch.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/HydraNotch"
chmod +x "$MACOS_DIR/HydraNotch"

# Bundle transparent Hydra logo assets & standalone MediaRemote bridge
cp "$ROOT_DIR/Resources/hydra-logo-full.png" "$RES_DIR/hydra-logo-full.png"
cp "$ROOT_DIR/Resources/hydra-emblem.png" "$RES_DIR/hydra-emblem.png"
cp "$ROOT_DIR/Resources/mediaremote_bridge.pl" "$RES_DIR/mediaremote_bridge.pl"
chmod +x "$RES_DIR/mediaremote_bridge.pl"

echo "Compiling standalone MediaRemote bridge dylib..."
clang -dynamiclib -O2 -fobjc-arc \
    -framework Foundation -framework CoreFoundation \
    -o "$RES_DIR/libHydraMediaRemoteBridge.dylib" \
    "$ROOT_DIR/Scripts/MediaRemoteBridge.m"

# Generate AppIcon.icns directly from background-removed Hydra logo
ICONSET_DIR="$ROOT_DIR/.build/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift -e '
import AppKit
import CoreGraphics

let srcPath = CommandLine.arguments[1]
let outDir = CommandLine.arguments[2]
guard let srcImg = NSImage(contentsOfFile: srcPath),
      let cgSrc = srcImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load \(srcPath)\n", stderr)
    exit(1)
}

let sizes = [16, 32, 128, 256, 512]
for s in sizes {
    for scale in [1, 2] {
        let px = s * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let cg = NSGraphicsContext.current!.cgContext
        cg.clear(CGRect(x: 0, y: 0, width: px, height: px))
        cg.interpolationQuality = .high
        cg.draw(cgSrc, in: CGRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()

        let filename = scale == 1 ? "icon_\(s)x\(s).png" : "icon_\(s)x\(s)@2x.png"
        let png = rep.representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
    }
}
' "$ROOT_DIR/Resources/hydra-logo-full.png" "$ICONSET_DIR"

iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"

cat << 'PLIST' > "$CONTENTS/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>id</string>
    <key>CFBundleExecutable</key>
    <string>HydraNotch</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.farrel.HydraNotch</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>HydraNotch</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.5.0</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCameraUsageDescription</key>
    <string>HydraNotch membutuhkan kamera untuk menampilkan cermin sebelum meeting.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>HydraNotch membaca judul lagu dari Spotify, Apple Music, dan browser YouTube.</string>
    <key>NSLocationUsageDescription</key>
    <string>HydraNotch menggunakan lokasi perangkat Mac untuk menghitung jadwal sholat sesuai kota saat ini.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>HydraNotch menggunakan CoreAudio Process Tap untuk mengatur volume output per aplikasi dan Live Equalizer tanpa mengubah volume master Mac.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR"
echo "Built: $APP_DIR"
PLIST_CHECK=$(plutil -lint "$CONTENTS/Info.plist")
echo "$PLIST_CHECK"

if [[ "${1:-}" == "--install" ]]; then
    INSTALL_PATH="/Applications/HydraNotch.app"
    rm -rf "$INSTALL_PATH"
    ditto "$APP_DIR" "$INSTALL_PATH"
    touch "$INSTALL_PATH"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_PATH" >/dev/null 2>&1 || true
    echo "Installed: $INSTALL_PATH"
fi
