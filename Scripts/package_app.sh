#!/bin/bash
# Build the HFHub.app bundle (release build) and ad-hoc sign it.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

BIN=".build/release/HFHub"
APP="HF Hub.app"

if [ ! -f "$BIN" ]; then
    echo "error: built binary not found at $BIN" >&2
    exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/HFHub"

# App 图标:官方 Hugging Face logo(缺失时从 SVG 生成 icns)
if [ ! -f Assets/AppIcon.icns ]; then
    echo "Generating Assets/AppIcon.icns …"
    ICONSET="$(mktemp -d)/HFHub.iconset"
    QR="$(mktemp -d)"
    mkdir -p "$ICONSET" "$QR"
    place() { swift Scripts/mask_corner.swift "$QR/huggingface-logo-square-light.svg.png" "$ICONSET/$1" 0.2233 0.0977; }
    for n in 16 32 64 128 256 512 1024; do
        qlmanage -t -s "$n" -o "$QR" Assets/huggingface-logo-square-light.svg >/dev/null 2>&1
        case $n in
            16) place icon_16x16.png ;;
            32) place icon_16x16@2x.png
                qlmanage -t -s 32 -o "$QR" Assets/huggingface-logo-square.svg >/dev/null 2>&1
                place icon_32x32.png ;;
            64) place icon_32x32@2x.png ;;
            128) place icon_128x128.png ;;
            256) place icon_128x128@2x.png
                qlmanage -t -s 256 -o "$QR" Assets/huggingface-logo-square.svg >/dev/null 2>&1
                place icon_256x256.png ;;
            512) place icon_256x256@2x.png
                qlmanage -t -s 512 -o "$QR" Assets/huggingface-logo-square.svg >/dev/null 2>&1
                place icon_512x512.png ;;
            1024) place icon_512x512@2x.png ;;
        esac
    done
    iconutil -c icns "$ICONSET" -o Assets/AppIcon.icns
fi
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# 明暗主题 Dock 图标变体(运行时按外观切换)
QR2="$(mktemp -d)"
for variant in light dark; do
    qlmanage -t -s 1024 -o "$QR2" "Assets/huggingface-logo-square-$variant.svg" >/dev/null 2>&1
    case $variant in
        light) swift Scripts/mask_corner.swift "$QR2/huggingface-logo-square-light.svg.png" "$APP/Contents/Resources/AppIconLight.png" 0.2233 0.0977 ;;
        dark)  swift Scripts/mask_corner.swift "$QR2/huggingface-logo-square-dark.svg.png"  "$APP/Contents/Resources/AppIconDark.png"  0.2233 0.0977 ;;
    esac
done

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>HF Hub</string>
    <key>CFBundleDisplayName</key>
    <string>HF Hub</string>
    <key>CFBundleIdentifier</key>
    <string>local.hfhub.HFHub</string>
    <key>CFBundleExecutable</key>
    <string>HFHub</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>27.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Local graphical client wrapping the Hugging Face CLI.</string>
</dict>
</plist>
PLIST

# 版本号:单一来源为仓库根目录 VERSION 文件(如 1.0.0)
VERSION="$( (cat VERSION 2>/dev/null || true) | tr -d '[:space:]' )"
[ -n "$VERSION" ] || VERSION="1.0.0"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
echo "Version: $VERSION"

codesign --force --sign - "$APP"

echo "Built: $APP"
