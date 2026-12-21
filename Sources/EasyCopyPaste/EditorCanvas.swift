import AppKit
import EasyCopyPasteCore
import SwiftUI

struct EditorCanvasRepresentable: NSViewRepresentable {
    @ObservedObject var session: EditorSession

    func makeNSView(context: Context) -> EditorScrollView {
        EditorScrollView(session: session)
    }

    func updateNSView(_ view: EditorScrollView, context: Context) {
        view.sync()
    }
}

/// 比可視範圍小的內容置中顯示，而不是貼齊左上角。
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        if rect.width > document.frame.width {
            rect.origin.x = (document.frame.width - rect.width) / 2
        }
        if rect.height > document.frame.height {
            rect.origin.y = (document.frame.height - rect.height) / 2
        }
        return rect
    }
}

/// 畫布外框：`magnification` 1.0 = 100% = 截圖原本在螢幕上的點尺寸；內建雙指縮放，⌘＋滾輪縮放、一般滾輪平移。
final class EditorScrollView: NSScrollView {
    let canvas: EditorCanvasView
    private unowned let session: EditorSession
    private var fitsToWindow = true
    private var lastDisplayRect: CGRect = .null
    private var observers: [NSObjectProtocol] = []
    private static let fitPadding: CGFloat = 16

    init(session: EditorSession) {
        self.session = session
        canvas = EditorCanvasView(session: session)
        super.init(frame: .zero)
        contentView = CenteringClipView()
        documentView = canvas
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = EditorZoom.minimum
        maxMagnification = EditorZoom.maximum
        drawsBackground = true
        backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.1, alpha: 1) : NSColor(white: 0.86, alpha: 1)
        }
        contentView.postsBoundsChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveMagnifyNotification, object: self, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.fitsToWindow = false
                self?.publishZoom()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: contentView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.publishZoom() }
        })
        session.canvasHost = self
        sync()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func sync() {
        let display = session.displayRect
        if display != lastDisplayRect {
            lastDisplayRect = display
            canvas.frame = NSRect(origin: .zero, size: NSSize(width: display.width / session.image.scale, height: display.height / session.image.scale))
            fitsToWindow = true
        }
        if fitsToWindow {
            applyFit()
        }
        canvas.sessionDidChange()
    }

    override func layout() {
        super.layout()
        if fitsToWindow {
            applyFit()
        }
    }

    func fitToWindow() {
        fitsToWindow = true
        lastDisplayRect = .null
        sync()
    }

    func zoomIn() { setZoom(EditorZoom.zoomIn(from: magnification)) }
    func zoomOut() { setZoom(EditorZoom.zoomOut(from: magnification)) }

    func setZoom(_ value: CGFloat, centeredAt point: NSPoint? = nil) {
        fitsToWindow = false
        let visible = contentView.documentVisibleRect
        let center = point ?? NSPoint(x: visible.midX, y: visible.midY)
        setMagnification(EditorZoom.clamp(value), centeredAt: center)
        publishZoom()
    }

    private func applyFit() {
        let size = contentView.bounds.size == .zero ? frame.size : contentSize
        guard size.width > 0, size.height > 0 else { return }
        let fit = EditorZoom.fit(content: canvas.frame.size, in: size, padding: Self.fitPadding)
        if abs(magnification - fit) > 0.0001 {
            magnification = fit
        }
        publishZoom()
    }

    private func publishZoom() {
        let value = magnification
        DispatchQueue.main.async { [weak session] in
            MainActor.assumeIsolated {
                guard let session, abs(session.zoom - value) > 0.001 else { return }
                session.zoom = value
            }
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) else {
            super.scrollWheel(with: event)
            return
        }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
        guard delta != 0 else { return }
        let point = canvas.convert(event.locationInWindow, from: nil)
        setZoom(magnification * exp(delta), centeredAt: point)
    }
}

/// 畫布本體：原圖以點為單位（像素 ÷ scale）擺放，y 向下；所有標註與輸出共用 `AnnotationRenderer.draw`，所見即所得。
final class EditorCanvasView: NSView, NSTextViewDelegate {
    private enum Interaction {
        case none
        case drawing(start: CGPoint, current: CGPoint, points: [CGPoint], constrained: Bool)
        case moving(id: UUID, start: CGPoint, offset: CGVector)
        case panning(startInWindow: NSPoint, startOrigin: NSPoint)
        case cropping(handle: CropHandle, start: CGPoint, original: CGRect)
    }

    enum CropHandle {
        case move, top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight, create
    }

    private unowned let session: EditorSession
    private var interaction: Interaction = .none
    private var textEditor: AnnotationTextView?
    private var editingTextID: UUID?
    private var editingOrigin: CGPoint = .zero
    private var trackingArea: NSTrackingArea?
    private static let minimumCropSide: CGFloat = 8

    var isSpaceHeld = false {
        didSet {
            guard isSpaceHeld != oldValue else { return }
            refreshCursor()
        }
    }

    init(session: EditorSession) {
        self.session = session
        super.init(frame: .zero)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var scale: CGFloat { session.image.scale }
    private var magnification: CGFloat { enclosingScrollView?.magnification ?? 1 }
    private var displayRect: CGRect { session.displayRect }
    /// 一個螢幕點換算成幾個原圖像素（考慮目前縮放）。
    private var pixelsPerScreenPoint: CGFloat { scale / max(magnification, 0.01) }

    func sessionDidChange() {
        needsDisplay = true
        if let textEditor {
            textEditor.frame.origin = viewPoint(fromImage: editingOrigin)
        }
        refreshCursor()
    }

    // MARK: - 座標

    private func imagePoint(_ event: NSEvent) -> CGPoint {
        imagePoint(fromView: convert(event.locationInWindow, from: nil))
    }

    private func imagePoint(fromView point: NSPoint) -> CGPoint {
        CGPoint(x: displayRect.minX + point.x * scale, y: displayRect.minY + point.y * scale)
    }

    private func viewPoint(fromImage point: CGPoint) -> NSPoint {
        NSPoint(x: (point.x - displayRect.minX) / scale, y: (point.y - displayRect.minY) / scale)
    }

    private func viewRect(fromImage rect: CGRect) -> NSRect {
        NSRect(origin: viewPoint(fromImage: rect.origin), size: NSSize(width: rect.width / scale, height: rect.height / scale))
    }

    // MARK: - 繪製

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let document = session.document
        context.saveGState()
        context.scaleBy(x: 1 / scale, y: 1 / scale)
        context.translateBy(x: -displayRect.minX, y: -displayRect.minY)
        context.interpolationQuality = magnification >= 2 ? .none : .high
        context.clip(to: displayRect)
        drawImage(session.baseImage, in: document.imageBounds, context: context)

        for annotation in document.annotations where !annotation.isMosaic && annotation.id != editingTextID {
            var shown = annotation
            if case .moving(let id, _, let offset) = interaction, id == annotation.id {
                shown = annotation.offsetBy(offset)
            }
            AnnotationRenderer.draw(shown, in: context, scale: scale)
        }
        if let preview = previewAnnotation() {
            if case .mosaic(let rect) = preview.kind {
                let clipped = rect.intersection(document.imageBounds)
                if !clipped.isNull, clipped.width >= 1, clipped.height >= 1,
                   let tile = AnnotationRenderer.pixelated(session.baseImage, rect: clipped,
                                                            blockSize: AnnotationRenderer.blockSize(for: preview.style, scale: scale)) {
                    drawImage(tile, in: clipped.integral, context: context)
                }
            } else {
                AnnotationRenderer.draw(preview, in: context, scale: scale)
            }
        }
        context.restoreGState()

        drawSelection(document)
        if let crop = session.cropDraft {
            drawCropOverlay(crop)
        }
    }

    private func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private func previewAnnotation() -> Annotation? {
        guard case .drawing(let start, let current, let points, let constrained) = interaction else { return nil }
        let kind: Annotation.Kind
        switch session.tool {
        case .pen: kind = .pen(points)
        case .highlighter: kind = .highlighter(points)
        case .arrow: kind = .arrow(start: start, end: constrained ? AnnotationGeometry.constrainedAngle(from: start, to: current) : current)
        case .line: kind = .line(start: start, end: constrained ? AnnotationGeometry.constrainedAngle(from: start, to: current) : current)
        case .rectangle: kind = .rectangle(AnnotationGeometry.rect(from: start, to: constrained ? AnnotationGeometry.constrainedSquare(from: start, to: current) : current))
        case .ellipse: kind = .ellipse(AnnotationGeometry.rect(from: start, to: constrained ? AnnotationGeometry.constrainedSquare(from: start, to: current) : current))
        case .mosaic: kind = .mosaic(AnnotationGeometry.rect(from: start, to: current))
        default: return nil
        }
        return Annotation(kind: kind, style: session.style)
    }

    private func drawSelection(_ document: AnnotationDocument) {
        guard let selected = document.selected, selected.id != editingTextID else { return }
        var bounds = selected.bounds(scale: scale)
        if case .moving(let id, _, let offset) = interaction, id == selected.id {
            bounds = bounds.offsetBy(dx: offset.dx, dy: offset.dy)
        }
        let rect = viewRect(fromImage: bounds).insetBy(dx: -4 / magnification, dy: -4 / magnification)
        let path = NSBezierPath(rect: rect)
        path.lineWidth = 1.5 / magnification
        NSColor.white.withAlphaComponent(0.9).setStroke()
        path.stroke()
        path.setLineDash([4 / magnification, 3 / magnification], count: 2, phase: 0)
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }

    private func drawCropOverlay(_ crop: CGRect) {
        let full = viewRect(fromImage: displayRect)
        let rect = viewRect(fromImage: crop)
        let shade = NSBezierPath(rect: full)
        shade.append(NSBezierPath(rect: rect))
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.55).setFill()
        shade.fill()

        let unit = 1 / magnification
        NSColor.white.withAlphaComponent(0.35).setStroke()
        for fraction in [1.0 / 3, 2.0 / 3] {
            let thirds = NSBezierPath()
            thirds.lineWidth = unit
            thirds.move(to: NSPoint(x: rect.minX + rect.width * fraction, y: rect.minY))
            thirds.line(to: NSPoint(x: rect.minX + rect.width * fraction, y: rect.maxY))
            thirds.move(to: NSPoint(x: rect.minX, y: rect.minY + rect.height * fraction))
            thirds.line(to: NSPoint(x: rect.maxX, y: rect.minY + rect.height * fraction))
            thirds.stroke()
        }
        let border = NSBezierPath(rect: rect)
        border.lineWidth = 1.5 * unit
        NSColor.white.setStroke()
        border.stroke()

        let handle = 9 * unit
        let points = [
            NSPoint(x: rect.minX, y: rect.minY), NSPoint(x: rect.midX, y: rect.minY), NSPoint(x: rect.maxX, y: rect.minY),
            NSPoint(x: rect.minX, y: rect.midY), NSPoint(x: rect.maxX, y: rect.midY),
            NSPoint(x: rect.minX, y: rect.maxY), NSPoint(x: rect.midX, y: rect.maxY), NSPoint(x: rect.maxX, y: rect.maxY),
        ]
        for point in points {
            let square = NSRect(x: point.x - handle / 2, y: point.y - handle / 2, width: handle, height: handle)
            NSColor.white.setFill()
            square.fill()
            NSColor.black.withAlphaComponent(0.5).setStroke()
            let outline = NSBezierPath(rect: square)
            outline.lineWidth = unit
            outline.stroke()
        }

        let label = "\(Int(crop.width)) × \(Int(crop.height)) px" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11 * unit, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attributes)
        let padding = NSSize(width: 6 * unit, height: 3 * unit)
        var pill = NSRect(x: rect.minX, y: rect.minY - size.height - padding.height * 2 - 6 * unit,
                          width: size.width + padding.width * 2, height: size.height + padding.height * 2)
        if pill.minY < full.minY { pill.origin.y = rect.minY + 6 * unit }
        pill.origin.x = min(max(pill.minX, full.minX), full.maxX - pill.width)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        label.draw(at: NSPoint(x: pill.minX + padding.width, y: pill.minY + padding.height), withAttributes: attributes)
    }

    // MARK: - 滑鼠

    override func mouseDown(with event: NSEvent) {
        if textEditor != nil {
            commitTextEditing()
            return
        }
        window?.makeFirstResponder(self)
        if isSpaceHeld, let clip = enclosingScrollView?.contentView {
            interaction = .panning(startInWindow: event.locationInWindow, startOrigin: clip.bounds.origin)
            NSCursor.closedHand.set()
            return
        }
        let point = imagePoint(event)
        let tolerance = 5 * pixelsPerScreenPoint
        switch session.tool {
        case .select:
            guard let id = session.document.hitTest(point, tolerance: tolerance) else {
                session.select(nil)
                return
            }
            session.select(id)
            if event.clickCount == 2, let annotation = session.document.annotation(withID: id), annotation.textString != nil {
                beginTextEditing(existing: annotation)
                return
            }
            interaction = .moving(id: id, start: point, offset: .zero)
        case .text:
            if let id = session.document.hitTest(point, tolerance: tolerance),
               let annotation = session.document.annotation(withID: id), annotation.textString != nil {
                beginTextEditing(existing: annotation)
            } else {
                beginTextEditing(at: point)
            }
        case .step:
            let number = session.document.nextStepNumber
            session.mutate { $0.add(.step(center: point, number: number), style: session.style) }
        case .crop:
            guard let crop = session.cropDraft else { return }
            interaction = .cropping(handle: cropHandle(at: point, crop: crop), start: point, original: crop)
        case .pen, .highlighter, .arrow, .rectangle, .ellipse, .line, .mosaic:
            interaction = .drawing(start: point, current: point, points: [point], constrained: event.modifierFlags.contains(.shift))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        switch interaction {
        case .none:
            return
        case .panning(let startInWindow, let startOrigin):
            guard let scrollView = enclosingScrollView else { return }
            let delta = NSPoint(x: event.locationInWindow.x - startInWindow.x, y: event.locationInWindow.y - startInWindow.y)
            let origin = NSPoint(x: startOrigin.x - delta.x / magnification, y: startOrigin.y + delta.y / magnification)
            scrollView.contentView.scroll(to: scrollView.contentView.constrainBoundsRect(NSRect(origin: origin, size: scrollView.contentView.bounds.size)).origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            return
        default:
            break
        }
        autoscroll(with: event)
        let point = imagePoint(event)
        switch interaction {
        case .drawing(let start, _, var points, _):
            if let last = points.last, AnnotationGeometry.distance(last, point) >= 0.75 * scale {
                points.append(point)
            }
            interaction = .drawing(start: start, current: point, points: points, constrained: event.modifierFlags.contains(.shift))
        case .moving(let id, let start, _):
            interaction = .moving(id: id, start: start, offset: CGVector(dx: point.x - start.x, dy: point.y - start.y))
        case .cropping(let handle, let start, let original):
            session.updateCropDraft(resizedCrop(original, handle: handle, from: start, to: point))
        default:
            break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            interaction = .none
            needsDisplay = true
            refreshCursor()
        }
        switch interaction {
        case .drawing:
            if let preview = previewAnnotation() {
                session.mutate { $0.add(preview.kind, style: preview.style) }
            }
        case .moving(let id, _, let offset):
            session.mutate { $0.move(id: id, by: offset) }
        default:
            break
        }
    }

    // MARK: - 裁切框

    private func cropHandle(at point: CGPoint, crop: CGRect) -> CropHandle {
        let reach = 8 * pixelsPerScreenPoint
        let nearLeft = abs(point.x - crop.minX) <= reach, nearRight = abs(point.x - crop.maxX) <= reach
        let nearTop = abs(point.y - crop.minY) <= reach, nearBottom = abs(point.y - crop.maxY) <= reach
        let withinX = point.x >= crop.minX - reach && point.x <= crop.maxX + reach
        let withinY = point.y >= crop.minY - reach && point.y <= crop.maxY + reach
        switch (nearLeft, nearRight, nearTop, nearBottom) {
        case (true, _, true, _): return .topLeft
        case (_, true, true, _): return .topRight
        case (true, _, _, true): return .bottomLeft
        case (_, true, _, true): return .bottomRight
        default: break
        }
        if nearLeft && withinY { return .left }
        if nearRight && withinY { return .right }
        if nearTop && withinX { return .top }
        if nearBottom && withinX { return .bottom }
        return crop.contains(point) ? .move : .create
    }

    private func resizedCrop(_ original: CGRect, handle: CropHandle, from start: CGPoint, to point: CGPoint) -> CGRect {
        let bounds = session.document.imageBounds
        let clamped = CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
        let minimum = Self.minimumCropSide * scale
        var minX = original.minX, maxX = original.maxX, minY = original.minY, maxY = original.maxY
        switch handle {
        case .create:
            let rect = AnnotationGeometry.rect(from: start, to: clamped)
            return rect.width >= minimum && rect.height >= minimum ? rect : original
        case .move:
            let dx = min(max(point.x - start.x, bounds.minX - original.minX), bounds.maxX - original.maxX)
            let dy = min(max(point.y - start.y, bounds.minY - original.minY), bounds.maxY - original.maxY)
            return original.offsetBy(dx: dx, dy: dy)
        case .left, .topLeft, .bottomLeft:
            minX = min(clamped.x, maxX - minimum)
        case .right, .topRight, .bottomRight:
            maxX = max(clamped.x, minX + minimum)
        default:
            break
        }
        switch handle {
        case .top, .topLeft, .topRight: minY = min(clamped.y, maxY - minimum)
        case .bottom, .bottomLeft, .bottomRight: maxY = max(clamped.y, minY + minimum)
        default: break
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - 游標

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) { cursor(for: event).set() }
    override func mouseMoved(with event: NSEvent) { cursor(for: event).set() }

    private func refreshCursor() {
        guard let window, window.isKeyWindow else { return }
        let location = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.contains(location) else { return }
        cursor(at: imagePoint(fromView: location)).set()
    }

    private func cursor(for event: NSEvent) -> NSCursor {
        cursor(at: imagePoint(event))
    }

    private func cursor(at point: CGPoint) -> NSCursor {
        if isSpaceHeld { return .openHand }
        switch session.tool {
        case .select:
            return session.document.hitTest(point, tolerance: 5 * pixelsPerScreenPoint) == nil ? .arrow : .openHand
        case .text:
            return .iBeam
        case .crop:
            guard let crop = session.cropDraft else { return .arrow }
            switch cropHandle(at: point, crop: crop) {
            case .left, .right: return .resizeLeftRight
            case .top, .bottom: return .resizeUpDown
            case .move: return .openHand
            default: return .crosshair
            }
        default:
            return .crosshair
        }
    }

    // MARK: - 文字

    var textEditorHasMarkedText: Bool { textEditor?.hasMarkedText() ?? false }

    private func beginTextEditing(at point: CGPoint) {
        editingTextID = nil
        presentTextEditor(origin: point, string: "", style: session.style)
    }

    private func beginTextEditing(existing annotation: Annotation) {
        guard case .text(let origin, let string) = annotation.kind else { return }
        editingTextID = annotation.id
        session.select(annotation.id)
        presentTextEditor(origin: origin, string: string, style: annotation.style)
    }

    private func presentTextEditor(origin: CGPoint, string: String, style: AnnotationStyle) {
        editingOrigin = origin
        let editor = AnnotationTextView(editorFrame: NSRect(origin: viewPoint(fromImage: origin), size: NSSize(width: 40, height: 30)))
        editor.delegate = self
        editor.string = string
        addSubview(editor)
        textEditor = editor
        restyleTextEditor(style)
        window?.makeFirstResponder(editor)
        editor.selectAll(nil)
        session.isEditingText = true
        needsDisplay = true
    }

    func restyleTextEditor(_ style: AnnotationStyle) {
        guard let editor = textEditor else { return }
        editor.apply(style: style, scale: scale)
        resizeTextEditor()
        if let id = editingTextID {
            session.mutate { $0.restyle(id: id, style: style) }
        }
    }

    func textDidChange(_ notification: Notification) {
        resizeTextEditor()
    }

    private func resizeTextEditor() {
        guard let editor = textEditor else { return }
        let fontSize = (editor.annotationStyle?.size.fontSize ?? session.style.size.fontSize) * scale
        var measured = editor.string.isEmpty ? "字" : editor.string
        if measured.hasSuffix("\n") { measured += " " }
        let box = AnnotationTextLayout.boxSize(for: measured, fontSize: fontSize)
        editor.frame.size = NSSize(width: box.width / scale + 3, height: box.height / scale)
    }

    func commitTextEditing() {
        guard let editor = textEditor else { return }
        let string = editor.string
        let style = editor.annotationStyle ?? session.style
        let id = editingTextID
        let origin = editingOrigin
        dismissTextEditor()
        if let id {
            session.mutate { $0.updateText(id: id, to: string) }
        } else {
            session.mutate { $0.add(.text(origin: origin, string: string), style: style) }
        }
    }

    func cancelTextEditing() {
        dismissTextEditor()
    }

    private func dismissTextEditor() {
        guard let editor = textEditor else { return }
        textEditor = nil
        editingTextID = nil
        editor.removeFromSuperview()
        session.isEditingText = false
        window?.makeFirstResponder(self)
        needsDisplay = true
    }
}

/// 文字標註的即時輸入框：字級、內距、底框色都與輸出一致；支援 IME 與多行（↵ 換行、⌘↵ 確認）。
final class AnnotationTextView: NSTextView {
    private(set) var annotationStyle: AnnotationStyle?

    convenience init(editorFrame frame: NSRect) {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 100_000, height: 100_000))
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        self.init(frame: frame, textContainer: container)
        isRichText = false
        allowsUndo = true
        isHorizontallyResizable = false
        isVerticallyResizable = false
        drawsBackground = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isContinuousSpellCheckingEnabled = false
        wantsLayer = true
        layer?.masksToBounds = true
        focusRingType = .none
    }

    func apply(style: AnnotationStyle, scale: CGFloat) {
        annotationStyle = style
        let fontPixels = style.size.fontSize * scale
        let font = AnnotationTextLayout.font(size: style.size.fontSize) as NSFont
        let color = NSColor(cgColor: style.color.cgColor()) ?? .red
        self.font = font
        textColor = color
        insertionPointColor = color
        typingAttributes = [.font: font, .foregroundColor: color]
        textStorage?.setAttributes([.font: font, .foregroundColor: color], range: NSRange(location: 0, length: textStorage?.length ?? 0))
        backgroundColor = NSColor(cgColor: AnnotationTextLayout.boxColor(for: style.color)) ?? .white
        let pad = AnnotationTextLayout.padding(fontSize: fontPixels)
        textContainerInset = NSSize(width: pad.width / scale, height: pad.height / scale)
        layer?.cornerRadius = min(fontPixels * 0.28, fontPixels) / scale
    }
}
