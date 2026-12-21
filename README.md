<p align="right">繁體中文 | <a href="README.en.md">English</a></p>

<p align="center">
  <img src="docs/images/logo.png" width="128" height="128" alt="EasyCopyPaste App 圖示">
</p>

<h1 align="center">EasyCopyPaste</h1>

<p align="center">
  <strong>連拍幾張截圖，一個快捷鍵全部複製，直接貼進聊天視窗。</strong><br>
  原生 macOS 選單列 App。截圖與剪貼簿 100% 本機處理、零遙測、不需要輔助使用權限；<br>
  僅內建的自動檢查更新（每 10 分鐘查一次 GitHub Releases，可在設定中關閉）會對外查詢版本號。
</p>

<p align="center">
  <a href="https://github.com/kay5124/EasyCopyPaste/actions/workflows/ci.yml"><img src="https://github.com/kay5124/EasyCopyPaste/actions/workflows/ci.yml/badge.svg" alt="CI 狀態"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111111?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/SwiftPM-ready-F05138?logo=swift&logoColor=white" alt="Swift Package Manager">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-3B82F6" alt="MIT 授權"></a>
  <img src="https://img.shields.io/badge/Accessibility%20permission-not%20required-22A06B" alt="不需要輔助使用權限">
</p>

<p align="center">
  <img src="docs/images/panel-dark.png" width="400" alt="深色模式的浮動縮圖面板，全部歷史 4 張依拍攝順序標 #1 到 #4，已勾選兩張">
  &nbsp;
  <img src="docs/images/panel-light.png" width="400" alt="淺色模式的浮動縮圖面板，全部歷史 4 張標 #1 到 #4，上方有刪除全部按鈕">
</p>

## 為什麼要用 EasyCopyPaste？

在聊天裡分享好幾張截圖，通常得這樣做：截一張、切過去貼、切回來、再截一張……EasyCopyPaste 把它變成一條流程：

1. **連續截圖。** 每張截圖都會自動進入「本次批次」，並立刻寫入剪貼簿。
2. **一鍵複製整批。** 按 <kbd>⌥</kbd><kbd>⇧</kbd><kbd>A</kbd>，本次批次的所有截圖依拍攝順序（舊→新）一次放上剪貼簿。
3. **按 <kbd>⌘</kbd><kbd>V</kbd> 貼上。** 聊天 App 一次收到全部截圖；這一批同時自動歸檔，下一輪從乾淨的批次開始。

它不模擬任何按鍵，也不讀取你的剪貼簿歷史，只在你要求時「寫入」剪貼簿。所以不需要輔助使用權限，只需要每個截圖工具都要的「螢幕錄製」權限。

## 功能

- **三種截圖模式**
  - **全螢幕**：截滑鼠所在的那個螢幕，接外接螢幕也截得對。
  - **焦點視窗**：截前景 App 的視窗，不會截到 EasyCopyPaste 自己的面板或提示。
  - **框選區域**：互動框選；按 <kbd>Esc</kbd> 取消時不會留下空紀錄或空檔。
- **本次批次與自動歸檔。** 新截圖會加入本次批次；複製整批後自動歸檔，所有截圖仍保留在歷史裡，之後可以再貼或再拖。
- **只寫剪貼簿，不搶焦點。** 單張同時寫入 PNG 圖片資料與檔案 URL；多張依拍攝順序寫入檔案 URL。提示以不啟用 App 的 HUD 顯示。
- **浮動縮圖面板**（<kbd>⌥</kbd><kbd>⇧</kbd><kbd>E</kbd>）。不啟用 App 的 `NSPanel`，分成「本次批次」與「全部歷史」。可以拖一張或多張縮圖，直接丟進任何接受圖片檔的聊天 App 或編輯器（每張都是真實的 PNG 檔案 URL）。點面板以外的地方就會自動收起。
  - **開在你正在用的螢幕。** 每次開啟都會出現在前景視窗所在的螢幕（多螢幕、外接螢幕都適用）；從選單列開啟時，出現在你點的那條選單列的螢幕。調過的面板大小會保留。
  - **拍攝順序編號。** 每張縮圖左下角標 `#1`（最早）到 `#N`（最新），就是複製全部、複製所選與多張拖曳時的貼上順序。「本次批次」只為本次批次編號，「全部歷史」為全部截圖編號。
- **放大預覽與標註編輯。** 雙擊縮圖、按縮圖右上角的放大按鈕、右鍵選「放大預覽與編輯」、勾選後按 <kbd>Space</kbd>，或從選單列「編輯最新截圖…」開啟編輯視窗。視窗開在你正在用的螢幕中央，會自動收起縮圖面板以免擋住畫布。
  - **縮放與切換。** 符合視窗、100% 原始尺寸、<kbd>⌘</kbd><kbd>+</kbd>／<kbd>⌘</kbd><kbd>−</kbd>、雙指縮放或 <kbd>⌘</kbd>＋滾輪；放大後可捲動或按住 <kbd>Space</kbd> 拖曳平移。頂部顯示 `#N`、拍攝時間與來源，用 <kbd>←</kbd>／<kbd>→</kbd> 切換上一張／下一張。
  - **11 種標註工具。** 選取／移動、畫筆、螢光筆、箭頭、矩形框、圓形／橢圓、直線、文字（支援中文輸入法與多行，自帶底框在深淺色截圖上都清楚）、馬賽克（真正像素化，存檔後無法還原）、步驟序號（自動遞增 1、2、3…）、裁切（可拖曳四邊四角，顯示像素尺寸）。8 色高對比調色盤，細／中／粗三檔同時控制線寬與字級；選取已畫的標註再點顏色或粗細可直接改樣式。
  - **復原與存檔。** 完整復原／重做（含移動、刪除、清除全部與裁切）。一律以原圖真實像素輸出（Retina 截圖維持 2x 與原 DPI）。「儲存並複製」覆寫原截圖（同一張、`#N` 不變、縮圖立即更新）並放上剪貼簿；「另存為新張」保留原圖、把結果加入本次批次；「複製」只寫剪貼簿不改檔。有未儲存的編輯時，關閉或切換前會先詢問。
- **勾選、複製、刪除。** 點擊勾選，並支援 <kbd>⌘</kbd><kbd>A</kbd>、<kbd>⌘</kbd><kbd>C</kbd>、<kbd>⌫</kbd>、右鍵選單。兩個分頁都直接有「刪除全部」按鈕，按下後需再確認一次：「本次批次」只刪本次批次（不動已歸檔的歷史），「全部歷史」則清空全部。刪除紀錄會一併刪除 PNG 檔。
- **自動上限淘汰。** 只保留最新 *N* 張（預設 20 張，可設 5～200）。超過時自動刪除最舊的截圖與檔案；調低上限時也會立即生效。
- **自訂全域快捷鍵。** 具衝突檢查，可單項或全部恢復預設。
- **自動檢查更新（可關閉）。** 預設每 10 分鐘向 GitHub Releases 查一次最新版本號（支援 ETag，沒有變動時不扣查詢額度）。有新版本時，選單列最上方會出現「有新版本 — 前往下載…」，設定頁可看更新摘要、前往下載頁或略過這個版本；也能隨時從選單列「檢查更新…」手動檢查。只開啟瀏覽器到 Release 頁，不會自動下載或覆蓋 App。

<p align="center">
  <img src="docs/images/editor-dark.png" width="720" alt="深色模式的預覽與編輯視窗：左側標註工具列，畫布上有馬賽克遮住的側欄、紅框與步驟編號 1、2、箭頭與文字標註，底部為調色盤、粗細與儲存並複製按鈕">
</p>

<p align="center">
  <img src="docs/images/settings.png" width="520" alt="設定視窗：保存張數、全域快捷鍵、截圖資料夾、權限狀態與軟體更新">
</p>

## 快捷鍵

| 動作 | 預設快捷鍵 |
| --- | --- |
| 全螢幕截圖（滑鼠所在螢幕） | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>1</kbd> |
| 焦點視窗截圖 | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>2</kbd> |
| 框選區域截圖（<kbd>Esc</kbd> 取消） | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>3</kbd> |
| 複製最新截圖 | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>V</kbd> |
| 複製本次批次並歸檔 | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>A</kbd> |
| 顯示／隱藏縮圖面板 | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>E</kbd> |

預覽與編輯視窗內的快捷鍵（輸入文字時不會觸發單鍵工具與方向鍵）：

| 動作 | 快捷鍵 |
| --- | --- |
| 選取／移動、畫筆、螢光筆、箭頭、矩形、橢圓、直線、文字、馬賽克、步驟序號、裁切 | <kbd>V</kbd> <kbd>P</kbd> <kbd>H</kbd> <kbd>A</kbd> <kbd>R</kbd> <kbd>O</kbd> <kbd>L</kbd> <kbd>T</kbd> <kbd>M</kbd> <kbd>N</kbd> <kbd>C</kbd> |
| 上一張／下一張 | <kbd>←</kbd>／<kbd>→</kbd> |
| 放大／縮小／符合視窗 | <kbd>⌘</kbd><kbd>+</kbd>／<kbd>⌘</kbd><kbd>−</kbd>／<kbd>⌘</kbd><kbd>0</kbd> |
| 平移 | 按住 <kbd>Space</kbd> 拖曳 |
| 復原／重做 | <kbd>⌘</kbd><kbd>Z</kbd>／<kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> |
| 刪除選取的標註 | <kbd>⌫</kbd> |
| 確認文字 | <kbd>⌘</kbd><kbd>↵</kbd> 或點畫布空白處 |
| 套用裁切／取消裁切 | <kbd>↵</kbd>／<kbd>Esc</kbd> |
| 儲存並複製／複製 | <kbd>⌘</kbd><kbd>S</kbd>／<kbd>⌘</kbd><kbd>C</kbd> |
| 關閉 | <kbd>Esc</kbd> 或 <kbd>⌘</kbd><kbd>W</kbd> |

畫矩形、橢圓時按住 <kbd>⇧</kbd> 鎖成正方形／正圓，畫直線、箭頭時鎖 45° 角。

所有全域快捷鍵都能在**設定**中更改。快捷鍵使用 Carbon `RegisterEventHotKey` 註冊，不需要輔助使用權限。部分 macOS 版本會拒絕註冊只用 <kbd>⌥</kbd> 或 <kbd>⌥</kbd><kbd>⇧</kbd> 的組合；遇到時設定頁會顯示錯誤，改成加上 <kbd>⌃</kbd> 或 <kbd>⌘</kbd> 即可。

## 安裝

### 從原始碼編譯並安裝（建議）

需求：macOS 14 Sonoma 以上，以及 Xcode 15.3 以上（Swift 5.10 以上）。

```bash
git clone https://github.com/kay5124/EasyCopyPaste.git
cd EasyCopyPaste
bash scripts/install-app.sh
```

`install-app.sh` 會編譯 release 版、組裝並簽名 `EasyCopyPaste.app`、安裝到 `/Applications`、註冊 Spotlight，然後啟動 App。想只裝給自己這個使用者，可以加上 `INSTALL_DIR=~/Applications`。

只打包、不安裝：

```bash
bash scripts/build-app.sh   # 產出 dist/EasyCopyPaste.app
```

### 螢幕錄製權限與程式碼簽名

第一次截圖時，系統會要求在「系統設定 › 隱私權與安全性 › 螢幕錄製」授權。授權後請結束並重新開啟 App。

macOS 把這個權限綁在 App 的簽名上：

- 鑰匙圈裡有 **Apple Development** 憑證時（任何登入 Xcode 的免費 Apple ID 都有），腳本會自動使用。簽名固定，重新打包後權限不會失效。
- 沒有憑證時改用 **ad-hoc 簽名**，macOS 會把每次重新打包都當成新 App，需要重新授權。也可以用 `SIGN_IDENTITY="你的憑證名稱"` 指定憑證。

### 預先編譯的版本

每個版本標籤都會在 [Releases](https://github.com/kay5124/EasyCopyPaste/releases) 發佈 `EasyCopyPaste-vX.Y.Z-macos.zip` 與 `SHA256SUMS.txt`。這些版本是 ad-hoc 簽名、尚未經過公證，第一次開啟請對 App 按右鍵選「打開」，或執行：

```bash
xattr -dr com.apple.quarantine /Applications/EasyCopyPaste.app
```

已規劃提供經過公證的版本與 Homebrew Cask。

## 架構

| 模組 | 職責 | 測試方式 |
| --- | --- | --- |
| `EasyCopyPasteCore` | 可注入相依的純邏輯：`CaptureStore`（歷史、批次、上限淘汰、`index.json` 持久化與自我修復）、`PasteboardService` 與 `ClipboardActions`（剪貼簿寫入規則）、`HotKeyConfiguration`（預設值、衝突、持久化）、`WindowLocator` 與 `DisplayLocator`（擷取目標選擇）、`ScreenCaptureCommand`（`screencapture` 參數）、`SemanticVersion` 與 `UpdateChecker`（版本比對、GitHub Releases 查詢與 ETag 快取、略過與提醒規則、下載網址白名單）、`AnnotationDocument` 與 `AnnotationRenderer`（標註、選取、裁切、復原重做、原解析度渲染與馬賽克）。 | XCTest（`Tests/EasyCopyPasteCoreTests`），使用暫存資料夾與記憶體假物件 |
| `EasyCopyPaste` | AppKit 與 SwiftUI 介面層：選單列、Carbon 快捷鍵、HUD、支援多檔 `NSDraggingSource` 的浮動面板、預覽與編輯視窗、設定視窗、更新檢查排程與提示、`screencapture` 程序執行、`os.Logger` 診斷日誌。 | 編譯檢查加人工驗證；`--render-previews` 可離屏渲染介面 |

資料存放在 `~/Library/Application Support/EasyCopyPaste/`（`captures/*.png` 與 `index.json`），設定存在 `UserDefaults`。

## 開發與測試

```bash
swift build          # 除錯版編譯
swift test           # EasyCopyPasteCore 單元測試
bash scripts/build-app.sh
```

診斷日誌（快捷鍵註冊結果、收到的快捷鍵、`screencapture` 結束碼）：

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "app.easycopypaste"'
```

不開視窗、不註冊快捷鍵，把介面渲染成 PNG，方便檢查 UI 改動（加 `--sample-data` 改用暫存目錄裡的中性假截圖，不讀你的真實截圖）：

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --render-previews /tmp/ecp-previews --sample-data
```

重新產生 README 截圖（一律用假截圖，只寫出 `panel-light.png`、`panel-dark.png` 與 `editor-dark.png`）：

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --render-readme-images docs/images
```

不開視窗、不動系統剪貼簿，用暫存目錄的假截圖實跑編輯器的多螢幕定位、儲存並複製、另存為新張、複製與縮圖刷新，結果寫進 `verify-report.txt`（全部通過才以 0 結束）：

```bash
dist/EasyCopyPaste.app/Contents/MacOS/EasyCopyPaste --verify-editor /tmp/ecp-verify
```

## 參與貢獻

歡迎回報問題、提出想法或送 Pull Request。開發環境、架構邊界與 PR 檢查清單請看 [CONTRIBUTING.md](CONTRIBUTING.md)，並請遵守[行為準則](CODE_OF_CONDUCT.md)。安全性問題請看 [SECURITY.md](SECURITY.md)。

### 規劃方向

特別歡迎以下方向的貢獻：

- [ ] 英文介面與在地化流程（String Catalog）
- [ ] Homebrew Cask 與經過公證的版本
- [ ] 開機自動啟動（`SMAppService`）
- [ ] 選用的自動貼上（需使用者主動開啟並授權輔助使用）
- [ ] 一次截下所有螢幕

## 授權

EasyCopyPaste 以 [MIT 授權](LICENSE)釋出。
