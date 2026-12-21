import AppKit
import EasyCopyPasteCore
import SwiftUI

struct EditorView: View {
    @ObservedObject var session: EditorSession

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hant_TW")
        formatter.dateFormat = "M/d HH:mm:ss"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                toolRail
                Divider()
                ZStack(alignment: .top) {
                    EditorCanvasRepresentable(session: session)
                    if session.navigation.isRecordMissing {
                        missingBanner.padding(.top, 10)
                    }
                }
            }
            Divider()
            bottomBar
        }
        .frame(minWidth: EditorWindowController.minSize.width, minHeight: EditorWindowController.minSize.height - 28)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(Brand.accent)
    }

    // MARK: - 頂部：前後切換、資訊、復原、縮放

    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                BarIconButton(symbol: "chevron.left", help: "上一張（←）") { session.controller?.showPrevious() }
                    .disabled(session.navigation.previous == nil)
                BarIconButton(symbol: "chevron.right", help: "下一張（→）") { session.controller?.showNext() }
                    .disabled(session.navigation.next == nil)
            }
            recordInfo
                .layoutPriority(-1)
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                BarIconButton(symbol: "arrow.uturn.backward", help: "復原（⌘Z）") { session.undo() }
                    .disabled(!session.document.canUndo)
                BarIconButton(symbol: "arrow.uturn.forward", help: "重做（⇧⌘Z）") { session.redo() }
                    .disabled(!session.document.canRedo)
                BarIconButton(symbol: "trash", help: "清除全部標註") { session.clearAnnotations() }
                    .disabled(!session.document.hasAnnotations)
            }
            Divider().frame(height: 18)
            zoomControls
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
    }

    private var recordInfo: some View {
        HStack(spacing: 6) {
            if session.navigation.ordinal > 0 {
                Text("#\(session.navigation.ordinal)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.72)))
                    .help("第 \(session.navigation.ordinal) 張，共 \(session.navigation.count) 張")
            }
            Text(Self.timeFormatter.string(from: session.record.createdAt))
                .font(.system(size: 12, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            EditorTag(text: session.record.source.displayName, color: .secondary)
            if session.navigation.isPending {
                EditorTag(text: "批次", color: Brand.accent)
            }
            Text(verbatim: "\(Int(session.document.outputPixelSize.width)) × \(Int(session.document.outputPixelSize.height)) px")
                .font(.system(size: 11, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .help("輸出像素尺寸")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var zoomControls: some View {
        HStack(spacing: 2) {
            BarIconButton(symbol: "minus.magnifyingglass", help: "縮小（⌘−）") { session.canvasHost?.zoomOut() }
            Menu {
                Button("符合視窗（⌘0）") { session.canvasHost?.fitToWindow() }
                Divider()
                ForEach([0.5, 1.0, 2.0, 4.0], id: \.self) { level in
                    Button(EditorZoom.percentText(level)) { session.canvasHost?.setZoom(level) }
                }
            } label: {
                Text(EditorZoom.percentText(session.zoom))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 44)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("目前縮放比例")
            BarIconButton(symbol: "plus.magnifyingglass", help: "放大（⌘+）") { session.canvasHost?.zoomIn() }
            BarIconButton(symbol: "arrow.down.right.and.arrow.up.left", help: "符合視窗（⌘0）") { session.canvasHost?.fitToWindow() }
            Button {
                session.canvasHost?.setZoom(1)
            } label: {
                Text("1:1")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .frame(width: 28, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("原始尺寸 100%")
        }
    }

    // MARK: - 左側：工具

    private static let toolGroups: [[AnnotationTool]] = [
        [.select],
        [.pen, .highlighter, .arrow, .rectangle, .ellipse, .line, .text, .step],
        [.mosaic, .crop],
    ]

    private var toolRail: some View {
        VStack(spacing: 2) {
            ForEach(Array(Self.toolGroups.enumerated()), id: \.offset) { index, group in
                if index > 0 {
                    Divider().frame(width: 22).padding(.vertical, 3)
                }
                ForEach(group) { tool in
                    ToolButton(tool: tool, isSelected: session.tool == tool) { session.selectTool(tool) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(width: 46)
    }

    // MARK: - 底部：樣式、動作

    private var bottomBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                ForEach(AnnotationColor.allCases) { color in
                    ColorSwatch(color: color, isSelected: session.style.color == color) { session.setColor(color) }
                }
            }
            SizePicker(selection: session.style.size) { session.setSize($0) }
            Spacer(minLength: 8)
            if session.isCropping {
                cropActions
            } else {
                saveActions
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
    }

    private var saveActions: some View {
        HStack(spacing: 8) {
            Button {
                session.controller?.copyResult()
            } label: {
                Label("複製", systemImage: "doc.on.doc")
            }
            .help("把編輯結果複製到剪貼簿，不改動截圖檔（⌘C）")
            Button {
                session.controller?.saveAsNew()
            } label: {
                Label("另存為新張", systemImage: "plus.square.on.square")
            }
            .help("保留原圖，編輯結果另存為一張新截圖並複製")
            Button {
                session.controller?.saveAndCopy()
            } label: {
                Label("儲存並複製", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            .disabled(session.navigation.isRecordMissing)
            .help("覆寫這張截圖並複製到剪貼簿（⌘S）")
        }
        .controlSize(.regular)
        .labelStyle(.titleAndIcon)
        .fixedSize()
    }

    private var cropActions: some View {
        HStack(spacing: 8) {
            if let crop = session.cropDraft {
                Text(verbatim: "\(Int(crop.width)) × \(Int(crop.height)) px")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Button("取消") { session.cancelCrop() }
                .help("離開裁切模式（Esc）")
            Button {
                session.applyCrop()
            } label: {
                Label("套用裁切", systemImage: "crop")
            }
            .buttonStyle(.borderedProminent)
            .help("套用裁切（↵），可用 ⌘Z 還原")
        }
        .fixedSize()
    }

    private var missingBanner: some View {
        Label("原截圖已被刪除，只能「另存為新張」或「複製」", systemImage: "exclamationmark.triangle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(.regularMaterial))
    }
}

private struct BarIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct ToolButton: View {
    let tool: AnnotationTool
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.symbolName)
                .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .frame(width: 32, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? Brand.accent : Color.primary.opacity(hovering ? 0.08 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(tool.title)（\(tool.shortcut)）")
        .accessibilityLabel(tool.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ColorSwatch: View {
    let color: AnnotationColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color(cgColor: color.cgColor()))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(color == .white || color == .black ? 0.35 : 0.12), lineWidth: 1))
                    .frame(width: 18, height: 18)
                if isSelected {
                    Circle()
                        .strokeBorder(Brand.accent, lineWidth: 2)
                        .frame(width: 24, height: 24)
                }
            }
            .frame(width: 24, height: 24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("\(color.title)色")
        .accessibilityLabel("\(color.title)色")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 粗細檔位：細／中／粗，同時決定筆寬、形狀線寬、文字字級與序號大小。
private struct SizePicker: View {
    let selection: AnnotationStrokeSize
    let onSelect: (AnnotationStrokeSize) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AnnotationStrokeSize.allCases) { size in
                let isSelected = selection == size
                Button {
                    onSelect(size)
                } label: {
                    HStack(spacing: 4) {
                        Capsule()
                            .fill(isSelected ? Color.white : Color.primary.opacity(0.7))
                            .frame(width: 12, height: size.lineWidth * 0.75 + 1)
                        Text(size.title)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? Brand.accent : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(size.title)：線寬 \(Int(size.lineWidth))pt、文字 \(Int(size.fontSize))pt")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
    }
}

private struct EditorTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.14)))
            .fixedSize()
    }
}
