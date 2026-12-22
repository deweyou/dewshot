import CoreGraphics
import Foundation
import FrameCore

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case zhHans
    case en

    var id: String {
        rawValue
    }
}

enum ResolvedAppLanguage: Equatable {
    case zhHans
    case en
}

struct AppStrings {
    let language: ResolvedAppLanguage

    init(
        language: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) {
        self.language = Self.resolvedLanguage(
            for: language,
            preferredLanguages: preferredLanguages
        )
    }

    static func current(
        defaults: UserDefaults = .standard,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppStrings {
        AppStrings(
            language: SettingsStore.appLanguage(defaults: defaults),
            preferredLanguages: preferredLanguages
        )
    }

    static func resolvedLanguage(
        for language: AppLanguage,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> ResolvedAppLanguage {
        switch language {
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        case .system:
            return preferredLanguages.contains { identifier in
                identifier.lowercased().hasPrefix("zh")
            } ? .zhHans : .en
        }
    }

    var settingsPrivacyAndPermissions: String {
        language == .zhHans ? "隐私与权限" : "Privacy & Permissions"
    }

    var settingsPrivacy: String {
        language == .zhHans ? "隐私" : "Privacy"
    }

    var shareUsageAndDiagnostics: String {
        language == .zhHans ? "共享使用统计与故障诊断" : "Share usage statistics and diagnostics"
    }

    var settingsPrivacyPolicy: String {
        language == .zhHans ? "隐私政策" : "Privacy Policy"
    }

    var settingsContactSupport: String {
        language == .zhHans ? "联系支持" : "Contact Support"
    }

    var selectionWidth: String { language == .zhHans ? "宽度" : "Width" }
    var selectionHeight: String { language == .zhHans ? "高度" : "Height" }
    var lockAspectRatio: String { language == .zhHans ? "锁定比例" : "Lock Aspect Ratio" }
    var unlockAspectRatio: String { language == .zhHans ? "解锁比例" : "Unlock Aspect Ratio" }
    var aspectRatioPresets: String { language == .zhHans ? "比例预设" : "Aspect Ratio Presets" }

    var confirmScreenshotHint: String {
        switch language {
        case .zhHans: "区域截图 ↵"
        case .en: "Capture Region ↵"
        }
    }

    var menuCapture: String {
        switch language {
        case .zhHans: "截屏"
        case .en: "Capture Screenshot"
        }
    }

    var menuRecordScreen: String {
        switch language {
        case .zhHans: "录屏"
        case .en: "Record Screen"
        }
    }

    var menuFullScreenCapture: String {
        language == .zhHans ? "全屏截屏" : "Capture Full Screen"
    }

    var menuDelayedCapture: String {
        language == .zhHans ? "延时截屏" : "Delayed Screenshot"
    }

    func captureSelectionPrompt(action: String) -> String {
        language == .zhHans ? "拖拽选区，按回车确认「\(action)」" : "Select an area and press Return for \(action)"
    }

    var menuSettings: String {
        switch language {
        case .zhHans: "设置…"
        case .en: "Settings..."
        }
    }

    var menuCaptureHistory: String {
        captureHistoryTitle
    }

    var recordingSettings: String { language == .zhHans ? "录屏" : "Recording" }
    var preparingRecording: String { language == .zhHans ? "准备录制…" : "Preparing…" }
    func recordingStartsIn(_ seconds: Int) -> String {
        language == .zhHans ? "\(seconds) 秒后开始录制" : "Starting in \(seconds)s"
    }

    var recordingCountdown: String { language == .zhHans ? "开始倒计时" : "Start countdown" }
    var recordingCursor: String { language == .zhHans ? "显示鼠标指针" : "Show cursor" }
    var recordingClicks: String { language == .zhHans ? "高亮鼠标点击" : "Highlight clicks" }
    var recordingGIFSize: String { language == .zhHans ? "GIF 分辨率" : "GIF resolution" }
    var recordingFormatCaption: String { language == .zhHans ? "格式" : "Format" }

    func switchRecordingFormatHint(to format: String) -> String {
        language == .zhHans ? "切换为 \(format)" : "Switch to \(format)"
    }
    func countdownLabel(_ seconds: Int) -> String {
        if seconds == 0 { return language == .zhHans ? "关闭" : "Off" }
        return language == .zhHans ? "\(seconds) 秒" : "\(seconds) seconds"
    }
    func gifScaleLabel(_ percent: Int) -> String {
        if percent == 100 { return language == .zhHans ? "原始尺寸" : "Original size" }
        return "\(percent)%"
    }

    var pauseRecording: String { language == .zhHans ? "暂停录制" : "Pause Recording" }
    var resumeRecording: String { language == .zhHans ? "继续录制" : "Resume Recording" }
    var restartRecording: String { language == .zhHans ? "重新开始" : "Restart Recording" }
    var discardRecording: String { language == .zhHans ? "删除录制" : "Discard Recording" }
    var confirmRestart: String { language == .zhHans ? "确认重录" : "Restart?" }
    var confirmDiscard: String { language == .zhHans ? "确认删除" : "Discard?" }
    var processingRecording: String { language == .zhHans ? "正在处理录制…" : "Finishing recording…" }
    var interruptedRecording: String { language == .zhHans ? "录屏已中断" : "Recording interrupted" }
    var keepPartialRecording: String { language == .zhHans ? "保留已录内容" : "Keep Recording" }
    var recordingDiskFull: String { language == .zhHans ? "磁盘空间不足，请腾出空间后再试。" : "Free up disk space and try again." }

    var menuStopRecording: String {
        switch language {
        case .zhHans: "停止录制"
        case .en: "Stop Recording"
        }
    }

    var menuQuit: String {
        switch language {
        case .zhHans: "退出"
        case .en: "Quit"
        }
    }

    var settingsTitle: String {
        switch language {
        case .zhHans: "设置"
        case .en: "Settings"
        }
    }

    var captureToolbarTitle: String { language == .zhHans ? "截图启动台" : "Capture Toolbar" }
    var captureToolbarShowLabels: String { language == .zhHans ? "显示按钮文字" : "Show button labels" }
    var settingsTheme: String { language == .zhHans ? "主题" : "Theme" }
    var toolbarButtonsTitle: String { language == .zhHans ? "按钮与排序" : "Buttons and Order" }
    var toolbarDragHint: String { language == .zhHans ? "拖动调整顺序" : "Drag to reorder" }
    var toolbarMinimumHint: String { language == .zhHans ? "至少保留一个按钮" : "Keep at least one button visible" }
    var captureToolbarReset: String { language == .zhHans ? "恢复默认" : "Restore Defaults" }
    var toolbarMoveUp: String { language == .zhHans ? "上移" : "Move Up" }
    var toolbarMoveDown: String { language == .zhHans ? "下移" : "Move Down" }

    var settingsCapture: String {
        switch language {
        case .zhHans: "捕获"
        case .en: "Capture"
        }
    }

    var settingsAppUpdates: String { language == .zhHans ? "软件更新" : "Software Updates" }
    var settingsCurrentVersion: String { language == .zhHans ? "当前版本" : "Current Version" }
    var settingsCheckForUpdates: String { language == .zhHans ? "检查更新" : "Check for Updates" }
    var settingsUpdaterUnavailable: String { language == .zhHans ? "此构建未配置更新服务。" : "Updates are unavailable for this build." }

    var developmentShortcutsDisabled: String {
        switch language {
        case .zhHans: "Dev 并行模式下，全局快捷键由正式版使用。可从 Dev 菜单栏发起截图或录屏。"
        case .en: "Global shortcuts stay with the production app in parallel mode. Use the Dev menu to capture."
        }
    }

    var settingsShortcuts: String {
        switch language {
        case .zhHans: "快捷键"
        case .en: "Shortcuts"
        }
    }

    var settingsLaunchAtLogin: String {
        switch language {
        case .zhHans: "登录时启动"
        case .en: "Launch at login"
        }
    }

    var settingsLaunchAtLoginRequiresApproval: String {
        switch language {
        case .zhHans: "请在系统设置的“登录项与扩展”中允许 DewShot。"
        case .en: "Allow DewShot in Login Items & Extensions in System Settings."
        }
    }

    func settingsLaunchAtLoginUpdateFailed(errorDescription: String) -> String {
        switch language {
        case .zhHans: "无法更新登录项：\(errorDescription)"
        case .en: "Could not update login item: \(errorDescription)"
        }
    }

    var settingsAutomaticallyCopyCaptures: String {
        switch language {
        case .zhHans: "自动复制到剪贴板"
        case .en: "Automatically copy to clipboard"
        }
    }

    var settingsAutomaticallyCopyCapturesDescription: String {
        switch language {
        case .zhHans: "截图或录屏完成后直接复制"
        case .en: "Copy screenshots and recordings when they finish"
        }
    }

    var settingsQuickAccessDismissal: String {
        switch language {
        case .zhHans: "角落预览自动关闭"
        case .en: "Close corner previews"
        }
    }

    func settingsQuickAccessDismissalOption(_ dismissal: QuickAccessDismissal) -> String {
        switch (language, dismissal) {
        case (.zhHans, .never): "永不"
        case (.en, .never): "Never"
        case (.zhHans, .oneMinute): "1 分钟后"
        case (.en, .oneMinute): "After 1 minute"
        case (.zhHans, _): "\(dismissal.rawValue) 秒后"
        case (.en, _): "After \(dismissal.rawValue) seconds"
        }
    }

    var settingsAfterCapture: String {
        switch language {
        case .zhHans: "捕获后"
        case .en: "After Capture"
        }
    }

    var settingsPermissions: String {
        switch language {
        case .zhHans: "权限"
        case .en: "Permissions"
        }
    }

    var settingsAbout: String {
        switch language {
        case .zhHans: "关于 DewShot"
        case .en: "About DewShot"
        }
    }

    var settingsScreenshotShortcut: String {
        switch language {
        case .zhHans: "截图快捷键"
        case .en: "Screenshot shortcut"
        }
    }

    var settingsRecordingShortcut: String {
        switch language {
        case .zhHans: "录屏快捷键"
        case .en: "Recording shortcut"
        }
    }

    var restoreShortcuts: String {
        switch language {
        case .zhHans: "重新注册快捷键"
        case .en: "Re-register Shortcuts"
        }
    }

    var shortcutsRegistered: String {
        switch language {
        case .zhHans: "快捷键已重新注册"
        case .en: "Shortcuts re-registered"
        }
    }

    var shortcutsRetrying: String {
        switch language {
        case .zhHans: "正在重试…"
        case .en: "Retrying…"
        }
    }

    var settingsShortcutRecorderPrompt: String {
        switch language {
        case .zhHans: "按下快捷键"
        case .en: "Press shortcut"
        }
    }

    var settingsShortcutRecorderUnset: String {
        switch language {
        case .zhHans: "未设置"
        case .en: "Not set"
        }
    }

    var settingsShortcutRecorderInsufficientModifiers: String {
        switch language {
        case .zhHans: "请使用 ⌘、⌥ 或 ⌃ 中的至少一个"
        case .en: "Use at least one of Command, Option, or Control"
        }
    }

    var settingsShortcutRecorderUnsupportedKey: String {
        switch language {
        case .zhHans: "只支持字母或数字"
        case .en: "Use a letter or number key"
        }
    }

    var settingsShortcutRecorderReservedShortcut: String {
        switch language {
        case .zhHans: "这个快捷键已由 DewShot 保留"
        case .en: "This shortcut is reserved by DewShot"
        }
    }

    var settingsShortcutRecorderDuplicateShortcut: String {
        switch language {
        case .zhHans: "这个快捷键已被 DewShot 的另一个操作使用"
        case .en: "Already used by another DewShot shortcut"
        }
    }

    func settingsShortcutRecorderError(_ failure: ScreenshotShortcutValidationFailure) -> String {
        switch failure {
        case .insufficientModifiers:
            settingsShortcutRecorderInsufficientModifiers
        case .unsupportedKey:
            settingsShortcutRecorderUnsupportedKey
        case .reservedShortcut:
            settingsShortcutRecorderReservedShortcut
        case .duplicateShortcut:
            settingsShortcutRecorderDuplicateShortcut
        }
    }

    var settingsScreenRecordingPermission: String {
        switch language {
        case .zhHans: "屏幕录制权限"
        case .en: "Screen Recording permission"
        }
    }

    var settingsAccessibilityPermission: String {
        switch language {
        case .zhHans: "辅助功能权限"
        case .en: "Accessibility permission"
        }
    }

    var settingsInputMonitoringPermission: String {
        switch language {
        case .zhHans: "输入监控权限"
        case .en: "Input Monitoring permission"
        }
    }

    var settingsScreenRecordingPurpose: String {
        switch language {
        case .zhHans: "用于截图和录屏"
        case .en: "Used to take screenshots and record your screen"
        }
    }

    var settingsAccessibilityPurpose: String {
        switch language {
        case .zhHans: "用于自动滚动截图"
        case .en: "Used for automatic scrolling during capture"
        }
    }

    var settingsInputMonitoringPurpose: String {
        switch language {
        case .zhHans: "用于录屏时显示按键"
        case .en: "Used to show keystrokes in recordings"
        }
    }

    var settingsPermissionGranted: String {
        switch language {
        case .zhHans: "已开启"
        case .en: "Granted"
        }
    }

    var settingsOpenSystemSettings: String {
        switch language {
        case .zhHans: "前往设置"
        case .en: "Open Settings"
        }
    }

    var autoScrollPermissionMessage: String {
        switch language {
        case .zhHans: "开启辅助功能权限以自动滚动"
        case .en: "Allow Accessibility to auto-scroll."
        }
    }

    var startRecording: String { language == .zhHans ? "开始录制" : "Start Recording" }
    var showMouseHints: String { language == .zhHans ? "显示鼠标提示" : "Show Mouse Hints" }
    var showKeyboardHints: String { language == .zhHans ? "显示键盘提示" : "Show Keyboard Hints" }
    var mouseHintsCaption: String { language == .zhHans ? "鼠标" : "Mouse" }
    var keyboardHintsCaption: String { language == .zhHans ? "按键" : "Keys" }

    var keyboardHintsPermissionTitle: String {
        switch language {
        case .zhHans: "按键提示需要输入监控权限"
        case .en: "Keystroke hints need Input Monitoring permission"
        }
    }

    var keyboardHintsPermissionMessage: String {
        switch language {
        case .zhHans: "在系统设置中允许 DewShot 在录屏时显示按键。你也可以直接开始录制。"
        case .en: "Allow DewShot in System Settings to show keystrokes in recordings. You can still start recording."
        }
    }

    var settingsSaveLocation: String {
        switch language {
        case .zhHans: "保存位置"
        case .en: "Save location"
        }
    }

    var settingsRestoreDefaultFolder: String {
        switch language {
        case .zhHans: "恢复默认"
        case .en: "Restore Default"
        }
    }

    var settingsSaveFolderOnFirstSave: String {
        switch language {
        case .zhHans: "首次保存时选择文件夹"
        case .en: "Choose a folder on first save"
        }
    }

    var settingsWindowScreenshotDecorationStyle: String {
        switch language {
        case .zhHans: "窗口截图样式"
        case .en: "Window screenshot style"
        }
    }

    var settingsImageWorkspaceSaveCurrentBehavior: String {
        switch language {
        case .zhHans: "编辑保存方式"
        case .en: "Edited screenshot save"
        }
    }

    func windowScreenshotDecorationStyleName(_ style: WindowScreenshotDecorationStyle) -> String {
        switch style {
        case .softBackdrop:
            switch language {
            case .zhHans: "柔和背景"
            case .en: "Soft Backdrop"
            }
        case .canvasGlow:
            switch language {
            case .zhHans: "画布光影"
            case .en: "Canvas Glow"
            }
        case .transparentShadow:
            switch language {
            case .zhHans: "透明投影"
            case .en: "Transparent Shadow"
            }
        case .original:
            switch language {
            case .zhHans: "原图"
            case .en: "Original"
            }
        }
    }

    func imageWorkspaceSaveCurrentBehaviorName(_ behavior: ImageWorkspaceSaveCurrentBehavior) -> String {
        switch behavior {
        case .askEveryTime:
            switch language {
            case .zhHans: "每次询问"
            case .en: "Ask Every Time"
            }
        case .replaceCurrent:
            switch language {
            case .zhHans: "替换当前图"
            case .en: "Replace Current"
            }
        case .saveAsNew:
            switch language {
            case .zhHans: "另存新图"
            case .en: "Save As New"
            }
        }
    }

    var settingsChooseFolder: String {
        switch language {
        case .zhHans: "选择..."
        case .en: "Choose..."
        }
    }

    var settingsLanguage: String {
        switch language {
        case .zhHans: "语言"
        case .en: "Language"
        }
    }

    var settingsOCRLanguages: String {
        switch language {
        case .zhHans: "OCR 识别语言"
        case .en: "OCR Languages"
        }
    }

    var settingsChooseOCRLanguages: String {
        switch language {
        case .zhHans: "选择语言..."
        case .en: "Select Languages..."
        }
    }

    func settingsOCRLanguagesSelected(count: Int, total: Int) -> String {
        switch language {
        case .zhHans: "\(count) / \(total) 种语言已启用"
        case .en: "\(count) of \(total) languages enabled"
        }
    }

    var settingsRecordingMouseHintColor: String {
        switch language {
        case .zhHans: "录屏鼠标提示颜色"
        case .en: "Recording mouse hint color"
        }
    }

    var settingsCaptureHistory: String {
        switch language {
        case .zhHans: "本地历史"
        case .en: "Local history"
        }
    }

    var settingsCaptureHistoryEnabled: String {
        switch language {
        case .zhHans: "保存最近捕获"
        case .en: "Keep recent captures"
        }
    }

    var settingsCaptureHistoryRetention: String {
        switch language {
        case .zhHans: "保留时间"
        case .en: "Retention"
        }
    }

    var settingsCaptureHistorySizeLimit: String {
        switch language {
        case .zhHans: "容量上限"
        case .en: "Size limit"
        }
    }

    var settingsCaptureHistoryClear: String {
        switch language {
        case .zhHans: "清空历史"
        case .en: "Clear History"
        }
    }

    var settingsCaptureHistoryClearConfirmationTitle: String {
        switch language {
        case .zhHans: "清空本地历史？"
        case .en: "Clear local history?"
        }
    }

    var settingsCaptureHistoryClearConfirmationMessage: String {
        switch language {
        case .zhHans: "这会删除 DewShot 缓存中的全部截图和录屏。已另存的文件会保留。"
        case .en: "This deletes all screenshots and recordings cached by DewShot. Files saved elsewhere will be kept."
        }
    }

    var settingsCaptureHistoryCleared: String {
        switch language {
        case .zhHans: "本地历史已清空"
        case .en: "Local history cleared"
        }
    }

    func settingsCaptureHistoryClearFailed(errorDescription: String) -> String {
        switch language {
        case .zhHans: "清空失败：\(errorDescription)"
        case .en: "Could not clear history: \(errorDescription)"
        }
    }

    var settingsAppName: String {
        switch language {
        case .zhHans: "应用"
        case .en: "App"
        }
    }

    var settingsVersion: String {
        switch language {
        case .zhHans: "版本"
        case .en: "Version"
        }
    }

    var settingsBuild: String {
        switch language {
        case .zhHans: "构建"
        case .en: "Build"
        }
    }

    var capturePlaceholder: String {
        switch language {
        case .zhHans: "拖拽以选择截图区域"
        case .en: "Drag to select an area"
        }
    }

    var regionCapture: String {
        switch language {
        case .zhHans: "区域截图"
        case .en: "Region capture"
        }
    }

    var scrollingScreenshotAction: String {
        switch language {
        case .zhHans: "滚动长截图"
        case .en: "Scrolling Screenshot"
        }
    }

    var scrollingScreenshotStart: String {
        switch language {
        case .zhHans: "开始"
        case .en: "Start"
        }
    }

    var scrollingScreenshotFinish: String {
        switch language {
        case .zhHans: "完成"
        case .en: "Finish"
        }
    }

    var scrollingScreenshotAutoScroll: String {
        switch language {
        case .zhHans: "自动滚动"
        case .en: "Auto Scroll"
        }
    }

    var scrollingScreenshotStopAutoScroll: String {
        switch language {
        case .zhHans: "停止滚动"
        case .en: "Stop Auto Scroll"
        }
    }

    var scrollingScreenshotCancel: String {
        switch language {
        case .zhHans: "取消"
        case .en: "Cancel"
        }
    }

    var scrollingScreenshotFailedTitle: String {
        switch language {
        case .zhHans: "滚动截图失败"
        case .en: "Scrolling screenshot failed"
        }
    }

    var scrollingScreenshotInsufficientProgress: String {
        switch language {
        case .zhHans: "没有检测到可滚动的内容。请确认选区覆盖可滚动区域。"
        case .en: "DewShot did not detect scrollable content. Make sure the selection covers a scrollable area."
        }
    }

    var scrollingScreenshotNoReliableOverlap: String {
        switch language {
        case .zhHans: "没有找到可拼接的重叠区域。请慢一点滚动，并保持同一个区域可见。"
        case .en: "DewShot could not match the captured frames. Scroll more slowly and keep the same region visible."
        }
    }

    var quickAccessSave: String {
        switch language {
        case .zhHans: "保存"
        case .en: "Save"
        }
    }

    var quickAccessCopy: String {
        switch language {
        case .zhHans: "复制"
        case .en: "Copy"
        }
    }

    var quickAccessOCR: String {
        switch language {
        case .zhHans: "识别文字"
        case .en: "Recognize Text"
        }
    }

    var quickAccessClose: String {
        switch language {
        case .zhHans: "关闭"
        case .en: "Close"
        }
    }

    var quickAccessOpen: String {
        switch language {
        case .zhHans: "在默认 App 中打开"
        case .en: "Open in Default App"
        }
    }

    var externalOpenFailed: String {
        switch language {
        case .zhHans: "无法在默认 App 中打开"
        case .en: "Couldn’t Open in Default App"
        }
    }

    var videoQuickAccessDownload: String {
        switch language {
        case .zhHans: "下载"
        case .en: "Download"
        }
    }

    var videoQuickAccessCopy: String {
        switch language {
        case .zhHans: "复制"
        case .en: "Copy"
        }
    }

    var videoQuickAccessPreview: String {
        switch language {
        case .zhHans: "预览"
        case .en: "Preview"
        }
    }

    var videoQuickAccessEdit: String {
        switch language {
        case .zhHans: "编辑"
        case .en: "Edit"
        }
    }

    var videoEditingMP4Only: String {
        switch language {
        case .zhHans: "此版本仅支持编辑 MP4"
        case .en: "MP4 editing only in this version"
        }
    }

    var videoEditorPlayPause: String {
        switch language {
        case .zhHans: "播放/暂停"
        case .en: "Play/Pause"
        }
    }

    var videoEditorStartTime: String {
        switch language {
        case .zhHans: "开始时间"
        case .en: "Start time"
        }
    }

    var videoEditorEndTime: String {
        switch language {
        case .zhHans: "结束时间"
        case .en: "End time"
        }
    }

    var videoEditorStartShort: String {
        switch language {
        case .zhHans: "开始"
        case .en: "Start"
        }
    }

    var videoEditorEndShort: String {
        switch language {
        case .zhHans: "结束"
        case .en: "End"
        }
    }

    var videoEditorPlaybackSpeed: String {
        switch language {
        case .zhHans: "播放速度"
        case .en: "Playback speed"
        }
    }

    var videoEditorSpeedShort: String {
        switch language {
        case .zhHans: "速度"
        case .en: "Speed"
        }
    }

    var videoEditorOutputDurationShort: String {
        switch language {
        case .zhHans: "变速后"
        case .en: "Output"
        }
    }

    var quickAccessCopied: String {
        switch language {
        case .zhHans: "已复制"
        case .en: "Copied"
        }
    }

    func quickAccessSaved(to folder: String) -> String {
        switch language {
        case .zhHans: "已保存到\(folder)"
        case .en: "Saved to \(folder)"
        }
    }

    var quickAccessPin: String {
        switch language {
        case .zhHans: "固定到预览窗口"
        case .en: "Pin to Preview Window"
        }
    }

    var workspaceUndo: String {
        switch language {
        case .zhHans: "撤销"
        case .en: "Undo"
        }
    }

    var workspaceRedo: String {
        switch language {
        case .zhHans: "重做"
        case .en: "Redo"
        }
    }

    var workspaceSaveCurrent: String {
        switch language {
        case .zhHans: "保存当前稿"
        case .en: "Save Current"
        }
    }

    var workspaceSaveAndCopy: String {
        switch language {
        case .zhHans: "保存并复制"
        case .en: "Save and Copy"
        }
    }

    var workspaceSaveAndDownload: String {
        switch language {
        case .zhHans: "保存并下载"
        case .en: "Save and Download"
        }
    }

    var workspaceReplaceCurrent: String {
        switch language {
        case .zhHans: "替换当前图"
        case .en: "Replace Current"
        }
    }

    var workspaceSaveAsNew: String {
        switch language {
        case .zhHans: "另存新图"
        case .en: "Save As New"
        }
    }

    var workspaceDiscardEdits: String {
        switch language {
        case .zhHans: "不保存"
        case .en: "Don't Save"
        }
    }

    var workspaceUnsavedChangesTitle: String {
        switch language {
        case .zhHans: "保存编辑？"
        case .en: "Save edits?"
        }
    }

    var workspaceUnsavedChangesMessage: String {
        switch language {
        case .zhHans: "关闭前选择替换当前图、保存为一张新的 Quick Access 预览、不保存并关闭，或取消并继续编辑。"
        case .en: "Before closing, replace the current image, save a new Quick Access preview, close without saving, or cancel and keep editing."
        }
    }

    var videoUnsavedChangesMessage: String {
        switch language {
        case .zhHans: "关闭前选择替换当前录屏、保存为一条新的 Quick Access 录屏、不保存并关闭，或取消并继续编辑。"
        case .en: "Before closing, replace the current recording, save a new Quick Access recording, close without saving, or cancel and keep editing."
        }
    }

    var videoReplaceCurrent: String {
        switch language {
        case .zhHans: "替换当前录屏"
        case .en: "Replace Current"
        }
    }

    var videoSaveAsNew: String {
        switch language {
        case .zhHans: "另存新录屏"
        case .en: "Save As New"
        }
    }

    var workspaceCopy: String {
        switch language {
        case .zhHans: "复制"
        case .en: "Copy"
        }
    }

    var workspaceDownload: String {
        switch language {
        case .zhHans: "下载"
        case .en: "Download"
        }
    }

    var workspaceEdit: String {
        switch language {
        case .zhHans: "编辑"
        case .en: "Edit"
        }
    }

    var workspaceColorOptions: String {
        switch language {
        case .zhHans: "颜色"
        case .en: "Color"
        }
    }

    var workspaceThicknessOptions: String {
        switch language {
        case .zhHans: "粗细"
        case .en: "Thickness"
        }
    }

    var workspaceFontSizeOptions: String {
        switch language {
        case .zhHans: "字号"
        case .en: "Font Size"
        }
    }

    func workspaceToolTitle(_ tool: ImageAnnotationTool) -> String {
        switch (language, tool) {
        case (.zhHans, .select): "选择"
        case (.en, .select): "Select"
        case (.zhHans, .mosaic): "马赛克"
        case (.en, .mosaic): "Mosaic"
        case (.zhHans, .shape): "形状"
        case (.en, .shape): "Shape"
        case (.zhHans, .brush): "画笔"
        case (.en, .brush): "Brush"
        case (.zhHans, .text): "文本"
        case (.en, .text): "Text"
        case (.zhHans, .highlight): "高亮"
        case (.en, .highlight): "Highlight"
        }
    }

    func workspaceToolOptionsTitle(_ tool: ImageAnnotationTool) -> String {
        switch language {
        case .zhHans: "\(workspaceToolTitle(tool))选项"
        case .en: "\(workspaceToolTitle(tool)) Options"
        }
    }

    func workspaceShapeKindTitle(_ shapeKind: ImageAnnotationShapeKind) -> String {
        switch (language, shapeKind) {
        case (.zhHans, .rectangle): "矩形"
        case (.en, .rectangle): "Rectangle"
        case (.zhHans, .ellipse): "椭圆"
        case (.en, .ellipse): "Oval"
        case (.zhHans, .line): "直线"
        case (.en, .line): "Line"
        case (.zhHans, .arrow): "箭头"
        case (.en, .arrow): "Arrow"
        }
    }

    func workspaceMosaicModeTitle(_ mosaicMode: ImageAnnotationMosaicMode) -> String {
        switch (language, mosaicMode) {
        case (.zhHans, .rectangle): "区域"
        case (.en, .rectangle): "Region"
        case (.zhHans, .brush): "画笔"
        case (.en, .brush): "Brush"
        case (.zhHans, .blur): "模糊"
        case (.en, .blur): "Blur"
        case (.zhHans, .redact): "纯色遮挡"
        case (.en, .redact): "Solid redaction"
        }
    }

    func workspaceColorTitle(_ color: ImageAnnotationColor) -> String {
        if color == .red {
            switch language {
            case .zhHans: return "红色"
            case .en: return "Red"
            }
        }

        if color == .yellow {
            switch language {
            case .zhHans: return "黄色"
            case .en: return "Yellow"
            }
        }

        if color == .blue {
            switch language {
            case .zhHans: return "蓝色"
            case .en: return "Blue"
            }
        }

        if color == .green {
            switch language {
            case .zhHans: return "绿色"
            case .en: return "Green"
            }
        }

        if color == .white {
            switch language {
            case .zhHans: return "白色"
            case .en: return "White"
            }
        }

        if color == .black {
            switch language {
            case .zhHans: return "黑色"
            case .en: return "Black"
            }
        }

        switch language {
        case .zhHans: return "颜色"
        case .en: return "Color"
        }
    }

    func workspaceLineWidth(_ width: CGFloat) -> String {
        "\(Int(width)) px"
    }

    func workspaceFontSize(_ size: CGFloat) -> String {
        "\(Int(size)) pt"
    }

    func workspaceFontWeightTitle(_ weight: ImageAnnotationFontWeight) -> String {
        switch (language, weight) {
        case (.zhHans, .regular): "常规"
        case (.en, .regular): "Regular"
        case (.zhHans, .bold): "粗体"
        case (.en, .bold): "Bold"
        }
    }

    var captureHistoryTitle: String {
        switch language {
        case .zhHans: "历史记录"
        case .en: "History"
        }
    }

    var captureHistoryMoreActions: String {
        switch language {
        case .zhHans: "更多操作"
        case .en: "More Actions"
        }
    }

    var captureHistoryOpen: String {
        switch language {
        case .zhHans: "打开预览"
        case .en: "Open Preview"
        }
    }

    var captureHistoryRestore: String {
        switch language {
        case .zhHans: "恢复"
        case .en: "Restore"
        }
    }

    var captureHistoryDelete: String {
        switch language {
        case .zhHans: "删除"
        case .en: "Delete"
        }
    }

    var captureHistoryDeleteConfirmationTitle: String {
        switch language {
        case .zhHans: "删除这条记录？"
        case .en: "Delete this capture?"
        }
    }

    var captureHistoryDeleteConfirmationMessage: String {
        switch language {
        case .zhHans: "这会永久删除 DewShot 缓存的文件，无法撤销。"
        case .en: "This permanently deletes the cached file from DewShot and cannot be undone."
        }
    }

    var captureHistoryFilterAccessibilityLabel: String {
        switch language {
        case .zhHans: "筛选历史记录"
        case .en: "Filter History"
        }
    }

    var captureHistoryEmpty: String {
        switch language {
        case .zhHans: "暂无本地历史"
        case .en: "No local history yet"
        }
    }

    var captureHistoryEmptyMessage: String {
        switch language {
        case .zhHans: "新截图和录屏会显示在这里。"
        case .en: "Screenshots and recordings you take will appear here."
        }
    }

    func captureHistoryFilterEmptyTitle(for kind: CaptureHistoryKind) -> String {
        switch (language, kind) {
        case (.zhHans, .screenshot): "暂无截图"
        case (.zhHans, .recording): "暂无录屏"
        case (.en, .screenshot): "No screenshots"
        case (.en, .recording): "No recordings"
        }
    }

    var captureHistoryDisabledTitle: String {
        switch language {
        case .zhHans: "历史记录已关闭"
        case .en: "Capture history is off"
        }
    }

    var captureHistoryDisabledMessage: String {
        switch language {
        case .zhHans: "在设置里开启「保存最近捕获」后，新记录会出现在这里。"
        case .en: "Turn on recent captures in Settings to keep new screenshots and recordings here."
        }
    }

    var captureHistoryFilterAll: String {
        switch language {
        case .zhHans: "全部"
        case .en: "All"
        }
    }

    var captureHistoryFilterScreenshots: String {
        switch language {
        case .zhHans: "截图"
        case .en: "Screenshots"
        }
    }

    var captureHistoryFilterRecordings: String {
        switch language {
        case .zhHans: "录屏"
        case .en: "Recordings"
        }
    }

    var captureHistoryKindScreenshot: String {
        switch language {
        case .zhHans: "截图"
        case .en: "Screenshot"
        }
    }

    var captureHistoryKindRecording: String {
        switch language {
        case .zhHans: "录屏"
        case .en: "Recording"
        }
    }

    var ocrPanelTitle: String {
        switch language {
        case .zhHans: "识别文字"
        case .en: "Recognized Text"
        }
    }

    var ocrFullTextView: String {
        language == .zhHans ? "全文" : "Full Text"
    }

    var ocrTextBlocksView: String {
        language == .zhHans ? "分块" : "Blocks"
    }

    var ocrCopyAll: String {
        switch language {
        case .zhHans: "复制全部"
        case .en: "Copy All"
        }
    }

    var ocrSelectAll: String {
        switch language {
        case .zhHans: "全选"
        case .en: "Select All"
        }
    }

    var ocrDeselectAll: String {
        switch language {
        case .zhHans: "清空"
        case .en: "Clear"
        }
    }

    var ocrCopySelected: String {
        switch language {
        case .zhHans: "复制"
        case .en: "Copy Selected"
        }
    }

    var ocrRecognizing: String {
        switch language {
        case .zhHans: "正在识别..."
        case .en: "Recognizing..."
        }
    }

    var ocrNoTextFound: String {
        switch language {
        case .zhHans: "未识别到文字"
        case .en: "No text found"
        }
    }

    var ocrFailedTitle: String {
        switch language {
        case .zhHans: "文字识别失败"
        case .en: "Text recognition failed"
        }
    }

    var ocrCopied: String {
        switch language {
        case .zhHans: "已复制文字"
        case .en: "Text copied"
        }
    }

    func ocrLanguageDisplayName(_ option: OCRLanguageOption) -> String {
        switch (language, option) {
        case (.zhHans, .simplifiedChinese): "简体中文"
        case (.en, .simplifiedChinese): "Simplified Chinese"
        case (.zhHans, .traditionalChinese): "繁体中文"
        case (.en, .traditionalChinese): "Traditional Chinese"
        case (.zhHans, .english): "英文"
        case (.en, .english): "English"
        case (.zhHans, .japanese): "日文"
        case (.en, .japanese): "Japanese"
        case (.zhHans, .korean): "韩文"
        case (.en, .korean): "Korean"
        case (.zhHans, .french): "法文"
        case (.en, .french): "French"
        case (.zhHans, .italian): "意大利文"
        case (.en, .italian): "Italian"
        case (.zhHans, .german): "德文"
        case (.en, .german): "German"
        case (.zhHans, .spanish): "西班牙文"
        case (.en, .spanish): "Spanish"
        case (.zhHans, .portugueseBrazil): "葡萄牙文（巴西）"
        case (.en, .portugueseBrazil): "Portuguese (Brazil)"
        case (.zhHans, .russian): "俄文"
        case (.en, .russian): "Russian"
        case (.zhHans, .ukrainian): "乌克兰文"
        case (.en, .ukrainian): "Ukrainian"
        case (.zhHans, .thai): "泰文"
        case (.en, .thai): "Thai"
        case (.zhHans, .vietnamese): "越南文"
        case (.en, .vietnamese): "Vietnamese"
        case (.zhHans, .arabic): "阿拉伯文"
        case (.en, .arabic): "Arabic"
        case (.zhHans, .turkish): "土耳其文"
        case (.en, .turkish): "Turkish"
        case (.zhHans, .indonesian): "印度尼西亚文"
        case (.en, .indonesian): "Indonesian"
        case (.zhHans, .czech): "捷克文"
        case (.en, .czech): "Czech"
        case (.zhHans, .danish): "丹麦文"
        case (.en, .danish): "Danish"
        case (.zhHans, .dutch): "荷兰文"
        case (.en, .dutch): "Dutch"
        case (.zhHans, .norwegian): "挪威文"
        case (.en, .norwegian): "Norwegian"
        case (.zhHans, .malay): "马来文"
        case (.en, .malay): "Malay"
        case (.zhHans, .polish): "波兰文"
        case (.en, .polish): "Polish"
        case (.zhHans, .romanian): "罗马尼亚文"
        case (.en, .romanian): "Romanian"
        case (.zhHans, .swedish): "瑞典文"
        case (.en, .swedish): "Swedish"
        }
    }

    var ok: String {
        switch language {
        case .zhHans: "好"
        case .en: "OK"
        }
    }

    var done: String {
        switch language {
        case .zhHans: "完成"
        case .en: "Done"
        }
    }

    var cancel: String {
        switch language {
        case .zhHans: "取消"
        case .en: "Cancel"
        }
    }

    var hotKeyRegistrationFailedTitle: String {
        switch language {
        case .zhHans: "DewShot 快捷键注册失败"
        case .en: "DewShot shortcut registration failed"
        }
    }

    var hotKeyConflictTitle: String {
        switch language {
        case .zhHans: "快捷键已被占用"
        case .en: "Shortcut is already in use"
        }
    }

    func systemHotKeyConflictMessage(shortcut: String) -> String {
        switch language {
        case .zhHans: "\(shortcut) 已在 macOS 键盘快捷键中启用。请选择另一个组合。"
        case .en: "\(shortcut) is enabled in macOS Keyboard Shortcuts. Choose a different shortcut."
        }
    }

    func appHotKeyConflictMessage(shortcut: String) -> String {
        switch language {
        case .zhHans: "另一个 App 已独占 \(shortcut)。请选择另一个组合。"
        case .en: "Another app has exclusive use of \(shortcut). Choose a different shortcut."
        }
    }

    var commonHotKeyWarningTitle: String {
        switch language {
        case .zhHans: "可能与其他 App 的快捷键冲突"
        case .en: "This shortcut may conflict with other apps"
        }
    }

    func commonHotKeyWarningMessage(shortcut: String) -> String {
        switch language {
        case .zhHans: "\(shortcut) 是许多 App 的常用快捷键。设为全局快捷键后，在其他 App 里按下它也可能触发 DewShot。"
        case .en: "Many apps use \(shortcut). If you use it as a global shortcut, pressing it in another app may trigger DewShot."
        }
    }

    var hotKeyChooseAnother: String {
        switch language {
        case .zhHans: "换一个"
        case .en: "Choose Another"
        }
    }

    var hotKeyUseAnyway: String {
        switch language {
        case .zhHans: "仍然使用"
        case .en: "Use Anyway"
        }
    }

    func hotKeyRegistrationFailedMessage(errorDescription: String) -> String {
        switch language {
        case .zhHans:
            "截图快捷键暂时无法使用。你仍然可以通过菜单栏使用截图功能。\n\n\(errorDescription)"
        case .en:
            "The screenshot shortcut is temporarily unavailable. You can still capture from the menu bar.\n\n\(errorDescription)"
        }
    }

    var captureFailedTitle: String {
        switch language {
        case .zhHans: "DewShot 截图失败"
        case .en: "DewShot capture failed"
        }
    }

    var firstRunTitle: String { "DewShot" }

    var firstRunPermissionExplanation: String {
        switch language {
        case .zhHans: "允许 DewShot 读取屏幕，即可截图和录屏。"
        case .en: "Allow screen access to take screenshots and record."
        }
    }

    var firstRunPermissionWaiting: String {
        switch language {
        case .zhHans: "在系统设置开启权限，按提示重开 DewShot。"
        case .en: "Enable access in System Settings and reopen if prompted."
        }
    }

    var firstRunScreenshot: String {
        switch language {
        case .zhHans: "截图"
        case .en: "Screenshot"
        }
    }

    var firstRunRecording: String {
        switch language {
        case .zhHans: "录屏"
        case .en: "Recording"
        }
    }

    var firstRunMenuBar: String {
        switch language {
        case .zhHans: "菜单栏"
        case .en: "Menu Bar"
        }
    }

    var firstRunOptionalPermissions: String {
        switch language {
        case .zhHans: "可选权限"
        case .en: "Optional Permissions"
        }
    }

    var firstRunStartCapture: String {
        switch language {
        case .zhHans: "开始截图"
        case .en: "Take a Screenshot"
        }
    }

    var firstRunReady: String {
        switch language {
        case .zhHans: "屏幕录制权限已开启。"
        case .en: "Screen recording permission is enabled."
        }
    }

    var screenRecordingGuideTitle: String {
        switch language {
        case .zhHans: "开启屏幕录制"
        case .en: "Allow Screen Recording"
        }
    }

    func permissionGuideMessage(appName: String, page: PermissionSettingsPage) -> String {
        let list = switch (language, page) {
        case (.zhHans, .screenRecording): "录屏与系统录音"
        case (.zhHans, .accessibility): "辅助功能"
        case (.zhHans, .inputMonitoring): "输入监控"
        case (.en, .screenRecording): "Screen & System Audio Recording"
        case (.en, .accessibility): "Accessibility"
        case (.en, .inputMonitoring): "Input Monitoring"
        }
        switch language {
        case .zhHans:
            return "将 \(appName) 拖到上方「\(list)」列表并打开开关"
        case .en:
            return "Drag \(appName) to the \(list) list above and turn it on."
        }
    }

    var copyFailedTitle: String {
        switch language {
        case .zhHans: "DewShot 复制失败"
        case .en: "DewShot copy failed"
        }
    }

    var saveFailedTitle: String {
        switch language {
        case .zhHans: "DewShot 保存失败"
        case .en: "DewShot save failed"
        }
    }

    func saveFailedMessage(path: String, errorDescription: String) -> String {
        switch language {
        case .zhHans:
            "无法保存截图到 \(path)：\(errorDescription)"
        case .en:
            "Could not save screenshot to \(path): \(errorDescription)"
        }
    }
}

extension AppLanguage {
    func displayName(strings: AppStrings) -> String {
        switch self {
        case .system:
            switch strings.language {
            case .zhHans: "跟随系统"
            case .en: "Follow System"
            }
        case .zhHans:
            "中文"
        case .en:
            "English"
        }
    }
}

extension AppStrings {
    func editorLabel(_ chinese: String, _ english: String) -> String {
        language == .zhHans ? chinese : english
    }
}
