import AppKit
import FrameCore
import SwiftUI
import XCTest
@testable import FrameApp

final class FirstRunSetupTests: XCTestCase {
    @MainActor
    func testLessonUsesIconsOnlyAndKeepsVisibleActionOrder() {
        let toolbar = CaptureToolbarConfiguration(order: [.recording, .text], hidden: [.delayed], showsLabels: true)
        let lesson = CaptureLesson(strings: AppStrings(language: .zhHans), toolbar: toolbar)
        XCTAssertFalse(lesson.toolbar.showsLabels)
        XCTAssertEqual(lesson.toolbar.visible, toolbar.visible)
    }

    func testGlobalShortcutTestingRequiresExplicitOptInForDev() {
        XCTAssertFalse(AppLaunchMode(bundleID: "dev.deweyou.dewshot.dev", arguments: []).usesGlobalShortcuts)
        XCTAssertTrue(AppLaunchMode(bundleID: "dev.deweyou.dewshot.dev", arguments: ["--hotkeys"]).usesGlobalShortcuts)
        XCTAssertTrue(AppLaunchMode(bundleID: "dev.deweyou.dewshot", arguments: []).usesGlobalShortcuts)
    }

    @MainActor
    func testParallelDevWelcomeOnlyRequiresScreenRecordingPermission() {
        var hasAccess = false
        let state = FirstRunSetupState(
            hasAccess: { hasAccess }, requestAccess: {}, openSettings: {}
        )
        let status = ShortcutRegistrationStatus()
        status.messages[.screenshot] = "Shortcut already in use"
        let view = FirstRunSetupView(
            strings: AppStrings(language: .en), screenshotShortcut: .default, recordingShortcut: nil,
            state: state, requiresShortcuts: false, shortcutControls: FirstRunShortcutControls(status: status),
            onStartCapture: {}
        )

        XCTAssertFalse(view.canStartCapture)
        hasAccess = true
        state.refresh()
        XCTAssertTrue(view.canStartCapture)
    }

    func testOnlyFinishedProgressUnlocksTheApp() {
        XCTAssertTrue(FirstRunSetupProgress.new.requiresSetup)
        XCTAssertTrue(FirstRunSetupProgress.inProgress.requiresSetup)
        XCTAssertFalse(FirstRunSetupProgress.finished.requiresSetup)
    }

    @MainActor
    func testPermissionActionRequestsOnceThenReturnsToSettingsUntilGranted() {
        var hasAccess = false
        var requests = 0
        var settingsOpens = 0
        let state = FirstRunSetupState(
            hasAccess: { hasAccess },
            requestAccess: { requests += 1 },
            openSettings: { settingsOpens += 1 }
        )

        XCTAssertEqual(state.phase, .needsPermission)
        state.requestPermission()
        state.requestPermission()
        XCTAssertEqual(state.phase, .waitingForPermission)
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(settingsOpens, 2)

        hasAccess = true
        state.refresh()
        XCTAssertEqual(state.phase, .ready)
        state.requestPermission()
        XCTAssertEqual(settingsOpens, 2)
    }

    @MainActor
    func testPermissionGrantedByTheSystemPromptSkipsOpeningSettings() {
        var hasAccess = false
        let state = FirstRunSetupState(
            hasAccess: { hasAccess },
            requestAccess: { hasAccess = true },
            openSettings: { XCTFail("Opening Settings after access is granted") }
        )

        state.requestPermission()
        XCTAssertEqual(state.phase, .ready)
    }

    @MainActor
    func testOptionalPermissionsCanChangeWithoutBlockingCapture() {
        var optionalPermissions: Set<PermissionSettingsPage> = []
        let state = FirstRunSetupState(
            hasAccess: { true },
            requestAccess: {},
            openSettings: {},
            readOptionalPermissions: { optionalPermissions }
        )

        XCTAssertEqual(state.phase, .ready)
        XCTAssertTrue(state.grantedOptionalPermissions.isEmpty)

        optionalPermissions = [.accessibility]
        state.refresh()
        XCTAssertEqual(state.grantedOptionalPermissions, [.accessibility])
        XCTAssertEqual(state.phase, .ready)
    }

    @MainActor
    func testRevokedAccessReturnsFromTutorialToPermissions() {
        var granted = true
        let state = FirstRunSetupState(hasAccess: { granted }, requestAccess: {}, openSettings: {})
        state.showingTutorial = true
        state.refresh()
        XCTAssertTrue(state.showingTutorial)
        granted = false
        state.refresh()
        XCTAssertFalse(state.showingTutorial)
        XCTAssertEqual(state.phase, .needsPermission)
    }

    @MainActor
    func testWelcomeViewFitsBothLanguagesAcrossPermissionPhases() {
        _ = NSApplication.shared
        for strings in [AppStrings(language: .en), AppStrings(language: .zhHans)] {
            var hasAccess = false
            let state = FirstRunSetupState(
                hasAccess: { hasAccess },
                requestAccess: {},
                openSettings: {}
            )
            let view = FirstRunSetupView(
                strings: strings,
                screenshotShortcut: .default,
                recordingShortcut: .defaultRecording,
                state: state,
                onStartCapture: {}
            )

            for phase in [FirstRunSetupState.Phase.needsPermission, .waitingForPermission, .ready] {
                if phase == .waitingForPermission { state.requestPermission() }
                if phase == .ready {
                    hasAccess = true
                    state.refresh()
                }
                let host = NSHostingView(rootView: view)
                XCTAssertEqual(host.fittingSize, CGSize(width: 580, height: 610))
            }
            state.showingTutorial = true
            XCTAssertEqual(NSHostingView(rootView: view).fittingSize, CGSize(width: 580, height: 610))
        }
    }

    @MainActor
    func testWelcomeRecorderRejectsDuplicateAndAppliesReplacement() throws {
        _ = NSApplication.shared
        var applied: [(HotKeyController.HotKeyKind, ScreenshotShortcut?)] = []
        let status = ShortcutRegistrationStatus()
        status.messages[.screenshot] = "Shortcut already in use"
        let view = FirstRunSetupView(
            strings: AppStrings(language: .en), screenshotShortcut: .default, recordingShortcut: .defaultRecording,
            state: FirstRunSetupState(hasAccess: { true }, requestAccess: {}, openSettings: {}),
            shortcutControls: FirstRunShortcutControls(status: status, apply: { kind, shortcut in
                applied.append((kind, shortcut))
                return nil
            }), onStartCapture: {}
        )
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let buttons = recorders(in: host)
        XCTAssertEqual(buttons.count, 2)
        let recorder = try XCTUnwrap(buttons.first { $0.title == ScreenshotShortcut.default.displayName })
        let recording = try XCTUnwrap(buttons.first { $0.title == ScreenshotShortcut.defaultRecording.displayName })
        let left = recorder.convert(recorder.bounds, to: nil)
        let right = recording.convert(recording.bounds, to: nil)
        XCTAssertLessThan(left.maxX, right.minX)
        XCTAssertEqual(left.midY, right.midY, accuracy: 1)
        XCTAssertFalse(view.canStartCapture)
        XCTAssertEqual(recorder.toolTip, status.messages[.screenshot])
        XCTAssertEqual(recorder.accessibilityHelp(), recorder.toolTip)
        func press(_ letter: String, code: UInt16) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: [.command, .shift], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: letter, charactersIgnoringModifiers: letter,
                isARepeat: false, keyCode: code))
            recorder.keyDown(with: event)
        }
        recorder.startRecording()
        try press("r", code: 15)
        XCTAssertTrue(applied.isEmpty)
        try press("k", code: 40)
        XCTAssertEqual(applied.count, 1)
        XCTAssertEqual(applied.first?.0, .screenshot)
        XCTAssertEqual(applied.first?.1?.key, .letter("K"))
    }

    @MainActor
    func testStartRequiresScreenAccessAndAcceptsUnassignedShortcuts() {
        var granted = false
        let state = FirstRunSetupState(hasAccess: { granted }, requestAccess: {}, openSettings: {})
        let status = ShortcutRegistrationStatus()
        func welcome(_ screenshot: ScreenshotShortcut?, _ recording: ScreenshotShortcut?) -> FirstRunSetupView {
            FirstRunSetupView(strings: AppStrings(language: .en), screenshotShortcut: screenshot,
                              recordingShortcut: recording, state: state,
                              shortcutControls: FirstRunShortcutControls(status: status), onStartCapture: {})
        }
        XCTAssertFalse(welcome(.default, .defaultRecording).canStartCapture)
        granted = true
        state.refresh()
        XCTAssertTrue(welcome(nil, nil).canStartCapture)
        XCTAssertTrue(welcome(nil, .defaultRecording).canStartCapture)
        XCTAssertTrue(welcome(.default, nil).canStartCapture)
        XCTAssertFalse(welcome(.default, .default).canStartCapture)
        for kind in [HotKeyController.HotKeyKind.screenshot, .recording] {
            status.messages[kind] = "Conflict"
            XCTAssertFalse(welcome(.default, .defaultRecording).canStartCapture)
            status.messages[kind] = nil
        }
        XCTAssertTrue(welcome(.default, .defaultRecording).canStartCapture)
    }

    @MainActor
    func testWelcomeShowsBothConfiguredShortcutsBeforeEditing() {
        let view = FirstRunSetupView(
            strings: AppStrings(language: .zhHans),
            screenshotShortcut: ScreenshotShortcut(key: .letter("K"), modifiers: [.option]),
            recordingShortcut: ScreenshotShortcut(key: .letter("B"), modifiers: [.command]),
            state: FirstRunSetupState(hasAccess: { false }, requestAccess: {}, openSettings: {}),
            onStartCapture: {}
        )
        let host = NSHostingView(rootView: view)
        host.setFrameSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let buttons = recorders(in: host)
        XCTAssertEqual(Set(buttons.map(\.title)), ["⌥K", "⌘B"])
        XCTAssertTrue(buttons.allSatisfy { $0.isEnabled && !$0.isHiddenOrHasHiddenAncestor })
    }

    @MainActor
    private func recorders(in view: NSView) -> [ShortcutRecorderButton] {
        if let button = view as? ShortcutRecorderButton { return [button] }
        return view.subviews.flatMap { recorders(in: $0) }
    }

    @MainActor
    func testWelcomeViewWrapsLongShortcutsWithoutClipping() {
        _ = NSApplication.shared
        let modifiers = Set(ScreenshotShortcutModifier.allCases)
        let view = FirstRunSetupView(
            strings: AppStrings(language: .en),
            screenshotShortcut: ScreenshotShortcut(key: .letter("A"), modifiers: modifiers),
            recordingShortcut: ScreenshotShortcut(key: .letter("R"), modifiers: modifiers),
            state: FirstRunSetupState(hasAccess: { true }, requestAccess: {}, openSettings: {}),
            onStartCapture: {}
        )
        let host = NSHostingView(rootView: view)

        XCTAssertEqual(host.fittingSize.width, 580)
        XCTAssertEqual(host.fittingSize.height, 610)
    }
}
