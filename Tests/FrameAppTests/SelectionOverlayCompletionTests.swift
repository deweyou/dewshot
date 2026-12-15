import AppKit
import os
import XCTest
@testable import FrameApp
@testable import FrameCore

final class SelectionOverlayCompletionTests: XCTestCase {
    @MainActor
    func testStackedSizeControlFitsFourDigitsAndKeepsLockIndependent() throws {
        _ = NSApplication.shared
        let control = HUDSizeControl(
            frame: CGRect(x: 0, y: 0, width: HUDSizeControl.preferredWidth, height: 42),
            strings: AppStrings(language: .zhHans)
        )
        func update(locked: Bool) {
            control.update(
                width: 3840, height: 2160, maximumWidth: 4096, maximumHeight: 2304,
                isLocked: locked, foregroundColor: .labelColor
            )
            control.layoutSubtreeIfNeeded()
        }

        update(locked: false)
        let textFields = control.subviews.compactMap { $0 as? NSTextField }
        let labels = textFields.filter { !$0.isEditable }
        XCTAssertEqual(Set(labels.map(\.stringValue)), ["W", "H"])
        XCTAssertTrue(labels.allSatisfy { $0.font?.isFixedPitch == true })
        let fields = textFields.filter(\.isEditable)
        XCTAssertTrue(fields.allSatisfy { !$0.drawsBackground })
        let width = try XCTUnwrap(fields.first { $0.stringValue == "3840" })
        let height = try XCTUnwrap(fields.first { $0.stringValue == "2160" })
        let lock = try XCTUnwrap(control.subviews.first { $0.identifier?.rawValue == "ratio-lock" })
        XCTAssertEqual(width.frame.minX, height.frame.minX)
        XCTAssertGreaterThanOrEqual(width.frame.minY, height.frame.maxY)
        for field in fields {
            XCTAssertTrue(control.bounds.contains(field.frame))
            XCTAssertGreaterThanOrEqual(field.frame.width, field.intrinsicContentSize.width)
            XCTAssertLessThan(field.frame.maxX, lock.frame.minX)
        }
        XCTAssertEqual(lock.accessibilityLabel(), "锁定比例")
        let lockFrame = lock.frame
        update(locked: true)
        XCTAssertEqual(lock.accessibilityLabel(), "解锁比例")
        XCTAssertEqual(lock.frame, lockFrame)
    }

    @MainActor
    func testRatioMenuUsesPressInsteadOfRelease() throws {
        _ = NSApplication.shared
        let control = HUDSizeControl()
        let menu = try XCTUnwrap(control.subviews.first { $0.identifier?.rawValue == "ratio-menu" } as? NSButton)
        XCTAssertFalse(menu.isAccessibilityExpanded())
        let events = NSEvent.EventTypeMask(rawValue: UInt64(menu.sendAction(on: [])))
        XCTAssertTrue(events.contains(.leftMouseDown))
        XCTAssertFalse(events.contains(.leftMouseUp))
    }

    @MainActor
    func testRatioMenuResetsOnDismissalButNotOnOpeningReleaseOrNavigation() {
        XCTAssertFalse(HUDSizeControl.dismissesRatioMenu(.leftMouseUp, inOverlay: true))
        XCTAssertFalse(HUDSizeControl.dismissesRatioMenu(.leftMouseDown, inOverlay: false))
        XCTAssertFalse(HUDSizeControl.dismissesRatioMenu(.keyDown, inOverlay: false, keyCode: 125))
        XCTAssertTrue(HUDSizeControl.dismissesRatioMenu(.leftMouseDown, inOverlay: true))
        XCTAssertTrue(HUDSizeControl.dismissesRatioMenu(.leftMouseUp, inOverlay: false))
        XCTAssertTrue(HUDSizeControl.dismissesRatioMenu(.keyDown, inOverlay: true, keyCode: 53))
        XCTAssertTrue(HUDSizeControl.dismissesRatioMenu(.keyUp, inOverlay: true, keyCode: 53))
        XCTAssertTrue(HUDSizeControl.dismissesRatioMenu(.keyDown, inOverlay: true, keyCode: 36))
    }

    @MainActor
    func testSizeControlRejectsZeroWidthOrHeightMetrics() {
        _ = NSApplication.shared
        let control = HUDSizeControl()
        func update(width: Int, height: Int) {
            control.update(
                width: width, height: height, maximumWidth: 1920, maximumHeight: 1080,
                isLocked: false, foregroundColor: .labelColor
            )
        }

        update(width: 0, height: 0)
        XCTAssertEqual(control.textForTesting(), " x ")
        update(width: 320, height: 180)
        for (width, height) in [(0, 0), (0, 180), (320, 0)] {
            update(width: width, height: height)
            XCTAssertEqual(control.textForTesting(), "320 x 180")
        }
        update(width: 640, height: 360)
        XCTAssertEqual(control.textForTesting(), "640 x 360")
    }

    @MainActor
    func testReturningToTheDragOriginHidesInvalidSelectionAndClearsItOnRelease() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let origin = CGPoint(x: screen.frame.minX + 50, y: screen.frame.minY + 50)
        let valid = CGPoint(x: origin.x + 180, y: origin.y + 100)
        let completionBox = CompletionBox()
        let window = try makeOverlayWindowForTesting(onComplete: { completionBox.completion = $0 })

        window.mouseDownForTesting(atGlobalPoint: origin)
        window.mouseDraggedForTesting(toGlobalPoint: valid)
        XCTAssertFalse(window.sizeHUDIsHiddenForTesting())

        let horizontal = CGPoint(x: valid.x, y: origin.y)
        let vertical = CGPoint(x: origin.x, y: valid.y)
        for invalid in [horizontal, vertical, origin] {
            window.mouseDraggedForTesting(toGlobalPoint: invalid)
            XCTAssertTrue(window.sizeHUDIsHiddenForTesting())
            XCTAssertNil(window.sizeHUDTextForTesting())
            XCTAssertTrue(window.placeholderIsVisibleForTesting())
            window.confirmSelection()
            XCTAssertNil(completionBox.completion)
        }

        window.mouseUpForTesting(atGlobalPoint: origin)
        XCTAssertNil(window.selectedGlobalRect)
    }

    @MainActor
    func testRedrawingAfterWindowSelectionSkipsScreenReadsUntilMouseUp() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let bounds = CGRect(x: screen.frame.minX + 40, y: screen.frame.minY + 40, width: 200, height: 120)
        let candidate = WindowCandidate(id: 42, ownerProcessID: 100, bounds: bounds)
        let window = try makeOverlayWindowForTesting(initialGlobalRect: bounds, initialWindowCandidate: candidate)
        let image = NSImage(size: NSSize(width: 500, height: 400))
        let reads = OSAllocatedUnfairLock(initialState: 0)
        let sample: @Sendable (CGRect) -> CGFloat? = { _ in
            XCTAssertFalse(Thread.isMainThread)
            reads.withLock { $0 += 1 }
            return 0.8
        }
        func draw() {
            image.lockFocus()
            defer { image.unlockFocus() }
            window.drawSelectionForTesting(sample: sample)
        }
        draw()
        await window.waitForContrastForTesting()
        XCTAssertEqual(reads.withLock { $0 }, 4)
        reads.withLock { $0 = 0 }
        draw()
        await window.waitForContrastForTesting()
        XCTAssertEqual(reads.withLock { $0 }, 0)

        let start = CGPoint(x: bounds.maxX + 40, y: bounds.minY)
        window.mouseDownForTesting(atGlobalPoint: start)
        draw()
        for distance in 10...30 {
            window.mouseDraggedForTesting(toGlobalPoint: CGPoint(x: start.x + CGFloat(distance), y: start.y + 40))
            draw()
        }
        await window.waitForContrastForTesting()
        XCTAssertEqual(reads.withLock { $0 }, 0)
        XCTAssertLessThan(window.redrawBoundsForTesting.width, screen.frame.width)
        window.mouseUpForTesting(atGlobalPoint: CGPoint(x: start.x + 30, y: start.y + 40))
        XCTAssertEqual(window.selectedGlobalRect, CGRect(origin: start, size: CGSize(width: 30, height: 40)))
        draw()
        await window.waitForContrastForTesting()
        XCTAssertEqual(reads.withLock { $0 }, 4)
    }

    @MainActor
    func testClearingSelectionCancelsPendingContrastRead() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = try makeOverlayWindowForTesting(initialGlobalRect: screen.frame.insetBy(dx: 100, dy: 100))
        let image = NSImage(size: NSSize(width: 100, height: 100))
        image.lockFocus()
        window.drawSelectionForTesting { _ in
            XCTFail("A cleared selection should not start a screen read")
            return nil
        }
        image.unlockFocus()
        window.clearSelection()
        await Task.yield()
        XCTAssertNil(window.activeSelection)
        XCTAssertEqual(window.redrawBoundsForTesting.size, screen.frame.size)
    }

    @MainActor
    func testSmallDragPreviewsImmediatelyWithoutReplacingTheWindowOnJitter() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let bounds = CGRect(x: screen.frame.minX + 40, y: screen.frame.minY + 40, width: 200, height: 120)
        let candidate = WindowCandidate(id: 42, ownerProcessID: 100, bounds: bounds)
        let window = try makeOverlayWindowForTesting(initialWindowCandidate: candidate)
        let start = screen.frame.center
        let jitter = CGPoint(x: start.x + 3, y: start.y + 2)
        window.mouseDownForTesting(atGlobalPoint: start)
        window.mouseDraggedForTesting(toGlobalPoint: jitter)
        XCTAssertEqual(window.dragPreviewForTesting?.size, CGSize(width: 3, height: 2))
        XCTAssertNil(window.activeSelection)
        XCTAssertTrue(window.sizeHUDIsHiddenForTesting())
        XCTAssertFalse(window.placeholderIsVisibleForTesting())
        window.mouseUpForTesting(atGlobalPoint: jitter)
        XCTAssertNil(window.dragPreviewForTesting)
        XCTAssertEqual(window.activeSelection?.kind, .window(id: 42))
        XCTAssertFalse(window.sizeHUDIsHiddenForTesting())

        window.mouseDownForTesting(atGlobalPoint: start)
        window.mouseDraggedForTesting(toGlobalPoint: CGPoint(x: start.x + 12, y: start.y + 6))
        XCTAssertNil(window.activeSelection)
        XCTAssertFalse(window.placeholderIsVisibleForTesting())
        XCTAssertEqual(window.dragPreviewForTesting?.size, CGSize(width: 12, height: 6))
        let end = CGPoint(x: start.x + 16, y: start.y + 8)
        window.mouseDraggedForTesting(toGlobalPoint: end)
        XCTAssertNil(window.dragPreviewForTesting)
        XCTAssertFalse(window.sizeHUDIsHiddenForTesting())
        window.mouseUpForTesting(atGlobalPoint: end)
        XCTAssertEqual(window.selectedGlobalRect, CGRect(origin: start, size: CGSize(width: 16, height: 8)))
    }

    @MainActor
    func testTinyMovementDuringADesktopClickKeepsTheCurrentSelection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let region = CGRect(x: screen.frame.minX + 40, y: screen.frame.minY + 40, width: 180, height: 100)
        let point = screen.frame.center
        let jitter = CGPoint(x: point.x + 1, y: point.y)
        let window = try makeOverlayWindowForTesting(initialGlobalRect: region)

        window.mouseDownForTesting(atGlobalPoint: point)
        window.mouseDraggedForTesting(toGlobalPoint: jitter)
        window.mouseUpForTesting(atGlobalPoint: jitter)
        XCTAssertEqual(window.selectedGlobalRect, region)
    }

    @MainActor
    func testClickingEmptyDesktopSelectsOnlyThatScreenUntilConfirmed() throws {
        let completionBox = CompletionBox()
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        let window = try makeOverlayWindowForTesting(onComplete: { completionBox.completion = $0 })
        window.mouseDownForTesting(atGlobalPoint: point)
        window.mouseUpForTesting(atGlobalPoint: point)

        XCTAssertEqual(window.selectedGlobalRect, screen.frame)
        XCTAssertNil(completionBox.completion)
        window.mouseDownForTesting(atGlobalPoint: point, clickCount: 2)
        window.mouseUpForTesting(atGlobalPoint: point)
        XCTAssertEqual(window.selectedGlobalRect, screen.frame)
        window.confirmSelection()
        guard case .singleScreen(let frame) = completionBox.completion else {
            return XCTFail("Return should capture the clicked display")
        }
        XCTAssertEqual(frame, screen.frame)
        XCTAssertNil(completionBox.completion?.selection)
    }

    @MainActor
    func testClickingEmptyDesktopKeepsAnExistingRegionSelection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let region = CGRect(x: screen.frame.minX + 40, y: screen.frame.minY + 40, width: 180, height: 100)
        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        let window = try makeOverlayWindowForTesting(initialGlobalRect: region)

        window.mouseDownForTesting(atGlobalPoint: point)
        window.mouseUpForTesting(atGlobalPoint: point)
        window.mouseDownForTesting(atGlobalPoint: point, clickCount: 2)
        window.mouseUpForTesting(atGlobalPoint: point)
        XCTAssertEqual(window.selectedGlobalRect, region)
    }

    @MainActor
    func testDoubleClickingAWindowReplacesTheScreenSelection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let emptyPoint = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        let bounds = CGRect(x: screen.frame.minX + 30, y: screen.frame.midY + 30, width: 160, height: 120)
        let candidate = WindowCandidate(id: 42, ownerProcessID: 100, bounds: bounds)
        let completionBox = CompletionBox()
        let window = try makeOverlayWindowForTesting(
            onComplete: { completionBox.completion = $0 },
            onWindowSelectionRequested: { point, _ in bounds.contains(point) ? candidate : nil }
        )
        window.mouseDownForTesting(atGlobalPoint: emptyPoint)
        window.mouseUpForTesting(atGlobalPoint: emptyPoint)
        XCTAssertEqual(window.selectedGlobalRect, screen.frame)

        window.mouseDownForTesting(atGlobalPoint: bounds.center)
        window.mouseUpForTesting(atGlobalPoint: bounds.center)
        window.mouseDownForTesting(atGlobalPoint: bounds.center, clickCount: 2)
        window.mouseUpForTesting(atGlobalPoint: bounds.center)
        XCTAssertNil(completionBox.completion)

        window.confirmSelection()
        guard case .capture(let selection) = completionBox.completion else {
            return XCTFail("Return should capture the window")
        }
        XCTAssertEqual(selection, SelectionCapture(rect: bounds, kind: .window(id: candidate.id)))
    }

    @MainActor
    func testDoubleClickingEmptyDesktopReplacesAnExistingWindowSelection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let bounds = CGRect(x: screen.frame.minX + 30, y: screen.frame.midY + 30, width: 160, height: 120)
        let candidate = WindowCandidate(id: 42, ownerProcessID: 100, bounds: bounds)
        let point = screen.frame.center
        let completionBox = CompletionBox()
        let window = try makeOverlayWindowForTesting(
            initialWindowCandidate: candidate,
            onComplete: { completionBox.completion = $0 }
        )

        window.mouseDownForTesting(atGlobalPoint: point)
        window.mouseUpForTesting(atGlobalPoint: point)
        XCTAssertEqual(window.selectedGlobalRect, bounds)
        window.mouseDownForTesting(atGlobalPoint: point, clickCount: 2)
        window.mouseUpForTesting(atGlobalPoint: point)
        XCTAssertEqual(window.selectedGlobalRect, screen.frame)
        XCTAssertNil(completionBox.completion)

        window.confirmSelection()
        guard case .singleScreen(let frame) = completionBox.completion else {
            return XCTFail("Return should capture the clicked display")
        }
        XCTAssertEqual(frame, screen.frame)
    }

    @MainActor
    func testClickingEmptyDesktopDoesNotReplaceAnExistingSelectionOnAnotherDisplay() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let start = CGPoint(x: screen.frame.minX + 50, y: screen.frame.minY + 50)
        let end = CGPoint(x: start.x + 180, y: start.y + 100)
        var activations = 0
        let window = try makeOverlayWindowForTesting(
            selectionKindOnAnotherDisplay: { .region },
            onInteraction: { activations += 1 }
        )

        window.mouseDownForTesting(atGlobalPoint: start)
        window.mouseUpForTesting(atGlobalPoint: start)
        window.mouseDownForTesting(atGlobalPoint: start, clickCount: 2)
        window.mouseUpForTesting(atGlobalPoint: start)
        XCTAssertNil(window.selectedGlobalRect)
        XCTAssertEqual(activations, 0)

        window.mouseDownForTesting(atGlobalPoint: start)
        window.mouseDraggedForTesting(toGlobalPoint: end)
        window.mouseUpForTesting(atGlobalPoint: end)
        XCTAssertEqual(window.selectedGlobalRect, CGRect(x: start.x, y: start.y, width: 180, height: 100))
        XCTAssertEqual(activations, 1)
    }

    @MainActor
    func testDoubleClickingEmptyDesktopCanReplaceAWindowSelectedOnAnotherDisplay() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let point = screen.frame.center
        var activations = 0
        let window = try makeOverlayWindowForTesting(
            selectionKindOnAnotherDisplay: { .window(id: 42) },
            onInteraction: { activations += 1 }
        )

        window.mouseDownForTesting(atGlobalPoint: point)
        window.mouseUpForTesting(atGlobalPoint: point)
        XCTAssertNil(window.selectedGlobalRect)
        window.mouseDownForTesting(atGlobalPoint: point, clickCount: 2)
        window.mouseUpForTesting(atGlobalPoint: point)
        XCTAssertEqual(window.selectedGlobalRect, screen.frame)
        XCTAssertEqual(activations, 1)
    }

    @MainActor
    func testDirectFullScreenCompletesWithoutPresentingASelection() {
        let controller = SelectionOverlayController(
            persistRememberedSelection: { XCTAssertNil($0) },
            resetCursor: {}
        )
        var completion: SelectionOverlayCompletion?
        controller.startSelection(initialMode: .fullScreen) { completion = $0 }

        guard case .fullScreen = completion else {
            return XCTFail("The full-screen action should complete immediately")
        }
        XCTAssertFalse(controller.isSelecting)
    }

    @MainActor
    func testConfirmingDirectCaptureModesRunsTheirSelectedAction() throws {
        let completionBox = CompletionBox()
        let rect = CGRect(x: 40, y: 40, width: 200, height: 100)
        for mode in [SelectionOverlayInitialMode.delayedScreenshot, .scrollingScreenshot, .recognizeText] {
            completionBox.completion = nil
            let window = try makeOverlayWindowForTesting(
                initialGlobalRect: rect,
                initialMode: mode,
                delayCountdownNanoseconds: 0,
                onComplete: { completionBox.completion = $0 }
            )
            window.confirmSelection()
            switch (mode, completionBox.completion) {
            case (.delayedScreenshot, .capture(let selection)),
                 (.scrollingScreenshot, .scrollingScreenshot(let selection)),
                 (.recognizeText, .recognizeText(let selection)):
                XCTAssertEqual(selection.rect, rect)
            default:
                XCTFail("Unexpected completion for \(mode)")
            }
        }
    }

    func testCaptureCompletionExposesSelection() {
        let selection = SelectionCapture(
            rect: CGRect(x: 10, y: 20, width: 120, height: 80),
            kind: .region
        )

        let completion = SelectionOverlayCompletion.capture(selection)

        XCTAssertEqual(completion.selection?.rect, selection.rect)
        XCTAssertEqual(completion.selection?.kind, selection.kind)
    }

    func testRecognizeTextCompletionExposesSelection() {
        let selection = SelectionCapture(
            rect: CGRect(x: 10, y: 20, width: 120, height: 80),
            kind: .region
        )

        let completion = SelectionOverlayCompletion.recognizeText(selection)

        XCTAssertEqual(completion.selection?.rect, selection.rect)
        XCTAssertEqual(completion.selection?.kind, selection.kind)
    }

    func testScrollingScreenshotCompletionExposesSelection() {
        let selection = SelectionCapture(
            rect: CGRect(x: 10, y: 20, width: 120, height: 80),
            kind: .region
        )

        let completion = SelectionOverlayCompletion.scrollingScreenshot(selection)

        XCTAssertEqual(completion.selection?.rect, selection.rect)
        XCTAssertEqual(completion.selection?.kind, selection.kind)
    }

    func testFullScreenCompletionDoesNotRequireSelection() {
        let completion = SelectionOverlayCompletion.fullScreen

        XCTAssertNil(completion.selection)
    }

    func testStartRecordingCompletionExposesSelectionAndOptions() {
        let selection = SelectionCapture(
            rect: CGRect(x: 1, y: 2, width: 300, height: 200),
            kind: .region
        )
        let options = RecordingOptions(
            format: .gif,
            showsCursor: false,
            showsKeyboardHints: true,
            audioSource: .none
        )

        let completion = SelectionOverlayCompletion.startRecording(selection, options)

        XCTAssertEqual(completion.selection?.rect, selection.rect)
        XCTAssertEqual(completion.recordingOptions, options)
    }

    @MainActor
    func testSelectionHUDExposesFullScreenAndDelayButtons() throws {
        let window = try makeOverlayWindowForTesting()

        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("全屏截图"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("延迟截图"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("滚动长截图"))
    }

    @MainActor
    func testSelectionHUDUsesReadableIcons() throws {
        let window = try makeOverlayWindowForTesting()

        XCTAssertEqual(
            window.hudButtonImageDescriptionsForTesting(),
            ["rectangle.dashed", "display", "timer", "arrow.up.and.down.square", "character.textbox", "record.circle"]
        )
    }

    @MainActor
    func testSelectionHUDUsesUntintedRegularGlassAndUpdatesIconsWhenAppearanceChanges() throws {
        let window = try makeOverlayWindowForTesting()
        let darkAppearance = try XCTUnwrap(NSAppearance(named: .darkAqua))
        let lightAppearance = try XCTUnwrap(NSAppearance(named: .aqua))

        if #available(macOS 26.0, *) {
            XCTAssertTrue(window.hudUsesUntintedRegularGlassForTesting())
        }

        window.setAppearanceForTesting(darkAppearance)
        let darkIcons = window.hudButtonTintColorsForTesting()
        XCTAssertEqual(darkIcons.count, 6)
        XCTAssertTrue(darkIcons.values.allSatisfy { (0.84...0.96).contains($0.relativeLuminanceForTesting) })

        window.setAppearanceForTesting(lightAppearance)
        let lightIcons = window.hudButtonTintColorsForTesting()
        XCTAssertEqual(lightIcons.count, 6)
        XCTAssertTrue(lightIcons.values.allSatisfy { (0.16...0.28).contains($0.relativeLuminanceForTesting) })

        window.setAppearanceForTesting(darkAppearance)
        XCTAssertEqual(window.hudButtonTintColorsForTesting(), darkIcons)
    }

    @MainActor
    func testSelectionHUDHoverBackgroundsAreCompact() throws {
        let window = try makeOverlayWindowForTesting()
        let metrics = window.hudButtonLayoutMetricsForTesting()

        XCTAssertEqual(metrics.buttonWidth, 36)
        XCTAssertEqual(metrics.hoverDiameter, metrics.buttonWidth)
        XCTAssertEqual(metrics.screenshotModeWidth, 230)
        XCTAssertTrue(window.hudButtonVisibleTitlesForTesting().isEmpty)
    }

    @MainActor
    func testToolbarCaptionsFitBelowIconsInBothLanguages() throws {
        _ = NSApplication.shared
        for language in [AppLanguage.zhHans, .en] {
            let toolbar = CaptureToolbarSample.make(
                configuration: .init(showsLabels: true),
                strings: AppStrings(language: language)
            )
            toolbar.setFrameSize(toolbar.fittingSize)
            toolbar.layoutSubtreeIfNeeded()
            let buttons = toolbar.arrangedSubviews.compactMap { $0 as? NSButton }
            XCTAssertEqual(buttons.count, CaptureToolbarAction.allCases.count)
            XCTAssertEqual(buttons.map { $0.frame.midX }, [20, 60, 100, 140, 180, 228])
            for button in buttons {
                XCTAssertEqual(button.frame.size, CGSize(width: 40, height: 44))
                let caption = try XCTUnwrap(button.subviews.compactMap { $0 as? NSTextField }.first)
                let icon = try XCTUnwrap(button.subviews.compactMap { $0 as? NSImageView }.first)
                XCTAssertTrue(button.bounds.contains(caption.frame), caption.stringValue)
                XCTAssertTrue(button.bounds.contains(icon.frame), caption.stringValue)
                XCTAssertGreaterThanOrEqual(caption.frame.width, caption.intrinsicContentSize.width, caption.stringValue)
                XCTAssertLessThanOrEqual(icon.frame.maxY, caption.frame.minY, caption.stringValue)
                XCTAssertGreaterThan(icon.frame.height, caption.frame.height)
            }
        }
    }

    @MainActor
    func testSingleLabeledButtonFitsCapsuleAndRecordingSetupKeepsHeight() throws {
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(x: 40, y: 40, width: 200, height: 100),
            toolbar: .init(hidden: [.region, .fullScreen, .delayed, .scrolling, .text], showsLabels: true)
        )
        XCTAssertEqual(window.hudButtonLayoutMetricsForTesting().screenshotModeWidth, 44)
        XCTAssertEqual(window.recordingHUDFrameForTesting().height, 44)
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "录屏"))
        XCTAssertEqual(window.recordingHUDModeForTesting(), "setup")
        XCTAssertEqual(window.recordingHUDFrameForTesting().height, 44)
        XCTAssertEqual(window.hudButtonVisibleTitlesForTesting().suffix(2), ["鼠标", "按键"])
    }

    @MainActor
    func testCustomToolbarUsesVisibleOrderAndDispatchesLabeledButtons() throws {
        let completion = CompletionBox()
        let rect = CGRect(x: 40, y: 40, width: 200, height: 100)
        let toolbar = CaptureToolbarConfiguration(
            order: [.recording, .text, .region],
            hidden: [.delayed, .fullScreen, .scrolling],
            showsLabels: true
        )
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: rect,
            toolbar: toolbar,
            onComplete: { completion.completion = $0 }
        )
        XCTAssertEqual(window.hudButtonVisibleTitlesForTesting(), ["录屏", "识别", "区域"])
        XCTAssertEqual(window.recordingHUDFrameForTesting().height, 44)
        XCTAssertEqual(window.hudButtonLayoutMetricsForTesting().screenshotModeWidth, 3 * 40 + 2 * 2)
        XCTAssertFalse(window.performHUDActionForTesting(accessibilityLabel: "全屏截图"))
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "识别文字"))
        guard case let .recognizeText(selection) = completion.completion else {
            return XCTFail("Expected text recognition")
        }
        XCTAssertEqual(selection.rect, rect)
    }

    @MainActor
    func testHiddenToolbarActionStillWorksInDirectCaptureMode() throws {
        let completion = CompletionBox()
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(x: 40, y: 40, width: 200, height: 100),
            initialMode: .scrollingScreenshot,
            toolbar: .init(hidden: [.scrolling]),
            onComplete: { completion.completion = $0 }
        )
        window.confirmSelection()
        guard case .scrollingScreenshot = completion.completion else {
            return XCTFail("Expected direct scrolling capture")
        }
    }

    @MainActor
    func testScreenshotHUDStaysAboveANarrowSelectionAtTheBottomEdge() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let selection = CGRect(x: screen.frame.minX + 18, y: screen.frame.minY + 18, width: 120, height: 75)
        let window = try makeOverlayWindowForTesting(initialGlobalRect: selection)

        let hudFrame = window.recordingHUDFrameForTesting()
        XCTAssertEqual(hudFrame.height, 42)
        XCTAssertGreaterThan(hudFrame.minY, 93)
        XCTAssertGreaterThanOrEqual(hudFrame.minX, 12)
        XCTAssertLessThanOrEqual(hudFrame.maxX, screen.frame.width - 12)
    }

    @MainActor
    func testRecordingButtonSwitchesHUDIntoRecordingSetupMode() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(
                x: screen.frame.minX + 20,
                y: screen.frame.minY + 20,
                width: 240,
                height: 160
            )
        )

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "录屏"))

        XCTAssertEqual(window.recordingHUDModeForTesting(), "setup")
        XCTAssertEqual(window.recordingHUDFrameForTesting().height, 44)
        XCTAssertEqual(window.hudButtonVisibleTitlesForTesting(), ["开始录制", "MP4"])
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("开始录制"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("MP4"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("显示鼠标提示"))
        XCTAssertFalse(window.hudButtonAccessibilityLabelsForTesting().contains("显示鼠标指针"))
        XCTAssertFalse(window.hudButtonAccessibilityLabelsForTesting().contains("显示点击提示"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("显示键盘提示"))
    }

    @MainActor
    func testEnglishRecordingSetupUsesLocalizedTitlesAndPreservesLabelsAfterFormatChange() throws {
        let previous = SettingsStore.recordingOptions()
        defer { SettingsStore.setRecordingOptions(previous) }
        SettingsStore.setRecordingOptions(.defaults)
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(x: 40, y: 40, width: 500, height: 300),
            initialMode: .recordingSetup,
            toolbar: .init(showsLabels: true),
            strings: AppStrings(language: .en),
            hasKeyboardHintsPermission: { false }
        )
        func checkFormatButton(_ title: String) throws {
            let button = try XCTUnwrap(window.recordingFormatButtonForTesting)
            let value = try XCTUnwrap(button.formatView)
            XCTAssertEqual(value.stringValue, title)
            XCTAssertEqual(button.captionView?.stringValue, "Format")
            XCTAssertNil(button.onHoverChange)
            XCTAssertNil(button.menu)
            XCTAssertNil(button.image)
            XCTAssertEqual(button.imagePosition, .noImage)
            XCTAssertEqual(value.alignment, .center)
            XCTAssertEqual(button.hoverFrameForTesting.width, button.bounds.width)
            XCTAssertEqual(button.hoverFrameForTesting.midX, button.bounds.midX)
            XCTAssertGreaterThan(button.bounds.width, value.intrinsicContentSize.width)
        }
        try checkFormatButton("MP4")
        XCTAssertEqual(window.hudButtonVisibleTitlesForTesting(), ["Start Recording", "MP4", "Mouse", "Keys"])
        XCTAssertTrue(window.startRecordingButtonIsPrimaryForTesting())
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "MP4"))
        XCTAssertEqual(SettingsStore.recordingOptions().format, .gif)
        try checkFormatButton("GIF")
        XCTAssertEqual(window.hudButtonVisibleTitlesForTesting(), ["Start Recording", "GIF", "Mouse", "Keys"])
        XCTAssertEqual(window.hudButtonSlashStatesForTesting()["Show Keyboard Hints"], true)
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "Show Mouse Hints"))
        XCTAssertEqual(window.hudButtonSlashStatesForTesting()["Show Mouse Hints"], true)
    }

    @MainActor
    func testRecordingKeyboardHintButtonKeepsVisibleIconWhenDisabled() throws {
        SettingsStore.setRecordingOptions(.defaults)
        defer {
            SettingsStore.setRecordingOptions(.defaults)
        }

        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(
                x: screen.frame.minX + 20,
                y: screen.frame.minY + 20,
                width: 240,
                height: 160
            )
        )

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "录屏"))
        XCTAssertTrue(window.hudButtonImageDescriptionsForTesting().contains("keyboard.badge.eye"))
        XCTAssertEqual(window.hudButtonSlashStatesForTesting()["显示键盘提示"], false)
        XCTAssertEqual(window.hudButtonIconPointSizesForTesting()["显示键盘提示"], 14.5)
        XCTAssertEqual(window.hudButtonIconPointSizesForTesting()["显示鼠标提示"], 17)

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "显示键盘提示"))

        XCTAssertTrue(window.hudButtonImageDescriptionsForTesting().contains("keyboard.badge.eye"))
        XCTAssertEqual(window.hudButtonSlashStatesForTesting()["显示键盘提示"], true)
    }

    @MainActor
    func testRecordingSetupHUDStaysBelowSelectionWithPrimaryStartAction() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let selectionRect = CGRect(
            x: screen.frame.minX + 80,
            y: screen.frame.minY + 120,
            width: 420,
            height: 260
        )
        let window = try makeOverlayWindowForTesting(initialGlobalRect: selectionRect)

        let screenshotHUD = window.recordingHUDFrameForTesting()
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "录屏"))

        let hudFrame = window.recordingHUDFrameForTesting()
        XCTAssertEqual(hudFrame.midX, selectionRect.midX - screen.frame.minX, accuracy: 1)
        XCTAssertEqual(hudFrame.maxY, selectionRect.minY - screen.frame.minY - 10, accuracy: 1)
        XCTAssertEqual(hudFrame.maxY, screenshotHUD.maxY)
        XCTAssertTrue(window.startRecordingButtonIsPrimaryForTesting())
    }

    @MainActor
    func testRecordingSetupUsesScreenshotPlacementAtScreenEdges() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let bottom = CGRect(x: screen.frame.midX - 240, y: screen.frame.minY + 20, width: 480, height: 180)
        let window = try makeOverlayWindowForTesting(initialGlobalRect: bottom, initialMode: .recordingSetup)
        XCTAssertEqual(window.recordingHUDFrameForTesting().minY, bottom.maxY - screen.frame.minY + 10)
        let full = try makeOverlayWindowForTesting(initialGlobalRect: screen.frame, initialMode: .recordingSetup)
        XCTAssertEqual(full.recordingHUDFrameForTesting().minY, 18)
    }

    @MainActor
    func testRecordingSetupRendersWhiteTitleOnTheRedStartButton() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let selection = CGRect(x: screen.frame.midX - 210, y: screen.frame.midY - 120, width: 420, height: 240)
        let existingWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        let overlay = try makeOverlayWindowForTesting(initialGlobalRect: selection, initialMode: .recordingSetup)
        defer { overlay.close() }
        overlay.orderFrontRegardless()
        overlay.makeKey()

        let window = try XCTUnwrap(NSApp.windows.first { !existingWindows.contains(ObjectIdentifier($0)) && $0.isVisible })
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        // Backdrop compositing happens outside the AppKit view cache.
        let bitmap = try XCTUnwrap(overlay.startRecordingButtonSnapshotForTesting())
        var whitePixels = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   color.alphaComponent > 0.9, color.redComponent > 0.85,
                   color.greenComponent > 0.85, color.blueComponent > 0.85 {
                    whitePixels += 1
                }
            }
        }

        XCTAssertGreaterThan(whitePixels, 16, "The red Start Recording button should contain its white title")
    }

    @MainActor
    func testStartRecordingButtonInvokesRecordingCallbackWithoutCompletingOverlay() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        var startedSelection: SelectionCapture?
        var startedOptions: RecordingOptions?
        var completion: SelectionOverlayCompletion?
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(
                x: screen.frame.minX + 20,
                y: screen.frame.minY + 20,
                width: 240,
                height: 160
            ),
            onComplete: { completion = $0 },
            onStartRecording: { selection, options in
                startedSelection = selection
                startedOptions = options
            }
        )

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "录屏"))
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "开始录制"))

        XCTAssertEqual(startedSelection?.rect, window.activeSelectionForTesting()?.rect)
        XCTAssertEqual(startedOptions, RecordingOptions.defaults)
        XCTAssertNil(completion)
    }

    @MainActor
    func testRecordingSetupMouseHintButtonTogglesCursorAndClickHighlightOptionsTogether() throws {
        SettingsStore.setRecordingOptions(.defaults)
        defer {
            SettingsStore.setRecordingOptions(.defaults)
        }

        let screen = try XCTUnwrap(NSScreen.screens.first)
        var startedOptions: RecordingOptions?
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(
                x: screen.frame.minX + 20,
                y: screen.frame.minY + 20,
                width: 240,
                height: 160
            ),
            onStartRecording: { _, options in
                startedOptions = options
            }
        )

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "录屏"))
        XCTAssertFalse(window.performHUDActionForTesting(accessibilityLabel: "显示鼠标指针"))
        XCTAssertFalse(window.performHUDActionForTesting(accessibilityLabel: "显示点击提示"))
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "显示鼠标提示"))
        XCTAssertEqual(window.hudButtonSlashStatesForTesting()["显示鼠标提示"], true)
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "开始录制"))

        XCTAssertEqual(startedOptions?.showsCursor, false)
        XCTAssertEqual(startedOptions?.showsMouseClickHighlights, false)
    }

    @MainActor
    func testRecordingFormatToggleShowsSelectedFormatAsVisibleText() throws {
        SettingsStore.setRecordingOptions(.defaults)
        defer {
            SettingsStore.setRecordingOptions(.defaults)
        }

        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(
                x: screen.frame.minX + 20,
                y: screen.frame.minY + 20,
                width: 240,
                height: 160
            )
        )

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "录屏"))
        XCTAssertTrue(window.hudButtonVisibleTitlesForTesting().contains("MP4"))
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "MP4"))
        XCTAssertEqual(SettingsStore.recordingOptions().format, .gif)

        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("GIF"))
        XCTAssertTrue(window.hudButtonVisibleTitlesForTesting().contains("GIF"))
        let button = try XCTUnwrap(window.recordingFormatButtonForTesting)
        XCTAssertNil(button.captionView)
        XCTAssertEqual(button.accessibilityHelp(), "切换为 MP4")
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "GIF"))
        XCTAssertEqual(button.formatView?.stringValue, "MP4")
        XCTAssertEqual(SettingsStore.recordingOptions().format, .mp4)
    }

    @MainActor
    func testActiveRecordingHandlersAreInvokedFromHUD() throws {
        let window = try makeOverlayWindowForTesting()
        var didStop = false

        window.setActiveRecordingHandlers(
            pause: {},
            resume: {},
            stop: { didStop = true }
        )
        window.enterActiveRecordingModeForTesting(elapsed: 3, isPaused: false)

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "停止录制"))
        XCTAssertTrue(didStop)
    }

    @MainActor
    func testActiveRecordingHUDAllowsDesktopInteractionOutsideHUD() throws {
        let window = try makeOverlayWindowForTesting()

        window.enterActiveRecordingModeForTesting(elapsed: 3, isPaused: false)

        let hudFrame = window.recordingHUDFrameForTesting()
        XCTAssertTrue(window.hitTestIsPassthroughForTesting(localPoint: CGPoint(x: 4, y: 4)))
        XCTAssertFalse(window.hitTestIsPassthroughForTesting(localPoint: hudFrame.center))
    }

    @MainActor
    func testRecordingHUDShowsElapsedTimeAndRecoveryActionsWhileActive() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(
                x: screen.frame.minX + 20,
                y: screen.frame.minY + 20,
                width: 240,
                height: 160
            )
        )

        window.enterActiveRecordingModeForTesting(elapsed: 24, isPaused: false)

        XCTAssertEqual(window.recordingHUDModeForTesting(), "active")
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("停止录制"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("重新开始"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("删除录制"))
        XCTAssertFalse(window.hudButtonAccessibilityLabelsForTesting().contains("暂停"))
        XCTAssertFalse(window.hudButtonAccessibilityLabelsForTesting().contains("继续"))
        XCTAssertEqual(window.recordingElapsedTextForTesting(), "00:24")
        XCTAssertLessThanOrEqual(window.recordingHUDFrameForTesting().width, 174)
    }

    @MainActor
    func testPausedRecordingHUDKeepsRecoveryActions() throws {
        let window = try makeOverlayWindowForTesting()

        window.enterActiveRecordingModeForTesting(elapsed: 24, isPaused: true)

        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("停止录制"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("重新开始"))
        XCTAssertTrue(window.hudButtonAccessibilityLabelsForTesting().contains("删除录制"))
        XCTAssertFalse(window.hudButtonAccessibilityLabelsForTesting().contains("继续"))
    }

    @MainActor
    func testHUDTooltipTextHasSymmetricHorizontalPadding() throws {
        let window = try makeOverlayWindowForTesting()
        let tooltipLayout = window.tooltipLayoutForTesting(text: "全屏截图")

        let leftPadding = tooltipLayout.textFrame.minX
        let rightPadding = tooltipLayout.size.width - tooltipLayout.textFrame.maxX

        XCTAssertEqual(leftPadding, rightPadding, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(leftPadding, 9)
    }

    @MainActor
    func testHUDTooltipUsesContrastingTextForThemeBackground() throws {
        let window = try makeOverlayWindowForTesting()

        window.setTooltipThemeForTesting("lightContent")
        let darkTooltip = window.tooltipColorsForTesting()
        XCTAssertLessThan(darkTooltip.background.relativeLuminanceForTesting, 0.2)
        XCTAssertGreaterThan(darkTooltip.foreground.relativeLuminanceForTesting, 0.8)

        window.setTooltipThemeForTesting("darkContent")
        let lightTooltip = window.tooltipColorsForTesting()
        XCTAssertGreaterThan(lightTooltip.background.relativeLuminanceForTesting, 0.8)
        XCTAssertLessThan(lightTooltip.foreground.relativeLuminanceForTesting, 0.2)
    }

    @MainActor
    func testFullScreenHUDButtonCompletesWithoutSelection() throws {
        let completionBox = CompletionBox()
        let window = try makeOverlayWindowForTesting(initialGlobalRect: nil) { completion in
            completionBox.completion = completion
        }

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "全屏截图"))

        guard case .fullScreen = completionBox.completion else {
            return XCTFail("Expected full-screen completion")
        }
    }

    @MainActor
    func testScrollingHoverSelectsOnlyTheDetectedPaneAndManualDragWins() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let candidate = WindowCandidate(id: 55, ownerProcessID: 42, bounds: screen.frame)
        let feed = CGRect(x: screen.frame.minX + 60, y: screen.frame.minY + 80, width: 200, height: 320)
        let point = CGPoint(x: feed.midX, y: feed.midY)
        let chat = feed.offsetBy(dx: 230, dy: 0)
        XCTAssertNil(ScrollingPaneDetector.clippedPane(chat, at: point, window: screen.frame))
        for drag in [false, true] {
            let box = CompletionBox()
            let overlay = try makeOverlayWindowForTesting(
                initialMode: .scrollingScreenshot,
                onComplete: { box.completion = $0 },
                onWindowSelectionRequested: { _, _ in candidate }
            )
            overlay.setPaneDetectorForTesting { point, _ in feed.contains(point) ? feed : chat }
            overlay.moveMouseForTesting(toGlobalPoint: CGPoint(x: chat.midX, y: chat.midY))
            overlay.moveMouseForTesting(toGlobalPoint: point)
            for _ in 0..<50 where overlay.activeSelectionForTesting()?.rect != feed {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(overlay.activeSelectionForTesting(), SelectionCapture(rect: feed, kind: .region))
            overlay.mouseDownForTesting(atGlobalPoint: point)
            let end = drag ? CGPoint(x: point.x + 85, y: point.y + 110) : point
            if drag { overlay.mouseDraggedForTesting(toGlobalPoint: end) }
            overlay.mouseUpForTesting(atGlobalPoint: end)
            guard case let .scrollingScreenshot(selection) = box.completion else {
                return XCTFail("Expected scrolling selection")
            }
            XCTAssertEqual(selection.kind, .region)
            XCTAssertEqual(selection.rect, drag ? CGRect(origin: point, size: CGSize(width: 85, height: 110)) : feed)
        }
    }

    @MainActor
    func testShortScrollingSelectionStaysEditableAndDoesNotBlockOrdinaryScreenshots() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let origin = CGPoint(x: screen.frame.minX + 80, y: screen.frame.minY + 80)
        let rect = CGRect(origin: origin, size: CGSize(width: 320, height: 79))
        let box = CompletionBox()
        let window = try makeOverlayWindowForTesting(initialGlobalRect: rect) { box.completion = $0 }
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "滚动长截图"))
        XCTAssertNil(box.completion)
        XCTAssertEqual(window.activeSelection?.rect, rect)
        window.confirmSelection()
        guard case .capture = box.completion else { return XCTFail("Expected ordinary capture") }
    }

    @MainActor
    func testDirectScrollingCaptureRequiresAtLeast80Points() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let start = CGPoint(x: screen.frame.minX + 80, y: screen.frame.minY + 80)
        for height in [79, 80] {
            let box = CompletionBox()
            let window = try makeOverlayWindowForTesting(initialMode: .scrollingScreenshot, onComplete: {
                box.completion = $0
            })
            let end = CGPoint(x: start.x + 240, y: start.y + CGFloat(height))
            window.mouseDownForTesting(atGlobalPoint: start)
            window.mouseDraggedForTesting(toGlobalPoint: end)
            window.mouseUpForTesting(atGlobalPoint: end)
            if height == 79 {
                XCTAssertNil(box.completion)
                XCTAssertEqual(window.activeSelection?.rect.height, 79)
            } else {
                guard case .scrollingScreenshot = box.completion else { return XCTFail("Expected scrolling capture") }
            }
        }
    }

    @MainActor
    func testScrollingMenuCommitsNewRegionOnMouseUp() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let start = CGPoint(x: screen.frame.minX + 80, y: screen.frame.minY + 80)
        let end = CGPoint(x: start.x + 240, y: start.y + 160)
        let box = CompletionBox()
        let window = try makeOverlayWindowForTesting(initialMode: .scrollingScreenshot, onComplete: {
            box.completion = $0
        })
        window.mouseDownForTesting(atGlobalPoint: start)
        window.mouseDraggedForTesting(toGlobalPoint: end)
        XCTAssertNil(box.completion)
        window.mouseUpForTesting(atGlobalPoint: end)
        guard case let .scrollingScreenshot(selection) = box.completion else {
            return XCTFail("Expected capture at release")
        }
        XCTAssertEqual(selection.rect, CGRect(origin: start, size: CGSize(width: 240, height: 160)))
    }

    @MainActor
    func testScrollingScreenshotButtonCompletesWithActiveSelection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let selectionRect = CGRect(
            x: screen.frame.minX + 24,
            y: screen.frame.minY + 32,
            width: 120,
            height: 90
        )
        let completionBox = CompletionBox()
        let window = try makeOverlayWindowForTesting(initialGlobalRect: selectionRect) { completion in
            completionBox.completion = completion
        }

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "滚动长截图"))

        guard case let .scrollingScreenshot(selection) = completionBox.completion else {
            return XCTFail("Expected scrolling screenshot completion")
        }
        XCTAssertEqual(selection.rect, selectionRect)
        XCTAssertEqual(selection.kind, .region)
    }

    @MainActor
    func testDelayCaptureCompletesWithInitialSelectionAfterCountdown() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let selectionRect = CGRect(
            x: screen.frame.minX + 24,
            y: screen.frame.minY + 32,
            width: 120,
            height: 90
        )
        let completionBox = CompletionBox()
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: selectionRect,
            delayCountdownNanoseconds: 0
        ) { completion in
            completionBox.completion = completion
        }

        XCTAssertEqual(window.activeSelectionForTesting()?.rect, selectionRect)
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "延迟截图"))
        XCTAssertFalse(window.isDelayCountdownActiveForTesting())

        guard case let .capture(selection) = completionBox.completion else {
            return XCTFail("Expected delayed capture completion")
        }
        XCTAssertEqual(selection.rect, selectionRect)
        XCTAssertEqual(selection.kind, .region)
    }

    @MainActor
    func testDelayCountdownAppearsBottomCenterAndProminentDuringPassiveCountdown() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let selectionRect = CGRect(
            x: screen.frame.maxX - 320,
            y: screen.frame.maxY - 300,
            width: 240,
            height: 180
        )
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: selectionRect,
            delayCountdownNanoseconds: 1_000_000_000
        )

        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "延迟截图"))

        let countdownFrame = try XCTUnwrap(window.countdownFrameForTesting())
        XCTAssertTrue(window.isHUDHiddenForTesting())
        let localScreenBounds = CGRect(origin: .zero, size: screen.frame.size)
        let desiredCountdownCenterY = localScreenBounds.minY + localScreenBounds.height * 0.04
        let expectedCountdownCenterY = min(
            max(desiredCountdownCenterY, localScreenBounds.minY + 8 + countdownFrame.height / 2),
            localScreenBounds.maxY - 8 - countdownFrame.height / 2
        )
        XCTAssertEqual(countdownFrame.midX, localScreenBounds.midX, accuracy: 1)
        XCTAssertEqual(countdownFrame.midY, expectedCountdownCenterY, accuracy: 1)
        XCTAssertLessThan(countdownFrame.midY, localScreenBounds.midY)
        XCTAssertGreaterThanOrEqual(countdownFrame.width, 72)
        XCTAssertGreaterThanOrEqual(countdownFrame.height, 58)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(window.countdownFontSizeForTesting()), 34)
        XCTAssertEqual(window.ignoresMouseEventsForTesting(), true)

        let colors = try XCTUnwrap(window.countdownColorsForTesting())
        XCTAssertGreaterThan(colors.background.relativeRedForTesting, 0.55)
        XCTAssertLessThan(colors.background.relativeRedForTesting, 0.75)
        XCTAssertLessThan(colors.background.relativeGreenForTesting, 0.12)
        XCTAssertLessThan(colors.background.relativeBlueForTesting, 0.12)
        XCTAssertLessThanOrEqual(colors.background.relativeAlphaForTesting, 0.62)
        XCTAssertEqual(window.countdownBorderAlphaForTesting(), 0, accuracy: 0.01)

        let textFrame = try XCTUnwrap(window.countdownTextFrameForTesting())
        XCTAssertEqual(textFrame.midX, countdownFrame.width / 2, accuracy: 0.5)
        XCTAssertEqual(textFrame.midY, countdownFrame.height / 2, accuracy: 0.5)
    }

    @MainActor
    func testRecordingSetupWithoutSelectionHidesZeroSizeHUD() throws {
        let window = try makeOverlayWindowForTesting(initialMode: .recordingSetup)

        XCTAssertFalse(window.hasSelection)
        XCTAssertTrue(window.placeholderIsVisibleForTesting())
        XCTAssertTrue(window.sizeHUDIsHiddenForTesting())
        XCTAssertEqual(window.sizeHUDTextForTesting(), nil)
    }

    @MainActor
    func testOverlayStartsWithoutRestoredSelectionAndAutoSelectsHoveredWindow() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let candidate = WindowCandidate(
            id: 42,
            ownerProcessID: 100,
            bounds: CGRect(
                x: screen.frame.minX + 60,
                y: screen.frame.minY + 80,
                width: 320,
                height: 180
            )
        )
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: nil,
            onWindowSelectionRequested: { point, _ in
                candidate.bounds.contains(point) ? candidate : nil
            }
        )

        XCTAssertFalse(window.hasSelection)
        XCTAssertTrue(window.placeholderIsVisibleForTesting())

        window.moveMouseForTesting(toGlobalPoint: candidate.bounds.center)

        XCTAssertEqual(window.activeSelectionForTesting()?.rect, candidate.bounds)
        XCTAssertEqual(window.activeSelectionForTesting()?.kind, .window(id: 42))
        XCTAssertFalse(window.placeholderIsVisibleForTesting())
    }

    @MainActor
    func testInitialRememberedWindowSkipsHoverWindowPreselection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let candidate = WindowCandidate(
            id: 42,
            ownerProcessID: 100,
            bounds: CGRect(
                x: screen.frame.minX + 60,
                y: screen.frame.minY + 80,
                width: 320,
                height: 180
            )
        )
        var windowLookupCount = 0
        let window = try makeOverlayWindowForTesting(
            initialWindowCandidate: candidate,
            onWindowSelectionRequested: { _, _ in
                windowLookupCount += 1
                return nil
            }
        )

        XCTAssertEqual(window.activeSelectionForTesting()?.kind, .window(id: candidate.id))
        window.moveMouseForTesting(toGlobalPoint: CGPoint(x: screen.frame.maxX - 12, y: screen.frame.maxY - 12))
        XCTAssertEqual(windowLookupCount, 0)
    }

    @MainActor
    func testInitialRememberedRegionSkipsHoverWindowPreselection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let selectionRect = CGRect(
            x: screen.frame.minX + 60,
            y: screen.frame.minY + 80,
            width: 320,
            height: 180
        )
        var windowLookupCount = 0
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: selectionRect,
            onWindowSelectionRequested: { _, _ in
                windowLookupCount += 1
                return nil
            }
        )

        XCTAssertEqual(window.activeSelectionForTesting()?.kind, .region)
        XCTAssertEqual(window.activeSelectionForTesting()?.rect, selectionRect)
        window.moveMouseForTesting(toGlobalPoint: CGPoint(x: screen.frame.maxX - 12, y: screen.frame.maxY - 12))
        XCTAssertEqual(windowLookupCount, 0)
    }

    func testRememberedSelectionExpiresAfterTenMinutes() {
        let recordedAt = Date(timeIntervalSinceReferenceDate: 1_000)
        let memory = RememberedSelection(
            windowID: 42,
            bounds: CGRect(x: 20, y: 30, width: 320, height: 180),
            recordedAt: recordedAt
        )

        XCTAssertTrue(memory.isValid(at: recordedAt.addingTimeInterval(599)))
        XCTAssertFalse(memory.isValid(at: recordedAt.addingTimeInterval(600)))
    }

    func testRememberedSelectionKeepsRegionBoundsWithoutWindowID() {
        let recordedAt = Date(timeIntervalSinceReferenceDate: 1_000)
        let selection = SelectionCapture(
            rect: CGRect(x: 20, y: 30, width: 320, height: 180),
            kind: .region
        )

        let memory = RememberedSelection(selection: selection, recordedAt: recordedAt)

        XCTAssertNil(memory.windowID)
        XCTAssertEqual(memory.bounds, selection.rect)
        XCTAssertEqual(memory.recordedAt, recordedAt)
    }

    @MainActor
    func testAutoHoveredWindowSelectionClearsOverEmptySpace() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let candidate = WindowCandidate(
            id: 43,
            ownerProcessID: 100,
            bounds: CGRect(
                x: screen.frame.minX + 60,
                y: screen.frame.minY + 80,
                width: 320,
                height: 180
            )
        )
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: nil,
            onWindowSelectionRequested: { point, _ in
                candidate.bounds.contains(point) ? candidate : nil
            }
        )

        window.moveMouseForTesting(toGlobalPoint: candidate.bounds.center)
        window.moveMouseForTesting(toGlobalPoint: CGPoint(x: screen.frame.maxX - 12, y: screen.frame.maxY - 12))

        XCTAssertNil(window.activeSelectionForTesting())
        XCTAssertTrue(window.placeholderIsVisibleForTesting())
    }

    @MainActor
    func testClickingAutoHoveredWindowConfirmsWindowSelection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let candidate = WindowCandidate(
            id: 45,
            ownerProcessID: 100,
            bounds: CGRect(
                x: screen.frame.minX + 60,
                y: screen.frame.minY + 80,
                width: 320,
                height: 180
            )
        )
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: nil,
            onWindowSelectionRequested: { point, _ in
                candidate.bounds.contains(point) ? candidate : nil
            }
        )

        window.moveMouseForTesting(toGlobalPoint: candidate.bounds.center)
        window.mouseDownForTesting(atGlobalPoint: candidate.bounds.center)
        window.mouseUpForTesting(atGlobalPoint: candidate.bounds.center)
        window.moveMouseForTesting(toGlobalPoint: CGPoint(x: screen.frame.maxX - 12, y: screen.frame.maxY - 12))

        XCTAssertEqual(
            window.activeSelectionForTesting(),
            SelectionCapture(rect: candidate.bounds, kind: .window(id: candidate.id))
        )
    }

    @MainActor
    func testAutoHoveredWindowUsesCrosshairCursorUntilClicked() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let candidate = WindowCandidate(
            id: 46,
            ownerProcessID: 100,
            bounds: CGRect(
                x: screen.frame.minX + 60,
                y: screen.frame.minY + 80,
                width: 320,
                height: 180
            )
        )
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: nil,
            onWindowSelectionRequested: { point, _ in
                candidate.bounds.contains(point) ? candidate : nil
            }
        )

        window.moveMouseForTesting(toGlobalPoint: candidate.bounds.center)

        XCTAssertEqual(window.cursorNameForTesting(atGlobalPoint: candidate.bounds.center), "crosshair")

        window.mouseDownForTesting(atGlobalPoint: candidate.bounds.center)
        window.mouseUpForTesting(atGlobalPoint: candidate.bounds.center)

        XCTAssertEqual(window.cursorNameForTesting(atGlobalPoint: candidate.bounds.center), "openHand")
    }

    @MainActor
    func testManualDragInsideAutoHoveredWindowCreatesRegionSelection() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let candidate = WindowCandidate(
            id: 44,
            ownerProcessID: 100,
            bounds: CGRect(
                x: screen.frame.minX + 60,
                y: screen.frame.minY + 80,
                width: 320,
                height: 180
            )
        )
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: nil,
            onWindowSelectionRequested: { point, _ in
                candidate.bounds.contains(point) ? candidate : nil
            }
        )
        let dragStart = CGPoint(x: candidate.bounds.minX + 24, y: candidate.bounds.minY + 24)
        let dragEnd = CGPoint(x: candidate.bounds.minX + 180, y: candidate.bounds.minY + 120)

        window.moveMouseForTesting(toGlobalPoint: candidate.bounds.center)
        window.mouseDownForTesting(atGlobalPoint: dragStart)
        window.mouseDraggedForTesting(toGlobalPoint: dragEnd)
        window.mouseUpForTesting(atGlobalPoint: dragEnd)

        XCTAssertEqual(
            window.activeSelectionForTesting(),
            SelectionCapture(
                rect: SelectionGeometry.normalizedRect(from: dragStart, to: dragEnd),
                kind: .region
            )
        )

        window.moveMouseForTesting(toGlobalPoint: CGPoint(x: candidate.bounds.maxX - 8, y: candidate.bounds.maxY - 8))

        XCTAssertEqual(window.activeSelectionForTesting()?.kind, .region)
    }

    @MainActor
    func testCancelSelectionRestoresCursor() {
        _ = NSApplication.shared
        var didResetCursor = false
        let controller = SelectionOverlayController(resetCursor: {
            didResetCursor = true
        })

        controller.startSelection { _ in }
        controller.cancelSelection()

        XCTAssertTrue(didResetCursor)
    }

    @MainActor
    func testFirstDragOnInactiveDisplayReplacesRememberedSelection() throws {
        try verifyDisplayDrag(moving: false)
    }

    @MainActor
    func testMoveRegionToAnotherDisplayPreservesGrabOffset() throws {
        let indices = NSScreen.screens.indices
        guard indices.count > 1 else { throw XCTSkip("Requires two displays") }
        for a in indices {
            for b in indices where a != b {
                try verifyDisplayDrag(moving: true, from: a, to: b)
            }
        }
    }

    @MainActor
    func testMoveRegionAcrossDisplaysAndBackWithoutReleasing() throws {
        try verifyDisplayDrag(moving: true, via: 1, to: 0)
    }

    @MainActor
    func testMoveCrossesDisplayBoundaryOnMouseUp() throws {
        try verifyDisplayDrag(moving: true, crossesOnRelease: true)
    }

    @MainActor
    func testMoveThroughThreeDisplaysAndClampAtDestinationEdge() throws {
        guard NSScreen.screens.count >= 3 else { throw XCTSkip("Requires three displays") }
        try verifyDisplayDrag(moving: true, via: 1, to: 2, atEdge: true)
    }

    @MainActor
    private func verifyDisplayDrag(
        moving: Bool, from origin: Int = 0, via intermediate: Int? = nil, to endScreen: Int = 1,
        atEdge: Bool = false, crossesOnRelease: Bool = false
    ) throws {
        let app = NSApplication.shared
        let screens = NSScreen.screens
        guard screens.count >= 2 else { throw XCTSkip("Requires two displays") }
        let original = CGRect(x: screens[origin].frame.minX + 40, y: screens[origin].frame.minY + 40, width: 240, height: 160)
        let controller = SelectionOverlayController(
            rememberedSelectionProvider: { RememberedSelection(selection: SelectionCapture(rect: original, kind: .region), recordedAt: $0) },
            persistRememberedSelection: { _ in }
        )
        let existing = Set(app.windows.map(ObjectIdentifier.init))
        let result = CompletionBox()
        controller.startSelection { result.completion = $0 }
        defer { controller.cancelSelection() }
        func overlay(_ frame: CGRect) throws -> NSWindow {
            try XCTUnwrap(app.windows.first {
                $0.isVisible && $0.level == .screenSaver && !existing.contains(ObjectIdentifier($0)) && $0.frame == frame
            })
        }
        let source = try overlay(screens[origin].frame)
        let destination = try overlay(screens[endScreen].frame)
        if source !== destination { XCTAssertFalse(destination.isKeyWindow) }
        let window = moving ? source : destination
        func mouse(_ type: NSEvent.EventType, _ location: CGPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
        }
        let start = CGPoint(x: 90, y: 100)
        let drop = atEdge ? CGPoint(x: 3, y: 4) : CGPoint(x: 270, y: 200)
        let end = window.convertPoint(fromScreen: destination.convertPoint(toScreen: drop))
        let target = try XCTUnwrap(window.contentView?.hitTest(start))
        let down = try mouse(.leftMouseDown, start)
        XCTAssertTrue(target.acceptsFirstMouse(for: down))
        window.sendEvent(down)
        if moving {
            window.sendEvent(try mouse(.leftMouseDragged, CGPoint(x: 120, y: 120)))
        }
        if let intermediate {
            let middle = try overlay(screens[intermediate].frame)
            let point = window.convertPoint(fromScreen: middle.convertPoint(toScreen: CGPoint(x: 320, y: 300)))
            window.sendEvent(try mouse(.leftMouseDragged, point))
        }
        if !crossesOnRelease {
            window.sendEvent(try mouse(.leftMouseDragged, end))
        }
        window.sendEvent(try mouse(.leftMouseUp, end))
        let finalWindow = destination
        let finalView = try XCTUnwrap(finalWindow.contentView)
        finalView.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: drop, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: finalWindow.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36
        )))
        guard case let .capture(selection) = result.completion else { return XCTFail("Expected a region on the drop display") }
        let local = moving ? CGRect(x: atEdge ? 0 : 220, y: atEdge ? 0 : 140, width: 240, height: 160)
                           : CGRect(x: 90, y: 100, width: 180, height: 100)
        XCTAssertEqual(selection, SelectionCapture(rect: finalWindow.convertToScreen(local), kind: .region))
    }

    @MainActor
    func testCancelSelectionReleasesOverlayView() throws {
        let application = NSApplication.shared
        let controller = SelectionOverlayController(
            rememberedSelectionProvider: { _ in nil },
            persistRememberedSelection: { _ in }
        )
        weak var overlayView: NSView?

        try autoreleasepool {
            let existingWindows = Set(application.windows.map(ObjectIdentifier.init))
            controller.startSelection { _ in }
            defer { controller.cancelSelection() }

            let window = try XCTUnwrap(application.windows.first {
                $0.isVisible && $0.level == .screenSaver && !existingWindows.contains(ObjectIdentifier($0))
            })
            overlayView = try XCTUnwrap(window.contentView)
        }

        XCTAssertNil(overlayView)
    }

    @MainActor
    func testMissingInputMonitoringOffersSettingsAndRecordingStillStarts() throws {
        let previousOptions = SettingsStore.recordingOptions()
        SettingsStore.setRecordingOptions(.defaults)
        defer { SettingsStore.setRecordingOptions(previousOptions) }

        var hasPermission = false
        var didShowPermissionHelp = false
        var startedOptions: RecordingOptions?
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let window = try makeOverlayWindowForTesting(
            initialGlobalRect: CGRect(x: screen.frame.minX + 20, y: screen.frame.minY + 20, width: 240, height: 160),
            initialMode: .recordingSetup,
            onStartRecording: { _, options in startedOptions = options },
            hasKeyboardHintsPermission: { hasPermission },
            showKeyboardHintsPermissionHelp: { _, _ in
                didShowPermissionHelp = true
                return false
            }
        )

        XCTAssertEqual(window.hudButtonSlashStatesForTesting()["显示键盘提示"], true)
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "显示键盘提示"))
        XCTAssertTrue(didShowPermissionHelp)
        XCTAssertTrue(window.performHUDActionForTesting(accessibilityLabel: "开始录制"))
        XCTAssertEqual(startedOptions?.showsKeyboardHints, false)
        XCTAssertTrue(SettingsStore.recordingOptions().showsKeyboardHints)

        hasPermission = true
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertEqual(window.hudButtonSlashStatesForTesting()["显示键盘提示"], false)
    }

    @MainActor
    private func makeOverlayWindowForTesting(
        initialGlobalRect: CGRect? = nil,
        initialWindowCandidate: WindowCandidate? = nil,
        initialMode: SelectionOverlayInitialMode = .screenshot,
        toolbar: CaptureToolbarConfiguration = .init(),
        strings: AppStrings = AppStrings(language: .zhHans),
        delayCountdownNanoseconds: UInt64 = 5_000_000_000,
        onComplete: @escaping (SelectionOverlayCompletion?) -> Void = { _ in },
        onStartRecording: @escaping (SelectionCapture, RecordingOptions) -> Void = { _, _ in },
        onWindowSelectionRequested: @escaping (CGPoint, Int?) -> WindowCandidate? = { _, _ in nil },
        hasKeyboardHintsPermission: @escaping @MainActor () -> Bool = { true },
        showKeyboardHintsPermissionHelp: @escaping @MainActor (AppStrings, NSWindow?) -> Bool = { _, _ in false },
        selectionKindOnAnotherDisplay: @escaping () -> SelectionCaptureKind? = { nil },
        onInteraction: @escaping () -> Void = {}
    ) throws -> SelectionOverlayWindow {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.screens.first)
        return SelectionOverlayWindow(
            screen: screen,
            initialGlobalRect: initialGlobalRect,
            initialWindowCandidate: initialWindowCandidate,
            initialMode: initialMode,
            showsCenteredHUDWhenEmpty: true,
            placeholderText: "Drag to select an area",
            toolbar: toolbar,
            strings: strings,
            delayCountdownNanoseconds: delayCountdownNanoseconds,
            hasKeyboardHintsPermission: hasKeyboardHintsPermission,
            showKeyboardHintsPermissionHelp: showKeyboardHintsPermissionHelp,
            selectionKindOnAnotherDisplay: selectionKindOnAnotherDisplay,
            onInteraction: onInteraction,
            onWindowSelectionRequested: onWindowSelectionRequested,
            onStartRecording: onStartRecording,
            onComplete: onComplete
        )
    }
}

@MainActor
private final class CompletionBox {
    var completion: SelectionOverlayCompletion?
}

private extension NSColor {
    var relativeLuminanceForTesting: CGFloat {
        let color = usingColorSpace(.deviceRGB) ?? self
        return 0.2126 * color.redComponent
            + 0.7152 * color.greenComponent
            + 0.0722 * color.blueComponent
    }

    var relativeRedForTesting: CGFloat {
        (usingColorSpace(.deviceRGB) ?? self).redComponent
    }

    var relativeGreenForTesting: CGFloat {
        (usingColorSpace(.deviceRGB) ?? self).greenComponent
    }

    var relativeBlueForTesting: CGFloat {
        (usingColorSpace(.deviceRGB) ?? self).blueComponent
    }

    var relativeAlphaForTesting: CGFloat {
        (usingColorSpace(.deviceRGB) ?? self).alphaComponent
    }
}
