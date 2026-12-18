#!/usr/bin/env bash
# 打包並安裝到 /Applications（Spotlight、啟動台才找得到），然後重新開啟 App。
# 用法：bash scripts/install-app.sh [--skip-build]
#   INSTALL_DIR=~/Applications bash scripts/install-app.sh   # 改裝到使用者的應用程式資料夾
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="EasyCopyPaste"
BUNDLE_ID="${BUNDLE_ID:-app.easycopypaste.EasyCopyPaste}"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
SOURCE_APP="$ROOT/dist/$APP_NAME.app"
TARGET_APP="$INSTALL_DIR/$APP_NAME.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

if [ "${1:-}" != "--skip-build" ]; then
    bash "$ROOT/scripts/build-app.sh"
fi
[ -d "$SOURCE_APP" ] || { echo "找不到 $SOURCE_APP，先跑 scripts/build-app.sh" >&2; exit 1; }

designated_requirement() {
    codesign -dr - "$1" 2>/dev/null | sed -n 's/^designated => //p'
}
OLD_REQUIREMENT=""
[ -d "$TARGET_APP" ] && OLD_REQUIREMENT="$(designated_requirement "$TARGET_APP")"
NEW_REQUIREMENT="$(designated_requirement "$SOURCE_APP")"

echo "==> 關閉執行中的 $APP_NAME"
osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -xq "$APP_NAME" || break
    sleep 0.3
done
pkill -x "$APP_NAME" 2>/dev/null || true

echo "==> 安裝到 $TARGET_APP"
mkdir -p "$INSTALL_DIR"
rm -rf "$TARGET_APP"
ditto "$SOURCE_APP" "$TARGET_APP"
"$LSREGISTER" -f "$TARGET_APP" >/dev/null 2>&1 || true
mdimport "$TARGET_APP" >/dev/null 2>&1 || true

if [ "$OLD_REQUIREMENT" != "$NEW_REQUIREMENT" ]; then
    echo "==> 簽名身分改變，清掉舊的螢幕錄製授權（只影響 $BUNDLE_ID），開啟後請重新授權一次"
    tccutil reset ScreenCapture "$BUNDLE_ID" >/dev/null 2>&1 || true
fi

echo "==> 開啟 $APP_NAME"
open "$TARGET_APP"
echo "完成：可用 Spotlight（⌘Space）搜尋「${APP_NAME}」開啟"
