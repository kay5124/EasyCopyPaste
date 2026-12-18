<img src="assets/icon.svg" width="64" height="64" alt="">

# EasyCopyPaste

macOS 選單列截圖與快速貼上工具：截圖自動進「本次批次」並寫入剪貼簿，一鍵把剛剛全部截圖複製給聊天視窗，或從浮動縮圖面板直接拖進去。**只寫剪貼簿、不模擬 ⌘V、不需要輔助使用權限。**

## 快捷鍵（設定頁可改）

| 動作 | 預設 |
| --- | --- |
| 全螢幕截圖（主螢幕） | ⌥⇧1 |
| 焦點視窗截圖 | ⌥⇧2 |
| 框選區域截圖（Esc 取消） | ⌥⇧3 |
| 複製最新截圖 | ⌥⇧V |
| 複製本次批次並歸檔 | ⌥⇧A |
| 顯示／隱藏縮圖面板 | ⌥⇧E |

## 建置

```bash
swift build          # 編譯
swift test           # 單元測試（EasyCopyPasteCore）
bash scripts/build-app.sh   # 產出 dist/EasyCopyPaste.app（ad-hoc 簽名）
```

需求：macOS 14 以上、Xcode（含 Swift 5.10+ 工具鏈）。

第一次截圖時系統會要求「螢幕錄製」權限；ad-hoc 簽名每次重新打包後簽章會變，macOS 可能要求重新授權。

## 資料位置

- 截圖：`~/Library/Application Support/EasyCopyPaste/captures/*.png`
- 索引：`~/Library/Application Support/EasyCopyPaste/index.json`
- 設定（保留張數、快捷鍵）：`UserDefaults`

## 結構

- `Sources/EasyCopyPasteCore`：可測試的核心（`CaptureStore` 歷史／批次／上限淘汰、`PasteboardService` 寫入規則、`ClipboardActions`、`HotKeyConfiguration` 與持久化、`WindowLocator`、`ScreenCaptureCommand`）。
- `Sources/EasyCopyPaste`：AppKit／SwiftUI 介面（選單列、Carbon 全域快捷鍵、HUD、浮動縮圖面板與多檔拖曳、設定頁）。
- `Tests/EasyCopyPasteCoreTests`：XCTest。
- 開發用：`EasyCopyPaste --render-previews <資料夾>` 會離屏把面板與設定頁（深淺色）輸出成 PNG 後結束，不註冊快捷鍵、不開視窗。
