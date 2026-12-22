import AVFoundation
import AppKit
import FrameCore
import ImageIO
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launchMode = AppLaunchMode.current
    private let overlayDismissalCaptureDelay: DispatchTimeInterval = .milliseconds(80)

    private var statusItemController: StatusItemController?
    private var hotKeyController: HotKeyController?
    private var shortcutRecovery: ShortcutRecovery?
    private let shortcutStatus = ShortcutRegistrationStatus()
    private let selectionOverlayController: SelectionOverlayControlling
    private let captureService = CaptureService()
    private let scrollingScreenshotSessionController: ScrollingScreenshotSessionControlling
    private let quickAccessPanelController: QuickAccessPanelController
    private let videoPreviewWindowController: VideoPreviewWindowController
    private lazy var imageWorkspacePanelController = ImageWorkspacePanelController(
        openPinnedScreenshot: { [weak self] screenshot in
            guard let self else { return }
            _ = self.openExternally(source: .pinned) { try self.externalCaptureOpener.open(screenshot) }
        }
    )
    private let externalCaptureOpener = ExternalCaptureOpener()
    private let captureHistoryStore: CaptureHistoryStore
    private let ocrService = OCRService()
    private let ocrTextPanelController = OCRTextPanelController()
    private let clipboardWriter: ClipboardWriter
    private let automaticallyCopiesCaptures: () -> Bool
    private let recordingService: RecordingServicing
    private let recordingFileWriter: RecordingFileWriter
    private let videoEditingExporter: VideoEditingExporting
    private let keyboardHintOverlayController: KeyboardHintOverlayControlling
    private let hasScreenRecordingAccess: () -> Bool
    private let showMissingScreenRecordingPermission: (() -> Void)?
    private let playInvalidActionFeedback: () -> Void
    enum InterruptionChoice { case keep, restart, discard }
    var interruptionChoice: ((String) -> InterruptionChoice)?
    private let activeRecordingHUDPanelController = ActiveRecordingHUDPanelController()
    private let recordingBoundaryOverlayController = RecordingBoundaryOverlayController()
    private let settingsWindowController = SettingsWindowController()
    private let firstRunSetupWindowController = FirstRunSetupWindowController()
    private var captureHistoryWindowController: CaptureHistoryWindowController?
    private var strings = AppStrings.current()
    private var activeQuickAccessScreenshotIDs: Set<UUID> = []
    private var activeQuickAccessScreenshots: [UUID: CapturedScreenshot] = [:]
    private var recognizingScreenshotIDs: Set<UUID> = []
    private var recognizedTextLayouts: [UUID: RecognizedTextLayout] = [:]
    private var activeRecordingSession: RecordingSessionControlling?
    private var activeRecordingSelection: SelectionCapture?
    private var activeRecordingOptions = RecordingOptions.defaults
    private var activeRecordingClock: RecordingElapsedClock?
    private var activeRecordingElapsedTimer: Timer?
    private var activeRecordingQuickAccessAnchor: CGRect?
    private let preparationPanel = RecordingPreparationPanel()
    private var pendingRecordingStartTask: Task<Void, Never>?
    private var isStoppingActiveRecording = false
    private var isCapturingFullScreen = false

    init(
        shortcutRecovery: ShortcutRecovery? = nil,
        selectionOverlayController: SelectionOverlayControlling = SelectionOverlayController(),
        scrollingScreenshotSessionController: ScrollingScreenshotSessionControlling = ScrollingScreenshotSessionController(),
        recordingService: RecordingServicing = ScreenCaptureRecordingService(),
        keyboardHintOverlayController: KeyboardHintOverlayControlling = KeyboardHintOverlayController(),
        quickAccessPanelController: QuickAccessPanelController = QuickAccessPanelController(),
        videoPreviewWindowController: VideoPreviewWindowController = VideoPreviewWindowController(),
        captureHistoryStore: CaptureHistoryStore = CaptureHistoryStore(),
        clipboardWriter: ClipboardWriter = ClipboardWriter(),
        automaticallyCopiesCaptures: @escaping () -> Bool = { SettingsStore.automaticallyCopiesCaptures() },
        recordingFileWriter: RecordingFileWriter = RecordingFileWriter(),
        videoEditingExporter: VideoEditingExporting = VideoEditingExporter(),
        hasScreenRecordingAccess: @escaping () -> Bool = { ScreenRecordingPermission.hasAccess },
        showMissingScreenRecordingPermission: (() -> Void)? = nil,
        playInvalidActionFeedback: @escaping () -> Void = { NSSound.beep() }
    ) {
        self.shortcutRecovery = shortcutRecovery
        self.selectionOverlayController = selectionOverlayController
        self.scrollingScreenshotSessionController = scrollingScreenshotSessionController
        self.recordingService = recordingService
        self.keyboardHintOverlayController = keyboardHintOverlayController
        self.quickAccessPanelController = quickAccessPanelController
        self.videoPreviewWindowController = videoPreviewWindowController
        self.captureHistoryStore = captureHistoryStore
        self.clipboardWriter = clipboardWriter
        self.automaticallyCopiesCaptures = automaticallyCopiesCaptures
        self.recordingFileWriter = recordingFileWriter
        self.videoEditingExporter = videoEditingExporter
        self.hasScreenRecordingAccess = hasScreenRecordingAccess
        self.showMissingScreenRecordingPermission = showMissingScreenRecordingPermission
        self.playInvalidActionFeedback = playInvalidActionFeedback
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        strings = AppStrings.current()
        WebsiteUpdater.shared.isCaptureBusy = { [weak self] in self?.isCaptureFlowBusy ?? false }
        AppTelemetry.resetDevelopmentConsentOnLaunch(bundleID: Bundle.main.bundleIdentifier, defaults: .standard)
        if launchMode.isDevelopment && launchMode.usesGlobalShortcuts {
            Logger(subsystem: "dev.deweyou.dewshot.dev", category: "DevSession").notice(
                "Auto-scroll enabled=\(SettingsStore.automaticScrolling(), privacy: .public) postAccess=\(AccessibilityPermission.hasAccess, privacy: .public)"
            )
        }
        AppTelemetry.refresh()
        SettingsStore.appTheme().apply(to: NSApp)
        try? captureHistoryStore.cleanup()

        if launchMode.usesGlobalShortcuts {
            configureGlobalShortcutController()
        }
        if SettingsStore.firstRunSetupProgress().requiresSetup {
            showFirstRunSetup()
        } else {
            shortcutRecovery?.recover(.launch)
            showStatusItem()
            if launchMode.isDevelopment, CommandLine.arguments.contains("--settings") {
                onSettings()
            }
        }
    }

    private func configureGlobalShortcutController() {
        let hotKeyController = HotKeyController(
            shortcut: SettingsStore.screenshotShortcut(),
            recordingShortcut: SettingsStore.recordingShortcut()
        )
        hotKeyController.onScreenshot = { [weak self] in
            self?.startCaptureFlow(initialMode: .screenshot, entry: "shortcut")
        }
        hotKeyController.onRecording = { [weak self] in
            self?.startCaptureFlow(initialMode: .recordingSetup, entry: "shortcut")
        }

        self.hotKeyController = hotKeyController
        shortcutRecovery = ShortcutRecovery(
            attempt: { [weak self] rebuild in
                guard let self else { return nil }
                if rebuild { self.hotKeyController?.unregister() }
                self.registerConfiguredShortcuts()
                return self.shortcutStatus.messages[.screenshot] ?? self.shortcutStatus.messages[.recording]
            },
            launchFailure: { [weak self] in self?.showHotKeyConflictAlert(message: $0) }
        )
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(restoreShortcuts(_:)), name: name, object: nil)
        }
    }

    @objc private func restoreShortcuts(_ notification: Notification) {
        shortcutRecovery?.recover(notification.name == NSWorkspace.didWakeNotification ? .wake : .session)
    }

    private func showStatusItem() {
        statusItemController = StatusItemController(
            strings: strings,
            screenshotShortcut: launchMode.usesGlobalShortcuts ? SettingsStore.screenshotShortcut() : nil,
            recordingShortcut: launchMode.usesGlobalShortcuts ? SettingsStore.recordingShortcut() : nil,
            isDevelopment: launchMode.isDevelopment,
            onCapture: { [weak self] in
                self?.onCapture()
            },
            onCaptureMode: { [weak self] mode in
                self?.startCaptureFlow(initialMode: mode)
            },
            onRecord: { [weak self] in
                self?.startRecordingCaptureFlow()
            },
            onHistory: { [weak self] in
                self?.onHistory()
            },
            onSettings: { [weak self] in
                self?.onSettings()
            },
            onToggleRecording: { [weak self] in
                guard let self, !self.activeRecordingHUDPanelController.isConfirming else { return }
                self.setRecordingPaused(self.activeRecordingSession?.state != .paused)
            },
            onStopRecording: { [weak self] in
                self?.stopActiveRecording()
            }
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        shortcutRecovery?.suspend()
        hotKeyController?.unregister()
    }

    @objc func onCapture() {
        startCaptureFlow()
    }

    @objc func onSettings() {
        guard !isConfiguringWelcome else { return }
        settingsWindowController.show(
            strings: strings,
            shortcutRecovery: shortcutRecovery,
            onShortcutChange: { [weak self] shortcut in
                self?.changeScreenshotShortcut(to: shortcut) ?? false
            },
            onRecordingShortcutChange: { [weak self] shortcut in
                self?.changeRecordingShortcut(to: shortcut) ?? false
            },
            onShortcutRecordingChange: { [weak self] isRecording in
                self?.setScreenshotShortcutRecorderActive(isRecording)
            },
            onLanguageChange: { [weak self] language in
                self?.changeLanguage(to: language)
            },
            onChooseScreenshotDirectory: { [weak self] in
                self?.chooseScreenshotDirectory()
            },
            onResetScreenshotDirectory: {
                CaptureSaveDirectory().reset()
            },
            onClearCaptureHistory: { [weak self] in
                guard let self else { return }
                try self.captureHistoryStore.clear()
                self.captureHistoryWindowController?.refreshRecords()
            }
        )
    }

    @objc func onHistory() {
        guard !isConfiguringWelcome else { return }
        showCaptureHistory()
    }

    private var isConfiguringWelcome = false

    private func showFirstRunSetup() {
        isConfiguringWelcome = true
        shortcutRecovery?.suspend()
        statusItemController?.removeFromMenuBar()
        statusItemController = nil
        registerConfiguredShortcuts()
        hotKeyController?.unregister()
        firstRunSetupWindowController.show(
            strings: strings,
            screenshotShortcut: SettingsStore.screenshotShortcut(),
            recordingShortcut: SettingsStore.recordingShortcut(),
            requiresShortcuts: launchMode.usesGlobalShortcuts,
            shortcutControls: FirstRunShortcutControls(
                status: shortcutStatus,
                apply: { [weak self] kind, shortcut in
                    guard let self else { return nil }
                    if let shortcut, !self.confirmShortcutChange(shortcut) {
                        return self.strings.commonHotKeyWarningMessage(shortcut: shortcut.displayName)
                    }
                    return self.applyShortcut(kind, value: shortcut)
                },
                recordingChanged: { [weak self] active in self?.setScreenshotShortcutRecorderActive(active) },
                configuredShortcuts: { (SettingsStore.screenshotShortcut(), SettingsStore.recordingShortcut()) }
            ),
            hasAccess: hasScreenRecordingAccess,
            canFinish: { [weak self] in
                guard let self, self.hasScreenRecordingAccess() else { return false }
                guard self.launchMode.usesGlobalShortcuts else { return true }
                self.registerConfiguredShortcuts()
                guard self.shortcutStatus.messages.isEmpty else {
                    self.hotKeyController?.unregister()
                    return false
                }
                return true
            }
        ) { [weak self] in
            guard let self else { return }
            self.isConfiguringWelcome = false
            self.shortcutRecovery?.resume()
            self.showStatusItem()
            DispatchQueue.main.asyncAfter(deadline: .now() + self.overlayDismissalCaptureDelay) { [weak self] in
                self?.startCaptureFlow(initialMode: .screenshot, entry: "welcome")
            }
        }
    }

    private var isCaptureFlowBusy: Bool {
        selectionOverlayController.isSelecting
            || scrollingScreenshotSessionController.isActive
            || pendingRecordingStartTask != nil
            || activeRecordingSession != nil
            || isStoppingActiveRecording
            || isCapturingFullScreen
    }

    @discardableResult
    func startCaptureFlow() -> Bool {
        startCaptureFlow(initialMode: .screenshot)
    }

    @discardableResult
    private func startRecordingCaptureFlow() -> Bool {
        startCaptureFlow(initialMode: .recordingSetup)
    }

    @discardableResult
    private func startCaptureFlow(initialMode: SelectionOverlayInitialMode, entry: String = "menu") -> Bool {
        guard !isConfiguringWelcome else { return false }
        if entry == "menu" { shortcutRecovery?.recover(.menu) }
        guard !isCaptureFlowBusy, !WebsiteUpdater.shared.isInstalling else {
            if entry == "shortcut" { shortcutLog.notice("Capture busy or installing update") }
            recordScreenshotShortcutHintIfRecording()
            playInvalidActionFeedback()
            return false
        }

        guard hasScreenRecordingAccess() else {
            if entry == "shortcut" { shortcutLog.notice("Screen recording access missing") }
            if let showMissingScreenRecordingPermission {
                showMissingScreenRecordingPermission()
            } else {
                showFirstRunSetup()
            }
            return false
        }

        let overlayStart = ContinuousClock.now
        quickAccessPanelController.temporarilyHidePreviews()

        let quickAccessAnchor = ActiveScreenResolver.preferredQuickAccessAnchor()

        selectionOverlayController.startSelection(
            strings: strings,
            initialMode: initialMode,
            onStartRecording: { [weak self] overlayWindow, selection, options in
                self?.startRecording(
                    selection: selection,
                    options: options,
                    overlayWindow: overlayWindow,
                    anchor: quickAccessAnchor
                )
            }
        ) { [weak self] completion in
            guard let self else {
                return
            }

            guard let completion else {
                self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                return
            }

            if completion.isFullScreenCapture { self.isCapturingFullScreen = true }
            let confirmed = ContinuousClock.now
            DispatchQueue.main.asyncAfter(deadline: .now() + overlayDismissalCaptureDelay) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else {
                        return
                    }

                    switch completion {
                    case let .startRecording(selection, options):
                        self.startRecording(
                            selection: selection,
                            options: options,
                            overlayWindow: nil,
                            anchor: quickAccessAnchor
                        )
                    case .fullScreen, .singleScreen:
                        defer { self.isCapturingFullScreen = false }
                        do {
                            let screenshots: [CapturedScreenshot]
                            if case .singleScreen(let frame) = completion {
                                screenshots = [try self.captureService.capture(rect: frame)]
                            } else {
                                screenshots = try self.captureService.captureFullScreens()
                            }
                            let anchorPoint = quickAccessAnchor?.center ?? NSEvent.mouseLocation
                            let activeScreenshot = screenshots.first { $0.rect.contains(anchorPoint) } ?? screenshots.first
                            let copied = activeScreenshot.map(self.automaticallyCopyScreenshot) ?? false
                            self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                            for (index, screenshot) in screenshots.enumerated() {
                                let stored = self.storeInCaptureHistory(screenshot)
                                self.showQuickAccess(
                                    for: screenshot,
                                    anchor: quickAccessAnchor,
                                    canAutoDismiss: stored || (copied && screenshot.id == activeScreenshot?.id)
                                )
                                if index == 0 { AppTelemetry.capture(.screenshotPreview, since: confirmed, fields: ["kind": "fullscreen"]) }
                            }
                            NSLog("DewShot 已捕获全屏截图：screens=\(screenshots.count)")
                        } catch {
                            self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                            AppTelemetry.capture(.screenshotPreview, since: confirmed, fields: ["kind": "fullscreen"], failed: true)
                            self.showCaptureFailedAlert(error)
                        }
                    case let .scrollingScreenshot(selection):
                        self.startScrollingScreenshot(selection: selection, anchor: quickAccessAnchor)
                    case let .capture(selection):
                        do {
                            let screenshot = try await self.captureService.capture(selection: selection)
                            let copied = self.automaticallyCopyScreenshot(screenshot)
                            let stored = self.storeInCaptureHistory(screenshot)
                            self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                            self.showQuickAccess(for: screenshot, anchor: quickAccessAnchor, canAutoDismiss: copied || stored)
                            AppTelemetry.capture(.screenshotPreview, since: confirmed, fields: ["kind": selection.kind == .region ? "region" : "window"])
                            NSLog("DewShot 截图选区类型：\(selection.kind)")
                        } catch {
                            self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                            AppTelemetry.capture(.screenshotPreview, since: confirmed, fields: ["kind": selection.kind == .region ? "region" : "window"], failed: true)
                            self.showCaptureFailedAlert(error)
                        }
                    case let .recognizeText(selection):
                        await self.recognizeTextFromSelection(selection)
                    }
                }
            }
        }

        if selectionOverlayController.isSelecting {
            AppTelemetry.capture(.overlayReady, since: overlayStart, fields: [
                "entry": entry, "initial_mode": initialMode.rawValue
            ])
        }
        return true
    }

    private func recordScreenshotShortcutHintIfRecording() {
        guard let activeRecordingSession else {
            return
        }

        guard let shortcut = hotKeyController?.shortcut ?? SettingsStore.screenshotShortcut() else { return }
        activeRecordingSession.recordKeyboardHint(recordingHintLabel(for: shortcut))
    }

    private func scrollFinalizeFields(mode: String) -> [String: String] {
        var fields = scrollingScreenshotSessionController.scrollingDiagnostics
        fields["kind"] = "scrolling"
        fields["scroll_mode"] = mode
        return fields
    }

    private func startScrollingScreenshot(selection: SelectionCapture, anchor: CGRect?) {
        var latestPreview: CapturedScreenshot?
        var pendingPreview: CapturedScreenshot?
        var finishStart: ContinuousClock.Instant?
        var scrollMode = "manual"
        scrollingScreenshotSessionController.start(
            selection: selection,
            strings: strings,
            onPreviewUpdate: { [weak self] preview in
                latestPreview = preview
                guard let self,
                      pendingPreview?.id == preview.id else {
                    return
                }

                self.activeQuickAccessScreenshots[preview.id] = preview
                self.quickAccessPanelController.updatePreview(for: preview)
                pendingPreview = preview
            },
            onFinishStarted: { [weak self] preview in
                finishStart = .now
                if self?.scrollingScreenshotSessionController.usedAutomaticScrolling == true { scrollMode = "automatic" }
                guard let self,
                      let preview = preview ?? latestPreview else {
                    return
                }

                pendingPreview = preview
                self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                self.showQuickAccess(for: preview, anchor: anchor, isPending: true)
            },
            onComplete: { [weak self] screenshot in
                guard let self else {
                    return
                }

                let copied = self.automaticallyCopyScreenshot(screenshot)
                let stored = self.storeInCaptureHistory(screenshot)
                if pendingPreview?.id == screenshot.id {
                    self.activeQuickAccessScreenshots[screenshot.id] = screenshot
                    self.quickAccessPanelController.updatePreview(for: screenshot)
                    self.quickAccessPanelController.setScreenshotPending(
                        false, for: screenshot, canAutoDismiss: copied || stored
                    )
                } else {
                    self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                    self.showQuickAccess(for: screenshot, anchor: anchor, canAutoDismiss: copied || stored)
                }
                pendingPreview = nil
                AppTelemetry.capture(.scrollFinalize, since: finishStart, fields: self.scrollFinalizeFields(mode: scrollMode))
                NSLog("DewShot 已完成滚动长截图：rect=\(screenshot.rect.debugDescription)")
            },
            onCancel: { [weak self] in
                guard let self else {
                    return
                }
                if let pendingPreview {
                    self.quickAccessPanelController.closePreview(for: pendingPreview, notify: false)
                    self.endQuickAccessLifecycle(for: pendingPreview)
                }
                self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                NSLog("DewShot 滚动长截图已取消")
            },
            onRetryableFailure: { [weak self] error in
                guard let self else {
                    return
                }
                if let pendingPreview {
                    self.quickAccessPanelController.closePreview(for: pendingPreview, notify: false)
                    self.endQuickAccessLifecycle(for: pendingPreview)
                }
                pendingPreview = nil
                self.quickAccessPanelController.temporarilyHidePreviews()
                NSLog("DewShot 滚动长截图拼接失败，已恢复采样：\(error.localizedDescription)")
            },
            onFailure: { [weak self] error in
                guard let self else {
                    return
                }

                if let pendingPreview {
                    self.quickAccessPanelController.closePreview(for: pendingPreview, notify: false)
                    self.endQuickAccessLifecycle(for: pendingPreview)
                }
                self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                AppTelemetry.capture(.scrollFinalize, since: finishStart, fields: self.scrollFinalizeFields(mode: scrollMode), failed: true)
                self.showScrollingScreenshotFailedAlert(error)
            }
        )
    }

    private func recordingHintLabel(for shortcut: ScreenshotShortcut) -> String {
        shortcut.displayName
    }

    private func recognizeTextFromSelection(_ selection: SelectionCapture) async {
        let screenshot: CapturedScreenshot
        do {
            screenshot = try await captureService.capture(selection: selection)
        } catch {
            quickAccessPanelController.restoreTemporarilyHiddenPreviews()
            showCaptureFailedAlert(error)
            return
        }

        quickAccessPanelController.restoreTemporarilyHiddenPreviews()

        do {
            let layout = try await ocrService.recognizeText(in: screenshot)
            guard !layout.isEmpty else {
                showOCRNoTextFoundAlert()
                return
            }

            showOCRPanel(layout, for: screenshot)
            NSLog("DewShot 已从截图 HUD 识别文字：选区类型=\(selection.kind)")
        } catch {
            showQuickAccessFailedAlert(title: strings.ocrFailedTitle, error: error)
        }
    }

    private func showQuickAccess(
        for screenshot: CapturedScreenshot,
        anchor: CGRect?,
        isPending: Bool = false,
        canAutoDismiss: Bool = false
    ) {
        if activeQuickAccessScreenshotIDs.contains(screenshot.id),
           quickAccessPanelController.updatePreview(for: screenshot) {
            activeQuickAccessScreenshots[screenshot.id] = screenshot
            return
        }

        activeQuickAccessScreenshotIDs.insert(screenshot.id)
        activeQuickAccessScreenshots[screenshot.id] = screenshot
        quickAccessPanelController.show(
            for: screenshot,
            preferredAnchor: anchor,
            strings: strings,
            isPending: isPending,
            canAutoDismiss: canAutoDismiss,
            isInUse: { [weak self] in
                guard let self else { return false }
                return self.recognizingScreenshotIDs.contains(screenshot.id)
                    || self.ocrTextPanelController.hasPanel(for: screenshot)
            },
            copy: { [weak self] in
                guard let self else {
                    return false
                }

                let currentScreenshot = self.currentQuickAccessScreenshot(for: screenshot)
                let didCopy = self.copyToClipboard(currentScreenshot)
                if didCopy {
                    self.quickAccessPanelController.showDeliveryFeedback(self.strings.quickAccessCopied, captureID: screenshot.id)
                    self.endQuickAccessLifecycle(for: screenshot)
                }

                return didCopy
            },
            save: { [weak self] in
                guard let self else {
                    return false
                }

                let currentScreenshot = self.currentQuickAccessScreenshot(for: screenshot)
                guard let savedURL = self.saveScreenshotFile(currentScreenshot) else {
                    return false
                }
                self.showQuickAccessSavedFeedback(for: screenshot.id, fileURL: savedURL)
                self.endQuickAccessLifecycle(for: screenshot)
                return true
            },
            recognizeText: { [weak self] in
                guard let self else {
                    return false
                }

                return self.recognizeText(in: self.currentQuickAccessScreenshot(for: screenshot))
            },
            openExternally: { [weak self] in
                guard let self else {
                    return false
                }

                return self.openExternally {
                    try self.externalCaptureOpener.open(self.currentQuickAccessScreenshot(for: screenshot))
                }
            },
            pin: { [weak self] in
                guard let self else {
                    return false
                }

                let didOpen = self.openWorkspace(self.currentQuickAccessScreenshot(for: screenshot), kind: .pinned)
                AppTelemetry.action(.pin, source: .preview, media: .screenshot, success: didOpen)
                if didOpen {
                    self.endQuickAccessLifecycle(for: screenshot)
                }

                return didOpen
            },
            close: { [weak self] in
                self?.endQuickAccessLifecycle(for: screenshot)
                NSLog("DewShot 快速操作已关闭")
            }
        )

        NSLog(
            "DewShot 已捕获截图：rect=\(screenshot.rect.debugDescription), pngSize=\(screenshot.pngData.count) bytes"
        )
    }

    private func startRecording(
        selection: SelectionCapture,
        options: RecordingOptions,
        overlayWindow: SelectionOverlayWindow?,
        anchor: CGRect?
    ) {
        guard activeRecordingSession == nil,
              pendingRecordingStartTask == nil else {
            NSSound.beep()
            return
        }

        quickAccessPanelController.setPreviewRestorationSuppressed(true)
        quickAccessPanelController.closePreviewsForRecordingStart()
        keyboardHintOverlayController.hide()

        beginRecordingPreparation(
            selection: selection,
            options: options,
            overlayWindow: overlayWindow,
            anchor: anchor
        )
    }

    private func beginRecordingPreparation(
        selection: SelectionCapture,
        options: RecordingOptions,
        overlayWindow: SelectionOverlayWindow?,
        anchor: CGRect?
    ) {
        activeRecordingQuickAccessAnchor = anchor
        recordingBoundaryOverlayController.show(rect: selection.rect)
        if overlayWindow != nil { selectionOverlayController.dismissSelectionForRecording() }
        let countdown = SettingsStore.recordingCountdown()
        preparationPanel.show(in: selection.rect, strings: strings) { [weak self] in
            self?.pendingRecordingStartTask?.cancel()
            self?.preparationPanel.close()
            self?.recordingBoundaryOverlayController.close()
        }
        pendingRecordingStartTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.pendingRecordingStartTask = nil
                self.preparationPanel.close()
                if self.activeRecordingSession == nil {
                    self.quickAccessPanelController.setPreviewRestorationSuppressed(false)
                    self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                    self.recordingBoundaryOverlayController.close()
                }
            }
            for remaining in stride(from: countdown, to: 0, by: -1) {
                self.preparationPanel.update(self.strings.recordingStartsIn(remaining))
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            let preparationStart = ContinuousClock.now
            self.preparationPanel.update(self.strings.preparingRecording)
            do {
                try Task.checkCancellation()
                let session = try await self.recordingService.startRecording(
                    RecordingRequest(selection: selection, options: options)
                )
                if Task.isCancelled {
                    await session.cancel()
                    return
                }
                self.preparationPanel.close()
                let startedAt = Date()
                self.activeRecordingSession = session
                self.activeRecordingSelection = selection
                self.activeRecordingOptions = options
                self.activeRecordingClock = RecordingElapsedClock(startedAt: startedAt)
                self.activeRecordingQuickAccessAnchor = anchor
                self.isStoppingActiveRecording = false

                self.recordingBoundaryOverlayController.show(rect: selection.rect)
                self.activeRecordingHUDPanelController.show(
                    near: selection.rect,
                    elapsed: 0,
                    isPaused: false,
                    pauseChange: { [weak self] in self?.setRecordingPaused($0) },
                    stop: { [weak self] in
                        self?.stopActiveRecording()
                    },
                    restart: { [weak self] in
                        self?.restartActiveRecording()
                    },
                    delete: { [weak self] in
                        self?.deleteActiveRecording()
                    }
                )
                self.statusItemController?.setRecordingState(.recording)
                self.startRecordingElapsedTimer()

                AppTelemetry.capture(.recordingStart, since: preparationStart, fields: ["format": options.format.rawValue])
                NSLog("DewShot 已开始录屏：rect=\(selection.rect.debugDescription), format=\(options.format.rawValue)")
            } catch {
                guard !Task.isCancelled else { return }
                self.preparationPanel.close()
                AppTelemetry.capture(.recordingStart, since: preparationStart, fields: ["format": options.format.rawValue], failed: true)
                self.quickAccessPanelController.setPreviewRestorationSuppressed(false)
                self.quickAccessPanelController.restoreTemporarilyHiddenPreviews()
                self.recordingBoundaryOverlayController.close()
                self.showCaptureFailedAlert(error)
            }
        }
    }

    private var recordingTransition: Task<Void, Never>?

    private func setRecordingPaused(_ paused: Bool) {
        guard let session = activeRecordingSession, !isStoppingActiveRecording else { return }
        let previous = recordingTransition
        recordingTransition = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, self.activeRecordingSession === session, !self.isStoppingActiveRecording else { return }
            do {
                if paused { try await session.pause() } else { try await session.resume() }
                guard self.activeRecordingSession === session, !self.isStoppingActiveRecording else { return }
                if paused { self.activeRecordingClock?.pause(at: Date()) }
                else { self.activeRecordingClock?.resume(at: Date()) }
                self.activeRecordingHUDPanelController.update(elapsed: self.currentRecordingElapsed(), isPaused: paused)
                self.statusItemController?.setRecordingState(paused ? .paused : .recording)
            } catch {
                self.showCaptureFailedAlert(error)
            }
        }
    }

    private func stopActiveRecording() {
        guard let session = activeRecordingSession,
              !isStoppingActiveRecording else {
            return
        }

        let stopStart = ContinuousClock.now
        let format = activeRecordingOptions.format.rawValue
        isStoppingActiveRecording = true
        let duration = currentRecordingElapsed()
        let lengthBucket = duration < 10 ? "lt_10s" : duration < 60 ? "lt_1m" : duration < 300 ? "lt_5m" : "ge_5m"
        activeRecordingElapsedTimer?.invalidate()
        activeRecordingElapsedTimer = nil
        activeRecordingHUDPanelController.close()
        recordingBoundaryOverlayController.close()
        statusItemController?.setRecordingState(.idle)
        let pending = quickAccessPanelController.showRecordingProgress(
            frame: session.previewFrame, rect: activeRecordingSelection?.rect ?? .zero,
            anchor: activeRecordingQuickAccessAnchor, strings: strings
        )

        Task { @MainActor [weak self] in
            guard let self else {
                return
            }

            do {
                let capturedRecording = try await session.stop()
                AppTelemetry.capture(.recordingFinalize, since: stopStart, fields: ["kind": "recording", "format": capturedRecording.format.rawValue, "length_bucket": lengthBucket])
                let recording = CapturedRecording(
                    id: capturedRecording.id,
                    fileURL: capturedRecording.fileURL,
                    format: capturedRecording.format,
                    rect: capturedRecording.rect,
                    pixelSize: capturedRecording.pixelSize,
                    byteSize: capturedRecording.byteSize,
                    duration: capturedRecording.duration
                )
                let (stableRecording, stored) = await self.storeInCaptureHistory(recording)
                if stored, session is ScreenCaptureRecordingSession {
                    try? FileManager.default.removeItem(at: recording.fileURL)
                }
                let anchor = self.activeRecordingQuickAccessAnchor
                self.quickAccessPanelController.closePreview(for: pending, notify: false)
                self.finishActiveRecording()
                let copied = self.automaticallyCopiesCaptures()
                    && self.copyRecordingFileToClipboard(stableRecording.fileURL, showsFailureAlert: false, source: .automatic)
                self.showVideoQuickAccess(for: stableRecording, anchor: anchor, canAutoDismiss: copied || stored)
                NSLog(
                    "DewShot 已停止录屏：url=\(stableRecording.fileURL.path), duration=\(stableRecording.duration)"
                )
            } catch {
                AppTelemetry.capture(.recordingFinalize, since: stopStart, fields: ["kind": "recording", "format": format, "length_bucket": lengthBucket], failed: true)
                self.quickAccessPanelController.closePreview(for: pending, notify: false)
                self.finishActiveRecording()
                self.showCaptureFailedAlert(error)
            }
        }
    }

    private func restartActiveRecording() {
        guard !isStoppingActiveRecording, let session = activeRecordingSession,
              let selection = activeRecordingSelection else {
            return
        }
        isStoppingActiveRecording = true
        let options = activeRecordingOptions
        let anchor = activeRecordingQuickAccessAnchor
        activeRecordingHUDPanelController.setStopping(true)

        Task { @MainActor [weak self] in
            guard let self else {
                return
            }

            await session.cancel()
            self.finishActiveRecording()
            self.startRecording(
                selection: selection,
                options: options,
                overlayWindow: nil,
                anchor: anchor
            )
            NSLog("DewShot 录屏已重新开始")
        }
    }

    private func deleteActiveRecording() {
        guard let session = activeRecordingSession, !isStoppingActiveRecording else { return }
        isStoppingActiveRecording = true
        activeRecordingHUDPanelController.setStopping(true)

        Task { @MainActor [weak self] in
            guard let self else {
                return
            }

            await session.cancel()
            self.finishActiveRecording()
            NSLog("DewShot 录屏已删除")
        }
    }

    private func startRecordingElapsedTimer() {
        activeRecordingElapsedTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshRecordingElapsedHUD()
            }
        }
        activeRecordingElapsedTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func refreshRecordingElapsedHUD() {
        guard let session = activeRecordingSession, !isStoppingActiveRecording else { return }
        if case let .failed(reason) = session.state {
            guard activeRecordingElapsedTimer != nil else { return }
            activeRecordingElapsedTimer?.invalidate()
            activeRecordingElapsedTimer = nil
            activeRecordingHUDPanelController.close()
            recordingBoundaryOverlayController.close()
            statusItemController?.setRecordingState(.idle)
            switch interruptionChoice?(reason) ?? askAboutInterruption(reason) {
            case .keep: stopActiveRecording()
            case .restart: restartActiveRecording()
            case .discard: deleteActiveRecording()
            }
            return
        }
        let isPaused = session.state == .paused
        activeRecordingHUDPanelController.update(elapsed: currentRecordingElapsed(), isPaused: isPaused)
    }

    private func askAboutInterruption(_ reason: String) -> InterruptionChoice {
        let alert = NSAlert()
        alert.messageText = strings.interruptedRecording
        alert.informativeText = reason
        alert.addButton(withTitle: strings.keepPartialRecording)
        alert.addButton(withTitle: strings.restartRecording)
        alert.addButton(withTitle: strings.discardRecording)
        switch alert.runModal() {
        case .alertSecondButtonReturn: return .restart
        case .alertThirdButtonReturn: return .discard
        default: return .keep
        }
    }

    private func currentRecordingElapsed() -> TimeInterval {
        activeRecordingClock?.elapsed(at: Date()) ?? 0
    }

    private func finishActiveRecording() {
        pendingRecordingStartTask?.cancel()
        pendingRecordingStartTask = nil
        activeRecordingElapsedTimer?.invalidate()
        activeRecordingElapsedTimer = nil
        activeRecordingHUDPanelController.close()
        recordingBoundaryOverlayController.close()
        keyboardHintOverlayController.hide()
        statusItemController?.setRecordingState(.idle)
        recordingTransition = nil
        activeRecordingSession = nil
        activeRecordingSelection = nil
        activeRecordingClock = nil
        activeRecordingQuickAccessAnchor = nil
        isStoppingActiveRecording = false
        quickAccessPanelController.setPreviewRestorationSuppressed(false)
    }

    func startRecordingForTesting(
        selection: SelectionCapture,
        options: RecordingOptions,
        anchor: CGRect? = nil
    ) {
        startRecording(
            selection: selection,
            options: options,
            overlayWindow: nil,
            anchor: anchor
        )
    }

    @discardableResult
    func startCaptureFlowForTesting() -> Bool {
        startCaptureFlow()
    }

    @discardableResult
    func startRecordingCaptureFlowForTesting() -> Bool {
        startRecordingCaptureFlow()
    }

    func cancelPreparationForTesting() { preparationPanel.cancelClicked() }

    func finishActiveRecordingForTesting() {
        finishActiveRecording()
    }

    func stopActiveRecordingForTesting() {
        stopActiveRecording()
    }

    func restartActiveRecordingForTesting() {
        restartActiveRecording()
    }

    func deleteActiveRecordingForTesting() {
        deleteActiveRecording()
    }

    func activeRecordingElapsedTimerIsValidForTesting() -> Bool {
        activeRecordingElapsedTimer?.isValid == true
    }

    func hasActiveRecordingForTesting() -> Bool {
        activeRecordingSession != nil && activeRecordingSelection != nil
    }

    func showVideoQuickAccessForTesting(_ recording: CapturedRecording) {
        showVideoQuickAccess(for: recording, anchor: nil)
    }

    func restoreHistoryRecordForTesting(_ record: CaptureHistoryRecord) async {
        guard record.kind == .screenshot else {
            await restoreHistoryRecording(record)
            return
        }

        restoreHistoryRecord(record)
    }

    func quickAccessRecordingCountForTesting() -> Int {
        quickAccessPanelController.recordingCountForTesting()
    }

    func quickAccessScreenshotCountForTesting() -> Int {
        activeQuickAccessScreenshotIDs.count
    }

    func quickAccessScreenshotIsPendingForTesting(id: UUID) -> Bool {
        quickAccessPanelController.screenshotIsPendingForTesting(id: id)
    }

    func quickAccessRecordingForTesting(id: UUID) -> CapturedRecording? {
        quickAccessPanelController.recordingForTesting(id: id)
    }

    func saveEditedRecordingForTesting(
        _ recording: CapturedRecording,
        editingState: VideoEditingState,
        choice: VideoPreviewSaveChoice
    ) async -> Bool {
        await exportEditedRecording(recording, editingState: editingState, choice: choice)
    }

    private func showVideoQuickAccess(
        for recording: CapturedRecording,
        anchor: CGRect?,
        canAutoDismiss: Bool = false
    ) {
        quickAccessPanelController.show(
            for: recording,
            preferredAnchor: anchor,
            strings: strings,
            canAutoDismiss: canAutoDismiss,
            download: { [weak self] in
                guard let self, let savedURL = self.saveRecordingFile(from: recording.fileURL, format: recording.format) else {
                    return false
                }
                self.showQuickAccessSavedFeedback(for: recording.id, fileURL: savedURL)
                return true
            },
            copy: { [weak self] in
                guard let self, self.copyRecordingToClipboard(recording) else {
                    return false
                }
                self.quickAccessPanelController.showDeliveryFeedback(self.strings.quickAccessCopied, captureID: recording.id)
                return true
            },
            preview: { [weak self] in
                self?.openVideoPreview(recording) ?? false
            },
            openExternally: { [weak self] in
                guard let self else { return false }
                return self.openExternally(media: .recording) { try self.externalCaptureOpener.open(recording) }
            },
            close: {
                NSLog("DewShot 录屏快速操作已关闭")
            }
        )
    }

    private func openVideoPreview(_ recording: CapturedRecording, source: AppTelemetry.Source = .preview) -> Bool {
        videoPreviewWindowController.show(
            recording: recording,
            strings: strings,
            copy: { [weak self] recording, editingState in
                self?.copyRecordingToClipboard(recording, editingState: editingState) ?? false
            },
            download: { [weak self] recording, editingState in
                self?.downloadRecording(recording, editingState: editingState) ?? false
            },
            saveCurrent: { [weak self] recording, editingState, choice in
                self?.saveEditedRecording(recording, editingState: editingState, choice: choice) ?? false
            },
            allowsEditing: false
        )
        AppTelemetry.action(.open, source: source, media: .recording, success: true)
        return true
    }

    private func openExternally(source: AppTelemetry.Source = .preview, media: AppTelemetry.Media = .screenshot, _ open: () throws -> Void) -> Bool {
        do {
            try open()
            AppTelemetry.action(.open, source: source, media: media, success: true)
            return true
        } catch {
            AppTelemetry.action(.open, source: source, media: media, success: false)
            showQuickAccessFailedAlert(title: strings.externalOpenFailed, error: error)
            return false
        }
    }

    private func saveEditedRecording(
        _ recording: CapturedRecording,
        editingState: VideoEditingState,
        choice: VideoPreviewSaveChoice
    ) -> Bool {
        Task { @MainActor in
            _ = await self.exportEditedRecording(recording, editingState: editingState, choice: choice)
        }
        return true
    }

    private func exportEditedRecording(
        _ recording: CapturedRecording,
        editingState: VideoEditingState,
        choice: VideoPreviewSaveChoice
    ) async -> Bool {
        do {
            let exportedURL = try await videoEditingExporter.export(
                sourceURL: recording.fileURL,
                format: recording.format,
                editingState: editingState
            )
            let editedRecording = CapturedRecording(
                id: choice == .replaceCurrent ? recording.id : UUID(),
                fileURL: exportedURL,
                format: .mp4,
                rect: recording.rect,
                pixelSize: recording.pixelSize,
                byteSize: byteSize(of: exportedURL),
                duration: editingState.outputDuration
            )

            switch choice {
            case .replaceCurrent:
                _ = quickAccessPanelController.updatePreview(for: editedRecording)
            case .saveAsNew:
                let (stableRecording, stored) = await storeInCaptureHistory(editedRecording)
                showVideoQuickAccess(for: stableRecording, anchor: nil, canAutoDismiss: stored)
            }

            return true
        } catch {
            showQuickAccessFailedAlert(title: strings.saveFailedTitle, error: error)
            return false
        }
    }

    private func showCaptureHistory() {
        let controller = captureHistoryWindowController ?? CaptureHistoryWindowController(
            store: captureHistoryStore,
            open: { [weak self] record in
                self?.openHistoryRecord(record)
            },
            restore: { [weak self] record in
                self?.restoreHistoryRecord(record)
            },
            copy: { [weak self] record in
                self?.copyHistoryRecord(record)
            },
            save: { [weak self] record in
                self?.saveHistoryRecord(record)
            },
            delete: { [weak self] record in
                self?.deleteHistoryRecord(record)
            },
            startCapture: { [weak self] filter in
                if filter == .recordings {
                    self?.startCaptureFlow(initialMode: .recordingSetup, entry: "history")
                } else {
                    self?.startCaptureFlow(initialMode: .screenshot, entry: "history")
                }
            },
            openHistorySettings: { [weak self] in
                self?.onSettings()
                self?.settingsWindowController.showHistorySettings()
            }
        )
        captureHistoryWindowController = controller
        controller.show(strings: strings)
    }

    private func storeInCaptureHistory(_ screenshot: CapturedScreenshot) -> Bool {
        do {
            return try captureHistoryStore.addScreenshot(screenshot) != nil
        } catch {
            NSLog("DewShot 写入截图历史失败: \(error.localizedDescription)")
            return false
        }
    }

    private func storeInCaptureHistory(_ recording: CapturedRecording) async -> (CapturedRecording, Bool) {
        do {
            guard let record = try await captureHistoryStore.importRecording(recording) else {
                return (recording, false)
            }

            let storedRecording = CapturedRecording(
                id: record.id,
                fileURL: captureHistoryStore.fileURL(for: record),
                format: recording.format,
                rect: record.rect,
                pixelSize: CGSize(width: CGFloat(record.pixelWidth), height: CGFloat(record.pixelHeight)),
                byteSize: record.byteSize,
                duration: recording.duration
            )
            return (storedRecording, true)
        } catch {
            NSLog("DewShot 写入录屏历史失败: \(error.localizedDescription)")
            return (recording, false)
        }
    }

    private func screenshot(from record: CaptureHistoryRecord) throws -> CapturedScreenshot {
        let data = try captureHistoryStore.data(for: record)
        guard let image = NSImage(data: data) else {
            throw CaptureHistoryError.imageDecodeFailed
        }

        return CapturedScreenshot(
            id: record.id, exportFilename: record.screenshotSaveFilename, pngData: data, image: image, rect: record.rect
        )
    }

    private func recording(from record: CaptureHistoryRecord) async throws -> CapturedRecording {
        guard let format = recordingFormat(for: record) else {
            throw CaptureHistoryError.recordingFormatUnsupported
        }

        return CapturedRecording(
            id: record.id,
            fileURL: captureHistoryStore.fileURL(for: record),
            format: format,
            rect: record.rect,
            pixelSize: CGSize(width: CGFloat(record.pixelWidth), height: CGFloat(record.pixelHeight)),
            byteSize: record.byteSize,
            duration: await recordingDuration(for: record, format: format)
        )
    }

    private func recordingDuration(for record: CaptureHistoryRecord, format: RecordingFormat) async -> TimeInterval {
        let fileURL = captureHistoryStore.fileURL(for: record)
        switch format {
        case .mp4:
            let asset = AVURLAsset(url: fileURL)
            guard let duration = try? await asset.load(.duration) else {
                return 0
            }

            return normalizedRecordingDuration(duration.seconds)
        case .gif:
            return gifRecordingDuration(for: fileURL)
        }
    }

    private func gifRecordingDuration(for fileURL: URL) -> TimeInterval {
        guard let imageSource = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else {
            return 0
        }

        let frameCount = CGImageSourceGetCount(imageSource)
        return (0..<frameCount).reduce(0) { duration, frameIndex in
            duration + gifFrameDuration(in: imageSource, at: frameIndex)
        }
    }

    private func gifFrameDuration(in imageSource: CGImageSource, at frameIndex: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, frameIndex, nil) as? [CFString: Any],
              let gifProperties = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return 0
        }

        let unclampedDelay = gifProperties[kCGImagePropertyGIFUnclampedDelayTime] as? NSNumber
        let delay = gifProperties[kCGImagePropertyGIFDelayTime] as? NSNumber
        return normalizedRecordingDuration((unclampedDelay ?? delay)?.doubleValue ?? 0)
    }

    private func normalizedRecordingDuration(_ duration: TimeInterval) -> TimeInterval {
        guard duration.isFinite, duration > 0 else {
            return 0
        }

        return duration
    }

    private func openHistoryRecord(_ record: CaptureHistoryRecord) {
        switch record.kind {
        case .screenshot:
            _ = openExternally(source: .history) { try externalCaptureOpener.open(screenshot(from: record)) }
        case .recording:
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    _ = self.openVideoPreview(try await self.recording(from: record), source: .history)
                } catch {
                    self.showQuickAccessFailedAlert(title: self.strings.captureFailedTitle, error: error)
                }
            }
        }
    }

    private func restoreHistoryRecord(_ record: CaptureHistoryRecord) {
        guard record.kind == .screenshot else {
            Task { @MainActor in
                await restoreHistoryRecording(record)
            }
            return
        }

        do {
            showQuickAccess(
                for: try screenshot(from: record),
                anchor: ActiveScreenResolver.preferredQuickAccessAnchor(),
                canAutoDismiss: true
            )
        } catch {
            showQuickAccessFailedAlert(title: strings.captureFailedTitle, error: error)
        }
    }

    private func restoreHistoryRecording(_ record: CaptureHistoryRecord) async {
        do {
            showVideoQuickAccess(
                for: try await recording(from: record),
                anchor: ActiveScreenResolver.preferredQuickAccessAnchor(),
                canAutoDismiss: true
            )
        } catch {
            showQuickAccessFailedAlert(title: strings.captureFailedTitle, error: error)
        }
    }

    private func copyHistoryRecord(_ record: CaptureHistoryRecord) {
        guard record.kind == .screenshot else {
            _ = copyRecordingFileToClipboard(captureHistoryStore.fileURL(for: record), source: .history)
            return
        }

        do {
            _ = copyToClipboard(try screenshot(from: record), source: .history)
        } catch {
            showQuickAccessFailedAlert(title: strings.copyFailedTitle, error: error)
        }
    }

    private func saveHistoryRecord(_ record: CaptureHistoryRecord) {
        do {
            let savedURL: URL?
            switch record.kind {
            case .screenshot:
                savedURL = saveScreenshotFile(try screenshot(from: record), source: .history)
            case .recording:
                guard let format = recordingFormat(for: record) else { return }
                savedURL = saveRecordingFile(
                    from: captureHistoryStore.fileURL(for: record), format: format, date: record.createdAt, source: .history
                )
            }

            if let savedURL, let window = captureHistoryWindowController?.visibleWindow {
                quickAccessPanelController.showDeliveryFeedback(savedFeedbackMessage(for: savedURL), anchoredTo: window)
            }
        } catch {
            showQuickAccessFailedAlert(title: strings.saveFailedTitle, error: error)
        }
    }

    private func deleteHistoryRecord(_ record: CaptureHistoryRecord) {
        do {
            try captureHistoryStore.delete(recordID: record.id)
        } catch {
            showQuickAccessFailedAlert(title: strings.captureHistoryDelete, error: error)
        }
    }

    private func openImageFile() {
        NSApp.activate(ignoringOtherApps: true)
        ImageWorkspaceFileDialogs.open(strings: strings, window: nil) { [weak self] url in
            self?.openEditorFile(at: url)
        }
    }

    private func openEditorFile(at url: URL) {
        do {
            if url.pathExtension.lowercased() == "frameimage" {
                let project = try ImageWorkspaceRaster.project(at: url)
                _ = openWorkspace(try project.screenshot(), kind: .temporaryPreview, initialElements: project.elements)
            } else {
                let screenshot = try ImageWorkspaceRaster.screenshot(data: Data(contentsOf: url))
                _ = openWorkspace(screenshot, kind: .temporaryPreview)
            }
        } catch {
            ImageWorkspaceFileDialogs.showError(error, strings: strings, window: nil)
        }
    }

    private func openClipboardImage() {
        NSApp.activate(ignoringOtherApps: true)
        do {
            _ = openWorkspace(try ImageWorkspaceRaster.pasteboardImage(.general), kind: .temporaryPreview)
        } catch {
            ImageWorkspaceFileDialogs.showError(error, strings: strings, window: nil,
                message: strings.editorLabel("剪贴板里没有可打开的图片。", "The clipboard doesn’t contain a readable image."))
        }
    }

    private func openWorkspace(
        _ screenshot: CapturedScreenshot,
        kind: ImageWorkspaceKind,
        initialElements: [ImageAnnotationElement] = []
    ) -> Bool {
        imageWorkspacePanelController.show(
            screenshot: screenshot,
            kind: kind,
            strings: strings,
            copy: { [weak self] editedScreenshot in
                guard let self,
                      self.copyToClipboard(editedScreenshot, source: .pinned) else {
                    return false
                }

                self.quickAccessPanelController.closePreview(for: screenshot, notify: false)
                self.endQuickAccessLifecycle(for: screenshot)
                return true
            },
            save: { [weak self] editedScreenshot in
                guard let self else { return false }
                let saved = kind == .pinned
                    ? self.saveToDesktop(editedScreenshot)
                    : ImageWorkspaceFileDialogs.export(editedScreenshot, strings: self.strings)
                guard saved else { return false }

                self.quickAccessPanelController.closePreview(for: screenshot, notify: false)
                self.endQuickAccessLifecycle(for: screenshot)
                return true
            },
            recognizeText: { [weak self] screenshot in
                guard let self else {
                    throw OCRServiceError.cgImageUnavailable
                }

                return try await self.ocrService.recognizeText(in: screenshot)
            },
            copyRecognizedText: { [weak self] text in
                self?.copyRecognizedText(text) ?? false
            },
            replaceCurrent: { [weak self] editedScreenshot in
                guard let self else {
                    throw CocoaError(.userCancelled)
                }

                let stored = try self.persistEditedScreenshot(editedScreenshot)
                guard stored || ImageWorkspaceFileDialogs.export(editedScreenshot, strings: self.strings) else {
                    throw CocoaError(.userCancelled)
                }
                self.recognizedTextLayouts.removeValue(forKey: editedScreenshot.id)
                if self.activeQuickAccessScreenshotIDs.contains(editedScreenshot.id) {
                    self.activeQuickAccessScreenshots[editedScreenshot.id] = editedScreenshot
                    self.quickAccessPanelController.updatePreview(for: editedScreenshot)
                }
            },
            saveAsNew: { [weak self] editedScreenshot in
                guard let self else {
                    return false
                }

                do {
                    let stored = try self.persistEditedScreenshot(editedScreenshot)
                    if stored {
                        self.showQuickAccess(for: editedScreenshot, anchor: editedScreenshot.rect, canAutoDismiss: true)
                        return true
                    }
                    return ImageWorkspaceFileDialogs.export(editedScreenshot, strings: self.strings)
                } catch {
                    return false
                }
            },
            initialElements: initialElements
        )
    }

    private func persistEditedScreenshot(_ screenshot: CapturedScreenshot) throws -> Bool {
        do {
            let stored = try captureHistoryStore.saveEditedScreenshot(screenshot)
            captureHistoryWindowController?.refreshRecords()
            return stored
        } catch {
            showQuickAccessFailedAlert(title: strings.saveFailedTitle, error: error)
            throw error
        }
    }

    private func recognizeText(in screenshot: CapturedScreenshot) -> Bool {
        guard activeQuickAccessScreenshotIDs.contains(screenshot.id) else {
            return false
        }

        if let layout = recognizedTextLayouts[screenshot.id] {
            quickAccessPanelController.setOCRStatus(.idle(accessibilityLabel: strings.quickAccessOCR), for: screenshot)
            showOCRPanel(layout, for: screenshot)
            return true
        }

        guard !recognizingScreenshotIDs.contains(screenshot.id) else {
            return true
        }

        recognizingScreenshotIDs.insert(screenshot.id)
        quickAccessPanelController.setOCRStatus(.recognizing(strings.ocrRecognizing), for: screenshot)
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }

            do {
                let layout = try await self.ocrService.recognizeText(in: screenshot)
                self.recognizingScreenshotIDs.remove(screenshot.id)

                guard self.activeQuickAccessScreenshotIDs.contains(screenshot.id) else {
                    return
                }

                guard !layout.isEmpty else {
                    self.quickAccessPanelController.setOCRStatus(
                        .message(self.strings.ocrNoTextFound, resetAfter: 2.2),
                        for: screenshot
                    )
                    return
                }

                self.recognizedTextLayouts[screenshot.id] = layout
                self.quickAccessPanelController.setOCRStatus(
                    .idle(accessibilityLabel: self.strings.quickAccessOCR),
                    for: screenshot
                )
                self.showOCRPanel(layout, for: screenshot)
            } catch {
                self.recognizingScreenshotIDs.remove(screenshot.id)
                guard self.activeQuickAccessScreenshotIDs.contains(screenshot.id) else {
                    return
                }

                self.quickAccessPanelController.setOCRStatus(
                    .message(self.strings.ocrFailedTitle, resetAfter: 2.2),
                    for: screenshot
                )
                self.showQuickAccessFailedAlert(title: self.strings.ocrFailedTitle, error: error)
            }
        }

        return true
    }

    private func showOCRPanel(_ layout: RecognizedTextLayout, for screenshot: CapturedScreenshot) {
        ocrTextPanelController.show(
            layout: layout,
            for: screenshot,
            strings: strings,
            copyText: { [weak self] text in
                guard let self,
                      self.copyRecognizedText(text) else {
                    return false
                }

                self.quickAccessPanelController.setOCRStatus(
                    .message(self.strings.ocrCopied, resetAfter: 1.4),
                    for: screenshot
                )
                return true
            }
        )
    }

    private func copyRecognizedText(_ text: String) -> Bool {
        do {
            try clipboardWriter.write(text: text)
            NSLog("DewShot 已复制识别文字到剪贴板")
            return true
        } catch {
            showQuickAccessFailedAlert(title: strings.copyFailedTitle, error: error)
            return false
        }
    }

    private func showOCRNoTextFoundAlert() {
        let alert = NSAlert()
        alert.messageText = strings.ocrNoTextFound
        alert.addButton(withTitle: strings.ok)
        alert.runModal()
    }

    private func endQuickAccessLifecycle(for screenshot: CapturedScreenshot) {
        activeQuickAccessScreenshotIDs.remove(screenshot.id)
        activeQuickAccessScreenshots.removeValue(forKey: screenshot.id)
        recognizingScreenshotIDs.remove(screenshot.id)
        recognizedTextLayouts.removeValue(forKey: screenshot.id)
        _ = ocrTextPanelController.closePanel(for: screenshot)
    }

    private func currentQuickAccessScreenshot(for screenshot: CapturedScreenshot) -> CapturedScreenshot {
        activeQuickAccessScreenshots[screenshot.id] ?? screenshot
    }

    private func automaticallyCopyScreenshot(_ screenshot: CapturedScreenshot) -> Bool {
        guard automaticallyCopiesCaptures() else {
            return false
        }

        return copyToClipboard(screenshot, showsFailureAlert: false, source: .automatic)
    }

    private func copyToClipboard(_ screenshot: CapturedScreenshot, showsFailureAlert: Bool = true, source: AppTelemetry.Source = .preview) -> Bool {
        do {
            try clipboardWriter.write(screenshot)
            NSLog("DewShot 已复制截图到剪贴板")
            AppTelemetry.action(.copy, source: source, media: .screenshot, success: true)
            return true
        } catch {
            reportClipboardFailure(error, showsAlert: showsFailureAlert)
            AppTelemetry.action(.copy, source: source, media: .screenshot, success: false)
            return false
        }
    }

    private func copyRecordingToClipboard(
        _ recording: CapturedRecording,
        editingState: VideoEditingState? = nil
    ) -> Bool {
        guard let editingState else {
            return copyRecordingFileToClipboard(recording.fileURL)
        }

        Task { @MainActor in
            _ = await self.copyEditedRecordingToClipboard(recording, editingState: editingState)
        }
        return true
    }

    private func copyRecordingFileToClipboard(_ fileURL: URL, showsFailureAlert: Bool = true, source: AppTelemetry.Source = .preview) -> Bool {
        do {
            try clipboardWriter.write(fileURL: fileURL)
            NSLog("DewShot 已复制录屏文件到剪贴板")
            AppTelemetry.action(.copy, source: source, media: .recording, success: true)
            return true
        } catch {
            reportClipboardFailure(error, showsAlert: showsFailureAlert)
            AppTelemetry.action(.copy, source: source, media: .recording, success: false)
            return false
        }
    }

    private func reportClipboardFailure(_ error: Error, showsAlert: Bool) {
        if showsAlert {
            showQuickAccessFailedAlert(title: strings.copyFailedTitle, error: error)
        } else {
            NSLog("DewShot 自动复制失败: \(error.localizedDescription)")
        }
    }

    private func copyEditedRecordingToClipboard(
        _ recording: CapturedRecording,
        editingState: VideoEditingState
    ) async -> Bool {
        do {
            let exportedURL = try await videoEditingExporter.export(
                sourceURL: recording.fileURL,
                format: recording.format,
                editingState: editingState
            )
            return copyRecordingFileToClipboard(exportedURL)
        } catch {
            showQuickAccessFailedAlert(title: strings.copyFailedTitle, error: error)
            return false
        }
    }

    private func showQuickAccessSavedFeedback(for captureID: UUID, fileURL: URL) {
        quickAccessPanelController.showDeliveryFeedback(savedFeedbackMessage(for: fileURL), captureID: captureID)
    }

    private func savedFeedbackMessage(for fileURL: URL) -> String {
        let folder = FileManager.default.displayName(atPath: fileURL.deletingLastPathComponent().path)
        return strings.quickAccessSaved(to: folder)
    }

    private func saveToDesktop(_ screenshot: CapturedScreenshot) -> Bool {
        saveScreenshotFile(screenshot, source: .pinned) != nil
    }

    private func saveScreenshotFile(_ screenshot: CapturedScreenshot, source: AppTelemetry.Source = .preview) -> URL? {
        saveCaptureFile(source: source, media: .screenshot) { directory in
            let result = try ScreenshotFileWriter(strings: strings).writeWithDisposition(
                pngData: screenshot.pngData,
                filename: screenshot.exportFilename,
                directory: directory
            )
            NSLog("DewShot 已保存截图：\(result.url.path)")
            return (result.url, result.reused ? "reused" : "created")
        }
    }

    private func downloadRecording(
        _ recording: CapturedRecording,
        editingState: VideoEditingState? = nil
    ) -> Bool {
        guard let editingState else {
            return downloadRecordingFile(recording.fileURL, format: recording.format)
        }

        Task { @MainActor in
            _ = await self.downloadEditedRecording(recording, editingState: editingState)
        }
        return true
    }

    private func downloadRecordingFile(_ fileURL: URL, format: RecordingFormat) -> Bool {
        saveRecordingFile(from: fileURL, format: format) != nil
    }

    private func saveRecordingFile(
        from fileURL: URL, format: RecordingFormat, date: Date = Date(), source: AppTelemetry.Source = .preview
    ) -> URL? {
        saveCaptureFile(source: source, media: .recording) { directory in
            let saveURL = try recordingFileWriter.copyRecording(
                from: fileURL,
                format: format,
                date: date,
                directory: directory
            )
            NSLog("DewShot 已保存录屏：\(saveURL.path)")
            return (saveURL, "created")
        }
    }

    private func saveCaptureFile(source: AppTelemetry.Source, media: AppTelemetry.Media, _ write: (URL?) throws -> (URL, String)) -> URL? {
        var start: ContinuousClock.Instant?
        func measuredWrite(_ directory: URL?) throws -> URL {
            start = .now
            let result = try write(directory)
            AppTelemetry.action(.save, source: source, media: media, success: true, since: start, disposition: result.1)
            return result.0
        }
        do {
            guard CaptureSaveDirectory.isSandboxed else { return try measuredWrite(nil) }
            let saveDirectory = CaptureSaveDirectory()
            do {
                return try saveDirectory.withAccess(measuredWrite)
            } catch CaptureSaveDirectory.AccessError.selectionRequired {
                guard chooseScreenshotDirectory() != nil else { return nil }
                return try saveDirectory.withAccess(measuredWrite)
            }
        } catch {
            AppTelemetry.action(.save, source: source, media: media, success: false, since: start, error: error)
            showQuickAccessFailedAlert(title: strings.saveFailedTitle, error: error)
            return nil
        }
    }

    private func downloadEditedRecording(
        _ recording: CapturedRecording,
        editingState: VideoEditingState
    ) async -> Bool {
        do {
            let exportedURL = try await videoEditingExporter.export(
                sourceURL: recording.fileURL,
                format: recording.format,
                editingState: editingState
            )
            return downloadRecordingFile(exportedURL, format: .mp4)
        } catch {
            showQuickAccessFailedAlert(title: strings.saveFailedTitle, error: error)
            return false
        }
    }

    private func byteSize(of url: URL) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes?[.size] as? NSNumber {
            return size.intValue
        }

        return attributes?[.size] as? Int ?? 0
    }

    private func recordingFormat(for record: CaptureHistoryRecord) -> RecordingFormat? {
        RecordingFormat(rawValue: (record.filename as NSString).pathExtension)
    }

    private func chooseScreenshotDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.title = strings.settingsSaveLocation
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK,
              let directory = panel.url else {
            return nil
        }

        if CaptureSaveDirectory.isSandboxed {
            defer { directory.stopAccessingSecurityScopedResource() }
            return persistScreenshotDirectory(directory)
        }
        return persistScreenshotDirectory(directory)
    }

    private func persistScreenshotDirectory(_ directory: URL) -> URL? {
        do {
            try CaptureSaveDirectory().select(directory)
            return directory
        } catch {
            showQuickAccessFailedAlert(title: strings.saveFailedTitle, error: error)
            return nil
        }
    }

    private func changeLanguage(to language: AppLanguage) {
        SettingsStore.setAppLanguage(language)
        strings = AppStrings.current()
        activeRecordingHUDPanelController.updateLanguage(strings)
        statusItemController?.reloadMenu(strings: strings)
        settingsWindowController.update(strings: strings)
    }

    private func changeScreenshotShortcut(to shortcut: ScreenshotShortcut?) -> Bool {
        applySettingsShortcut(.screenshot, value: shortcut)
    }

    private func changeRecordingShortcut(to shortcut: ScreenshotShortcut?) -> Bool {
        applySettingsShortcut(.recording, value: shortcut)
    }

    private func applySettingsShortcut(_ kind: HotKeyController.HotKeyKind, value: ScreenshotShortcut?) -> Bool {
        guard launchMode.usesGlobalShortcuts else { return false }
        if let value, !confirmShortcutChange(value) { return false }
        if let message = applyShortcut(kind, value: value) {
            showHotKeyConflictAlert(message: message)
            return false
        }
        // The clear button can change a binding outside a recording session.
        if value == nil { shortcutRecovery?.recover(.editingEnded) }
        return true
    }

    private func applyShortcut(_ kind: HotKeyController.HotKeyKind, value: ScreenshotShortcut?) -> String? {
        if let value {
            if HotKeyController.systemShortcutIsInUse(value) {
                return strings.systemHotKeyConflictMessage(shortcut: value.displayName)
            }
        }
        do {
            defer { if isConfiguringWelcome { hotKeyController?.unregister() } }
            try hotKeyController?.register(kind, value: value)
            if kind == .screenshot { SettingsStore.setScreenshotShortcut(value) }
            if kind == .recording { SettingsStore.setRecordingShortcut(value) }
            shortcutStatus.messages[kind] = nil
            statusItemController?.updateShortcuts(screenshotShortcut: SettingsStore.screenshotShortcut(),
                                                  recordingShortcut: SettingsStore.recordingShortcut())
            return nil
        } catch {
            return shortcutFailureMessage(error)
        }
    }

    private func shortcutFailureMessage(_ error: Error) -> String {
        if case let HotKeyRegistrationError.shortcutInUse(shortcut) = error {
            return HotKeyController.systemShortcutIsInUse(shortcut)
                ? strings.systemHotKeyConflictMessage(shortcut: shortcut.displayName)
                : strings.appHotKeyConflictMessage(shortcut: shortcut.displayName)
        }
        return strings.hotKeyRegistrationFailedMessage(errorDescription: error.localizedDescription)
    }

    private func registerConfiguredShortcuts() {
        guard let hotKeyController else { return }
        for kind in [HotKeyController.HotKeyKind.screenshot, .recording] {
            let shortcut = kind == .screenshot ? SettingsStore.screenshotShortcut() : SettingsStore.recordingShortcut()
            do {
                try hotKeyController.register(kind, value: shortcut)
                shortcutStatus.messages[kind] = nil
            } catch {
                shortcutStatus.messages[kind] = shortcutFailureMessage(error)
            }
        }
    }

    private func confirmShortcutChange(_ shortcut: ScreenshotShortcut) -> Bool {
        guard HotKeyController.overlapsCommonAppShortcut(shortcut) else {
            return true
        }

        let alert = NSAlert()
        alert.messageText = strings.commonHotKeyWarningTitle
        alert.informativeText = strings.commonHotKeyWarningMessage(shortcut: shortcut.displayName)
        alert.addButton(withTitle: strings.hotKeyChooseAnother).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: strings.hotKeyUseAnyway)
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func setScreenshotShortcutRecorderActive(_ isRecording: Bool) {
        guard let hotKeyController else {
            return
        }

        if isRecording {
            shortcutRecovery?.suspend()
            hotKeyController.unregister()
        } else if isConfiguringWelcome {
            registerConfiguredShortcuts()
            hotKeyController.unregister()
        } else {
            shortcutRecovery?.resume()
        }
    }

    private func showHotKeyConflictAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = strings.hotKeyConflictTitle
        alert.informativeText = message
        alert.addButton(withTitle: strings.ok)
        alert.runModal()
    }

    private func showCaptureFailedAlert(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = strings.captureFailedTitle
        alert.informativeText = ScreenCaptureRecordingSession.outOfSpace(error)
            ? strings.recordingDiskFull : error.localizedDescription
        alert.addButton(withTitle: strings.ok)
        alert.runModal()
    }

    private func showScrollingScreenshotFailedAlert(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = strings.scrollingScreenshotFailedTitle
        if let stitchingError = error as? ScrollingScreenshotStitchingError,
           stitchingError == .insufficientFrames || stitchingError == .noScrollProgress {
            alert.informativeText = strings.scrollingScreenshotInsufficientProgress
        } else if let stitchingError = error as? ScrollingScreenshotStitchingError,
                  stitchingError == .noReliableOverlap {
            alert.informativeText = strings.scrollingScreenshotNoReliableOverlap
        } else {
            alert.informativeText = error.localizedDescription
        }
        alert.addButton(withTitle: strings.ok)
        alert.runModal()
    }

    private func showQuickAccessFailedAlert(title: String, error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: strings.ok)
        alert.runModal()
    }
}

private enum CaptureHistoryError: Error, LocalizedError {
    case imageDecodeFailed
    case recordingFormatUnsupported

    var errorDescription: String? {
        switch self {
        case .imageDecodeFailed:
            "Could not decode the cached capture image."
        case .recordingFormatUnsupported:
            "Could not restore the cached recording because its format is unsupported."
        }
    }
}
