import AppKit
import XCTest
@testable import FrameApp
@testable import FrameCore

@MainActor
final class ScrollingScreenshotIncrementalSessionControllerTests: XCTestCase {
    func testScrollPaceTracksHeightAndCapsTravelAt120PointsPerSecond() {
        for height in [80, 107, 163, 164, 200, 1000] {
            var pace = ScrollPace()
            for _ in 0..<4 { pace.observe(processingTime: 0.02, confidence: 1) }
            var distance: Int32 = 0
            for tick in 0..<300 {
                if tick % 10 == 0 {
                    pace.accountForImmediatePulse()
                    distance += 1
                }
                distance += pace.nextPulse(height: CGFloat(height), remaining: 48)
            }
            XCTAssertEqual(Int(distance), min(600, height * 3))
        }
    }

    func testScrollPaceSlowsOnLagOrWeakMatchAndRecoversWithoutCatchUp() {
        var pace = ScrollPace()
        func travel() -> Int32 {
            (0..<60).reduce(0) { sum, _ in sum + pace.nextPulse(height: 400, remaining: 48) }
        }
        XCTAssertEqual(travel(), 60)
        for speed in [75, 90, 105, 120] {
            pace.observe(processingTime: 0.01, confidence: 1)
            XCTAssertEqual(travel(), Int32(speed))
        }
        pace.observe(processingTime: 0.2, confidence: 1)
        XCTAssertEqual(travel(), 90)
        pace.observe(processingTime: 0.01, confidence: 0.9)
        XCTAssertEqual(travel(), 60)
        for _ in 0..<30 { XCTAssertEqual(pace.nextPulse(height: 400, remaining: 0), 0) }
        XCTAssertEqual(pace.nextPulse(height: 400, remaining: 48), 1)
    }

    func testFractionalSelectionUsesSameWholePointsInsideBothCaptureSources() {
        let rect = CGRect(x: -362.6, y: 668.66, width: 226.37, height: 143.81)
        let sample = ScrollingScreenshotSessionController.samplingRect(rect)
        XCTAssertEqual(sample, CGRect(x: -362, y: 669, width: 225, height: 143))
        XCTAssertTrue(rect.contains(sample))
        XCTAssertEqual(ScrollingScreenshotSessionController.samplingRect(sample), sample)
    }

    func testDefaultBackgroundExecutorIngestsAndFinishesWithoutActorViolation() async throws {
        let previewExpectation = expectation(description: "background ingest publishes preview")
        let completionExpectation = expectation(description: "background finish publishes screenshot")
        let controller = ScrollingScreenshotSessionController(
            showsInterface: false,
            captureRegion: { rect in try self.makeCapturedFrame(rect: rect) },
            scheduleStep: { delay, step in if delay < 0.2 { step() } },
            incrementalPipelineFactory: {
                ScrollingScreenshotIncrementalPipeline(previewMaximumPixelWidth: 4)
            }
        )
        controller.start(
            selection: SelectionCapture(
                rect: CGRect(x: 10, y: 20, width: 4, height: 4),
                kind: .region
            ),
            strings: AppStrings(language: .zhHans),
            onPreviewUpdate: { _ in previewExpectation.fulfill() },
            onFinishStarted: { _ in },
            onComplete: { _ in completionExpectation.fulfill() },
            onCancel: {},
            onRetryableFailure: { error in XCTFail("Unexpected retry: \(error)") },
            onFailure: { error in XCTFail("Unexpected failure: \(error)") }
        )

        await fulfillment(of: [previewExpectation], timeout: 1)
        controller.finish()
        await fulfillment(of: [completionExpectation], timeout: 1)
        XCTAssertFalse(controller.isActive)
    }

    func testDefaultPreferenceAndExplicitOptOut() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(SettingsStore.automaticScrolling(defaults: defaults))
        defaults.set(false, forKey: SettingsStore.automaticScrollingKey)
        XCTAssertFalse(SettingsStore.automaticScrolling(defaults: defaults))
    }

    func testScrollTargetUsesDisplayLocalQuartzCoordinates() {
        let target = CaptureService.quartzRect(
            CGRect(x: -900, y: 1200, width: 200, height: 100),
            screenFrame: CGRect(x: -1000, y: 800, width: 1000, height: 600),
            displayBounds: CGRect(x: -1000, y: -600, width: 1000, height: 600)
        )
        XCTAssertEqual(target.midX, -800)
        XCTAssertEqual(target.midY, -450)
    }

    func testWheelTargetsWindowLocalCropCenterWithSignedDeltas() throws {
        let window = WindowCandidate(id: 987654, ownerProcessID: 12345,
                                     bounds: CGRect(x: -1300, y: -210, width: 900, height: 900))
        let rect = CGRect(x: -1250, y: 20, width: 300, height: 500)
        for up in [false, true] {
            for unit: CGScrollEventUnit in [.pixel, .line] {
                let event = try XCTUnwrap(ScrollingScreenshotSessionController.scrollEvent(
                    for: rect, window: window, up: up, unit: unit
                ))
                XCTAssertEqual(event.type, .scrollWheel)
                XCTAssertEqual(NSEvent(cgEvent: event)?.windowNumber, Int(window.id))
                XCTAssertEqual(event.location, CGPoint(x: 200, y: 420))
                let field: CGEventField = unit == .pixel ? .scrollWheelEventPointDeltaAxis1 : .scrollWheelEventDeltaAxis1
                let distance: Int64 = unit == .pixel ? 20 : 1
                XCTAssertEqual(event.getIntegerValueField(field), up ? distance : -distance)
                XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventIsContinuous), unit == .pixel ? 1 : 0)
            }
        }
        XCTAssertNil(ScrollingScreenshotSessionController.scrollEvent(
            for: rect.offsetBy(dx: 2000, dy: 0), window: window, up: false
        ))
    }

    func testWebListExcludesFixedHeaderAndRejectsUnrelatedGroups() {
        let area = CGRect(x: 0, y: 0, width: 455, height: 1264)
        let row = CGRect(x: 48, y: 600, width: 407, height: 62)
        let list = CGRect(x: 48, y: 119, width: 407, height: 1145)
        XCTAssertEqual(ScrollingPaneDetector.listViewport(groups: [row, list, area], in: area), list)
        XCTAssertNil(ScrollingPaneDetector.listViewport(groups: [row, area], in: area))
        XCTAssertNil(ScrollingPaneDetector.listViewport(groups: [list, area], in: area))
    }

    func testDismissedSelectionOverlayCanDelayFirstHitWithoutLosingTarget() async {
        let harness = IncrementalControllerHarness()
        let controller = await startWithPendingTarget(harness)
        defer { controller.cancel() }
        XCTAssertTrue(controller.isAutoScrollingEnabledForTesting())
        XCTAssertEqual(harness.delays, [0.08])
        XCTAssertTrue(harness.directions.isEmpty)
        harness.hit = WindowCandidate(id: 8, ownerProcessID: 42, bounds: harness.front!.bounds)
        harness.pendingSteps.removeLast()()
        XCTAssertEqual(harness.directions, [false])
        XCTAssertEqual(harness.delays.last, 0.15)
    }

    func testReplacedWindowCannotReceiveRetriesAndResumeRechecksOriginal() async {
        let harness = IncrementalControllerHarness()
        let controller = await startWithPendingTarget(harness)
        defer { controller.cancel() }
        let original = harness.front
        harness.front = WindowCandidate(id: 9, ownerProcessID: 42, bounds: original!.bounds)
        harness.hit = harness.front
        for _ in 0..<3 { harness.pendingSteps.removeLast()() }
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertTrue(harness.directions.isEmpty)
        harness.front = original
        harness.hit = original
        controller.toggleAutoScroll()
        XCTAssertEqual(harness.directions, [false])
    }

    func testPendingTargetRetryRespectsPauseAndCancel() async {
        for pause in [true, false] {
            let harness = IncrementalControllerHarness()
            let controller = await startWithPendingTarget(harness)
            if pause { controller.toggleAutoScroll() } else { controller.cancel() }
            harness.hit = harness.front
            harness.pendingSteps.removeLast()()
            XCTAssertTrue(harness.directions.isEmpty)
            XCTAssertEqual(harness.pendingSteps.count, pause ? 1 : 0)
            controller.cancel()
        }
    }

    private func startWithPendingTarget(
        _ harness: IncrementalControllerHarness
    ) async -> ScrollingScreenshotSessionController {
        harness.front = WindowCandidate(id: 7, ownerProcessID: 42, bounds: CGRect(x: 0, y: 0, width: 200, height: 100))
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true },
            directedScroll: { _, up, _ in harness.directions.append(up) },
            windowAtPoint: { _ in harness.hit },
            frontWindowAtPoint: { _ in harness.front },
            showsInterface: false,
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { delay, step in harness.delays.append(delay); harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { IncrementalPipelineStub(states: [.initialized]) }, canAutoScroll: { true }
        )
        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        return controller
    }

    func testScrollLocksToCropCenterAndPausesWhenTargetChanges() async throws {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended, .appended, .noProgress])
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let original = WindowCandidate(id: 1, ownerProcessID: 42, bounds: bounds)
        harness.front = original
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true },
            directedScroll: { _, up, _ in harness.directions.append(up) },
            windowAtPoint: { point in
                XCTAssertEqual(point, CGPoint(x: 12, y: 22))
                return harness.front
            },
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
        )
        start(controller)
        defer { controller.cancel() }
        func sample() async {
            harness.pendingSteps.popLast()?()
            harness.pendingWork.removeFirst()()
            await settleMainActor()
        }
        await sample()
        await sample()
        XCTAssertEqual(harness.directions.count, 2)
        let blocker = WindowCandidate(id: 2, ownerProcessID: 42, bounds: bounds)
        harness.front = blocker
        harness.pendingSteps.popLast()?()
        XCTAssertTrue(harness.pendingWork.isEmpty)
        XCTAssertTrue(controller.isAutoScrollingEnabledForTesting())
        XCTAssertNil(controller.hudNoticeForTesting())
        harness.front = original
        await sample()
        XCTAssertEqual(harness.directions.count, 3)
        harness.front = blocker
        for _ in 0..<4 { harness.pendingSteps.removeLast()() }
        XCTAssertTrue(harness.pendingWork.isEmpty)
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertEqual(controller.hudNoticeForTesting(), "请恢复原窗口后继续")
        XCTAssertEqual(harness.directions.count, 3)
        harness.front = original
        controller.toggleAutoScroll()
        XCTAssertEqual(harness.directions.count, 4)
        let pause = try XCTUnwrap(controller.pauseButtonForTesting)
        pause.performClick(nil)
        await sample()
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertEqual(harness.directions.count, 4)
    }

    func testAutomaticStartAndUpwardDirectionUseBoundedCadence() async {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended, .noProgress, .retracing, .appended, .noProgress])
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true },
            directedScroll: { _, up, unit in
                harness.directions.append(up)
                harness.units.append(unit)
            },
            showsInterface: false,
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { delay, step in harness.delays.append(delay); harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
        )
        start(controller)
        XCTAssertTrue(controller.isAutoScrollingEnabledForTesting())
        XCTAssertTrue(harness.directions.isEmpty)
        for index in 0...5 {
            if index > 0 { harness.pendingSteps.removeLast()() }
            harness.pendingWork.removeFirst()()
            await settleMainActor()
            if index == 1 { controller.setScrollDirection(up: true) }
        }
        XCTAssertEqual(harness.directions, [false, false, true, true, true])
        XCTAssertEqual(harness.delays, Array(repeating: 0.15, count: 6))
        controller.cancel()
    }

    func testSamplingRetriesStayOnSameStepAndOfferRetryAfterExhaustion() async {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended])
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true }, showsInterface: false,
            captureRegion: { rect in
                harness.captures += 1
                if (2...5).contains(harness.captures) { throw ScrollingScreenshotStitchingError.outputEncodingFailed }
                return try self.makeCapturedFrame(rect: rect)
            },
            scrollRegion: { harness.scrolledRects.append($0) },
            scheduleStep: { delay, step in harness.delays.append(delay); harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }
        )
        start(controller)
        defer { controller.cancel() }
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        for _ in 0..<3 {
            harness.pendingSteps.removeLast()()
            XCTAssertNil(controller.hudNoticeForTesting())
        }
        XCTAssertEqual(harness.delays, [0.15, 0.1, 0.3, 0.5])
        harness.pendingSteps.removeLast()()
        XCTAssertEqual(harness.scrolledRects.count, 1)
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertEqual(controller.hudNoticeForTesting(), "截图中断，请重试")
        controller.retrySample()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertNil(controller.hudNoticeForTesting())
        XCTAssertEqual(controller.scrollingDiagnostics["interruption"], "recovered")
    }

    func testAlternateWheelPointRequiresMatchingPane() async {
        for same in [true, false] {
            let harness = IncrementalControllerHarness()
            let rect = CGRect(x: 10, y: 10, width: 160, height: 200)
            let window = WindowCandidate(id: 1, ownerProcessID: 42, bounds: rect)
            let pipeline = IncrementalPipelineStub(states: [.initialized, .noProgress, .noProgress, .noProgress])
            let controller = ScrollingScreenshotSessionController(
                automaticScrolling: { true }, directedScroll: { _, _, unit in harness.units.append(unit) },
                windowAtPoint: { _ in window },
                detectPane: { point, _ in
                    point.y == rect.midY || same ? rect : rect.offsetBy(dx: 200, dy: 0)
                },
                showsInterface: false, captureRegion: { try self.makeCapturedFrame(rect: $0) },
                scheduleStep: { _, step in harness.pendingSteps.append(step) },
                performStitch: { harness.pendingWork.append($0) },
                incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
            )
            controller.start(selection: .init(rect: rect, kind: .region), strings: .init(language: .zhHans),
                             onComplete: { _ in }, onCancel: {}, onFailure: { XCTFail(String(describing: $0)) })
            for i in 0...3 {
                if i > 0 { harness.pendingSteps.removeLast()() }
                harness.pendingWork.removeFirst()()
                await settleMainActor()
            }
            await settleMainActor()
            XCTAssertEqual(harness.units, same ? [.pixel, .line, .pixel] : [.pixel, .line])
            XCTAssertEqual(controller.isAutoScrollingEnabledForTesting(), same)
            XCTAssertEqual(controller.hudNoticeForTesting(), same ? nil : "请尝试手动滚动")
            controller.cancel()
        }
    }

    func testMissingPermissionAndTransientCaptureErrorPreserveCanvas() async {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended])
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true }, showsInterface: false,
            captureRegion: { rect in
                harness.captures += 1
                if harness.captures == 2 || harness.captures == 4 {
                    throw ScrollingScreenshotStitchingError.outputEncodingFailed
                }
                return try self.makeCapturedFrame(rect: rect)
            },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { false }
        )
        start(controller)
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertEqual(controller.hudNoticeForTesting(), AppStrings(language: .zhHans).autoScrollPermissionMessage)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        harness.pendingSteps.removeLast()()
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(controller.hudNoticeForTesting(), "开启辅助功能权限以自动滚动")
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertNil(controller.hudNoticeForTesting())
        XCTAssertEqual(controller.scrollingDiagnostics["interruption"], "none")
        controller.finish()
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(pipeline.finishCallCount, 1)
        XCTAssertFalse(controller.isActive)
    }

    func testAutomaticScrollWaitsForCurrentFrameClassification() async throws {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended])
        let harness = IncrementalControllerHarness()
        let controller = makeController(pipeline: pipeline, harness: harness)

        start(controller)
        XCTAssertEqual(harness.pendingWork.count, 1)
        XCTAssertEqual(harness.scrolledRects.count, 0)

        controller.toggleAutoScroll()
        XCTAssertEqual(harness.scrolledRects.count, 0)

        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(harness.scrolledRects.count, 1)
        XCTAssertEqual(harness.pendingSteps.count, 1)

        harness.pendingSteps.removeLast()()
        XCTAssertEqual(harness.pendingWork.count, 1)
        XCTAssertEqual(harness.scrolledRects.count, 1)

        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(harness.scrolledRects.count, 2)
        controller.cancel()
    }

    func testAutomaticStartRetriesOnceAfterTwoStillFramesThenStops() async {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .noProgress, .noProgress, .noProgress])
        let harness = IncrementalControllerHarness()
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true },
            directedScroll: { _, up, unit in
                harness.directions.append(up)
                harness.units.append(unit)
            },
            showsInterface: false,
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
        )
        start(controller)
        for index in 0...3 {
            if index > 0 { harness.pendingSteps.removeLast()() }
            harness.pendingWork.removeFirst()()
            await settleMainActor()
            XCTAssertEqual(harness.directions, index < 2 ? [false] : [false, false])
        }
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertEqual(harness.units, [.pixel, .line])
        XCTAssertEqual(controller.hudNoticeForTesting(), "请尝试手动滚动")
        controller.cancel()
    }

    func testManualStartLearnsLineScrollingAndKeepsItAfterPause() async {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .noProgress, .noProgress, .appended])
        let harness = IncrementalControllerHarness()
        let controller = ScrollingScreenshotSessionController(
            directedScroll: { _, _, unit in harness.units.append(unit) },
            showsInterface: false,
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
        )
        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        controller.toggleAutoScroll()
        for _ in 0..<3 {
            harness.pendingSteps.removeLast()()
            harness.pendingWork.removeFirst()()
            await settleMainActor()
        }
        XCTAssertEqual(harness.units, [.pixel, .line, .line])
        controller.toggleAutoScroll()
        controller.toggleAutoScroll()
        XCTAssertEqual(harness.units, [.pixel, .line, .line, .line])
        controller.cancel()
    }

    func testAutomaticScrollConfirmsBottomWithoutSendingMoreScrollEvents() async throws {
        let pipeline = IncrementalPipelineStub(
            states: [.initialized, .appended, .noProgress, .noProgress, .noProgress]
        )
        let harness = IncrementalControllerHarness()
        let controller = makeController(pipeline: pipeline, harness: harness)

        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        controller.toggleAutoScroll()
        XCTAssertEqual(harness.scrolledRects.count, 1)

        for _ in 0..<4 {
            harness.pendingSteps.removeLast()()
            harness.pendingWork.removeFirst()()
            await settleMainActor()
        }

        XCTAssertEqual(harness.scrolledRects.count, 2)
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertNil(controller.hudNoticeForTesting())
        XCTAssertTrue(controller.isActive)
        controller.cancel()
    }

    func testTransientRejectionRetriesSamePositionBeforeSendingNextWheel() async {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .unreliableOverlap, .historicalRepeat, .appended])
        let harness = IncrementalControllerHarness()
        let controller = makeController(pipeline: pipeline, harness: harness)
        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        controller.toggleAutoScroll()
        for count in [1, 1, 2] {
            harness.pendingSteps.removeLast()()
            harness.pendingWork.removeFirst()()
            await settleMainActor()
            XCTAssertEqual(harness.scrolledRects.count, count)
            XCTAssertTrue(controller.isAutoScrollingEnabledForTesting())
        }
        XCTAssertEqual(controller.scrollingDiagnostics["interruption"], "recovered")
        controller.cancel()
    }

    func testRepeatedUnmatchedSnapshotAfterManualProgressDoesNotRequestRollback() async throws {
        let harness = IncrementalControllerHarness()
        let controller = ScrollingScreenshotSessionController(
            showsInterface: false,
            captureRegion: { rect in
                // The second frame overlaps by two rows. All later samples
                // contain the same unmatched, stationary content.
                let firstRow = harness.captures == 0 ? 10 : (harness.captures == 1 ? 100 : 30)
                harness.captures += 1
                return try self.makeCapturedFrame(rect: rect, firstRow: firstRow)
            },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { ScrollingScreenshotIncrementalPipeline() }
        )
        start(controller)
        defer { controller.cancel() }
        for index in 0..<7 {
            if index > 0 { harness.pendingSteps.removeLast()() }
            harness.pendingWork.removeFirst()()
            await settleMainActor()
            if index == 1 { XCTAssertNil(controller.hudNoticeForTesting()) }
        }
        XCTAssertEqual(controller.scrollingDiagnostics["stop_reason"], "unmatched")
        XCTAssertNil(controller.hudNoticeForTesting())
    }

    func testManualHintsExpireAndOnlyReappearAfterRecovery() async throws {
        let harness = IncrementalControllerHarness()
        let misses = Array(repeating: ScrollingScreenshotIngestState.unreliableOverlap, count: 3)
        let pipeline = IncrementalPipelineStub(states: [.initialized] + misses + [.unreliableOverlap, .appended] + misses)
        let controller = makeController(pipeline: pipeline, harness: harness)
        start(controller)
        defer { controller.cancel() }
        func advance() async {
            if harness.pendingWork.isEmpty { harness.pendingSteps.removeLast()() }
            harness.pendingWork.removeFirst()()
            await settleMainActor()
        }
        await advance()
        XCTAssertEqual(controller.hudNoticeForTesting(), "请缓慢滚动")
        try await Task.sleep(for: .milliseconds(2150))
        XCTAssertNil(controller.hudNoticeForTesting())
        await advance()
        await advance()
        XCTAssertNil(controller.hudNoticeForTesting())
        await advance()
        XCTAssertEqual(controller.hudNoticeForTesting(), "请往回滚一点")
        try await Task.sleep(for: .milliseconds(2150))
        await advance()
        XCTAssertNil(controller.hudNoticeForTesting())
        await advance()
        for _ in 0..<3 { await advance() }
        XCTAssertEqual(controller.hudNoticeForTesting(), "请往回滚一点")
        controller.toggleAutoScroll()
        controller.toggleAutoScroll()
        XCTAssertNil(controller.hudNoticeForTesting())
    }

    func testDirectionChangeCapturesPulsesPostedDuringStitchingBeforeReversing() async throws {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended, .appended, .retracing])
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true },
            directedScroll: { _, up, _ in harness.directions.append(up) },
            showsInterface: false,
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
        )
        controller.start(
            selection: .init(rect: CGRect(x: 10, y: 20, width: 4, height: 224), kind: .region),
            strings: .init(language: .zhHans), onComplete: { _ in }, onCancel: {},
            onFailure: { XCTFail(String(describing: $0)) }
        )
        defer { controller.cancel() }
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        harness.pendingSteps.removeLast()()
        controller.advanceWheelPulse()
        controller.setScrollDirection(up: true)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertFalse(harness.directions.contains(true))
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(pipeline.shifts.last ?? nil, 1)
        XCTAssertEqual(harness.directions.last, true)
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertLessThan(try XCTUnwrap(pipeline.shifts.last ?? nil), 0)
    }

    func testSmoothWheelBoundsPendingMotionAndNeverReversesOnAMiss() async {
        for recovers in [true, false] {
            let harness = IncrementalControllerHarness()
            let states: [ScrollingScreenshotIngestState] = [
                .initialized, .appended, .unreliableOverlap, .unreliableOverlap,
                recovers ? .appended : .unreliableOverlap
            ]
            let pipeline = IncrementalPipelineStub(states: states)
            let controller = ScrollingScreenshotSessionController(
                automaticScrolling: { true },
                directedScroll: { _, up, _ in harness.directions.append(up) },
                showsInterface: false,
                captureRegion: { try self.makeCapturedFrame(rect: $0) },
                scheduleStep: { _, step in harness.pendingSteps.append(step) },
                performStitch: { harness.pendingWork.append($0) },
                incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
            )
            controller.start(
                selection: .init(rect: CGRect(x: 10, y: 20, width: 4, height: 160), kind: .region),
                strings: .init(language: .zhHans), onComplete: { _ in }, onCancel: {},
                onFailure: { XCTFail(String(describing: $0)) }
            )
            for i in states.indices {
                if i > 0 { harness.pendingSteps.removeLast()() }
                if i == 1 {
                    // Hold stitching while pulses continue, then hit the safety bound.
                    for _ in 0..<50 { controller.advanceWheelPulse() }
                    XCTAssertEqual(harness.directions.count, 35)
                }
                harness.pendingWork.removeFirst()()
                await settleMainActor()
                if i == 1 {
                    for _ in 0..<50 { controller.advanceWheelPulse() }
                }
                if i == 2 || i == 3 {
                    controller.advanceWheelPulse()
                    XCTAssertEqual(harness.directions.count, 35 + pipeline.shifts[1]!)
                }
            }
            XCTAssertEqual(Array(pipeline.shifts.suffix(3)), [35, 35, 35])
            XCTAssertEqual(controller.isAutoScrollingEnabledForTesting(), recovers)
            XCTAssertEqual(controller.hudNoticeForTesting(), recovers ? nil : "请往回滚一点")
            XCTAssertFalse(harness.directions.contains(true))
            if recovers { controller.toggleAutoScroll() }
            let count = harness.directions.count
            controller.advanceWheelPulse()
            XCTAssertEqual(harness.directions.count, count)
            controller.cancel()
        }
    }

    func testPersistentRejectionPausesWithoutExtraWheelEvents() async {
        for state: ScrollingScreenshotIngestState in [.historicalRepeat, .unreliableOverlap] {
            let pipeline = IncrementalPipelineStub(states: [.initialized, state, state, state])
            let harness = IncrementalControllerHarness()
            let controller = makeController(pipeline: pipeline, harness: harness)
            start(controller)
            harness.pendingWork.removeFirst()()
            await settleMainActor()
            controller.toggleAutoScroll()
            for attempt in 1...3 {
                harness.pendingSteps.removeLast()()
                harness.pendingWork.removeFirst()()
                await settleMainActor()
                XCTAssertEqual(controller.isAutoScrollingEnabledForTesting(), attempt < 3)
                XCTAssertEqual(harness.scrolledRects.count, 1)
            }
            XCTAssertTrue(controller.isActive)
            XCTAssertEqual(controller.hudNoticeForTesting(), state == .historicalRepeat ? nil : "请往回滚一点")
            controller.cancel()
        }
    }

    func testFinishDuringFirstIngestDrainsItBeforeTheFinalSample() async {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended])
        let harness = IncrementalControllerHarness()
        let controller = makeController(pipeline: pipeline, harness: harness)
        start(controller)
        controller.toggleAutoScroll()
        controller.finish()
        XCTAssertTrue(harness.pendingSteps.isEmpty)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(pipeline.ingestCount, 1)
        XCTAssertTrue(harness.scrolledRects.isEmpty)
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(pipeline.ingestCount, 2)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(pipeline.finishCallCount, 1)
        XCTAssertFalse(controller.isActive)
    }

    func testCancelledFinalSampleCannotCaptureInReplacementSession() async {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .initialized])
        let harness = IncrementalControllerHarness()
        let controller = makeController(pipeline: pipeline, harness: harness)
        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        controller.finish()
        let stale = harness.pendingSteps.removeLast()
        controller.cancel()
        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        stale()
        XCTAssertTrue(harness.pendingWork.isEmpty)
        XCTAssertEqual(pipeline.finishCallCount, 0)
        controller.cancel()
    }

    func testFinishUsesAcceptedAccumulatorWithoutCallingBatchStitcher() async throws {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended])
        let harness = IncrementalControllerHarness()
        var completedScreenshot: CapturedScreenshot?
        let controller = makeController(pipeline: pipeline, harness: harness)

        start(controller, onComplete: { completedScreenshot = $0 })
        harness.pendingWork.removeFirst()()
        await settleMainActor()

        controller.finish()
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertEqual(pipeline.ingestCount, 2)
        XCTAssertEqual(harness.pendingWork.count, 1)
        harness.pendingWork.removeFirst()()
        await settleMainActor()

        XCTAssertEqual(pipeline.finishCallCount, 1)
        XCTAssertNotNil(completedScreenshot)
        XCTAssertFalse(controller.isActive)
    }

    private func makeController(
        pipeline: IncrementalPipelineStub,
        harness: IncrementalControllerHarness
    ) -> ScrollingScreenshotSessionController {
        ScrollingScreenshotSessionController(
            stepDelay: 60,
            showsInterface: false,
            captureRegion: { rect in try self.makeCapturedFrame(rect: rect) },
            scrollRegion: { rect in harness.scrolledRects.append(rect) },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            stitch: { _ in
                XCTFail("The live incremental path must not invoke batch stitching")
                throw ScrollingScreenshotStitchingError.noReliableOverlap
            },
            performStitch: { work in harness.pendingWork.append(work) },
            incrementalPipelineFactory: { pipeline }
        )
    }

    private func start(
        _ controller: ScrollingScreenshotSessionController,
        onComplete: @escaping (CapturedScreenshot) -> Void = { _ in }
    ) {
        controller.start(
            selection: SelectionCapture(
                rect: CGRect(x: 10, y: 20, width: 4, height: 4),
                kind: .region
            ),
            strings: AppStrings(language: .zhHans),
            onComplete: onComplete,
            onCancel: {},
            onFailure: { error in XCTFail("Unexpected failure: \(error)") }
        )
    }

    private func makeCapturedFrame(rect: CGRect, firstRow: Int? = nil) throws -> CapturedScreenshot {
        var pixels = [UInt8](repeating: 0, count: 4 * 4 * 4)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            pixels[offset] = firstRow.map { UInt8($0 + 45 * (offset / 16)) } ?? 20
            pixels[offset + 1] = 40
            pixels[offset + 2] = 60
            pixels[offset + 3] = 255
        }
        guard let context = CGContext(
            data: &pixels,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 16,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = context.makeImage() else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }
        return CapturedScreenshot(
            pngData: Data(),
            image: NSImage(cgImage: image, size: rect.size),
            rect: rect
        )
    }

    private func settleMainActor() async {
        await Task.yield()
        await Task.yield()
    }
}

@MainActor
private final class IncrementalControllerHarness {
    var pendingSteps: [@MainActor @Sendable () -> Void] = []
    var pendingWork: [() -> Void] = []
    var captures = 0
    var hit: WindowCandidate?
    var front: WindowCandidate?
    var directions: [Bool] = []
    var units: [CGScrollEventUnit] = []
    var delays: [TimeInterval] = []
    var scrolledRects: [CGRect] = []
}

private final class IncrementalPipelineStub: ScrollingScreenshotIncrementalProcessing, @unchecked Sendable {
    private var states: [ScrollingScreenshotIngestState]
    private let previewImage: NSImage
    private(set) var shifts: [Int?] = []
    private(set) var ingestCount = 0
    private(set) var finishCallCount = 0

    init(states: [ScrollingScreenshotIngestState]) {
        self.states = states
        previewImage = NSImage(size: CGSize(width: 4, height: 4))
    }

    func ingest(_ frame: ScrollingScreenshotProcessingFrame) throws -> ScrollingScreenshotProcessedSample {
        shifts.append(frame.expectedPixelShift)
        ingestCount += 1
        let state = states.removeFirst()
        let totalHeight = state == .appended ? 6 : 4
        return ScrollingScreenshotProcessedSample(
            progress: ScrollingScreenshotIngestResult(
                state: state,
                appendedPixelHeight: state == .appended ? 2 : 0,
                totalPixelHeight: totalHeight,
                verticalDisplacement: state == .appended ? 2 : nil,
                confidence: state == .unreliableOverlap ? 0 : 1
            ),
            previewImage: state == .initialized || state == .appended ? previewImage : nil
        )
    }

    func finish(outputID: UUID) throws -> CapturedScreenshot {
        finishCallCount += 1
        return CapturedScreenshot(
            id: outputID,
            pngData: Data([1]),
            image: previewImage,
            rect: CGRect(x: 10, y: 20, width: 4, height: 4)
        )
    }
}
