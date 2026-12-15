import AppKit
import XCTest
@testable import FrameApp
@testable import FrameCore

@MainActor
final class ScrollingScreenshotIncrementalSessionControllerTests: XCTestCase {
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

    func testWheelKeepsNativePointerLocationAndCarriesSignedPixelDelta() throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let rect = CGRect(x: screen.frame.minX + 35, y: screen.frame.minY + 25, width: 300, height: 500)

        for up in [false, true] {
            let before = try XCTUnwrap(CGEvent(source: nil)).location
            let event = try XCTUnwrap(ScrollingScreenshotSessionController.scrollEvent(for: rect, up: up))
            let after = try XCTUnwrap(CGEvent(source: nil)).location
            if before == after { XCTAssertEqual(event.location, before) }
            XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), up ? 20 : -20)
            XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventIsContinuous), 1)
        }
    }

    func testDiscreteWheelUsesSmallSignedStepsWithoutMovingPointer() throws {
        for up in [false, true] {
            let before = try XCTUnwrap(CGEvent(source: nil)).location
            let event = try XCTUnwrap(ScrollingScreenshotSessionController.scrollEvent(
                for: CGRect(x: 0, y: 0, width: 300, height: 700), up: up, unit: .line
            ))
            if before == CGEvent(source: nil)?.location { XCTAssertEqual(event.location, before) }
            XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventIsContinuous), 0)
            XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), up ? 1 : -1)
        }
    }

    func testWebListExcludesFixedHeaderAndRejectsUnrelatedGroups() {
        let area = CGRect(x: 0, y: 0, width: 455, height: 1264)
        let row = CGRect(x: 48, y: 600, width: 407, height: 62)
        let list = CGRect(x: 48, y: 119, width: 407, height: 1145)
        XCTAssertEqual(ScrollingPaneDetector.listViewport(groups: [row, list, area], in: area), list)
        XCTAssertNil(ScrollingPaneDetector.listViewport(groups: [row, area], in: area))
        XCTAssertNil(ScrollingPaneDetector.listViewport(groups: [list, area], in: area))
    }

    func testPointerMayLeaveCropWithinPaneButCannotCrossPanesOrWindows() async {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended, .appended, .appended, .appended])
        let window = WindowCandidate(id: 1, ownerProcessID: getpid(), bounds: CGRect(x: 0, y: 0, width: 200, height: 100))
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true },
            directedScroll: { _, up, _ in harness.directions.append(up) },
            pointerLocation: { harness.pointer },
            windowAtPoint: { $0.y < 80 ? window : nil },
            detectPane: { _, _ in CGRect(x: 0, y: 0, width: 100, height: 100) },
            showsInterface: false,
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
        )
        start(controller)
        await settleMainActor()
        for (x, y, expected) in [(11, 22, 1), (65, 65, 2), (120, 22, 2), (45, 85, 2), (46, 40, 3)] {
            harness.pointer = CGPoint(x: x, y: y)
            harness.pendingSteps.popLast()?()
            harness.pendingWork.removeFirst()()
            await settleMainActor()
            XCTAssertEqual(harness.directions.count, expected)
        }
        controller.cancel()
    }

    func testLeavingSelectionWaitsForPointerAndPausePreventsResume() async throws {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended] + Array(repeating: .noProgress, count: 7))
        let inside = CGPoint(x: 14, y: 24)
        let outside = CGPoint(x: 12, y: 2)
        harness.pointer = inside
        let controller = ScrollingScreenshotSessionController(
            automaticScrolling: { true },
            directedScroll: { _, up, unit in
                harness.directions.append(up)
                harness.units.append(unit)
            },
            pointerLocation: { harness.pointer },
            showsInterface: true,
            captureRegion: { try self.makeCapturedFrame(rect: $0) },
            scheduleStep: { _, step in harness.pendingSteps.append(step) },
            performStitch: { harness.pendingWork.append($0) },
            incrementalPipelineFactory: { pipeline }, canAutoScroll: { true }
        )
        start(controller)
        func sample() async {
            if !harness.pendingSteps.isEmpty { harness.pendingSteps.removeLast()() }
            harness.pendingWork.removeFirst()()
            await settleMainActor()
        }
        await sample()
        XCTAssertEqual(harness.directions.count, 1)
        harness.pointer = outside
        let pause = try XCTUnwrap(controller.pauseButtonForTesting)
        for _ in 0..<5 { await sample() }
        XCTAssertEqual(harness.directions.count, 1)
        XCTAssertEqual(controller.hudNoticeForTesting(), "将鼠标移回滚动区域即可继续")
        harness.pointer = inside
        await sample()
        XCTAssertEqual(harness.directions.count, 2)
        XCTAssertNil(controller.hudNoticeForTesting())
        harness.pointer = outside
        await sample()
        XCTAssertTrue(controller.pauseButtonForTesting === pause)
        pause.performClick(nil)
        harness.pointer = inside
        await sample()
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertEqual(harness.directions.count, 2)
        controller.cancel()
    }

    func testAutomaticStartAndUpwardDirectionUseBoundedCadence() async {
        let harness = IncrementalControllerHarness()
        let pipeline = IncrementalPipelineStub(states: [.initialized, .appended, .appended, .appended, .noProgress])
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
        for index in 0...4 {
            if index > 0 { harness.pendingSteps.removeLast()() }
            harness.pendingWork.removeFirst()()
            await settleMainActor()
            if index == 0 { controller.setScrollDirection(up: true) }
        }
        XCTAssertEqual(harness.directions, [false, true, true, true])
        XCTAssertEqual(harness.delays, Array(repeating: 0.15, count: 5))
        controller.cancel()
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
        XCTAssertEqual(controller.hudNoticeForTesting(), "捕获中断，可重试或完成")
        controller.retrySample()
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        XCTAssertNil(controller.hudNoticeForTesting())
        XCTAssertEqual(controller.scrollingDiagnostics["interruption"], "recovered")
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
        XCTAssertEqual(controller.hudNoticeForTesting(), "页面没有移动，请在选区内手动滚动")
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
        XCTAssertTrue(controller.isActive)
        controller.cancel()
    }

    func testHistoricalRepeatStopsAutomaticScrollImmediately() async throws {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .historicalRepeat])
        let harness = IncrementalControllerHarness()
        let controller = makeController(pipeline: pipeline, harness: harness)

        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        controller.toggleAutoScroll()
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()

        XCTAssertEqual(harness.scrolledRects.count, 1)
        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        controller.cancel()
    }

    func testUnreliableOverlapPausesAutomaticScrollAndPreservesSession() async throws {
        let pipeline = IncrementalPipelineStub(states: [.initialized, .unreliableOverlap])
        let harness = IncrementalControllerHarness()
        let controller = makeController(pipeline: pipeline, harness: harness)

        start(controller)
        harness.pendingWork.removeFirst()()
        await settleMainActor()
        controller.toggleAutoScroll()
        harness.pendingSteps.removeLast()()
        harness.pendingWork.removeFirst()()
        await settleMainActor()

        XCTAssertFalse(controller.isAutoScrollingEnabledForTesting())
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(harness.scrolledRects.count, 1)
        controller.cancel()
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

    private func makeCapturedFrame(rect: CGRect) throws -> CapturedScreenshot {
        var pixels = [UInt8](repeating: 0, count: 4 * 4 * 4)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            pixels[offset] = 20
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
    var pointer = CGPoint.zero
    var directions: [Bool] = []
    var units: [CGScrollEventUnit] = []
    var delays: [TimeInterval] = []
    var scrolledRects: [CGRect] = []
}

private final class IncrementalPipelineStub: ScrollingScreenshotIncrementalProcessing, @unchecked Sendable {
    private var states: [ScrollingScreenshotIngestState]
    private let previewImage: NSImage
    private(set) var ingestCount = 0
    private(set) var finishCallCount = 0

    init(states: [ScrollingScreenshotIngestState]) {
        self.states = states
        previewImage = NSImage(size: CGSize(width: 4, height: 4))
    }

    func ingest(_ frame: ScrollingScreenshotProcessingFrame) throws -> ScrollingScreenshotProcessedSample {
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
