import CoreGraphics
import Foundation

public enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case select, pen, highlighter, arrow, rectangle, ellipse, line, text, mosaic, step, crop

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .select: return "選取／移動"
        case .pen: return "畫筆"
        case .highlighter: return "螢光筆"
        case .arrow: return "箭頭"
        case .rectangle: return "矩形框"
        case .ellipse: return "圓形／橢圓"
        case .line: return "直線"
        case .text: return "文字"
        case .mosaic: return "馬賽克遮罩"
        case .step: return "步驟序號"
        case .crop: return "裁切"
        }
    }

    /// 單鍵快捷鍵（大寫顯示，比對時不分大小寫）。
    public var shortcut: String {
        switch self {
        case .select: return "V"
        case .pen: return "P"
        case .highlighter: return "H"
        case .arrow: return "A"
        case .rectangle: return "R"
        case .ellipse: return "O"
        case .line: return "L"
        case .text: return "T"
        case .mosaic: return "M"
        case .step: return "N"
        case .crop: return "C"
        }
    }

    public var symbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .text: return "character.cursor.ibeam"
        case .mosaic: return "checkerboard.rectangle"
        case .step: return "1.circle"
        case .crop: return "crop"
        }
    }

    public static func tool(forShortcut key: String) -> AnnotationTool? {
        let upper = key.uppercased()
        return allCases.first { $0.shortcut == upper }
    }
}

public enum AnnotationColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case red, orange, yellow, green, blue, purple, white, black

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .red: return "紅"
        case .orange: return "橘"
        case .yellow: return "黃"
        case .green: return "綠"
        case .blue: return "藍"
        case .purple: return "紫"
        case .white: return "白"
        case .black: return "黑"
        }
    }

    /// sRGB 0～1。
    public var components: (red: CGFloat, green: CGFloat, blue: CGFloat) {
        switch self {
        case .red: return (1, 0.231, 0.188)
        case .orange: return (1, 0.584, 0)
        case .yellow: return (1, 0.839, 0.039)
        case .green: return (0.204, 0.78, 0.349)
        case .blue: return (0, 0.478, 1)
        case .purple: return (0.686, 0.322, 0.871)
        case .white: return (1, 1, 1)
        case .black: return (0, 0, 0)
        }
    }

    /// 淺色（白、黃）上面要配深色字與深色底框，其餘配白色。
    public var isLight: Bool {
        self == .white || self == .yellow
    }

    public func cgColor(alpha: CGFloat = 1) -> CGColor {
        let c = components
        return CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: alpha)
    }
}

/// 粗細檔位；數值單位是「點」，乘上文件的 `scale`（Retina 截圖為 2）才是像素。
public enum AnnotationStrokeSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case thin, medium, thick

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .thin: return "細"
        case .medium: return "中"
        case .thick: return "粗"
        }
    }

    public var lineWidth: CGFloat {
        switch self {
        case .thin: return 2
        case .medium: return 4
        case .thick: return 7
        }
    }

    public var highlighterWidth: CGFloat {
        switch self {
        case .thin: return 10
        case .medium: return 18
        case .thick: return 28
        }
    }

    public var fontSize: CGFloat {
        switch self {
        case .thin: return 16
        case .medium: return 22
        case .thick: return 32
        }
    }

    public var stepDiameter: CGFloat {
        switch self {
        case .thin: return 24
        case .medium: return 32
        case .thick: return 42
        }
    }

    public var mosaicBlock: CGFloat {
        switch self {
        case .thin: return 8
        case .medium: return 12
        case .thick: return 18
        }
    }
}

public struct AnnotationStyle: Equatable, Sendable {
    public var color: AnnotationColor
    public var size: AnnotationStrokeSize

    public init(color: AnnotationColor = .red, size: AnnotationStrokeSize = .medium) {
        self.color = color
        self.size = size
    }
}

/// 一筆標註。座標一律是「原圖像素、左上原點、y 向下」，與裁切無關；裁切只在輸出時套用。
public struct Annotation: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case pen([CGPoint])
        case highlighter([CGPoint])
        case arrow(start: CGPoint, end: CGPoint)
        case rectangle(CGRect)
        case ellipse(CGRect)
        case line(start: CGPoint, end: CGPoint)
        /// `origin` 是文字底框的左上角。
        case text(origin: CGPoint, string: String)
        case mosaic(CGRect)
        case step(center: CGPoint, number: Int)
    }

    public let id: UUID
    public var kind: Kind
    public var style: AnnotationStyle

    public init(id: UUID = UUID(), kind: Kind, style: AnnotationStyle) {
        self.id = id
        self.kind = kind
        self.style = style
    }

    public var isMosaic: Bool {
        if case .mosaic = kind { return true }
        return false
    }

    public var textString: String? {
        if case .text(_, let string) = kind { return string }
        return nil
    }

    public func offsetBy(_ delta: CGVector) -> Annotation {
        func shift(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x + delta.dx, y: point.y + delta.dy) }
        var copy = self
        switch kind {
        case .pen(let points): copy.kind = .pen(points.map(shift))
        case .highlighter(let points): copy.kind = .highlighter(points.map(shift))
        case .arrow(let start, let end): copy.kind = .arrow(start: shift(start), end: shift(end))
        case .rectangle(let rect): copy.kind = .rectangle(rect.offsetBy(dx: delta.dx, dy: delta.dy))
        case .ellipse(let rect): copy.kind = .ellipse(rect.offsetBy(dx: delta.dx, dy: delta.dy))
        case .line(let start, let end): copy.kind = .line(start: shift(start), end: shift(end))
        case .text(let origin, let string): copy.kind = .text(origin: shift(origin), string: string)
        case .mosaic(let rect): copy.kind = .mosaic(rect.offsetBy(dx: delta.dx, dy: delta.dy))
        case .step(let center, let number): copy.kind = .step(center: shift(center), number: number)
        }
        return copy
    }

    /// 外框（含筆寬），選取框與 hit-test 用。
    public func bounds(scale: CGFloat) -> CGRect {
        let half = strokeWidth(scale: scale) / 2
        switch kind {
        case .pen(let points), .highlighter(let points):
            return AnnotationGeometry.boundingRect(of: points).insetBy(dx: -half, dy: -half)
        case .arrow(let start, let end):
            let head = AnnotationGeometry.arrowHead(start: start, end: end, lineWidth: strokeWidth(scale: scale))
            return AnnotationGeometry.boundingRect(of: [start, end] + head.polygon).insetBy(dx: -half, dy: -half)
        case .line(let start, let end):
            return AnnotationGeometry.boundingRect(of: [start, end]).insetBy(dx: -half, dy: -half)
        case .rectangle(let rect), .ellipse(let rect):
            return rect.standardized.insetBy(dx: -half, dy: -half)
        case .mosaic(let rect):
            return rect.standardized
        case .text(let origin, let string):
            return CGRect(origin: origin, size: AnnotationTextLayout.boxSize(for: string, fontSize: style.size.fontSize * scale))
        case .step(let center, _):
            let radius = style.size.stepDiameter * scale / 2
            return CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        }
    }

    /// 線條類的像素筆寬；文字、馬賽克、序號回 0。
    public func strokeWidth(scale: CGFloat) -> CGFloat {
        switch kind {
        case .highlighter: return style.size.highlighterWidth * scale
        case .pen, .arrow, .line, .rectangle, .ellipse: return style.size.lineWidth * scale
        case .text, .mosaic, .step: return 0
        }
    }

    public func hitTest(_ point: CGPoint, scale: CGFloat, tolerance: CGFloat) -> Bool {
        let reach = strokeWidth(scale: scale) / 2 + tolerance
        switch kind {
        case .pen(let points), .highlighter(let points):
            if points.count == 1 { return AnnotationGeometry.distance(point, points[0]) <= reach }
            return zip(points, points.dropFirst()).contains { AnnotationGeometry.distance(from: point, toSegment: $0, $1) <= reach }
        case .arrow(let start, let end):
            let head = AnnotationGeometry.arrowHead(start: start, end: end, lineWidth: strokeWidth(scale: scale))
            return AnnotationGeometry.distance(from: point, toSegment: start, end) <= reach
                || AnnotationGeometry.boundingRect(of: head.polygon).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .line(let start, let end):
            return AnnotationGeometry.distance(from: point, toSegment: start, end) <= reach
        case .rectangle(let rect):
            let outer = rect.standardized.insetBy(dx: -reach, dy: -reach)
            let inner = rect.standardized.insetBy(dx: reach, dy: reach)
            return outer.contains(point) && (inner.isNull || inner.isEmpty || !inner.contains(point))
        case .ellipse(let rect):
            return AnnotationGeometry.isNearEllipseOutline(point, rect: rect.standardized, reach: reach)
        case .mosaic, .text, .step:
            return bounds(scale: scale).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }
}

public enum AnnotationGeometry {
    public struct ArrowHead: Equatable {
        public let tip: CGPoint
        public let base: CGPoint
        public let polygon: [CGPoint]
    }

    /// 實心三角箭頭：長度隨筆寬放大，但不超過整支箭頭的 60%，短箭頭也看得出方向。
    public static func arrowHead(start: CGPoint, end: CGPoint, lineWidth: CGFloat) -> ArrowHead {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = max(hypot(dx, dy), 0.0001)
        let headLength = min(max(lineWidth * 4.2, 12), length * 0.6)
        let headHalfWidth = max(headLength * 0.5, lineWidth * 1.6)
        let ux = dx / length
        let uy = dy / length
        let base = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)
        let left = CGPoint(x: base.x - uy * headHalfWidth, y: base.y + ux * headHalfWidth)
        let right = CGPoint(x: base.x + uy * headHalfWidth, y: base.y - ux * headHalfWidth)
        return ArrowHead(tip: end, base: base, polygon: [end, left, right])
    }

    public static func boundingRect(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    public static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    public static func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(point, a) }
        let t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return distance(point, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    public static func isNearEllipseOutline(_ point: CGPoint, rect: CGRect, reach: CGFloat) -> Bool {
        let outer = rect.insetBy(dx: -reach, dy: -reach)
        guard outer.width > 0, outer.height > 0, inEllipse(point, outer) else { return false }
        let inner = rect.insetBy(dx: reach, dy: reach)
        guard inner.width > 0, inner.height > 0 else { return true }
        return !inEllipse(point, inner)
    }

    private static func inEllipse(_ point: CGPoint, _ rect: CGRect) -> Bool {
        let rx = rect.width / 2, ry = rect.height / 2
        let nx = (point.x - rect.midX) / rx, ny = (point.y - rect.midY) / ry
        return nx * nx + ny * ny <= 1
    }

    /// 按住 Shift：直線／箭頭鎖 45° 倍數，矩形／橢圓鎖正方形／正圓。
    public static func constrainedAngle(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return end }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        return CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
    }

    public static func constrainedSquare(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }
}

/// 編輯中的標註、裁切與 Undo/Redo。純值型別，畫面只負責把操作轉成這裡的呼叫。
public struct AnnotationDocument: Equatable {
    private struct Snapshot: Equatable {
        var annotations: [Annotation]
        var cropRect: CGRect?
    }

    /// 原圖像素尺寸。
    public let imageSize: CGSize
    /// 每點幾像素（Retina 截圖為 2），筆寬、字級依此換算成像素。
    public let scale: CGFloat
    public var selectedID: UUID? {
        didSet {
            if let selectedID, !current.annotations.contains(where: { $0.id == selectedID }) {
                self.selectedID = nil
            }
        }
    }

    private var current: Snapshot
    private var saved: Snapshot
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private static let undoLimit = 200
    /// 小於這個像素的形狀視為誤觸，不新增。
    public static let minimumShapeExtent: CGFloat = 2

    public init(imageSize: CGSize, scale: CGFloat = 1) {
        self.imageSize = imageSize
        self.scale = max(1, scale)
        current = Snapshot(annotations: [], cropRect: nil)
        saved = current
    }

    // MARK: - 查詢

    public var annotations: [Annotation] { current.annotations }
    public var cropRect: CGRect? { current.cropRect }
    public var imageBounds: CGRect { CGRect(origin: .zero, size: imageSize) }
    /// 輸出（裁切後）在原圖上的範圍。
    public var outputRect: CGRect { current.cropRect ?? imageBounds }
    public var outputPixelSize: CGSize { outputRect.size }
    public var hasAnnotations: Bool { !current.annotations.isEmpty }
    public var isDirty: Bool { current != saved }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var selected: Annotation? { selectedID.flatMap(annotation(withID:)) }

    /// 下一個步驟序號：現有最大號 +1，刪掉或復原後會跟著回補。
    public var nextStepNumber: Int {
        let numbers = current.annotations.compactMap { annotation -> Int? in
            if case .step(_, let number) = annotation.kind { return number }
            return nil
        }
        return (numbers.max() ?? 0) + 1
    }

    public func annotation(withID id: UUID) -> Annotation? {
        current.annotations.first { $0.id == id }
    }

    /// 由上往下找第一個命中的標註（後畫的在上面）。`point` 是原圖像素座標。
    public func hitTest(_ point: CGPoint, tolerance: CGFloat = 4) -> UUID? {
        current.annotations.last { $0.hitTest(point, scale: scale, tolerance: tolerance) }?.id
    }

    public func imagePoint(fromOutput point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + outputRect.minX, y: point.y + outputRect.minY)
    }

    public func outputPoint(fromImage point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - outputRect.minX, y: point.y - outputRect.minY)
    }

    /// 裁切框對齊整數像素並夾進原圖範圍；太小（任一邊 < 1px）回 `nil`。
    public func normalizedCrop(_ rect: CGRect) -> CGRect? {
        let clipped = rect.standardized.intersection(imageBounds)
        guard !clipped.isNull else { return nil }
        let minX = clipped.minX.rounded(), minY = clipped.minY.rounded()
        let maxX = clipped.maxX.rounded(), maxY = clipped.maxY.rounded()
        guard maxX - minX >= 1, maxY - minY >= 1 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - 編輯

    /// 新增標註；誤觸的零面積形狀、空白文字、範圍外的馬賽克不新增並回 `nil`。
    @discardableResult
    public mutating func add(_ kind: Annotation.Kind, style: AnnotationStyle, id: UUID = UUID()) -> UUID? {
        guard let normalized = normalize(kind) else { return nil }
        let annotation = Annotation(id: id, kind: normalized, style: style)
        commit { $0.annotations.append(annotation) }
        return annotation.id
    }

    public mutating func remove(id: UUID) {
        guard annotation(withID: id) != nil else { return }
        commit { $0.annotations.removeAll { $0.id == id } }
        if selectedID == id { selectedID = nil }
    }

    public mutating func removeSelected() {
        if let selectedID { remove(id: selectedID) }
    }

    public mutating func move(id: UUID, by delta: CGVector) {
        guard delta.dx != 0 || delta.dy != 0, let index = current.annotations.firstIndex(where: { $0.id == id }) else { return }
        commit { $0.annotations[index] = $0.annotations[index].offsetBy(delta) }
    }

    /// 改文字內容；改成空白等於刪除。
    public mutating func updateText(id: UUID, to string: String) {
        guard let index = current.annotations.firstIndex(where: { $0.id == id }),
              case .text(let origin, let old) = current.annotations[index].kind else { return }
        guard !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            remove(id: id)
            return
        }
        guard string != old else { return }
        commit { $0.annotations[index].kind = .text(origin: origin, string: string) }
    }

    public mutating func restyle(id: UUID, style: AnnotationStyle) {
        guard let index = current.annotations.firstIndex(where: { $0.id == id }),
              current.annotations[index].style != style else { return }
        commit { $0.annotations[index].style = style }
    }

    public mutating func clearAnnotations() {
        guard hasAnnotations else { return }
        commit { $0.annotations.removeAll() }
        selectedID = nil
    }

    /// 套用裁切；與目前相同或無效時回 `false`。裁成整張原圖等於取消裁切。
    @discardableResult
    public mutating func applyCrop(_ rect: CGRect) -> Bool {
        guard let normalized = normalizedCrop(rect) else { return false }
        let next: CGRect? = normalized == imageBounds ? nil : normalized
        guard next != current.cropRect else { return false }
        commit { $0.cropRect = next }
        return true
    }

    public mutating func resetCrop() {
        guard current.cropRect != nil else { return }
        commit { $0.cropRect = nil }
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(current)
        current = previous
        revalidateSelection()
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(current)
        current = next
        revalidateSelection()
    }

    /// 存檔後呼叫：目前狀態成為「未修改」基準。
    public mutating func markSaved() {
        saved = current
    }

    // MARK: - 內部

    private mutating func commit(_ change: (inout Snapshot) -> Void) {
        var next = current
        change(&next)
        guard next != current else { return }
        undoStack.append(current)
        if undoStack.count > Self.undoLimit {
            undoStack.removeFirst(undoStack.count - Self.undoLimit)
        }
        redoStack.removeAll()
        current = next
    }

    private mutating func revalidateSelection() {
        let id = selectedID
        selectedID = id
    }

    private func normalize(_ kind: Annotation.Kind) -> Annotation.Kind? {
        let minimum = Self.minimumShapeExtent
        switch kind {
        case .pen(let points), .highlighter(let points):
            guard !points.isEmpty else { return nil }
            return kind
        case .arrow(let start, let end), .line(let start, let end):
            return AnnotationGeometry.distance(start, end) >= minimum ? kind : nil
        case .rectangle(let rect):
            let rect = rect.standardized
            return rect.width >= minimum && rect.height >= minimum ? .rectangle(rect) : nil
        case .ellipse(let rect):
            let rect = rect.standardized
            return rect.width >= minimum && rect.height >= minimum ? .ellipse(rect) : nil
        case .mosaic(let rect):
            guard let clipped = normalizedCrop(rect), clipped.width >= minimum, clipped.height >= minimum else { return nil }
            return .mosaic(clipped)
        case .text(let origin, let string):
            return string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .text(origin: origin, string: string)
        case .step(let center, let number):
            return number > 0 ? .step(center: center, number: number) : nil
        }
    }
}

/// 縮放檔位與「符合視窗」計算；1.0 = 100% = 截圖原本在螢幕上的點尺寸。
public enum EditorZoom {
    public static let levels: [CGFloat] = [0.1, 0.25, 0.33, 0.5, 0.67, 0.75, 1, 1.25, 1.5, 2, 3, 4, 6, 8]
    public static var minimum: CGFloat { levels[0] }
    public static var maximum: CGFloat { levels[levels.count - 1] }

    public static func zoomIn(from current: CGFloat) -> CGFloat {
        levels.first { $0 > current + 0.001 } ?? maximum
    }

    public static func zoomOut(from current: CGFloat) -> CGFloat {
        levels.last { $0 < current - 0.001 } ?? minimum
    }

    /// 符合視窗：完整放進可視範圍，小圖不放大超過 100%。
    public static func fit(content: CGSize, in viewport: CGSize, padding: CGFloat = 0) -> CGFloat {
        guard content.width > 0, content.height > 0 else { return 1 }
        let width = max(1, viewport.width - padding * 2)
        let height = max(1, viewport.height - padding * 2)
        return clamp(min(1, width / content.width, height / content.height))
    }

    public static func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, minimum), maximum)
    }

    public static func percentText(_ value: CGFloat) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}
