import AppKit
import EasyCopyPasteCore
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private unowned let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        let window = window ?? makeWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 720),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered,
                              defer: false)
        window.title = "EasyCopyPaste 設定"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(model: model))
        window.center()
        window.delegate = self
        self.window = window
        return window
    }

    func windowWillClose(_ notification: Notification) {
        model.cancelRecording()
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                retentionRow
            } header: {
                Text("保存張數")
            } footer: {
                Text("每次截圖或調低上限時，會自動刪除最舊的截圖與對應檔案，只保留最新 \(model.retentionLimit) 張。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(HotKeyAction.allCases) { action in
                    HotKeyRow(model: model, action: action)
                }
                HStack {
                    if let message = model.hotKeyMessage {
                        Label(message, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Button("全部恢復預設") { model.resetAllHotKeys() }
                }
            } header: {
                Text("全域快捷鍵")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("點按鈕後直接按下新組合；Esc 取消、⌫ 停用。只寫入剪貼簿，不會模擬 ⌘V，也不需要輔助使用權限。")
                    if model.hotKeyFailures.keys.contains(where: { model.hotKeys.combo(for: $0)?.mayBeBlockedBySystem == true }) {
                        Text("只用 ⌥／⌥⇧ 的組合在部分 macOS 版本會被系統拒絕註冊；請改成加上 ⌃ 或 ⌘ 的組合。")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("截圖資料夾") {
                HStack {
                    Text((model.store.capturesDirectory.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Spacer()
                    Button("開啟資料夾") { model.openCapturesFolder() }
                }
            }

            Section("螢幕錄製權限") {
                HStack(spacing: 10) {
                    Image(systemName: model.permissionGranted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.permissionGranted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.permissionGranted ? "已授權" : "尚未授權")
                            .font(.callout.weight(.semibold))
                        if !model.permissionGranted {
                            Text("授權後若仍無法截圖，請結束並重新開啟 EasyCopyPaste。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("重新檢查") { model.refreshPermission() }
                    Button("開啟系統設定") {
                        ScreenRecordingPermission.request()
                        ScreenRecordingPermission.openSystemSettings()
                    }
                }
            }

            SoftwareUpdateSection(updates: model.updates)
        }
        .formStyle(.grouped)
        .frame(minWidth: 500, minHeight: 600)
        .tint(Brand.accent)
        .onAppear { model.refreshPermission() }
    }

    private var retentionRow: some View {
        RetentionRow(model: model)
    }
}

private struct SoftwareUpdateSection: View {
    @ObservedObject var updates: UpdateCenter

    var body: some View {
        Section {
            LabeledContent("目前版本") {
                Text(updates.version.displayString)
                    .monospacedDigit()
                    .textSelection(.enabled)
            }

            Toggle(isOn: Binding(get: { updates.autoCheckEnabled }, set: { updates.setAutoCheckEnabled($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自動檢查更新（每 10 分鐘）")
                    Text("只會向 GitHub 查詢最新版本號，不傳送任何個人資料或截圖。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                statusLabel
                Spacer()
                if updates.isChecking {
                    ProgressView().controlSize(.small)
                }
                Button("立即檢查") { updates.checkNow() }
                    .disabled(updates.isChecking)
            }

            if case .available(let release, let isSkipped) = updates.status {
                UpdateAvailableCard(updates: updates, release: release, isSkipped: isSkipped)
            }
        } header: {
            Text("軟體更新")
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch updates.status {
        case .checking:
            Label("正在檢查…", systemImage: "arrow.triangle.2.circlepath")
                .foregroundStyle(.secondary)
        case .upToDate:
            Label("已是最新版本 · \(lastCheckedText)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
                .labelStyle(TintedIconLabelStyle(tint: .green))
        case .available(let release, _):
            Label("有新版本 \(release.version.displayString)", systemImage: "arrow.down.circle.fill")
                .labelStyle(TintedIconLabelStyle(tint: Brand.accent))
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.secondary)
                .labelStyle(TintedIconLabelStyle(tint: .orange))
        case .idle:
            Label(updates.lastCheckedAt == nil ? "尚未檢查" : lastCheckedText, systemImage: "clock")
                .foregroundStyle(.secondary)
        }
    }

    private var lastCheckedText: String {
        guard let date = updates.lastCheckedAt else { return "尚未檢查" }
        return "上次檢查 " + date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

private struct UpdateAvailableCard: View {
    @ObservedObject var updates: UpdateCenter
    let release: UpdateRelease
    let isSkipped: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("EasyCopyPaste \(release.version.displayString)")
                    .font(.headline)
                if isSkipped {
                    Text("已略過")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let published = release.publishedAt {
                    Text(published.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let summary = release.summary() {
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button {
                    updates.openDownloadPage(release)
                } label: {
                    Label("前往下載頁", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.borderedProminent)
                if isSkipped {
                    Button("取消略過") { updates.clearSkipped() }
                } else {
                    Button("略過此版本") { updates.skip(release) }
                }
                Spacer()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.accent.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Brand.accent.opacity(0.25)))
    }
}

private struct TintedIconLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}

/// 拖動滑桿時只改草稿值，放開才套用，避免拖過低值時就把舊截圖刪掉。
private struct RetentionRow: View {
    @ObservedObject var model: AppModel
    @State private var draft: Double?

    private var displayed: Int { draft.map { Int($0.rounded()) } ?? model.retentionLimit }

    var body: some View {
        HStack(spacing: 12) {
            Text("保留最新")
            Slider(value: Binding(get: { draft ?? Double(model.retentionLimit) }, set: { draft = $0 }),
                   in: Double(RetentionPolicy.allowedRange.lowerBound)...Double(RetentionPolicy.allowedRange.upperBound),
                   step: 1) { editing in
                if !editing, let value = draft {
                    model.setRetentionLimit(Int(value.rounded()))
                    draft = nil
                }
            }
            Stepper(value: Binding(get: { model.retentionLimit }, set: { model.setRetentionLimit($0) }),
                    in: RetentionPolicy.allowedRange) {
                Text("\(displayed) 張")
                    .monospacedDigit()
                    .frame(minWidth: 52, alignment: .trailing)
            }
        }
        .help(model.records.count > displayed ? "放開後會刪除最舊的 \(model.records.count - displayed) 張" : "")
    }
}

private struct HotKeyRow: View {
    @ObservedObject var model: AppModel
    let action: HotKeyAction

    private var isRecording: Bool { model.recordingAction == action }
    private var isDefault: Bool { model.hotKeys.combo(for: action) == HotKeyConfiguration.defaults.combo(for: action) }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                if let failure = model.hotKeyFailures[action] {
                    Text(failure)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Spacer()
            Button {
                isRecording ? model.cancelRecording() : model.beginRecording(action)
            } label: {
                Text(label)
                    .font(.system(.body, design: .monospaced))
                    .frame(minWidth: 110)
                    .foregroundStyle(isRecording ? Brand.accent : .primary)
            }
            .help(isRecording ? "按下新組合；Esc 取消、⌫ 停用" : "點一下後錄製新快捷鍵")
            Button {
                model.resetBinding(action)
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.borderless)
            .disabled(isDefault)
            .help("恢復預設")
        }
    }

    private var label: String {
        if isRecording { return "請按下組合…" }
        return model.hotKeys.combo(for: action)?.displayString ?? "未設定"
    }
}
