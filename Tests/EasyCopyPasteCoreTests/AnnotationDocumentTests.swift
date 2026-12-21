import CoreGraphics
import XCTest
@testable import EasyCopyPasteCore

final class AnnotationDocumentTests: XCTestCase {
    private let style = AnnotationStyle(color: .red, size: .medium)

    private func makeDocument(scale: CGFloat = 1) -> AnnotationDocument {
        AnnotationDocument(imageSize: CGSize(width: 400, height: 300), scale: scale)
    }

    func testAddsEveryToolKindAndRejectsAccidentalTaps() throws {
        var document = makeDocument()
        let kinds: [Annotation.Kind] = [
            .pen([CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 40)]),
            .highlighter([CGPoint(x: 50, y: 50), CGPoint(x: 120, y: 50)]),
            .arrow(start: CGPoint(x: 10, y: 200), end: CGPoint(x: 120, y: 150)),
            .rectangle(CGRect(x: 150, y: 20, width: 80, height: 40)),
            .ellipse(CGRect(x: 250, y: 20, width: 60, height: 60)),
            .line(start: CGPoint(x: 10, y: 280), end: CGPoint(x: 200, y: 280)),
            .text(origin: CGPoint(x: 220, y: 200), string: "這裡要改"),
            .mosaic(CGRect(x: 300, y: 150, width: 60, height: 40)),
            .step(center: CGPoint(x: 350, y: 260), number: 1),
        ]
        for kind in kinds {
            XCTAssertNotNil(document.add(kind, style: style), "\(kind) 應該能新增")
        }
        XCTAssertEqual(document.annotations.count, kinds.count)
        XCTAssertTrue(document.hasAnnotations)

        XCTAssertNil(document.add(.rectangle(CGRect(x: 5, y: 5, width: 1, height: 30)), style: style), "零寬矩形是誤觸")
        XCTAssertNil(document.add(.arrow(start: CGPoint(x: 1, y: 1), end: CGPoint(x: 1.5, y: 1)), style: style))
        XCTAssertNil(document.add(.text(origin: .zero, string: "  \n "), style: style), "空白文字不新增")
        XCTAssertNil(document.add(.mosaic(CGRect(x: 500, y: 500, width: 40, height: 40)), style: style), "原圖範圍外的馬賽克不新增")
        XCTAssertNil(document.add(.pen([]), style: style))
        XCTAssertEqual(document.annotations.count, kinds.count)
    }

    func testRectanglesAreStandardizedAndMosaicIsClippedToImage() throws {
        var document = makeDocument()
        let rectID = try XCTUnwrap(document.add(.rectangle(CGRect(x: 100, y: 100, width: -50, height: -20)), style: style))
        XCTAssertEqual(document.annotation(withID: rectID)?.kind, .rectangle(CGRect(x: 50, y: 80, width: 50, height: 20)))

        let mosaicID = try XCTUnwrap(document.add(.mosaic(CGRect(x: 380.4, y: -10, width: 60, height: 50.2)), style: style))
        XCTAssertEqual(document.annotation(withID: mosaicID)?.kind, .mosaic(CGRect(x: 380, y: 0, width: 20, height: 40)))
    }

    func testHitTestFindsTopmostAndIgnoresHollowInterior() throws {
        var document = makeDocument()
        let rectID = try XCTUnwrap(document.add(.rectangle(CGRect(x: 100, y: 100, width: 200, height: 100)), style: style))
        XCTAssertEqual(document.hitTest(CGPoint(x: 100, y: 150)), rectID, "點在邊框上")
        XCTAssertNil(document.hitTest(CGPoint(x: 200, y: 150)), "空心矩形內部點不到，才能選到框裡的其他標註")

        let stepID = try XCTUnwrap(document.add(.step(center: CGPoint(x: 200, y: 150), number: 1), style: style))
        XCTAssertEqual(document.hitTest(CGPoint(x: 205, y: 152)), stepID)

        let lineID = try XCTUnwrap(document.add(.line(start: CGPoint(x: 90, y: 150), end: CGPoint(x: 310, y: 150)), style: style))
        XCTAssertEqual(document.hitTest(CGPoint(x: 100, y: 151)), lineID, "後畫的蓋在上面，優先命中")

        let ellipseID = try XCTUnwrap(document.add(.ellipse(CGRect(x: 0, y: 220, width: 80, height: 60)), style: style))
        XCTAssertEqual(document.hitTest(CGPoint(x: 0, y: 250)), ellipseID)
        XCTAssertNil(document.hitTest(CGPoint(x: 40, y: 250)), "橢圓中心不算命中")
        XCTAssertNil(document.hitTest(CGPoint(x: 2, y: 222)), "橢圓外接矩形角落不算命中")

        let textID = try XCTUnwrap(document.add(.text(origin: CGPoint(x: 320, y: 10), string: "A"), style: style))
        XCTAssertEqual(document.hitTest(CGPoint(x: 325, y: 15)), textID)
    }

    func testPenHitTestFollowsStrokeAndScaleWidensReach() throws {
        var document = makeDocument(scale: 2)
        let penID = try XCTUnwrap(document.add(.pen([CGPoint(x: 10, y: 10), CGPoint(x: 100, y: 10), CGPoint(x: 100, y: 100)]), style: style))
        XCTAssertEqual(document.hitTest(CGPoint(x: 50, y: 14), tolerance: 0), penID, "中等筆寬 4pt × 2 = 8px，半寬 4px 以內命中")
        XCTAssertNil(document.hitTest(CGPoint(x: 50, y: 15), tolerance: 0))
        XCTAssertNil(document.hitTest(CGPoint(x: 50, y: 50), tolerance: 0))
    }

    func testMoveDeleteAndSelection() throws {
        var document = makeDocument()
        let id = try XCTUnwrap(document.add(.arrow(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 60, y: 40)), style: style))
        document.selectedID = id
        XCTAssertEqual(document.selected?.id, id)

        document.move(id: id, by: CGVector(dx: 5, dy: -3))
        XCTAssertEqual(document.annotation(withID: id)?.kind, .arrow(start: CGPoint(x: 15, y: 7), end: CGPoint(x: 65, y: 37)))
        let undoDepthBefore = document.canUndo
        document.move(id: id, by: .zero)
        XCTAssertEqual(document.canUndo, undoDepthBefore)

        document.removeSelected()
        XCTAssertNil(document.annotation(withID: id))
        XCTAssertNil(document.selectedID, "刪掉後選取一併清除")

        document.selectedID = UUID()
        XCTAssertNil(document.selectedID, "不存在的 id 不能被選取")
    }

    func testStepNumbersAutoIncrementAndBackfillAfterUndo() throws {
        var document = makeDocument()
        XCTAssertEqual(document.nextStepNumber, 1)
        for _ in 0..<3 {
            document.add(.step(center: CGPoint(x: 50, y: 50), number: document.nextStepNumber), style: style)
        }
        let numbers = document.annotations.compactMap { annotation -> Int? in
            if case .step(_, let number) = annotation.kind { return number }
            return nil
        }
        XCTAssertEqual(numbers, [1, 2, 3])
        XCTAssertEqual(document.nextStepNumber, 4)
        document.undo()
        XCTAssertEqual(document.nextStepNumber, 3)
    }

    func testTextEditingUpdatesOrRemovesWhenEmptied() throws {
        var document = makeDocument()
        let id = try XCTUnwrap(document.add(.text(origin: CGPoint(x: 10, y: 10), string: "第一行"), style: style))
        document.updateText(id: id, to: "第一行\n第二行")
        XCTAssertEqual(document.annotation(withID: id)?.textString, "第一行\n第二行")
        document.updateText(id: id, to: "   ")
        XCTAssertNil(document.annotation(withID: id), "清空文字等於刪除")
        document.undo()
        XCTAssertEqual(document.annotation(withID: id)?.textString, "第一行\n第二行")
    }

    func testRestyleChangesColorAndSize() throws {
        var document = makeDocument()
        let id = try XCTUnwrap(document.add(.rectangle(CGRect(x: 1, y: 1, width: 20, height: 20)), style: style))
        let next = AnnotationStyle(color: .blue, size: .thick)
        document.restyle(id: id, style: next)
        XCTAssertEqual(document.annotation(withID: id)?.style, next)
        document.undo()
        XCTAssertEqual(document.annotation(withID: id)?.style, style)
    }

    func testCropNormalizesClampsAndConvertsCoordinates() {
        var document = makeDocument()
        XCTAssertEqual(document.outputRect, CGRect(x: 0, y: 0, width: 400, height: 300))

        XCTAssertTrue(document.applyCrop(CGRect(x: 350.6, y: 250.2, width: -300.4, height: -200)))
        XCTAssertEqual(document.cropRect, CGRect(x: 50, y: 50, width: 301, height: 200))
        XCTAssertEqual(document.outputPixelSize, CGSize(width: 301, height: 200))
        XCTAssertEqual(document.imagePoint(fromOutput: CGPoint(x: 10, y: 20)), CGPoint(x: 60, y: 70))
        XCTAssertEqual(document.outputPoint(fromImage: CGPoint(x: 60, y: 70)), CGPoint(x: 10, y: 20))

        XCTAssertFalse(document.applyCrop(CGRect(x: 50, y: 50, width: 301, height: 200)), "同樣的裁切不重複記錄")
        XCTAssertTrue(document.applyCrop(CGRect(x: 300, y: 200, width: 500, height: 500)), "超出原圖的部分夾回原圖範圍")
        XCTAssertEqual(document.cropRect, CGRect(x: 300, y: 200, width: 100, height: 100))
        XCTAssertFalse(document.applyCrop(CGRect(x: 1000, y: 1000, width: 10, height: 10)))
        XCTAssertTrue(document.applyCrop(CGRect(x: -10, y: -10, width: 999, height: 999)), "裁成整張等於取消裁切")
        XCTAssertNil(document.cropRect)
    }

    func testUndoRedoCoversAddMoveDeleteClearAndCrop() throws {
        var document = makeDocument()
        let id = try XCTUnwrap(document.add(.rectangle(CGRect(x: 10, y: 10, width: 50, height: 50)), style: style))
        document.move(id: id, by: CGVector(dx: 10, dy: 0))
        document.add(.line(start: .zero, end: CGPoint(x: 30, y: 30)), style: style)
        document.applyCrop(CGRect(x: 0, y: 0, width: 200, height: 200))
        document.clearAnnotations()
        XCTAssertFalse(document.hasAnnotations)

        document.undo()
        XCTAssertEqual(document.annotations.count, 2, "復原清除全部")
        document.undo()
        XCTAssertNil(document.cropRect, "復原裁切")
        document.undo()
        XCTAssertEqual(document.annotations.count, 1)
        document.undo()
        XCTAssertEqual(document.annotation(withID: id)?.kind, .rectangle(CGRect(x: 10, y: 10, width: 50, height: 50)), "復原移動")
        document.undo()
        XCTAssertTrue(document.annotations.isEmpty)
        XCTAssertFalse(document.canUndo)

        document.redo()
        document.redo()
        XCTAssertEqual(document.annotation(withID: id)?.kind, .rectangle(CGRect(x: 20, y: 10, width: 50, height: 50)))
        XCTAssertTrue(document.canRedo)
        document.add(.step(center: CGPoint(x: 5, y: 5), number: 1), style: style)
        XCTAssertFalse(document.canRedo, "新操作清空重做")
    }

    func testDirtyTracksSavedBaselineIncludingUndoBackToSaved() throws {
        var document = makeDocument()
        XCTAssertFalse(document.isDirty)
        document.add(.line(start: .zero, end: CGPoint(x: 30, y: 30)), style: style)
        XCTAssertTrue(document.isDirty)
        document.undo()
        XCTAssertFalse(document.isDirty, "復原回原狀就不算未存檔")
        document.redo()
        document.markSaved()
        XCTAssertFalse(document.isDirty)
        document.applyCrop(CGRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertTrue(document.isDirty)
        document.selectedID = document.annotations.first?.id
        document.undo()
        XCTAssertFalse(document.isDirty)
    }

    func testToolShortcutsAreUniqueAndCaseInsensitive() {
        XCTAssertEqual(Set(AnnotationTool.allCases.map(\.shortcut)).count, AnnotationTool.allCases.count)
        XCTAssertEqual(AnnotationTool.tool(forShortcut: "m"), .mosaic)
        XCTAssertEqual(AnnotationTool.tool(forShortcut: "N"), .step)
        XCTAssertNil(AnnotationTool.tool(forShortcut: "z"))
    }

    func testShiftConstraints() {
        let snapped = AnnotationGeometry.constrainedAngle(from: .zero, to: CGPoint(x: 100, y: 10))
        XCTAssertEqual(snapped.y, 0, accuracy: 0.001)
        XCTAssertEqual(snapped.x, hypot(100, 10), accuracy: 0.001)
        XCTAssertEqual(AnnotationGeometry.constrainedSquare(from: .zero, to: CGPoint(x: -30, y: 10)), CGPoint(x: -30, y: 30))
    }
}

final class ThumbnailClickTests: XCTestCase {
    func testDoubleClickLeavesSelectionUnchangedAndOpensEditor() {
        let id = UUID()
        for initial in [Set<UUID>(), [id]] {
            var selection = initial
            var opened = 0
            for clickCount in [1, 2] {
                for action in ThumbnailClick.actions(forClickCount: clickCount) {
                    switch action {
                    case .toggleSelection:
                        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
                    case .openEditor:
                        opened += 1
                    }
                }
            }
            XCTAssertEqual(selection, initial, "雙擊後勾選狀態與雙擊前相同")
            XCTAssertEqual(opened, 1)
        }
        XCTAssertEqual(ThumbnailClick.actions(forClickCount: 1), [.toggleSelection])
        XCTAssertEqual(ThumbnailClick.actions(forClickCount: 3), [], "三連擊不再切換")
    }
}

final class EditorZoomTests: XCTestCase {
    func testZoomStepsAndClamp() {
        XCTAssertEqual(EditorZoom.zoomIn(from: 1), 1.25)
        XCTAssertEqual(EditorZoom.zoomOut(from: 1), 0.75)
        XCTAssertEqual(EditorZoom.zoomIn(from: 0.8), 1)
        XCTAssertEqual(EditorZoom.zoomIn(from: 8), 8)
        XCTAssertEqual(EditorZoom.zoomOut(from: 0.1), 0.1)
        XCTAssertEqual(EditorZoom.clamp(20), 8)
        XCTAssertEqual(EditorZoom.percentText(0.666), "67%")
    }

    func testFitNeverUpscalesBeyondActualSize() {
        XCTAssertEqual(EditorZoom.fit(content: CGSize(width: 1512, height: 982), in: CGSize(width: 756, height: 600)), 0.5)
        XCTAssertEqual(EditorZoom.fit(content: CGSize(width: 200, height: 100), in: CGSize(width: 800, height: 600)), 1)
        XCTAssertEqual(EditorZoom.fit(content: CGSize(width: 1000, height: 1000), in: CGSize(width: 520, height: 520), padding: 10), 0.5)
    }
}
