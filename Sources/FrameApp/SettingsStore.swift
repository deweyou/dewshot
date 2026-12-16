import Foundation
import FrameCore

enum QuickAccessDismissal: Int, CaseIterable, Identifiable {
    case tenSeconds = 10
    case thirtySeconds = 30
    case oneMinute = 60
    case never = 0

    var id: Int { rawValue }

    var delay: TimeInterval? {
        self == .never ? nil : TimeInterval(rawValue)
    }
}

enum SettingsStore {
    static let automaticScrollingKey = "automaticScrolling"

    static func automaticScrolling(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: automaticScrollingKey) as? Bool ?? true
    }

    private static let captureToolbarKey = "captureToolbar"

    static func captureToolbar(defaults: UserDefaults = .standard) -> CaptureToolbarConfiguration {
        let saved = defaults.dictionary(forKey: captureToolbarKey)
        func actions(_ key: String) -> [CaptureToolbarAction] {
            (saved?[key] as? [String] ?? []).compactMap(CaptureToolbarAction.init(rawValue:))
        }
        return CaptureToolbarConfiguration(
            order: actions("order"),
            hidden: Set(actions("hidden")),
            showsLabels: saved?["showsLabels"] as? Bool ?? false
        )
    }

    static func setCaptureToolbar(_ toolbar: CaptureToolbarConfiguration, defaults: UserDefaults = .standard) {
        defaults.set([
            "order": toolbar.order.map(\.rawValue),
            "hidden": toolbar.hidden.map(\.rawValue).sorted(),
            "showsLabels": toolbar.showsLabels,
        ] as [String: Any], forKey: captureToolbarKey)
    }

    private static let firstRunSetupProgressKey = "firstRunSetupProgress"
    static let screenshotShortcutKey = "screenshotShortcut"
    static let recordingShortcutKey = "recordingShortcut"
    static let appLanguageKey = "appLanguage"
    static let appThemeKey = "appTheme"
    static let screenshotDirectoryKey = "screenshotDirectory"
    static let windowScreenshotDecorationStyleKey = "windowScreenshotDecorationStyle"
    static let rememberedSelectionKey = "rememberedWindowSelection"
    static let imageWorkspaceSaveCurrentBehaviorKey = "imageWorkspaceSaveCurrentBehavior"
    static let automaticallyCopiesCapturesKey = "automaticallyCopiesCaptures"
    static let quickAccessDismissalKey = "quickAccessDismissal"
    static let ocrRecognitionLanguagesKey = "ocrRecognitionLanguages"
    static let captureHistoryEnabledKey = "captureHistoryEnabled"
    static let captureHistoryRetentionKey = "captureHistoryRetention"
    static let captureHistorySizeLimitKey = "captureHistorySizeLimit"
    static let recordingCountdownKey = "recordingCountdown"
    static let gifScaleKey = "recordingGIFScale"
    private static let rememberedMouseHintsKey = "recordingMouseHintCombination"

    static func recordingCountdown(defaults: UserDefaults = .standard) -> Int {
        let seconds = defaults.integer(forKey: recordingCountdownKey)
        return [3, 5].contains(seconds) ? seconds : 0
    }

    static func gifScale(defaults: UserDefaults = .standard) -> Int {
        let value = defaults.integer(forKey: gifScaleKey)
        return [50, 75].contains(value) ? value : 100
    }

    static func toggleMouseHints(_ options: RecordingOptions, defaults: UserDefaults = .standard) -> (Bool, Bool) {
        let flags = (options.showsCursor ? 1 : 0) | (options.showsMouseClickHighlights ? 2 : 0)
        if flags != 0 {
            defaults.set(flags, forKey: rememberedMouseHintsKey)
            return (false, false)
        }
        let previous = defaults.integer(forKey: rememberedMouseHintsKey)
        return (previous == 0 || previous & 1 != 0, previous == 0 || previous & 2 != 0)
    }

    static let recordingFormatKey = "recordingFormat"
    static let recordingShowsCursorKey = "recordingShowsCursor"
    static let recordingShowsMouseClickHighlightsKey = "recordingShowsMouseClickHighlights"
    static let recordingShowsKeyboardHintsKey = "recordingShowsKeyboardHints"
    static let recordingAudioSourceKey = "recordingAudioSource"
    static let recordingMouseHintColorKey = "recordingMouseHintColor"
    static let imageAnnotationShapeKindKey = "imageAnnotationShapeKind"
    static let imageAnnotationMosaicModeKey = "imageAnnotationMosaicMode"
    static let imageAnnotationStrokeColorKey = "imageAnnotationStrokeColor"
    static let imageAnnotationLineWidthKey = "imageAnnotationLineWidth"
    static let imageAnnotationFontSizeKey = "imageAnnotationFontSize"
    private static let imageAnnotationDetailedStyleKey = "imageAnnotationDetailedStyle"
    private static let disabledShortcut = ""

    static func firstRunSetupProgress(defaults: UserDefaults = .standard) -> FirstRunSetupProgress {
        FirstRunSetupProgress(rawValue: defaults.string(forKey: firstRunSetupProgressKey) ?? "") ?? .new
    }

    static func setFirstRunSetupProgress(
        _ progress: FirstRunSetupProgress,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(progress.rawValue, forKey: firstRunSetupProgressKey)
    }

    static func screenshotShortcut(defaults: UserDefaults = .standard) -> ScreenshotShortcut? {
        let rawValue = defaults.string(forKey: screenshotShortcutKey)
        guard rawValue != disabledShortcut else { return nil }
        return ScreenshotShortcut.persistedValue(for: rawValue)
    }

    static func setScreenshotShortcut(
        _ shortcut: ScreenshotShortcut?,
        defaults: UserDefaults = .standard
    ) {
        // Preserve the unassigned recording shortcut for legacy users who took its default.
        if !hasSavedRecordingShortcut(defaults: defaults), screenshotShortcut(defaults: defaults) == .defaultRecording {
            setRecordingShortcut(nil, defaults: defaults)
        }
        defaults.set(shortcut?.storageValue ?? disabledShortcut, forKey: screenshotShortcutKey)
    }

    static func recordingShortcut(defaults: UserDefaults = .standard) -> ScreenshotShortcut? {
        guard let rawValue = defaults.string(forKey: recordingShortcutKey) else {
            return screenshotShortcut(defaults: defaults) == .defaultRecording ? nil : .defaultRecording
        }

        return ScreenshotShortcut.shortcut(storageValue: rawValue, reservedShortcuts: [])
    }

    static func setRecordingShortcut(
        _ shortcut: ScreenshotShortcut?,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(shortcut?.storageValue ?? disabledShortcut, forKey: recordingShortcutKey)
    }

    static func hasSavedRecordingShortcut(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: recordingShortcutKey) != nil
    }

    static func appLanguage(defaults: UserDefaults = .standard) -> AppLanguage {
        AppLanguage(rawValue: defaults.string(forKey: appLanguageKey) ?? "") ?? .system
    }

    static func setAppLanguage(
        _ language: AppLanguage,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(language.rawValue, forKey: appLanguageKey)
    }

    static func appTheme(defaults: UserDefaults = .standard) -> AppTheme {
        AppTheme(rawValue: defaults.string(forKey: appThemeKey) ?? "") ?? .system
    }

    static func setAppTheme(_ theme: AppTheme, defaults: UserDefaults = .standard) {
        defaults.set(theme.rawValue, forKey: appThemeKey)
    }

    static func ocrRecognitionLanguages(defaults: UserDefaults = .standard) -> [String] {
        guard let identifiers = defaults.array(forKey: ocrRecognitionLanguagesKey) as? [String] else {
            return OCRLanguageOption.defaultIdentifiers
        }

        return OCRLanguageOption.validatedIdentifiers(identifiers)
    }

    @discardableResult
    static func setOCRRecognitionLanguages(
        _ identifiers: [String],
        defaults: UserDefaults = .standard
    ) -> [String] {
        let validatedIdentifiers = OCRLanguageOption.validatedIdentifiers(identifiers)
        defaults.set(validatedIdentifiers, forKey: ocrRecognitionLanguagesKey)
        return validatedIdentifiers
    }

    static func screenshotDirectory(
        defaults: UserDefaults = .standard,
        desktopDirectory: () throws -> URL = { try ScreenshotNaming.desktopDirectory() }
    ) throws -> URL {
        guard let path = defaults.string(forKey: screenshotDirectoryKey),
              !path.isEmpty else {
            return try desktopDirectory()
        }

        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func setScreenshotDirectory(
        _ directory: URL,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(directory.path, forKey: screenshotDirectoryKey)
    }

    static func resetScreenshotDirectory(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: screenshotDirectoryKey)
    }

    static func windowScreenshotDecorationStyle(
        defaults: UserDefaults = .standard
    ) -> WindowScreenshotDecorationStyle {
        WindowScreenshotDecorationStyle(rawValue: defaults.string(forKey: windowScreenshotDecorationStyleKey) ?? "")
            ?? .original
    }

    static func setWindowScreenshotDecorationStyle(
        _ style: WindowScreenshotDecorationStyle,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(style.rawValue, forKey: windowScreenshotDecorationStyleKey)
    }

    static func rememberedSelection(
        defaults: UserDefaults = .standard,
        currentDate: Date = Date()
    ) -> RememberedSelection? {
        guard let data = defaults.data(forKey: rememberedSelectionKey) else {
            return nil
        }

        do {
            let selection = try JSONDecoder().decode(RememberedSelection.self, from: data)
            guard selection.isValid(at: currentDate) else {
                defaults.removeObject(forKey: rememberedSelectionKey)
                return nil
            }

            return selection
        } catch {
            defaults.removeObject(forKey: rememberedSelectionKey)
            return nil
        }
    }

    static func setRememberedSelection(
        _ selection: RememberedSelection?,
        defaults: UserDefaults = .standard
    ) {
        guard let selection else {
            defaults.removeObject(forKey: rememberedSelectionKey)
            return
        }

        do {
            defaults.set(try JSONEncoder().encode(selection), forKey: rememberedSelectionKey)
        } catch {
            defaults.removeObject(forKey: rememberedSelectionKey)
            assertionFailure("Unable to persist remembered selection: \(error.localizedDescription)")
        }
    }

    static func imageWorkspaceSaveCurrentBehavior(
        defaults: UserDefaults = .standard
    ) -> ImageWorkspaceSaveCurrentBehavior {
        ImageWorkspaceSaveCurrentBehavior(rawValue: defaults.string(forKey: imageWorkspaceSaveCurrentBehaviorKey) ?? "")
            ?? .defaultBehavior
    }

    static func setImageWorkspaceSaveCurrentBehavior(
        _ behavior: ImageWorkspaceSaveCurrentBehavior,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(behavior.rawValue, forKey: imageWorkspaceSaveCurrentBehaviorKey)
    }

    static func automaticallyCopiesCaptures(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: automaticallyCopiesCapturesKey) != nil else {
            return true
        }

        return defaults.bool(forKey: automaticallyCopiesCapturesKey)
    }

    static func setAutomaticallyCopiesCaptures(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: automaticallyCopiesCapturesKey)
    }

    static func quickAccessDismissal(defaults: UserDefaults = .standard) -> QuickAccessDismissal {
        (defaults.object(forKey: quickAccessDismissalKey) as? Int)
            .flatMap(QuickAccessDismissal.init(rawValue:)) ?? .thirtySeconds
    }

    static func setQuickAccessDismissal(_ dismissal: QuickAccessDismissal, defaults: UserDefaults = .standard) {
        defaults.set(dismissal.rawValue, forKey: quickAccessDismissalKey)
    }

    static func isCaptureHistoryEnabled(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: captureHistoryEnabledKey) != nil else {
            return true
        }

        return defaults.bool(forKey: captureHistoryEnabledKey)
    }

    static func setCaptureHistoryEnabled(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: captureHistoryEnabledKey)
    }

    static func captureHistoryRetention(defaults: UserDefaults = .standard) -> CaptureHistoryRetention {
        CaptureHistoryRetention(rawValue: defaults.string(forKey: captureHistoryRetentionKey) ?? "")
            ?? .sevenDays
    }

    static func setCaptureHistoryRetention(
        _ retention: CaptureHistoryRetention,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(retention.rawValue, forKey: captureHistoryRetentionKey)
    }

    static func captureHistorySizeLimit(defaults: UserDefaults = .standard) -> CaptureHistorySizeLimit {
        CaptureHistorySizeLimit(rawValue: defaults.string(forKey: captureHistorySizeLimitKey) ?? "")
            ?? .twoGB
    }

    static func setCaptureHistorySizeLimit(
        _ sizeLimit: CaptureHistorySizeLimit,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(sizeLimit.rawValue, forKey: captureHistorySizeLimitKey)
    }

    static func recordingOptions(defaults: UserDefaults = .standard) -> RecordingOptions {
        let defaultOptions = RecordingOptions.defaults
        let format = RecordingFormat(rawValue: defaults.string(forKey: recordingFormatKey) ?? "")
            ?? defaultOptions.format
        let audioSource = RecordingAudioSource(rawValue: defaults.string(forKey: recordingAudioSourceKey) ?? "")
            ?? defaultOptions.audioSource
        let showsCursor = defaults.object(forKey: recordingShowsCursorKey) == nil
            ? defaultOptions.showsCursor
            : defaults.bool(forKey: recordingShowsCursorKey)
        let showsMouseClickHighlights = defaults.object(forKey: recordingShowsMouseClickHighlightsKey) == nil
            ? defaultOptions.showsMouseClickHighlights
            : defaults.bool(forKey: recordingShowsMouseClickHighlightsKey)
        let showsKeyboardHints = defaults.object(forKey: recordingShowsKeyboardHintsKey) == nil
            ? defaultOptions.showsKeyboardHints
            : defaults.bool(forKey: recordingShowsKeyboardHintsKey)
        let mouseHintColor = RecordingMouseHintColor(
            storageValue: defaults.string(forKey: recordingMouseHintColorKey)
        ) ?? defaultOptions.mouseHintColor

        return RecordingOptions(
            format: format,
            showsCursor: showsCursor,
            showsMouseClickHighlights: showsMouseClickHighlights,
            showsKeyboardHints: showsKeyboardHints,
            audioSource: audioSource,
            mouseHintColor: mouseHintColor
        )
    }

    static func setRecordingOptions(
        _ options: RecordingOptions,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(options.format.rawValue, forKey: recordingFormatKey)
        defaults.set(options.showsCursor, forKey: recordingShowsCursorKey)
        defaults.set(options.showsMouseClickHighlights, forKey: recordingShowsMouseClickHighlightsKey)
        defaults.set(options.showsKeyboardHints, forKey: recordingShowsKeyboardHintsKey)
        defaults.set(options.audioSource.rawValue, forKey: recordingAudioSourceKey)
        defaults.set(options.mouseHintColor.storageValue, forKey: recordingMouseHintColorKey)
    }

    static func imageAnnotationEditingOptions(defaults: UserDefaults = .standard) -> ImageAnnotationEditingOptions {
        var options = ImageAnnotationEditingOptions()
        options.shapeKind = ImageAnnotationShapeKind(storageValue: defaults.string(forKey: imageAnnotationShapeKindKey))
            ?? options.shapeKind
        options.mosaicMode = ImageAnnotationMosaicMode(storageValue: defaults.string(forKey: imageAnnotationMosaicModeKey))
            ?? options.mosaicMode
        options.style.strokeColor = ImageAnnotationColor(storageValue: defaults.string(forKey: imageAnnotationStrokeColorKey))
            ?? options.style.strokeColor

        if let data = defaults.data(forKey: imageAnnotationDetailedStyleKey),
           let style = try? JSONDecoder().decode(ImageAnnotationStyle.self, from: data) {
            options.style = style
        }

        let lineWidth = CGFloat(defaults.double(forKey: imageAnnotationLineWidthKey))
        if Self.imageAnnotationLineWidths.contains(lineWidth) {
            options.style.lineWidth = lineWidth
        }

        let fontSize = CGFloat(defaults.double(forKey: imageAnnotationFontSizeKey))
        if [12, 14, 16, 18, 22, 28, 36, 48, 64, 80, 96].contains(fontSize) {
            options.style.fontSize = fontSize
        }

        return options
    }

    static func setImageAnnotationEditingOptions(
        _ options: ImageAnnotationEditingOptions,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(options.shapeKind.storageValue, forKey: imageAnnotationShapeKindKey)
        defaults.set(options.mosaicMode.storageValue, forKey: imageAnnotationMosaicModeKey)
        defaults.set(options.style.strokeColor.storageValue, forKey: imageAnnotationStrokeColorKey)
        defaults.set(Double(options.style.lineWidth), forKey: imageAnnotationLineWidthKey)
        defaults.set(Double(options.style.fontSize), forKey: imageAnnotationFontSizeKey)
        if let style = try? JSONEncoder().encode(options.style) {
            defaults.set(style, forKey: imageAnnotationDetailedStyleKey)
        }
    }

    private static let imageAnnotationLineWidths: [CGFloat] = [1, 2, 4, 8, 12, 16, 24]
}

private extension ImageAnnotationShapeKind {
    init?(storageValue: String?) {
        switch storageValue {
        case "rectangle":
            self = .rectangle
        case "ellipse":
            self = .ellipse
        case "line":
            self = .line
        case "arrow":
            self = .arrow
        default:
            return nil
        }
    }

    var storageValue: String {
        switch self {
        case .rectangle:
            "rectangle"
        case .ellipse:
            "ellipse"
        case .line:
            "line"
        case .arrow:
            "arrow"
        }
    }
}

private extension ImageAnnotationMosaicMode {
    init?(storageValue: String?) {
        switch storageValue {
        case "rectangle":
            self = .rectangle
        case "brush":
            self = .brush
        case "blur":
            self = .blur
        case "redact":
            self = .redact
        default:
            return nil
        }
    }

    var storageValue: String {
        switch self {
        case .rectangle:
            "rectangle"
        case .brush:
            "brush"
        case .blur:
            "blur"
        case .redact:
            "redact"
        }
    }
}

private extension ImageAnnotationColor {
    init?(storageValue: String?) {
        switch storageValue {
        case "red":
            self = .red
        case "yellow":
            self = .yellow
        case "blue":
            self = .blue
        case "green":
            self = .green
        case "white":
            self = .white
        case "black":
            self = .black
        default:
            return nil
        }
    }

    var storageValue: String {
        switch self {
        case .red:
            "red"
        case .yellow:
            "yellow"
        case .blue:
            "blue"
        case .green:
            "green"
        case .white:
            "white"
        case .black:
            "black"
        default:
            "red"
        }
    }
}

private extension RecordingMouseHintColor {
    init?(storageValue: String?) {
        guard let storageValue,
              storageValue.count == 8,
              let value = UInt32(storageValue, radix: 16) else {
            return nil
        }

        self.init(
            red: Double((value >> 24) & 0xFF) / 255,
            green: Double((value >> 16) & 0xFF) / 255,
            blue: Double((value >> 8) & 0xFF) / 255,
            alpha: Double(value & 0xFF) / 255
        )
    }

    var storageValue: String {
        let red = UInt8((self.red * 255).rounded())
        let green = UInt8((self.green * 255).rounded())
        let blue = UInt8((self.blue * 255).rounded())
        let alpha = UInt8((self.alpha * 255).rounded())
        return String(format: "%02X%02X%02X%02X", red, green, blue, alpha)
    }
}
