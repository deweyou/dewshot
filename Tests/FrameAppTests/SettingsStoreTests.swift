import FrameCore
import XCTest
@testable import FrameApp

final class SettingsStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "FrameTests.SettingsStore.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testCaptureToolbarPersistsOrderVisibilityAndLabels() throws {
        var toolbar = SettingsStore.captureToolbar(defaults: defaults)
        XCTAssertEqual(toolbar.visible, [.region, .fullScreen, .delayed, .scrolling, .text, .recording])
        XCTAssertFalse(toolbar.showsLabels)
        XCTAssertTrue(toolbar.separatesRecording)

        toolbar.move(from: IndexSet(integer: 5), to: 0)
        toolbar.setVisible(false, for: .fullScreen)
        toolbar.showsLabels = true
        SettingsStore.setCaptureToolbar(toolbar, defaults: defaults)

        let reloaded = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        var saved = SettingsStore.captureToolbar(defaults: reloaded)
        XCTAssertEqual(saved, toolbar)
        XCTAssertEqual(saved.visible, [.recording, .region, .delayed, .scrolling, .text])
        XCTAssertFalse(saved.separatesRecording)
        saved.setVisible(true, for: .fullScreen)
        saved.move(from: IndexSet(integer: 0), to: 6)
        XCTAssertEqual(saved.visible, CaptureToolbarAction.allCases)

        SettingsStore.setCaptureToolbar(.init(), defaults: reloaded)
        XCTAssertEqual(SettingsStore.captureToolbar(defaults: defaults), .init())
    }

    func testCaptureToolbarRepairsUnknownAndDuplicateActionsAndKeepsOneButton() {
        defaults.set([
            "order": ["text", "unknown", "text"],
            "hidden": CaptureToolbarAction.allCases.map(\.rawValue),
        ], forKey: "captureToolbar")
        var toolbar = SettingsStore.captureToolbar(defaults: defaults)
        XCTAssertEqual(toolbar.visible, [.text, .region, .fullScreen, .delayed, .scrolling, .recording])
        for action in toolbar.order {
            toolbar.setVisible(false, for: action)
        }
        XCTAssertEqual(toolbar.visible, [.recording])
        XCTAssertFalse(toolbar.separatesRecording)
    }

    func testLanguageDefaultsToSystem() {
        XCTAssertEqual(SettingsStore.appLanguage(defaults: defaults), .system)
    }

    func testLanguagePersistsExplicitChoice() {
        SettingsStore.setAppLanguage(.en, defaults: defaults)

        XCTAssertEqual(SettingsStore.appLanguage(defaults: defaults), .en)
    }

    func testThemeDefaultsToSystemForMissingOrUnknownPreference() {
        XCTAssertEqual(SettingsStore.appTheme(defaults: defaults), .system)

        defaults.set("unknown", forKey: SettingsStore.appThemeKey)
        XCTAssertEqual(SettingsStore.appTheme(defaults: defaults), .system)
    }

    func testThemePersistsEachAppearanceChoice() {
        for theme in AppTheme.allCases {
            SettingsStore.setAppTheme(theme, defaults: defaults)
            XCTAssertEqual(SettingsStore.appTheme(defaults: defaults), theme)
        }
    }

    func testAutomaticallyCopiesCapturesDefaultsOnAndPersistsChanges() {
        XCTAssertTrue(SettingsStore.automaticallyCopiesCaptures(defaults: defaults))

        SettingsStore.setAutomaticallyCopiesCaptures(false, defaults: defaults)
        XCTAssertFalse(SettingsStore.automaticallyCopiesCaptures(defaults: defaults))

        SettingsStore.setAutomaticallyCopiesCaptures(true, defaults: defaults)
        XCTAssertTrue(SettingsStore.automaticallyCopiesCaptures(defaults: defaults))
    }

    func testQuickAccessDismissalDefaultsToThirtySecondsAndPersistsChoices() {
        XCTAssertEqual(SettingsStore.quickAccessDismissal(defaults: defaults), .thirtySeconds)
        XCTAssertEqual(QuickAccessDismissal.allCases.map(\.delay), [10, 30, 60, nil])

        for dismissal in QuickAccessDismissal.allCases {
            SettingsStore.setQuickAccessDismissal(dismissal, defaults: defaults)
            XCTAssertEqual(SettingsStore.quickAccessDismissal(defaults: defaults), dismissal)
        }
    }

    func testClearedShortcutsPersistIndependently() throws {
        SettingsStore.setScreenshotShortcut(nil, defaults: defaults)
        XCTAssertNil(SettingsStore.screenshotShortcut(defaults: defaults))
        XCTAssertEqual(SettingsStore.recordingShortcut(defaults: defaults), .defaultRecording)
        SettingsStore.setRecordingShortcut(nil, defaults: defaults)
        let reloaded = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        XCTAssertNil(SettingsStore.screenshotShortcut(defaults: reloaded))
        XCTAssertNil(SettingsStore.recordingShortcut(defaults: reloaded))
        SettingsStore.setScreenshotShortcut(.default, defaults: reloaded)
        XCTAssertEqual(SettingsStore.screenshotShortcut(defaults: reloaded), .default)
        XCTAssertNil(SettingsStore.recordingShortcut(defaults: reloaded))
    }

    func testClearingLegacyScreenshotBindingDoesNotEnableRecording() {
        SettingsStore.setScreenshotShortcut(.defaultRecording, defaults: defaults)
        XCTAssertNil(SettingsStore.recordingShortcut(defaults: defaults))
        SettingsStore.setScreenshotShortcut(nil, defaults: defaults)
        XCTAssertNil(SettingsStore.recordingShortcut(defaults: defaults))
    }

    func testScreenshotShortcutPersistsCustomStorageValue() {
        let shortcut = ScreenshotShortcut(key: .number("7"), modifiers: [.command, .option])

        SettingsStore.setScreenshotShortcut(shortcut, defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: SettingsStore.screenshotShortcutKey), "cmd+option+7")
        XCTAssertEqual(SettingsStore.screenshotShortcut(defaults: defaults), shortcut)
    }

    func testScreenshotShortcutPersistsPresetAsCustomStorageValue() {
        SettingsStore.setScreenshotShortcut(.commandShiftS, defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: SettingsStore.screenshotShortcutKey), "cmd+shift+s")
        XCTAssertEqual(
            SettingsStore.screenshotShortcut(defaults: defaults),
            ScreenshotShortcut(key: .letter("S"), modifiers: [.command, .shift])
        )
    }

    func testScreenshotShortcutReadsLegacyPresetValue() {
        defaults.set("commandShiftS", forKey: SettingsStore.screenshotShortcutKey)

        XCTAssertEqual(
            SettingsStore.screenshotShortcut(defaults: defaults),
            ScreenshotShortcut(key: .letter("S"), modifiers: [.command, .shift])
        )
    }

    func testRecordingShortcutDefaultsToCommandShiftR() {
        XCTAssertFalse(SettingsStore.hasSavedRecordingShortcut(defaults: defaults))
        XCTAssertEqual(SettingsStore.recordingShortcut(defaults: defaults), .defaultRecording)
    }

    func testDefaultRecordingShortcutDoesNotDuplicateExistingScreenshotShortcut() {
        SettingsStore.setScreenshotShortcut(.defaultRecording, defaults: defaults)

        XCTAssertNil(SettingsStore.recordingShortcut(defaults: defaults))
        XCTAssertEqual(SettingsStore.screenshotShortcut(defaults: defaults), .defaultRecording)
    }

    func testRecordingShortcutPersistsCustomStorageValue() {
        let shortcut = ScreenshotShortcut(key: .number("8"), modifiers: [.command, .control])

        SettingsStore.setRecordingShortcut(shortcut, defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: SettingsStore.recordingShortcutKey), "cmd+control+8")
        XCTAssertEqual(SettingsStore.recordingShortcut(defaults: defaults), shortcut)
    }

    func testRecordingShortcutPersistsEmptyChoice() {
        SettingsStore.setRecordingShortcut(
            ScreenshotShortcut(key: .number("8"), modifiers: [.command, .control]),
            defaults: defaults
        )

        SettingsStore.setRecordingShortcut(nil, defaults: defaults)

        XCTAssertTrue(SettingsStore.hasSavedRecordingShortcut(defaults: defaults))
        XCTAssertNil(SettingsStore.recordingShortcut(defaults: defaults))
    }

    func testWindowScreenshotDecorationStyleDefaultsToOriginal() {
        XCTAssertEqual(SettingsStore.windowScreenshotDecorationStyle(defaults: defaults), .original)
    }

    func testWindowScreenshotDecorationStylePersistsExplicitChoice() {
        SettingsStore.setWindowScreenshotDecorationStyle(.canvasGlow, defaults: defaults)

        XCTAssertEqual(SettingsStore.windowScreenshotDecorationStyle(defaults: defaults), .canvasGlow)
    }

    func testWindowScreenshotDecorationStylePersistsOriginalChoice() {
        SettingsStore.setWindowScreenshotDecorationStyle(.original, defaults: defaults)

        XCTAssertEqual(SettingsStore.windowScreenshotDecorationStyle(defaults: defaults), .original)
    }

    func testWindowScreenshotDecorationStyleFallsBackWhenPersistedValueIsInvalid() {
        defaults.set("bad-style", forKey: SettingsStore.windowScreenshotDecorationStyleKey)

        XCTAssertEqual(SettingsStore.windowScreenshotDecorationStyle(defaults: defaults), .original)
    }

    func testRememberedSelectionPersistsUntilItExpires() {
        let recordedAt = Date(timeIntervalSinceReferenceDate: 1_000)
        let memory = RememberedSelection(
            windowID: 42,
            bounds: CGRect(x: 20, y: 30, width: 320, height: 180),
            recordedAt: recordedAt
        )

        SettingsStore.setRememberedSelection(memory, defaults: defaults)

        XCTAssertEqual(
            SettingsStore.rememberedSelection(
                defaults: defaults,
                currentDate: recordedAt.addingTimeInterval(300)
            ),
            memory
        )
        XCTAssertNil(SettingsStore.rememberedSelection(
            defaults: defaults,
            currentDate: recordedAt.addingTimeInterval(RememberedSelection.lifetime)
        ))
        XCTAssertNil(defaults.data(forKey: SettingsStore.rememberedSelectionKey))
    }

    func testRememberedRegionSelectionPersistsUntilItExpires() {
        let recordedAt = Date(timeIntervalSinceReferenceDate: 1_000)
        let memory = RememberedSelection(
            bounds: CGRect(x: 20, y: 30, width: 320, height: 180),
            recordedAt: recordedAt
        )

        SettingsStore.setRememberedSelection(memory, defaults: defaults)

        XCTAssertEqual(
            SettingsStore.rememberedSelection(
                defaults: defaults,
                currentDate: recordedAt.addingTimeInterval(300)
            ),
            memory
        )
        XCTAssertNil(SettingsStore.rememberedSelection(
            defaults: defaults,
            currentDate: recordedAt.addingTimeInterval(RememberedSelection.lifetime)
        ))
    }

    func testOCRLanguagesDefaultToChineseEnglishJapaneseAndKorean() {
        XCTAssertEqual(
            SettingsStore.ocrRecognitionLanguages(defaults: defaults),
            ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]
        )
    }

    func testOCRLanguagesPersistSelectedIdentifiers() {
        SettingsStore.setOCRRecognitionLanguages(["en-US", "fr-FR"], defaults: defaults)

        XCTAssertEqual(SettingsStore.ocrRecognitionLanguages(defaults: defaults), ["en-US", "fr-FR"])
    }

    func testOCRLanguagesFilterInvalidIdentifiers() {
        defaults.set(["en-US", "bad-language", "zh-Hans"], forKey: SettingsStore.ocrRecognitionLanguagesKey)

        XCTAssertEqual(SettingsStore.ocrRecognitionLanguages(defaults: defaults), ["en-US", "zh-Hans"])
    }

    func testOCRLanguagesFallBackToDefaultsWhenPersistedListIsEmptyOrInvalid() {
        SettingsStore.setOCRRecognitionLanguages([], defaults: defaults)

        XCTAssertEqual(
            SettingsStore.ocrRecognitionLanguages(defaults: defaults),
            OCRLanguageOption.defaultIdentifiers
        )

        defaults.set(["bad-language"], forKey: SettingsStore.ocrRecognitionLanguagesKey)

        XCTAssertEqual(
            SettingsStore.ocrRecognitionLanguages(defaults: defaults),
            OCRLanguageOption.defaultIdentifiers
        )
    }

    func testScreenshotDirectoryDefaultsToDesktop() throws {
        let desktop = URL(fileURLWithPath: "/Users/test/Desktop", isDirectory: true)
        let directory = try SettingsStore.screenshotDirectory(
            defaults: defaults,
            desktopDirectory: { desktop }
        )

        XCTAssertEqual(directory, desktop)
    }

    func testScreenshotDirectoryPersistsCustomFolder() throws {
        let custom = URL(fileURLWithPath: "/Users/test/Pictures/Captures", isDirectory: true)
        SettingsStore.setScreenshotDirectory(custom, defaults: defaults)

        let directory = try SettingsStore.screenshotDirectory(
            defaults: defaults,
            desktopDirectory: { URL(fileURLWithPath: "/Users/test/Desktop", isDirectory: true) }
        )

        XCTAssertEqual(directory, custom)
    }

    func testResetScreenshotDirectoryReturnsToDesktop() throws {
        SettingsStore.setScreenshotDirectory(
            URL(fileURLWithPath: "/Users/test/Pictures/Captures", isDirectory: true),
            defaults: defaults
        )
        SettingsStore.resetScreenshotDirectory(defaults: defaults)

        let desktop = URL(fileURLWithPath: "/Users/test/Desktop", isDirectory: true)
        let directory = try SettingsStore.screenshotDirectory(
            defaults: defaults,
            desktopDirectory: { desktop }
        )

        XCTAssertEqual(directory, desktop)
    }

    func testSandboxedSaveRequiresAuthorizationEvenWithRememberedPath() throws {
        let directory = URL(fileURLWithPath: "/Users/test/Pictures/Captures", isDirectory: true)
        try CaptureSaveDirectory(defaults: defaults, isSandboxed: false).select(directory)

        let sandboxed = CaptureSaveDirectory(defaults: defaults, isSandboxed: true)
        XCTAssertThrowsError(try sandboxed.withAccess { _ in XCTFail("Wrote without a bookmark") }) { error in
            XCTAssertTrue(error is CaptureSaveDirectory.AccessError)
        }

        sandboxed.reset()
        XCTAssertNil(defaults.string(forKey: SettingsStore.screenshotDirectoryKey))
    }

    func testUnrestrictedSaveUsesRememberedPath() throws {
        let directory = URL(fileURLWithPath: "/Users/test/Pictures/Captures", isDirectory: true)
        let destination = CaptureSaveDirectory(defaults: defaults, isSandboxed: false)
        try destination.select(directory)

        XCTAssertEqual(try destination.withAccess { $0 }, directory)
    }

    func testCaptureHistoryDefaultsToEnabledSevenDaysAndTwoGB() {
        XCTAssertTrue(SettingsStore.isCaptureHistoryEnabled(defaults: defaults))
        XCTAssertEqual(SettingsStore.captureHistoryRetention(defaults: defaults), .sevenDays)
        XCTAssertEqual(SettingsStore.captureHistorySizeLimit(defaults: defaults), .twoGB)
    }

    func testCaptureHistoryPersistsSettings() {
        SettingsStore.setCaptureHistoryEnabled(false, defaults: defaults)
        SettingsStore.setCaptureHistoryRetention(.thirtyDays, defaults: defaults)
        SettingsStore.setCaptureHistorySizeLimit(.fiveGB, defaults: defaults)

        XCTAssertFalse(SettingsStore.isCaptureHistoryEnabled(defaults: defaults))
        XCTAssertEqual(SettingsStore.captureHistoryRetention(defaults: defaults), .thirtyDays)
        XCTAssertEqual(SettingsStore.captureHistorySizeLimit(defaults: defaults), .fiveGB)
    }

    func testCaptureHistoryInvalidPersistedValuesFallBackToDefaults() {
        defaults.set("bad-retention", forKey: SettingsStore.captureHistoryRetentionKey)
        defaults.set("bad-size", forKey: SettingsStore.captureHistorySizeLimitKey)

        XCTAssertEqual(SettingsStore.captureHistoryRetention(defaults: defaults), .sevenDays)
        XCTAssertEqual(SettingsStore.captureHistorySizeLimit(defaults: defaults), .twoGB)
    }

    func testRecordingOptionsDefaultToCoreDefaults() {
        XCTAssertEqual(SettingsStore.recordingOptions(defaults: defaults), RecordingOptions.defaults)
    }

    func testRecordingOptionsPersistMouseHintColor() {
        let options = RecordingOptions(
            format: .mp4,
            showsCursor: true,
            showsMouseClickHighlights: true,
            showsKeyboardHints: true,
            audioSource: .none,
            mouseHintColor: RecordingMouseHintColor(red: 0.1, green: 0.5, blue: 0.9, alpha: 1)
        )

        SettingsStore.setRecordingOptions(options, defaults: defaults)

        XCTAssertEqual(SettingsStore.recordingOptions(defaults: defaults), options)
    }

    func testRecordingOptionsFallBackToDefaultMouseHintColorWhenPersistedColorIsInvalid() {
        defaults.set("not-a-color", forKey: SettingsStore.recordingMouseHintColorKey)

        XCTAssertEqual(SettingsStore.recordingOptions(defaults: defaults), RecordingOptions.defaults)
    }

    func testRecordingOptionsPersistSelectedValues() {
        let options = RecordingOptions(
            format: .gif,
            showsCursor: false,
            showsMouseClickHighlights: false,
            showsKeyboardHints: false,
            audioSource: .none
        )

        SettingsStore.setRecordingOptions(options, defaults: defaults)

        XCTAssertEqual(SettingsStore.recordingOptions(defaults: defaults), options)
    }

    func testRecordingOptionsKeepIndependentCursorAndClickSettings() {
        let options = RecordingOptions(
            format: .mp4,
            showsCursor: false,
            showsMouseClickHighlights: true,
            showsKeyboardHints: false,
            audioSource: .none
        )

        SettingsStore.setRecordingOptions(options, defaults: defaults)

        XCTAssertEqual(SettingsStore.recordingOptions(defaults: defaults), options)
        let off = SettingsStore.toggleMouseHints(options, defaults: defaults)
        XCTAssertFalse(off.0 || off.1)
        let restored = SettingsStore.toggleMouseHints(RecordingOptions(format: .mp4, showsCursor: false,
            showsMouseClickHighlights: false, showsKeyboardHints: false, audioSource: .none), defaults: defaults)
        XCTAssertFalse(restored.0)
        XCTAssertTrue(restored.1)
    }

    func testRecordingCountdownAndGIFScaleAreBounded() {
        for invalid in [0, 23, -1] {
            defaults.set(invalid, forKey: SettingsStore.recordingCountdownKey)
            defaults.set(invalid, forKey: SettingsStore.gifScaleKey)
            XCTAssertEqual(SettingsStore.recordingCountdown(defaults: defaults), 0)
            XCTAssertEqual(SettingsStore.gifScale(defaults: defaults), 100)
        }
        defaults.set(3, forKey: SettingsStore.recordingCountdownKey)
        defaults.set(75, forKey: SettingsStore.gifScaleKey)
        XCTAssertEqual(SettingsStore.recordingCountdown(defaults: defaults), 3)
        XCTAssertEqual(SettingsStore.gifScale(defaults: defaults), 75)
    }

    func testRecordingOptionsFallbackWhenPersistedFormatIsInvalid() {
        defaults.set("bad-format", forKey: SettingsStore.recordingFormatKey)
        defaults.set("bad-audio", forKey: SettingsStore.recordingAudioSourceKey)

        XCTAssertEqual(SettingsStore.recordingOptions(defaults: defaults), RecordingOptions.defaults)
    }

    func testImageAnnotationEditingOptionsDefaultToCoreDefaults() {
        XCTAssertEqual(
            SettingsStore.imageAnnotationEditingOptions(defaults: defaults),
            ImageAnnotationEditingOptions()
        )
    }

    func testImageAnnotationEditingOptionsPersistSelectedValues() {
        var options = ImageAnnotationEditingOptions()
        options.shapeKind = .arrow
        options.mosaicMode = .brush
        options.style.strokeColor = .blue
        options.style.lineWidth = 24
        options.style.fontSize = 96

        SettingsStore.setImageAnnotationEditingOptions(options, defaults: defaults)

        XCTAssertEqual(SettingsStore.imageAnnotationEditingOptions(defaults: defaults), options)
    }

    func testImageAnnotationEditingOptionsPersistExtendedPaletteColors() {
        var options = ImageAnnotationEditingOptions()
        options.style.strokeColor = .white

        SettingsStore.setImageAnnotationEditingOptions(options, defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: SettingsStore.imageAnnotationStrokeColorKey), "white")
        XCTAssertEqual(SettingsStore.imageAnnotationEditingOptions(defaults: defaults).style.strokeColor, .white)

        options.style.strokeColor = .black
        SettingsStore.setImageAnnotationEditingOptions(options, defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: SettingsStore.imageAnnotationStrokeColorKey), "black")
        XCTAssertEqual(SettingsStore.imageAnnotationEditingOptions(defaults: defaults).style.strokeColor, .black)
    }

    func testImageAnnotationEditingOptionsFallbackWhenPersistedValuesAreInvalid() {
        defaults.set("bad-shape", forKey: SettingsStore.imageAnnotationShapeKindKey)
        defaults.set("bad-mosaic", forKey: SettingsStore.imageAnnotationMosaicModeKey)
        defaults.set("bad-color", forKey: SettingsStore.imageAnnotationStrokeColorKey)
        defaults.set(99, forKey: SettingsStore.imageAnnotationLineWidthKey)
        defaults.set(99, forKey: SettingsStore.imageAnnotationFontSizeKey)

        XCTAssertEqual(
            SettingsStore.imageAnnotationEditingOptions(defaults: defaults),
            ImageAnnotationEditingOptions()
        )
    }

    func testImageWorkspaceSaveCurrentBehaviorDefaultsToReplaceCurrent() {
        XCTAssertEqual(SettingsStore.imageWorkspaceSaveCurrentBehavior(defaults: defaults), .replaceCurrent)
    }

    func testImageWorkspaceSaveCurrentBehaviorPersistsSelectedValues() {
        for behavior in ImageWorkspaceSaveCurrentBehavior.allCases {
            SettingsStore.setImageWorkspaceSaveCurrentBehavior(behavior, defaults: defaults)

            XCTAssertEqual(defaults.string(forKey: SettingsStore.imageWorkspaceSaveCurrentBehaviorKey), behavior.rawValue)
            XCTAssertEqual(SettingsStore.imageWorkspaceSaveCurrentBehavior(defaults: defaults), behavior)
        }
    }

    func testImageWorkspaceSaveCurrentBehaviorFallbackWhenPersistedValueIsInvalid() {
        defaults.set("bad-behavior", forKey: SettingsStore.imageWorkspaceSaveCurrentBehaviorKey)

        XCTAssertEqual(SettingsStore.imageWorkspaceSaveCurrentBehavior(defaults: defaults), .replaceCurrent)
    }
}
