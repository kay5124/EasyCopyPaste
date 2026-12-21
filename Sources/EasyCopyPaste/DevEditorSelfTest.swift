import AppKit
import EasyCopyPasteCore
import SwiftUI

/// 開發驗收用：`EasyCopyPaste --verify-editor <dir>` 以暫存目錄的假截圖、私有剪貼簿、靜音 HUD 實跑編輯器存檔流程，
/// 不顯示任何視窗、不碰系統剪貼簿與使用者截圖。結果寫進 `<dir>/verify-report.txt`，全部通過才以 0 結束。
@MainActor
enum DevEditorSelfTest {
    static let flag = "--verify-editor"

    static var directory: URL? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }

    private final class Report {
        var lines: [String] = []
        var failures = 0

        func check(_ condition: Bool, _ title: String, _ detail: @autoclosure () -> String = "") {
            if !condition { failures += 1 }
            let suffix = detail().isEmpty ? "" : "（\(detail())）"
            lines.append("\(condition ? "PASS" : "FAIL") \(title)\(suffix)")
        }

        func note(_ text: String) {
            lines.append("---- \(text)")
        }
    }

    static func run(model: AppModel, pasteboard: NSPasteboard, into directory: URL, cleaningUp sampleRoot: URL) {
        Task { @MainActor in
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let report = Report()
            checkPlacement(report)
            await checkCanvasInteractions(model: model, report: report)
            await checkKeyboard(model: model, report: report)
            await checkSaveFlows(model: model, pasteboard: pasteboard, directory: directory, report: report)
            report.lines.append("合計：\(report.lines.filter { $0.hasPrefix("PASS") }.count) 通過，\(report.failures) 失敗")
            let text = report.lines.joined(separator: "\n") + "\n"
            try? text.write(to: directory.appendingPathComponent("verify-report.txt"), atomically: true, encoding: .utf8)
            FileHandle.standardOutput.write(Data(text.utf8))
            pasteboard.releaseGlobally()
            try? FileManager.default.removeItem(at: sampleRoot)
            exit(report.failures == 0 ? 0 : 1)
        }
    }

    // MARK: - 多螢幕定位

    private static func checkPlacement(_ report: Report) {
        let screens = NSScreen.screens
        report.note("螢幕 \(screens.count) 顆：" + screens.map { "\(Int($0.frame.width))×\(Int($0.frame.height))@(\(Int($0.frame.minX)),\(Int($0.frame.minY)))" }.joined(separator: "、"))
        for (index, screen) in screens.enumerated() {
            let label = "螢幕 \(index + 1)"
            guard let target = EditorWindowController.targetFrame(preferredScreen: screen, frontWindowFrame: nil) else {
                report.check(false, "\(label) 指定螢幕可算出視窗位置")
                continue
            }
            report.check(target.screen == screen, "\(label) 從面板／選單列開啟時開在同一顆螢幕")
            report.check(screen.visibleFrame.contains(target.frame), "\(label) 視窗完整落在可視範圍", "\(target.frame)")
            report.check(abs(target.frame.midX - screen.visibleFrame.midX) <= 1 && abs(target.frame.midY - screen.visibleFrame.midY) <= 1,
                         "\(label) 視窗置中")
            let fitsDefault = screen.visibleFrame.width >= EditorWindowController.defaultSize.width + 48
                && screen.visibleFrame.height >= EditorWindowController.defaultSize.height + 48
            report.check(fitsDefault ? target.frame.size == EditorWindowController.defaultSize
                                     : target.frame.width >= min(EditorWindowController.minSize.width, screen.visibleFrame.width),
                         "\(label) 預設 960×680，放不下時縮小但不小於最小尺寸", "\(target.frame.size)")

            let frontWindow = CGRect(x: screen.frame.midX - 300, y: screen.frame.midY - 200, width: 600, height: 400)
            let byFront = EditorWindowController.targetFrame(preferredScreen: nil, frontWindowFrame: frontWindow)
            report.check(byFront?.screen == screen, "\(label) 快捷鍵開啟時跟著前景視窗所在螢幕")

            let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.minSize = EditorWindowController.minSize
            window.setFrame(target.frame, display: false)
            report.check(window.screen == screen && window.frame == target.frame, "\(label) 真實 NSWindow 套用後 screen 與 frame 正確")
            window.close()
        }
    }

    // MARK: - 畫布互動（離屏視窗＋合成滑鼠事件，走真正的 EditorCanvasView）

    private static func checkCanvasInteractions(model: AppModel, report: Report) async {
        guard let record = model.editorRecords(in: .history).first,
              let image = AnnotationRenderer.loadImage(url: model.fileURL(for: record)) else {
            report.check(false, "載入假截圖（畫布互動）")
            return
        }
        report.note("畫布互動（\(image.image.width)×\(image.image.height)）")
        let session = EditorSession(record: record, image: image)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: EditorWindowController.defaultSize),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EditorView(session: session))
        window.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard let host = session.canvasHost else {
            report.check(false, "畫布已掛上視窗")
            window.close()
            return
        }
        let canvas = host.canvas
        host.fitToWindow()
        report.check(host.magnification < 1 && host.magnification > 0.3, "開啟時符合視窗", EditorZoom.percentText(host.magnification))

        func event(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent {
            let display = session.displayRect
            let view = NSPoint(x: (point.x - display.minX) / session.image.scale, y: (point.y - display.minY) / session.image.scale)
            return NSEvent.mouseEvent(with: type, location: canvas.convert(view, to: nil), modifierFlags: flags, timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
        }
        func drag(_ points: [CGPoint], flags: NSEvent.ModifierFlags = []) {
            guard let first = points.first, let last = points.last else { return }
            canvas.mouseDown(with: event(.leftMouseDown, first, flags: flags))
            for point in points.dropFirst() { canvas.mouseDragged(with: event(.leftMouseDragged, point, flags: flags)) }
            canvas.mouseUp(with: event(.leftMouseUp, last, flags: flags))
        }
        func click(_ point: CGPoint, clicks: Int = 1) {
            canvas.mouseDown(with: event(.leftMouseDown, point, clicks: clicks))
            canvas.mouseUp(with: event(.leftMouseUp, point, clicks: clicks))
        }
        func near(_ a: CGRect?, _ b: CGRect, _ tolerance: CGFloat = 2) -> Bool {
            guard let a else { return false }
            return abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
                && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
        }

        session.selectTool(.rectangle)
        drag([CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 180), CGPoint(x: 300, y: 250)])
        var rectangle: CGRect?
        if case .rectangle(let rect) = session.document.annotations.last?.kind { rectangle = rect }
        report.check(near(rectangle, CGRect(x: 100, y: 100, width: 200, height: 150)), "矩形工具拖曳畫出對應的原圖座標框", "\(rectangle ?? .null)")

        session.selectTool(.ellipse)
        drag([CGPoint(x: 500, y: 100), CGPoint(x: 620, y: 140)], flags: .shift)
        var ellipse: CGRect?
        if case .ellipse(let rect) = session.document.annotations.last?.kind { ellipse = rect }
        report.check(ellipse.map { abs($0.width - $0.height) < 1 } == true, "按住 ⇧ 畫出正圓", "\(ellipse ?? .null)")

        session.selectTool(.pen)
        drag((0..<12).map { CGPoint(x: 100 + CGFloat($0) * 20, y: 400 + CGFloat($0 % 3) * 10) })
        if case .pen(let points) = session.document.annotations.last?.kind {
            report.check(points.count >= 10, "畫筆收集連續筆跡點", "\(points.count) 點")
        } else {
            report.check(false, "畫筆新增筆跡")
        }

        session.selectTool(.step)
        click(CGPoint(x: 700, y: 300))
        click(CGPoint(x: 760, y: 300))
        let steps = session.document.annotations.compactMap { annotation -> Int? in
            if case .step(_, let number) = annotation.kind { return number }
            return nil
        }
        report.check(steps == [1, 2], "步驟序號點兩下依序放下 1、2", "\(steps)")

        let baseBefore = session.baseImage
        session.selectTool(.mosaic)
        drag([CGPoint(x: 20, y: 60), CGPoint(x: 280, y: 300)])
        report.check(session.baseImage !== baseBefore && session.document.annotations.last?.isMosaic == true, "馬賽克拖曳後底圖即時像素化")

        session.selectTool(.select)
        click(CGPoint(x: 100, y: 175))
        report.check(session.document.selected?.isMosaic == true, "後畫的馬賽克蓋在矩形左邊框上，優先選到馬賽克")
        click(CGPoint(x: 300, y: 175))
        let rectangleID = session.document.annotations.first { if case .rectangle = $0.kind { return true } else { return false } }?.id
        report.check(session.document.selectedID == rectangleID && rectangleID != nil, "點邊框選取矩形")
        drag([CGPoint(x: 300, y: 175), CGPoint(x: 330, y: 190), CGPoint(x: 350, y: 205)])
        if let rectangleID, case .rectangle(let moved) = session.document.annotation(withID: rectangleID)?.kind {
            report.check(near(moved, CGRect(x: 150, y: 130, width: 200, height: 150)), "拖曳移動 (+50, +30)", "\(moved)")
        }
        session.setColor(.blue)
        report.check(session.document.selected?.style.color == .blue, "選取後點顏色直接改樣式")
        click(CGPoint(x: 1000, y: 700))
        report.check(session.document.selectedID == nil, "點空白處取消選取")

        session.selectTool(.text)
        click(CGPoint(x: 400, y: 600))
        report.check(session.isEditingText, "文字工具點畫布進入輸入")
        if let editor = window.firstResponder as? NSTextView {
            editor.setMarkedText("ㄘㄜˋ", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            report.check(canvas.textEditorHasMarkedText, "注音組字中可被辨識（此時不攔截 Esc／⌘↵）")
            editor.insertText("測試", replacementRange: NSRange(location: NSNotFound, length: 0))
            editor.insertText("\n第二行", replacementRange: NSRange(location: NSNotFound, length: 0))
            report.check(editor.frame.height > 40 / session.image.scale, "多行時輸入框長高")
        } else {
            report.check(false, "文字輸入框成為第一回應者")
        }
        click(CGPoint(x: 1100, y: 100))
        let textAnnotation = session.document.annotations.last { $0.textString != nil }
        report.check(!session.isEditingText && textAnnotation?.textString == "測試\n第二行", "點畫布空白處確認多行文字",
                     textAnnotation?.textString ?? "無")

        session.selectTool(.select)
        if let textAnnotation {
            let box = textAnnotation.bounds(scale: session.image.scale)
            click(CGPoint(x: box.midX, y: box.midY))
            click(CGPoint(x: box.midX, y: box.midY), clicks: 2)
            report.check(session.isEditingText, "雙擊既有文字重新編輯")
            (window.firstResponder as? NSTextView)?.insertText("改好了", replacementRange: NSRange(location: 0, length: 6))
            canvas.commitTextEditing()
            report.check(session.document.annotation(withID: textAnnotation.id)?.textString == "改好了", "重新編輯後內容更新")
        }

        session.selectTool(.crop)
        report.check(session.cropDraft == session.document.imageBounds, "進入裁切模式預設整張")
        drag([CGPoint(x: 0, y: 380), CGPoint(x: 100, y: 380), CGPoint(x: 200, y: 380)])
        drag([CGPoint(x: 1200, y: 760), CGPoint(x: 1000, y: 600)])
        report.check(near(session.cropDraft, CGRect(x: 200, y: 0, width: 800, height: 600)), "拖曳左邊與右下角把手調整裁切框", "\(session.cropDraft ?? .null)")
        session.applyCrop()
        report.check(session.document.cropRect.map { near($0, CGRect(x: 200, y: 0, width: 800, height: 600)) } == true && !session.isCropping, "套用裁切")
        host.sync()
        report.check(abs(canvas.frame.width - 800 / session.image.scale) < 1.5, "畫布縮成裁切後尺寸", "\(canvas.frame.size)")
        session.undo()
        host.sync()
        report.check(session.document.cropRect == nil && abs(canvas.frame.width - 1200 / session.image.scale) < 1, "⌘Z 還原裁切")

        let fit = host.magnification
        host.zoomIn()
        report.check(host.magnification > fit, "放大", EditorZoom.percentText(host.magnification))
        host.setZoom(1)
        report.check(abs(host.magnification - 1) < 0.001, "1:1 原始尺寸")
        host.fitToWindow()
        report.check(abs(host.magnification - fit) < 0.001, "⌘0 回到符合視窗")

        let count = session.document.annotations.count
        session.clearAnnotations()
        report.check(!session.document.hasAnnotations, "清除全部標註")
        session.undo()
        report.check(session.document.annotations.count == count, "⌘Z 還原清除全部")
        window.close()
    }

    // MARK: - 快捷鍵（走 EditorWindowController 的真正分派）

    private static func checkKeyboard(model: AppModel, report: Report) async {
        let list = model.editorRecords(in: .history)
        let controller = EditorWindowController(model: model)
        guard list.count >= 2, let window = controller.loadWithoutPresenting(list[0], scope: .history), let session = controller.session else {
            report.check(false, "載入編輯視窗（快捷鍵）")
            return
        }
        report.note("快捷鍵")
        window.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: 300_000_000)

        func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags = [], up: Bool = false) -> Bool {
            let event = NSEvent.keyEvent(with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: characters,
                                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
            return controller.handleKey(event)
        }

        report.check(session.navigation.ordinal == 1 && session.navigation.next?.id == list[1].id, "導覽列顯示 #1 並有下一張")
        _ = key("r", code: 0x0F)
        report.check(session.tool == .rectangle, "R 切到矩形")
        _ = key("n", code: 0x2D)
        report.check(session.tool == .step, "N 切到步驟序號")
        session.mutate { $0.add(.step(center: CGPoint(x: 50, y: 50), number: 1), style: session.style) }
        session.mutate { $0.add(.line(start: .zero, end: CGPoint(x: 99, y: 99)), style: session.style) }
        _ = key("z", code: 0x06, flags: .command)
        report.check(session.document.annotations.count == 1, "⌘Z 復原")
        _ = key("z", code: 0x06, flags: [.command, .shift])
        report.check(session.document.annotations.count == 2, "⇧⌘Z 重做")
        session.select(session.document.annotations.last?.id)
        _ = key("\u{7F}", code: KeyCode.delete)
        report.check(session.document.annotations.count == 1, "⌫ 刪除選取的標註")

        let fit = session.canvasHost?.magnification ?? 0
        _ = key("=", code: 0x18, flags: .command)
        report.check((session.canvasHost?.magnification ?? 0) > fit, "⌘= 放大")
        _ = key("-", code: 0x1B, flags: .command)
        _ = key("-", code: 0x1B, flags: .command)
        report.check((session.canvasHost?.magnification ?? 1) < fit, "⌘- 縮小")
        _ = key("0", code: 0x1D, flags: .command)
        report.check(abs((session.canvasHost?.magnification ?? 0) - fit) < 0.001, "⌘0 符合視窗")

        report.check(key(" ", code: KeyCode.space) && session.canvasHost?.canvas.isSpaceHeld == true, "按住空白鍵進入平移")
        report.check(key(" ", code: KeyCode.space, up: true) && session.canvasHost?.canvas.isSpaceHeld == false, "放開空白鍵結束平移")

        _ = key("c", code: 0x08)
        report.check(session.isCropping, "C 進入裁切")
        session.updateCropDraft(CGRect(x: 10, y: 10, width: 300, height: 200))
        _ = key("\u{1B}", code: KeyCode.escape)
        report.check(!session.isCropping && session.document.cropRect == nil, "Esc 取消裁切")
        _ = key("c", code: 0x08)
        session.updateCropDraft(CGRect(x: 10, y: 10, width: 300, height: 200))
        _ = key("\r", code: 0x24)
        report.check(session.document.cropRect == CGRect(x: 10, y: 10, width: 300, height: 200), "↵ 套用裁切")

        session.selectTool(.text)
        let canvas = session.canvasHost?.canvas
        canvas?.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: canvas?.convert(NSPoint(x: 100, y: 100), to: nil) ?? .zero,
                                                   modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                   eventNumber: 0, clickCount: 1, pressure: 1)!)
        report.check(session.isEditingText, "文字輸入中")
        report.check(!key("r", code: 0x0F) && session.tool == .text, "輸入文字時 R 不切換工具（交給輸入框）")
        report.check(!key("", code: KeyCode.leftArrow) && session.record.id == list[0].id, "輸入文字時 ← 不切換截圖")
        (window.firstResponder as? NSTextView)?.insertText("快捷鍵", replacementRange: NSRange(location: NSNotFound, length: 0))
        _ = key("\r", code: 0x24, flags: .command)
        report.check(!session.isEditingText && session.document.annotations.contains { $0.textString == "快捷鍵" }, "⌘↵ 確認文字")

        session.mutate { $0.markSaved() }
        _ = key("", code: KeyCode.rightArrow)
        report.check(session.record.id == list[1].id && session.navigation.ordinal == 2, "→ 切到下一張（#2）")
        _ = key("", code: KeyCode.leftArrow)
        report.check(session.record.id == list[0].id && session.navigation.previous == nil, "← 回到第一張，沒有上一張")
        window.close()
    }

    // MARK: - 存檔、複製與縮圖刷新

    private static func checkSaveFlows(model: AppModel, pasteboard: NSPasteboard, directory: URL, report: Report) async {
        guard let record = model.editorRecords(in: .history).last,
              let image = AnnotationRenderer.loadImage(url: model.fileURL(for: record)) else {
            report.check(false, "載入假截圖")
            return
        }
        report.note("儲存並複製（覆寫 #\(model.editorRecords(in: .history).count)，\(image.image.width)×\(image.image.height)）")
        let idsBefore = model.store.records.map(\.id)
        let ordinalBefore = CaptureOrdinal.numbers(oldestFirst: model.store.records)[record.id]
        let originalData = try? Data(contentsOf: model.fileURL(for: record))

        model.tab = .history
        let panelBefore = directory.appendingPathComponent("verify-panel-before.png")
        await DevPreviewRenderer.render(LibraryView(model: model), size: LibraryPanelController.defaultSize,
                                        appearance: NSAppearance(named: .darkAqua), to: panelBefore)
        let cachedBefore = model.thumbnails.cached(for: record.id.uuidString)

        let session = EditorSession(record: record, image: image)
        session.mutate { document in
            document.add(.rectangle(CGRect(x: 40, y: 120, width: 1120, height: 560)), style: AnnotationStyle(color: .green, size: .thick))
            document.add(.arrow(start: CGPoint(x: 200, y: 700), end: CGPoint(x: 600, y: 400)), style: AnnotationStyle(color: .red, size: .thick))
            document.add(.mosaic(CGRect(x: 16, y: 66, width: 270, height: 224)), style: AnnotationStyle(size: .thick))
        }
        session.selectTool(.crop)
        session.updateCropDraft(CGRect(x: 0, y: 44, width: 1200, height: 716))
        report.check(session.document.isDirty, "加標註後標成未存檔")
        guard let edited = session.exportPNG() else {
            report.check(false, "輸出 PNG")
            return
        }
        report.check(!session.isCropping && session.document.cropRect == nil,
                     "存檔前自動結束裁切模式（未套用的裁切框不會被寫入）")
        let saved = model.saveEditedCapture(record, pngData: edited)
        report.check(saved, "儲存並複製回報成功")
        report.check(model.store.records.map(\.id) == idsBefore, "同一筆紀錄、順序不變")
        report.check(CaptureOrdinal.numbers(oldestFirst: model.store.records)[record.id] == ordinalBefore, "#N 編號不跑位", "#\(ordinalBefore ?? 0)")
        let onDisk = try? Data(contentsOf: model.fileURL(for: record))
        report.check(onDisk == edited && onDisk != originalData, "磁碟檔已覆寫為編輯結果")
        if let onDisk, let reloaded = AnnotationRenderer.loadImage(data: onDisk) {
            report.check(reloaded.image.width == image.image.width && reloaded.image.height == image.image.height, "覆寫後維持原解析度")
            let pixel = samplePixel(reloaded.image, x: 600 - 10, y: 400 + 12)
            report.check(pixel.r > 180 && pixel.g < 120, "箭頭確實畫進檔案像素", "\(pixel)")
            let mosaicBlock = (samplePixel(reloaded.image, x: 18, y: 68), samplePixel(reloaded.image, x: 30, y: 80))
            report.check(mosaicBlock.0 == mosaicBlock.1, "馬賽克在檔案中已像素化")
        }
        report.check(model.thumbnailRevision(for: record.id) == 1, "縮圖 revision 遞增")
        report.check(model.hud.lastMessage?.text == "已儲存並複製，按 ⌘V 貼上", "HUD 提示", model.hud.lastMessage?.text ?? "無")
        let item = pasteboard.pasteboardItems?.first
        report.check(item?.data(forType: .png) == edited, "剪貼簿是編輯後的 PNG")
        report.check(item?.string(forType: .fileURL).flatMap(URL.init(string:))?.standardizedFileURL == model.fileURL(for: record).standardizedFileURL,
                     "剪貼簿檔案 URL 指向同一個截圖檔")
        session.markSaved(reloadingWith: edited)
        report.check(!session.document.isDirty && !session.document.hasAnnotations, "存檔後重新載入為乾淨狀態")

        let panelAfter = directory.appendingPathComponent("verify-panel-after.png")
        await DevPreviewRenderer.render(LibraryView(model: model), size: LibraryPanelController.defaultSize,
                                        appearance: NSAppearance(named: .darkAqua), to: panelAfter)
        let cachedAfter = model.thumbnails.cached(for: record.id.uuidString)
        report.check(cachedAfter != nil && cachedAfter !== cachedBefore, "縮圖快取已換成新圖")
        let before = try? Data(contentsOf: panelBefore), after = try? Data(contentsOf: panelAfter)
        report.check(before != nil && after != nil && before != after, "縮圖面板畫面在存檔後已重繪新縮圖")

        report.note("另存為新張")
        let countBefore = model.store.records.count
        session.mutate { $0.add(.step(center: CGPoint(x: 600, y: 380), number: 1), style: AnnotationStyle(color: .blue, size: .thick)) }
        guard let asNew = session.exportPNG(), let newRecord = model.addEditedCapture(pngData: asNew, source: record.source) else {
            report.check(false, "另存為新張")
            return
        }
        report.check(model.store.records.count == countBefore + 1 && model.store.latest?.id == newRecord.id, "新增為最新一張")
        report.check(model.store.isInPendingBatch(newRecord.id), "新張進入本次批次")
        report.check((try? Data(contentsOf: model.fileURL(for: record))) == edited, "原圖不變")
        report.check((try? Data(contentsOf: model.fileURL(for: newRecord))) == asNew, "新檔內容是編輯結果")
        report.check(pasteboard.pasteboardItems?.first?.string(forType: .fileURL).flatMap(URL.init(string:))?.standardizedFileURL
                     == model.fileURL(for: newRecord).standardizedFileURL, "剪貼簿指向新張")
        report.check(model.hud.lastMessage?.text == "已另存為新張並複製，按 ⌘V 貼上", "HUD 提示", model.hud.lastMessage?.text ?? "無")

        report.note("僅複製（不改磁碟）")
        let filesBefore = model.store.records.map { try? Data(contentsOf: model.fileURL(for: $0)) }
        session.mutate { $0.add(.line(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 300, y: 10)), style: AnnotationStyle()) }
        if let copied = session.exportPNG() {
            model.copyEditedImage(pngData: copied)
            let copiedItem = pasteboard.pasteboardItems?.first
            report.check(copiedItem?.data(forType: .png) == copied, "剪貼簿是編輯結果")
            report.check(copiedItem?.data(forType: .tiff) != nil, "同時附 TIFF")
            report.check(copiedItem?.string(forType: .fileURL) == nil, "沒有檔案 URL")
        }
        report.check(model.store.records.map { try? Data(contentsOf: model.fileURL(for: $0)) } == filesBefore, "所有截圖檔都沒被改動")

        report.note("原截圖被刪除後儲存")
        model.delete(ids: [newRecord.id])
        report.check(!model.saveEditedCapture(newRecord, pngData: asNew), "改回報失敗")
        report.check(model.hud.lastMessage?.text == "原截圖已被刪除", "HUD 提示改用另存", model.hud.lastMessage?.text ?? "無")
        report.check(!FileManager.default.fileExists(atPath: model.fileURL(for: newRecord).path), "不會把已刪除的檔案寫回")

        report.note("Retina 2x 截圖")
        let retinaSource = AnnotationRenderer.render(AnnotationDocument(imageSize: image.pixelSize), on: image.image)
        if let retinaSource, let retinaPNG = AnnotationRenderer.pngData(from: retinaSource, scale: 2),
           let retinaRecord = try? model.store.add(imageData: retinaPNG, source: .region).record,
           let loaded = AnnotationRenderer.loadImage(url: model.fileURL(for: retinaRecord)) {
            report.check(loaded.scale == 2, "讀出 144 DPI → scale 2")
            let retinaSession = EditorSession(record: retinaRecord, image: loaded)
            retinaSession.mutate { $0.add(.line(start: CGPoint(x: 0, y: 300), end: CGPoint(x: 1200, y: 300)), style: AnnotationStyle()) }
            if let output = retinaSession.exportPNG(), model.saveEditedCapture(retinaRecord, pngData: output),
               let result = AnnotationRenderer.loadImage(url: model.fileURL(for: retinaRecord)) {
                report.check(result.image.width == retinaSource.width && result.image.height == retinaSource.height, "存檔後像素尺寸不變（不降解析度）")
                report.check(result.scale == 2, "存檔後仍是 144 DPI")
                report.check(samplePixel(result.image, x: 600, y: 303).r > 180, "中等線寬在 2x 下為 8px（偏離 3px 仍在線上）")
            } else {
                report.check(false, "Retina 存檔")
            }
        } else {
            report.check(false, "建立 Retina 假截圖")
        }
    }

    private static func samplePixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.draw(image, in: CGRect(x: -CGFloat(x), y: CGFloat(y) - CGFloat(image.height) + 1, width: CGFloat(image.width), height: CGFloat(image.height)))
        }
        return (pixel[0], pixel[1], pixel[2])
    }
}
