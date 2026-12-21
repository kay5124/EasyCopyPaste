#!/usr/bin/env bash
# 建置 dist/EasyCopyPaste.app：release 編譯 → 組 bundle → assets/icon.png 轉 AppIcon.icns（檢查角落透明）→ Info.plist → 簽名 → 驗證結構。
# 簽名：SIGN_IDENTITY 未指定時自動用鑰匙圈裡第一個「Apple Development」憑證；找不到才退回 ad-hoc。
# ad-hoc 簽名每次打包都不同，macOS 會把「螢幕錄製」授權當成另一個 App，需重新授權。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="EasyCopyPaste"
BUNDLE_ID="${BUNDLE_ID:-app.easycopypaste.EasyCopyPaste}"
VERSION="${VERSION:-1.2.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
MIN_MACOS="14.0"
DIST_DIR="$ROOT/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
ICON_PNG="$ROOT/assets/icon.png"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> swift build -c release"
swift build -c release --product "$APP_NAME"
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "==> 組裝 $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod 755 "$APP_DIR/Contents/MacOS/$APP_NAME"

echo "==> 由 assets/icon.png 產生 AppIcon.icns"
[ -s "$ICON_PNG" ] || { echo "找不到圖示來源 $ICON_PNG" >&2; exit 1; }
[ "$(sips -g pixelWidth -g pixelHeight "$ICON_PNG" | awk '/pixel/ {print $2}' | sort -u)" = "1024" ] \
    || { echo "$ICON_PNG 必須是 1024×1024" >&2; exit 1; }
ICONSET="$WORK_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
for spec in 16:icon_16x16 32:icon_16x16@2x 32:icon_32x32 64:icon_32x32@2x 128:icon_128x128 \
    256:icon_128x128@2x 256:icon_256x256 512:icon_256x256@2x 512:icon_512x512 1024:icon_512x512@2x; do
    sips -z "${spec%%:*}" "${spec%%:*}" "$ICON_PNG" --out "$ICONSET/${spec#*:}.png" >/dev/null
done
xcrun swiftc -O "$ROOT/scripts/check-icon.swift" -o "$WORK_DIR/check-icon"
"$WORK_DIR/check-icon" "$ICON_PNG" "$ICONSET"/*.png || { echo "圖示角落必須透明（alpha=0），否則 Dock 會出現方框" >&2; exit 1; }
iconutil -c icns "$ICONSET" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

echo "==> 寫入 Info.plist"
cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_TW</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>zh-Hant</string>
    </array>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MIN_MACOS</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -n 1)"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [ "$SIGN_IDENTITY" = "-" ]; then
    echo "==> ad-hoc 簽名（找不到 Apple Development 憑證；每次重新打包都要重新授權螢幕錄製）"
else
    echo "==> 以固定憑證簽名：$SIGN_IDENTITY"
fi
codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" --timestamp=none "$APP_DIR"

echo "==> 驗證 bundle"
fail() { echo "驗證失敗：$1" >&2; exit 1; }
[ -x "$APP_DIR/Contents/MacOS/$APP_NAME" ] || fail "缺少可執行檔"
[ -s "$APP_DIR/Contents/Resources/AppIcon.icns" ] || fail "缺少 AppIcon.icns"
plutil -lint "$APP_DIR/Contents/Info.plist" >/dev/null || fail "Info.plist 格式錯誤"
[ "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$APP_DIR/Contents/Info.plist")" = "true" ] || fail "LSUIElement 不是 true"
file "$APP_DIR/Contents/MacOS/$APP_NAME" | grep -q "Mach-O" || fail "可執行檔不是 Mach-O"
codesign --verify --strict --verbose=1 "$APP_DIR" || fail "簽名驗證失敗"

echo "完成：$APP_DIR"
echo "    架構：$(lipo -archs "$APP_DIR/Contents/MacOS/$APP_NAME")"
echo "    版本：$VERSION ($BUILD_NUMBER)  Bundle ID：$BUNDLE_ID"
REQUIREMENT="$(codesign -dr - "$APP_DIR" 2>&1 | sed -n 's/^designated => //p')"
echo "    簽名：${REQUIREMENT:-ad-hoc（每次打包都不同，需重新授權螢幕錄製）}"
