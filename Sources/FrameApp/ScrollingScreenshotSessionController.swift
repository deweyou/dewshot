import AppKit
import FrameCore
import OSLog

typealias ScrollingScreenshotStitch = ([CapturedScreenshot]) throws -> CapturedScreenshot
typealias ScrollingScreenshotPreviewStitch = ([CapturedScreenshot]) throws -> ScrollingScreenshotPreviewSnapshot

@MainActor
protocol ScrollingScreenshotSessionControlling: AnyObject {
    var isActive: Bool { get }
    var usedAutomaticScrolling: Bool { get }
    var scrollingDiagnostics: [String: String] { get }

    func start(
        selection: SelectionCapture,
        strings: AppStrings,
        onPreviewUpdate: @escaping (CapturedScreenshot) -> Void,
        onFinishStarted: @escaping (CapturedScreenshot?) -> Void,
        onComplete: @escaping (CapturedScreenshot) -> Void,
        onCancel: @escaping () -> Void,
        onRetryableFailure: @escaping (Error) -> Void,
        onFailure: @escaping (Error) -> Void
    )
}

extension ScrollingScreenshotSessionControlling {
    var usedAutomaticScrolling: Bool { false }
    var scrollingDiagnostics: [String: String] { [:] }

    func start(
        selection: SelectionCapture,
        strings: AppStrings,
        onComplete: @escaping (CapturedScreenshot) -> Void,
        onCancel: @escaping () -> Void,
        onFailure: @escaping (Error) -> Void
    ) {
        start(
            selection: selection,
            strings: strings,
            onPreviewUpdate: { _ in },
            onFinishStarted: { _ in },
            onComplete: onComplete,
            onCancel: onCancel,
            onRetryableFailure: onFailure,
            onFailure: onFailure
        )
    }
}

@MainActor
final class ScrollingScreenshotSessionController: ScrollingScreenshotSessionControlling {
    typealias CaptureRegion = (CGRect) throws -> CapturedScreenshot
    typealias ScrollRegion = @MainActor (CGRect) -> Void
    typealias DirectedScroll = @MainActor (CGRect, Bool, CGScrollEventUnit) -> Void
    typealias ScheduleStep = @MainActor (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> Void
    typealias PerformStitch = (@escaping () -> Void) -> Void
    typealias IncrementalPipelineFactory = () -> any ScrollingScreenshotIncrementalProcessing
    typealias PermissionCheck = @MainActor () -> Bool

    private static let devLog = AppLaunchMode.current.isDevelopment
        ? Logger(subsystem: "dev.deweyou.dewshot.dev", category: "ScrollingCapture") : nil

    private let showsButtonLabels: @MainActor () -> Bool
    private let automaticScrolling: @MainActor () -> Bool
    private(set) var scrollingDiagnostics: [String: String] = [:]
    private let stepDelay: TimeInterval
    private let maximumScrollSteps: Int
    private let maximumConsecutiveAutoScrollNoProgressSamples = 2
    private let maximumConsecutiveIncrementalNoProgressSamples = 3
    private let showsInterface: Bool
    private let captureRegion: CaptureRegion
    private var targetWindow: WindowCandidate?
    private var pendingWindow: WindowCandidate?
    private let frontWindowAtPoint: (@MainActor (CGPoint) -> WindowCandidate?)?
    private let windowAtPoint: (@MainActor (CGPoint) -> WindowCandidate?)?
    private let directedScroll: DirectedScroll?
    private let detectPane: @MainActor (CGPoint, WindowCandidate) async -> CGRect?
    private let stitchScreenshots: ScrollingScreenshotStitch
    private let recoverScreenshots: ScrollingScreenshotStitch
    private let stitchPreview: ScrollingScreenshotPreviewStitch
    private let scheduleStep: ScheduleStep
    private let performStitch: PerformStitch
    private let performPreviewStitch: PerformStitch
    private let usesDefaultFinalPipeline: Bool
    private let usesDefaultPreviewPipeline: Bool
    private let incrementalPipelineFactory: IncrementalPipelineFactory?
    private let canAutoScroll: PermissionCheck
    private let openAccessibilitySettings: @MainActor () -> Void
    private let previewPresenter: (any ScrollingScreenshotPreviewPresenting)?
    private let boundaryOverlayController = RecordingBoundaryOverlayController()
    private var pulseTimer: Timer?
    private var activeSession: ScrollingScreenshotSession? {
        didSet {
            if activeSession?.isAutoScrollingEnabled != true || activeSession?.wheelUnit != .pixel {
                pulseTimer?.invalidate()
                pulseTimer = nil
            }
        }
    }
    private var scheduledStepGeneration = 0
    private let streamsManualFrames: Bool
    private var manualStream: ScrollingFrameStream?
    private var frameSize: (width: Int, height: Int)?
    private var noticeExpiry: Task<Void, Never>?
    private var scrollPanel: NSPanel?
    private var hudPanel: NSPanel?
    private var hudStackView: NSStackView?
    private var hudChromeView: HUDGlassCapsule?
    private var noticePanel: NSPanel?
    private var previewRenderGeneration = 0
    private var isPreviewRendering = false
    private var pendingPreviewSamples: [CapturedScreenshot]?
    private var lastPreviewPixelHeight = 0
    private var incrementalPipeline: (any ScrollingScreenshotIncrementalProcessing)?
    private var incrementalProcessingSessionID: UUID?

    var usedAutomaticScrolling: Bool { (activeSession?.completedScrollSteps ?? 0) > 0 }

    var isActive: Bool {
        activeSession != nil
    }

    init(
        stepDelay: TimeInterval = 0.30,
        streamsManualFrames: Bool = false,
        showsButtonLabels: @escaping @MainActor () -> Bool = { false },
        automaticScrolling: @escaping @MainActor () -> Bool = { false },
        directedScroll: DirectedScroll? = nil,
        windowAtPoint: (@MainActor (CGPoint) -> WindowCandidate?)? = nil,
        frontWindowAtPoint: (@MainActor (CGPoint) -> WindowCandidate?)? = nil,
        detectPane: @escaping @MainActor (CGPoint, WindowCandidate) async -> CGRect? = ScrollingPaneDetector.detect,
        maximumScrollSteps: Int = 2000,
        showsInterface: Bool = true,
        captureRegion: @escaping CaptureRegion,
        scrollRegion: ScrollRegion? = nil,
        scheduleStep: ScheduleStep? = nil,
        stitch: ScrollingScreenshotStitch? = nil,
        recoverStitch: ScrollingScreenshotStitch? = nil,
        previewStitch: ScrollingScreenshotPreviewStitch? = nil,
        performStitch: PerformStitch? = nil,
        performPreviewStitch: PerformStitch? = nil,
        previewPresenter: (any ScrollingScreenshotPreviewPresenting)? = nil,
        incrementalPipelineFactory: IncrementalPipelineFactory? = nil,
        canAutoScroll: PermissionCheck? = nil,
        openAccessibilitySettings: @escaping @MainActor () -> Void = AccessibilityPermission.openSettings
    ) {
        self.showsButtonLabels = showsButtonLabels
        self.automaticScrolling = automaticScrolling
        self.stepDelay = stepDelay
        self.streamsManualFrames = streamsManualFrames
        self.windowAtPoint = windowAtPoint
        self.frontWindowAtPoint = frontWindowAtPoint
        self.maximumScrollSteps = maximumScrollSteps
        self.detectPane = detectPane
        self.showsInterface = showsInterface
        self.captureRegion = captureRegion
        if let scrollRegion {
            self.directedScroll = { rect, _, _ in scrollRegion(rect) }
        } else {
            self.directedScroll = directedScroll
        }
        self.stitchScreenshots = stitch ?? Self.defaultStitch
        self.recoverScreenshots = recoverStitch ?? Self.defaultRecoveringStitch
        self.stitchPreview = previewStitch ?? Self.defaultPreviewStitch
        self.scheduleStep = scheduleStep ?? ScrollingScreenshotSessionController.defaultScheduleStep
        self.performStitch = performStitch ?? ScrollingScreenshotSessionController.defaultPerformStitch
        self.performPreviewStitch = performPreviewStitch ?? ScrollingScreenshotSessionController.defaultPerformStitch
        self.usesDefaultFinalPipeline = stitch == nil && recoverStitch == nil && performStitch == nil
        self.usesDefaultPreviewPipeline = previewStitch == nil && performPreviewStitch == nil
        self.previewPresenter = previewPresenter ?? (showsInterface ? ScrollingScreenshotPreviewPanelController() : nil)
        self.incrementalPipelineFactory = incrementalPipelineFactory
        self.canAutoScroll = canAutoScroll ?? {
            scrollRegion != nil || AccessibilityPermission.hasAccess
        }
        self.openAccessibilitySettings = openAccessibilitySettings
    }

    convenience init(captureService: CaptureService = CaptureService()) {
        self.init(
            streamsManualFrames: true,
            showsButtonLabels: { SettingsStore.captureToolbar().showsLabels },
            automaticScrolling: { SettingsStore.automaticScrolling() },
            windowAtPoint: { point in
                let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
                return WindowCandidateProvider().scrollTarget(at: point, hitWindowNumber: hit)
            },
            frontWindowAtPoint: { WindowCandidateProvider().candidate(at: $0) },
            captureRegion: { rect in
                try captureService.captureScrollingFrame(rect: rect)
            },
            incrementalPipelineFactory: {
                ScrollingScreenshotIncrementalPipeline()
            },
            openAccessibilitySettings: { PermissionSettingsPage.accessibility.open(guide: .current()) }
        )
    }

    func start(
        selection: SelectionCapture,
        strings: AppStrings,
        onPreviewUpdate: @escaping (CapturedScreenshot) -> Void,
        onFinishStarted: @escaping (CapturedScreenshot?) -> Void,
        onComplete: @escaping (CapturedScreenshot) -> Void,
        onCancel: @escaping () -> Void,
        onRetryableFailure: @escaping (Error) -> Void,
        onFailure: @escaping (Error) -> Void
    ) {
        stopManualStream()
        frameSize = nil
        closeInterface()
        scheduledStepGeneration += 1
        previewRenderGeneration += 1
        isPreviewRendering = false
        pendingPreviewSamples = nil
        lastPreviewPixelHeight = 0
        scrollingDiagnostics = ["stop_reason": "finish", "interruption": "none"]
        incrementalPipeline = incrementalPipelineFactory?()
        incrementalProcessingSessionID = nil
        activeSession = ScrollingScreenshotSession(
            selection: selection,
            showsLabels: showsButtonLabels(),
            strings: strings,
            onPreviewUpdate: onPreviewUpdate,
            onFinishStarted: onFinishStarted,
            onComplete: onComplete,
            onCancel: onCancel,
            onRetryableFailure: onRetryableFailure,
            onFailure: onFailure
        )

        let center = CGPoint(x: selection.rect.midX, y: selection.rect.midY)
        targetWindow = windowAtPoint?(center)
        // The selection overlay can still be the hit-test result after orderOut.
        // Pin the underlying capture candidate before waiting for it to disappear.
        pendingWindow = targetWindow == nil ? frontWindowAtPoint?(center) : nil
        if incrementalPipeline != nil {
            activeSession?.phase = .running
            let requested = automaticScrolling()
            let enabled = requested && canAutoScroll()
            Self.devLog?.notice("Start auto requested=\(requested, privacy: .public) enabled=\(enabled, privacy: .public)")
            activeSession?.isAutoScrollingEnabled = enabled
            activeSession?.showsAutoScrollPermissionHelp = requested && !enabled
            if !requested {
                activeSession?.notice = .manualHint
                expireNotice(.manualHint)
            }
        }
        if showsInterface {
            showInterface(selection: selection, strings: strings)
        }
        if incrementalPipeline != nil {
            previewPresenter?.show(selectionRect: selection.rect)
            captureIncrementalSample()
        }
    }

    func beginScrolling() {
        guard var session = activeSession,
              session.phase == .waiting else {
            return
        }

        session.phase = .running
        session.notice = .manualHint
        activeSession = session
        expireNotice(.manualHint)
        updateHUDControls()
        previewPresenter?.show(selectionRect: session.selection.rect)
        if incrementalPipeline != nil {
            captureIncrementalSample()
        } else {
            captureInitialSampleAndSchedule()
        }
    }

    func finish() {
        guard var session = activeSession,
              session.phase == .running else {
            return
        }

        scheduledStepGeneration += 1
        previewRenderGeneration += 1
        isPreviewRendering = false
        pendingPreviewSamples = nil
        session.needsFinalSample = session.notice != .captureFailure && session.notice != .captureLimit
        stopManualStream()
        session.phase = .finishing
        session.isAutoScrollingEnabled = false
        session.showsAutoScrollPermissionHelp = false
        activeSession = session
        hideInterfaceForFinalization()
        previewPresenter?.close()
        session.onFinishStarted(session.latestPreview)

        if incrementalPipeline != nil {
            if incrementalProcessingSessionID != session.id {
                finishIncrementalCapture(session)
            }
            return
        }

        let samples = session.samples
        if samples.count == 1, let screenshot = samples.first {
            completeFinalScreenshot(screenshot, sessionID: session.id)
            return
        }

        if usesDefaultFinalPipeline {
            Self.scheduleDefaultFinalStitch(samples) { [weak self] result in
                self?.completeFinalStitch(result, sessionID: session.id)
            }
            return
        }

        performStitch { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }
                let result = Result<CapturedScreenshot, Error> {
                    do {
                        return try self.stitchScreenshots(samples)
                    } catch {
                        return try self.recoverScreenshots(samples)
                    }
                }
                self.completeFinalStitch(result, sessionID: session.id)
            }
        }
    }

    func cancel() {
        guard let session = activeSession else {
            return
        }

        finishSession()
        session.onCancel()
    }

    func toggleAutoScroll() {
        guard var session = activeSession,
              session.phase == .running,
              session.notice != .captureLimit, session.notice != .captureFailure,
              session.notice != .automaticLimit else {
            return
        }

        if !session.isAutoScrollingEnabled,
           !canAutoScroll() {
            session.showsAutoScrollPermissionHelp = true
            activeSession = session
            updateHUDControls()
            return
        }

        session.showsAutoScrollPermissionHelp = false
        if !session.isAutoScrollingEnabled && !session.hasAutoScrollProgress {
            session.wheelUnit = .pixel
        }
        session.pendingWheelPoints = nil
        session.pace = ScrollPace()
        session.needsManualOverlapRetry = false
        session.rejectedSamples = 0
        session.targetRetries = 0
        if !session.hasAutoScrollProgress {
            session.triedAlternatePoint = false
            session.scrollPoint = nil
        }
        session.didPauseAutoScroll = session.isAutoScrollingEnabled
        session.isAutoScrollingEnabled.toggle()
        session.notice = nil
        session.sampledWheelPoints = 0
        session.didWarnAboutOverlap = false
        session.firstMissTime = nil
        if session.isAutoScrollingEnabled { stopManualStream() }
        session.consecutiveAutoScrollNoProgressSamples = 0
        activeSession = session
        updateHUDControls()

        if incrementalPipeline != nil {
            if session.isAutoScrollingEnabled,
               incrementalProcessingSessionID != session.id {
                scheduledStepGeneration += 1
                postIncrementalAutoScrollAndScheduleCapture(sessionID: session.id)
            }
            return
        }

        if session.isAutoScrollingEnabled, sendScroll(for: session) {
            incrementAutoScrollStepCount()
        }
    }

    private func finishIncrementalCapture(_ session: ScrollingScreenshotSession) {
        guard session.needsFinalSample else {
            scheduleIncrementalFinalization(for: session)
            return
        }
        activeSession?.needsFinalSample = false
        // Let the last wheel event settle after removing the HUD. Never send a new event.
        let id = session.id
        scheduleStep(0.16) { [weak self] in
            guard let self, self.activeSession?.id == id, self.activeSession?.phase == .finishing else { return }
            self.captureIncrementalSample(final: true)
        }
    }

    private func captureIncrementalSample(final: Bool = false, streamedImage: CGImage? = nil) {
        guard var session = activeSession,
              session.phase == (final ? .finishing : .running),
              let pipeline = incrementalPipeline,
              incrementalProcessingSessionID == nil else {
            return
        }

        // Never stitch an occluding window into a capture, including the last frame.
        if session.processedSampleCount > 0, targetWindow != nil || pendingWindow != nil,
           !captureWindowIsVisible(in: session.selection.rect) {
            if final {
                scheduleIncrementalFinalization(for: session)
            } else {
                if session.notice != .missingTarget && session.visibilityRetries < 3 {
                    session.visibilityRetries += 1
                    activeSession = session
                    retrySnapshot(after: 0.1 * Double(session.visibilityRetries))
                    return
                }
                if session.notice != .missingTarget { pauseForMissingTarget(session) }
                scheduleNextIncrementalSample()
            }
            return
        }

        session.visibilityRetries = 0
        if session.notice == .missingTarget, targetWindow != nil || pendingWindow != nil {
            session.notice = session.completedScrollSteps >= maximumScrollSteps ? .automaticLimit : nil
            activeSession = session
            updateHUDControls()
        }
        activeSession = session
        do {
            activeSession?.sampleStarted = ProcessInfo.processInfo.systemUptime
            let rect = Self.samplingRect(session.selection.rect)
            let image: CGImage
            if let streamedImage {
                image = streamedImage
            } else {
                let screenshot = try captureRegion(rect)
                guard let snapshot = screenshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    throw ScrollingScreenshotStitchingError.outputEncodingFailed
                }
                image = snapshot
            }
            frameSize = (image.width, image.height)
            let scale = CGFloat(image.width) / max(rect.width, 1)
            let processingFrame = ScrollingScreenshotProcessingFrame(
                image: image,
                scale: scale,
                rect: rect,
                expectedPixelShift: session.pendingWheelPoints.flatMap { points in
                    if session.wheelUnit == .line {
                        return session.lineStepPixels.map { points < 0 ? -$0 : $0 }
                    }
                    return Int((CGFloat(points) * scale).rounded())
                }
            )
            activeSession?.sampledWheelPoints = session.pendingWheelPoints ?? 0
            incrementalProcessingSessionID = session.id
            let input = ScrollingScreenshotIncrementalIngestInput(
                pipeline: pipeline,
                frame: processingFrame,
                sessionID: session.id
            )
            let work = Self.incrementalIngestWork(input: input) { [weak self] result, sessionID in
                self?.completeIncrementalSample(result, sessionID: sessionID)
            }
            performStitch(work)
        } catch {
            if !final, session.processedSampleCount > 0, session.captureRetries < 3,
               error as? ScrollingScreenshotStitchingError != .resourceLimitExceeded {
                let delay = [0.1, 0.3, 0.5][session.captureRetries]
                session.captureRetries += 1
                activeSession = session
                retrySnapshot(after: delay)
                return
            }
            handleSamplingFailure(error, session: session)
        }
    }

    private func retrySnapshot(after delay: TimeInterval) {
        // Never advance the page or reuse a frame captured during occlusion.
        stopManualStream()
        scheduledStepGeneration += 1
        let generation = scheduledStepGeneration
        scheduleStep(delay) { [weak self] in
            guard let self, self.scheduledStepGeneration == generation else { return }
            self.captureIncrementalSample()
        }
    }

    private func completeIncrementalSample(
        _ result: Result<ScrollingScreenshotProcessedSample, Error>,
        sessionID: UUID
    ) {
        guard var session = activeSession,
              session.id == sessionID,
              incrementalProcessingSessionID == sessionID else {
            return
        }
        incrementalProcessingSessionID = nil

        switch result {
        case let .success(sample):
            session.captureRetries = 0
            session.processedSampleCount += 1
            session.canvasHeight = sample.progress.totalPixelHeight
            // Account for in-flight pulses even when Finish was clicked during stitching.
            if let pending = session.pendingWheelPoints,
               sample.progress.state == .appended || sample.progress.state == .retracing {
                let remaining = pending - session.sampledWheelPoints
                session.pendingWheelPoints = remaining == 0 ? nil : remaining
            }
            activeSession = session
            applyIncrementalProgress(sample, sessionID: sessionID)
            guard let currentSession = activeSession,
                  currentSession.id == sessionID else {
                return
            }
            if currentSession.phase == .finishing {
                finishIncrementalCapture(currentSession)
            } else {
                advanceIncrementalCapture(after: sample, sessionID: sessionID)
            }
        case let .failure(error):
            handleSamplingFailure(error, session: session)
        }
    }

    private func handleSamplingFailure(_ error: Error, session: ScrollingScreenshotSession) {
        let limit = error as? ScrollingScreenshotStitchingError == .resourceLimitExceeded
        scrollingDiagnostics["stop_reason"] = limit ? "limit" : "capture_error"
        scrollingDiagnostics["interruption"] = "unresolved"
        guard session.processedSampleCount > 0 else {
            finishSession()
            session.onFailure(error)
            return
        }
        if session.phase == .finishing {
            scheduleIncrementalFinalization(for: session)
            return
        }
        activeSession?.pendingWheelPoints = nil
        activeSession?.isAutoScrollingEnabled = false
        activeSession?.showsAutoScrollPermissionHelp = false
        stopManualStream()
        scheduledStepGeneration += 1
        activeSession?.notice = limit ? .captureLimit : .captureFailure
        updateHUDControls()
    }

    @objc func retrySample() {
        guard activeSession?.phase == .running, activeSession?.notice == .captureFailure else { return }
        activeSession?.notice = nil
        activeSession?.captureRetries = 0
        if let session = activeSession, session.completedScrollSteps >= maximumScrollSteps {
            activeSession?.notice = .automaticLimit
        }
        updateHUDControls()
        captureIncrementalSample()
    }

    private func applyIncrementalProgress(
        _ sample: ScrollingScreenshotProcessedSample,
        sessionID: UUID
    ) {
        switch sample.progress.state {
        case .unreliableOverlap, .historicalRepeat:
            scrollingDiagnostics["interruption"] = "unresolved"
            scrollingDiagnostics["stop_reason"] = sample.progress.state == .historicalRepeat ? "repeat" : "unmatched"
        case .appended, .retracing:
            if scrollingDiagnostics["interruption"] == "unresolved" {
                scrollingDiagnostics["interruption"] = "recovered"
            }
            scrollingDiagnostics["stop_reason"] = "finish"
        default: break
        }
        let status: ScrollingScreenshotPreviewStatus
        switch sample.progress.state {
        case .initialized, .appended, .retracing:
            status = .capturing
        case .noProgress, .historicalRepeat:
            status = .noNewContent
        case .unreliableOverlap:
            status = .unreliableOverlap
        }

        if let previewImage = sample.previewImage {
            previewPresenter?.update(image: previewImage, status: status)
            lastPreviewPixelHeight = sample.progress.totalPixelHeight
            publishPreview(
                image: previewImage,
                pixelHeight: sample.progress.totalPixelHeight,
                sessionID: sessionID
            )
        }
    }

    private func advanceIncrementalCapture(
        after sample: ScrollingScreenshotProcessedSample,
        sessionID: UUID
    ) {
        guard var session = activeSession,
              session.id == sessionID,
              session.phase == .running else {
            return
        }

        let progress = sample.progress
        if !session.isAutoScrollingEnabled {
            let previousNotice = session.notice
            let showedPermissionHelp = session.showsAutoScrollPermissionHelp
            // An idle snapshot can flush the preview without adding evidence
            // of a gap. Wait for the stream to deliver new content after that.
            session.needsManualOverlapRetry = progress.state == .unreliableOverlap && !sample.repeatedMismatch
            if progress.state != .unreliableOverlap {
                session.rejectedSamples = 0
                session.firstMissTime = nil
            }
            switch progress.state {
            case .appended, .retracing, .historicalRepeat, .noProgress:
                session.pendingWheelPoints = nil
                session.didWarnAboutOverlap = false
                if progress.state != .noProgress && previousNotice != .automaticLimit {
                    session.showsAutoScrollPermissionHelp = false
                    session.notice = nil
                } else if previousNotice == .unmatched {
                    session.notice = nil
                }
            case .unreliableOverlap:
                guard !sample.repeatedMismatch else { break }
                session.rejectedSamples += 1
                // Three streamed frames can arrive within one short animation.
                let now = ProcessInfo.processInfo.systemUptime
                let firstMiss = session.firstMissTime ?? now
                session.firstMissTime = firstMiss
                if previousNotice != .automaticLimit, session.rejectedSamples >= 3, !session.didWarnAboutOverlap,
                   manualStream?.ready != true || now - firstMiss >= 0.25 {
                    session.didWarnAboutOverlap = true
                    session.notice = .unmatched
                    session.showsAutoScrollPermissionHelp = false
                    expireNotice(.unmatched)
                }
            case .initialized:
                break
            }
            activeSession = session
            if session.notice != previousNotice || session.showsAutoScrollPermissionHelp != showedPermissionHelp {
                updateHUDControls()
            }
            scheduleNextIncrementalSample()
            return
        }

        if !session.hasAutoScrollProgress || progress.state == .unreliableOverlap || progress.state == .historicalRepeat {
            Self.devLog?.notice("Wheel result=\(String(describing: progress.state), privacy: .public) points=\(session.sampledWheelPoints, privacy: .public) steps=\(session.completedScrollSteps, privacy: .public)")
        }
        switch progress.state {
        case .initialized, .appended, .retracing:
            if progress.state != .initialized, session.wheelUnit == .pixel,
               session.sampledWheelPoints != 0, (session.sampledWheelPoints < 0) == session.scrollsUp {
                session.pace.observe(
                    processingTime: ProcessInfo.processInfo.systemUptime - session.sampleStarted,
                    confidence: progress.confidence
                )
            }
            session.rejectedSamples = 0
            if progress.state != .initialized, session.completedScrollSteps > 0 {
                if session.wheelUnit == .line, let delta = progress.verticalDisplacement {
                    session.lineStepPixels = abs(delta)
                }
                session.hasAutoScrollProgress = true
            }
            session.consecutiveAutoScrollNoProgressSamples = 0
            activeSession = session
            // Capture the last strip before changing direction. Otherwise the first
            // reverse pulse can erase motion sent while the last frame was in flight.
            if let pending = session.pendingWheelPoints, (pending < 0) != session.scrollsUp {
                retrySnapshot(after: 0.04)
                return
            }
            postIncrementalAutoScrollAndScheduleCapture(sessionID: sessionID)
        case .noProgress:
            if let pending = session.pendingWheelPoints, (pending < 0) != session.scrollsUp {
                postIncrementalAutoScrollAndScheduleCapture(sessionID: sessionID)
                return
            }
            session.consecutiveAutoScrollNoProgressSamples += 1
            // Try a discrete wheel notch only before the first successful automatic step.
            // At the bottom of a moving list, extra events could scroll its parent.
            if !session.hasAutoScrollProgress,
               session.wheelUnit == .pixel,
               session.consecutiveAutoScrollNoProgressSamples == 2 {
                session.wheelUnit = .line
                activeSession = session
                postIncrementalAutoScrollAndScheduleCapture(sessionID: sessionID)
                return
            }
            if session.consecutiveAutoScrollNoProgressSamples >= maximumConsecutiveIncrementalNoProgressSamples {
                if !session.hasAutoScrollProgress, !session.triedAlternatePoint, let targetWindow {
                    session.triedAlternatePoint = true
                    activeSession = session
                    tryAlternatePoint(for: session, window: targetWindow)
                    return
                }
                pauseForNoMotion(session)
                return
            }
            activeSession = session
            scheduleNextIncrementalSample()
        case .historicalRepeat, .unreliableOverlap:
            session.pace.slowDown()
            // Sample again without advancing the page while animations settle.
            session.rejectedSamples += 1
            if session.rejectedSamples < 3 {
                activeSession = session
                scheduleNextIncrementalSample()
                return
            }
            // Keep the direction guard on a rejected position until the user
            // returns to the last good frame or the next overlap is verified.
            session.isAutoScrollingEnabled = false
            session.notice = progress.state == .historicalRepeat ? nil : .unmatched
            if session.notice == .unmatched {
                session.didWarnAboutOverlap = true
                expireNotice(.unmatched)
            }
            activeSession = session
            updateHUDControls()
            scheduleNextIncrementalSample()
        }
    }

    private func pauseForNoMotion(_ session: ScrollingScreenshotSession) {
        var paused = session
        paused.pendingWheelPoints = nil
        paused.isAutoScrollingEnabled = false
        paused.notice = session.hasAutoScrollProgress ? nil : .startupStalled
        activeSession = paused
        if paused.notice == .startupStalled { expireNotice(.startupStalled) }
        scrollingDiagnostics["stop_reason"] = "no_motion"
        updateHUDControls()
        scheduleNextIncrementalSample()
    }

    private func tryAlternatePoint(for session: ScrollingScreenshotSession, window: WindowCandidate) {
        let generation = scheduledStepGeneration
        let rect = session.selection.rect
        let center = CGPoint(x: rect.midX, y: rect.midY)
        Task { @MainActor [weak self, detectPane] in
            var point: CGPoint?
            if let pane = await detectPane(center, window) {
                let area = rect.intersection(pane)
                let candidate = CGPoint(x: area.midX, y: area.minY + area.height * 0.35)
                if area.height >= 80, area.contains(candidate), await detectPane(candidate, window) == pane {
                    point = candidate
                }
            }
            guard let self, generation == self.scheduledStepGeneration,
                  var current = self.activeSession, current.id == session.id, current.phase == .running else { return }
            guard current.isAutoScrollingEnabled else {
                self.scheduleNextIncrementalSample()
                return
            }
            guard current.scrollsUp == session.scrollsUp else {
                self.postIncrementalAutoScrollAndScheduleCapture(sessionID: current.id)
                return
            }
            guard self.targetIsVisible(in: rect) else {
                self.retrySnapshot(after: 0.1)
                return
            }
            guard let point, self.windowAtPoint?(point) == window else {
                self.pauseForNoMotion(current)
                return
            }
            current.scrollPoint = point
            current.pendingWheelPoints = nil
            current.wheelUnit = .pixel
            current.consecutiveAutoScrollNoProgressSamples = 0
            self.activeSession = current
            self.postIncrementalAutoScrollAndScheduleCapture(sessionID: current.id)
        }
    }

    private func postIncrementalAutoScrollAndScheduleCapture(sessionID: UUID) {
        guard var session = activeSession,
              session.id == sessionID,
              session.phase == .running,
              session.isAutoScrollingEnabled else {
            return
        }

        if session.completedScrollSteps >= maximumScrollSteps {
            session.isAutoScrollingEnabled = false
            session.notice = .automaticLimit
            scrollingDiagnostics["stop_reason"] = "step_limit"
            activeSession = session
            updateHUDControls()
            scheduleNextIncrementalSample()
            return
        }

        let rect = session.selection.rect
        let unresolved = targetWindow == nil && pendingWindow != nil && !resolvePendingTarget(in: rect)
        if (unresolved || (targetWindow != nil && !targetIsVisible(in: rect))), session.targetRetries < 3 {
            session.targetRetries += 1
            activeSession = session
            scheduledStepGeneration += 1
            let generation = scheduledStepGeneration
            scheduleStep(0.08) { [weak self] in
                guard let self, self.scheduledStepGeneration == generation else { return }
                if self.activeSession?.isAutoScrollingEnabled == true {
                    self.postIncrementalAutoScrollAndScheduleCapture(sessionID: sessionID)
                } else {
                    self.scheduleNextIncrementalSample()
                }
            }
            return
        }
        session.targetRetries = 0
        if let pending = session.pendingWheelPoints, (pending < 0) != session.scrollsUp {
            session.pendingWheelPoints = nil
        }
        if session.wheelUnit == .line || session.pendingWheelPoints == nil {
            guard sendScroll(for: session, distance: 1) else {
                scheduleNextIncrementalSample()
                return
            }
            if session.wheelUnit == .pixel, pulseTimer != nil {
                session.pace.accountForImmediatePulse()
            }
            session.pendingWheelPoints = session.scrollsUp ? -1 : 1
        }
        session.completedScrollSteps += 1
        activeSession = session
        if session.wheelUnit == .pixel, pulseTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
                guard let self else {
                    timer.invalidate()
                    return
                }
                MainActor.assumeIsolated { self.advanceWheelPulse() }
            }
            timer.fireDate = Date(timeIntervalSinceNow: timer.timeInterval)
            RunLoop.main.add(timer, forMode: .common)
            pulseTimer = timer
        }
        scheduleNextIncrementalSample()
    }

    // Never catch up with a large jump after a slow snapshot. Bound all motion
    // since the last accepted frame, including while its successor is in flight.
    func advanceWheelPulse() {
        guard var session = activeSession, session.isAutoScrollingEnabled,
              session.phase == .running, session.wheelUnit == .pixel,
              session.visibilityRetries == 0, session.captureRetries == 0, session.targetRetries == 0,
              session.rejectedSamples == 0, session.consecutiveAutoScrollNoProgressSamples == 0,
              let pending = session.pendingWheelPoints, (pending < 0) == session.scrollsUp else { return }
        let rect = session.selection.rect
        let remaining = Self.maximumPendingWheelPoints(for: rect) - abs(pending)
        let distance = session.pace.nextPulse(height: rect.height, remaining: remaining)
        guard distance > 0 else {
            activeSession = session
            return
        }
        if let window = targetWindow {
            let point = session.scrollPoint ?? CGPoint(x: rect.midX, y: rect.midY)
            guard NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == Int(window.id) else { return }
        }
        guard postWheel(for: session, distance: distance) else { return }
        session.pendingWheelPoints = pending + pending.signum() * distance
        activeSession = session
    }

    private func stopManualStream() {
        manualStream?.stop()
        manualStream = nil
    }

    private func consumeLatestFrame(_ source: ScrollingFrameStream) {
        guard source === manualStream, incrementalProcessingSessionID == nil,
              let image = source.take() else { return }
        scheduledStepGeneration += 1
        captureIncrementalSample(streamedImage: image)
    }

    private func expireNotice(_ notice: ScrollingScreenshotNotice) {
        noticeExpiry?.cancel()
        let id = activeSession?.id
        noticeExpiry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self, self.activeSession?.id == id, self.activeSession?.notice == notice else { return }
            self.activeSession?.notice = nil
            self.updateHUDControls()
        }
    }

    private func scheduleNextIncrementalSample() {
        if streamsManualFrames, let session = activeSession, !session.isAutoScrollingEnabled,
           session.notice != .missingTarget, let frameSize {
            if let manualStream {
                if incrementalProcessingSessionID == nil, let image = manualStream.take() {
                    captureIncrementalSample(streamedImage: image)
                    return
                }
            } else {
                let source = ScrollingFrameStream { [weak self] in self?.consumeLatestFrame($0) }
                manualStream = source
                let rect = Self.samplingRect(session.selection.rect)
                Task { await source.start(rect: rect, width: frameSize.width, height: frameSize.height) }
            }
        }
        scheduledStepGeneration += 1
        let generation = scheduledStepGeneration
        let delay = activeSession?.isAutoScrollingEnabled == true ? 0.15 : stepDelay
        scheduleStep(delay) { [weak self] in
            guard let self,
                  self.scheduledStepGeneration == generation else {
                return
            }
            // Idle streams produce no complete frames. Flush a deferred preview or
            // retry a failed match once the page settles, otherwise stay asleep.
            if self.manualStream?.ready == true, let session = self.activeSession,
               session.notice != .missingTarget,
               !session.needsManualOverlapRetry || session.didWarnAboutOverlap || session.notice == .automaticLimit,
               self.lastPreviewPixelHeight == session.canvasHeight {
                self.scheduleNextIncrementalSample()
                return
            }
            self.captureIncrementalSample()
        }
    }

    private func scheduleIncrementalFinalization(for session: ScrollingScreenshotSession) {
        guard let pipeline = incrementalPipeline else {
            resumeAfterFinalStitchFailure(
                ScrollingScreenshotStitchingError.insufficientFrames,
                sessionID: session.id
            )
            return
        }

        let input = ScrollingScreenshotIncrementalFinalizationInput(
            pipeline: pipeline,
            outputID: session.outputID,
            sessionID: session.id
        )
        let work = Self.incrementalFinalizationWork(input: input) { [weak self] result, sessionID in
            self?.completeFinalStitch(result, sessionID: sessionID)
        }
        performStitch(work)
    }

    private func captureInitialSampleAndSchedule() {
        guard var session = activeSession else {
            return
        }

        do {
            let screenshot = try captureRegion(session.selection.rect)
            session.samples.append(screenshot)
            activeSession = session
            requestPreviewUpdate(for: session.samples, sessionID: session.id)
            scheduleNextSample()
        } catch {
            finishSession()
            session.onFailure(error)
        }
    }

    private func captureScheduledSample() {
        guard var session = activeSession,
              session.phase == .running
        else {
            return
        }

        do {
            let screenshot = try captureRegion(session.selection.rect)
            session.samples.append(screenshot)
            activeSession = session
            requestPreviewUpdate(for: session.samples, sessionID: session.id)

            if session.isAutoScrollingEnabled, sendScroll(for: session) {
                incrementAutoScrollStepCount()
            }
            scheduleNextSample()
        } catch {
            finishSession()
            session.onFailure(error)
        }
    }

    private func scheduleNextSample() {
        scheduledStepGeneration += 1
        let generation = scheduledStepGeneration
        scheduleStep(stepDelay) { [weak self] in
            guard let self,
                  self.scheduledStepGeneration == generation else {
                return
            }

            self.captureScheduledSample()
        }
    }

    private func incrementAutoScrollStepCount() {
        guard var session = activeSession else {
            return
        }

        session.completedScrollSteps += 1
        if session.completedScrollSteps >= maximumScrollSteps {
            session.isAutoScrollingEnabled = false
            session.notice = .automaticLimit
        }
        activeSession = session
        updateHUDControls()
    }

    private func finishSession() {
        stopManualStream()
        noticeExpiry?.cancel()
        targetWindow = nil
        pendingWindow = nil
        scheduledStepGeneration += 1
        previewRenderGeneration += 1
        isPreviewRendering = false
        pendingPreviewSamples = nil
        previewPresenter?.close()
        closeInterface()
        incrementalPipeline = nil
        incrementalProcessingSessionID = nil
        activeSession = nil
    }

    private func completeFinalStitch(
        _ result: Result<CapturedScreenshot, Error>,
        sessionID: UUID
    ) {
        switch result {
        case let .success(screenshot):
            completeFinalScreenshot(screenshot, sessionID: sessionID)
        case let .failure(error):
            resumeAfterFinalStitchFailure(error, sessionID: sessionID)
        }
    }

    private func completeFinalScreenshot(_ screenshot: CapturedScreenshot, sessionID: UUID) {
        guard let session = activeSession,
              session.id == sessionID,
              session.phase == .finishing else {
            return
        }

        let completedScreenshot = CapturedScreenshot(
            id: session.outputID,
            pngData: screenshot.pngData,
            image: screenshot.image,
            rect: screenshot.rect,
            scrollingPreview: screenshot.scrollingPreview
        )
        finishSession()
        session.onComplete(completedScreenshot)
    }

    private func resumeAfterFinalStitchFailure(_ error: Error, sessionID: UUID) {
        guard var session = activeSession,
              session.id == sessionID,
              session.phase == .finishing else {
            return
        }

        session.phase = .running
        scrollingDiagnostics["interruption"] = "unresolved"
        scrollingDiagnostics["stop_reason"] = "encode_error"
        session.notice = .captureFailure
        activeSession = session
        restoreInterfaceAfterFinalizationFailure(for: session)
        previewPresenter?.show(selectionRect: session.selection.rect)
        previewPresenter?.update(image: session.latestPreview?.image, status: .unreliableOverlap)
        if incrementalPipeline == nil { scheduleNextSample() }
        session.onRetryableFailure(error)
    }

    private func requestPreviewUpdate(
        for samples: [CapturedScreenshot],
        sessionID: UUID
    ) {
        guard let latestSample = samples.last else {
            return
        }

        if samples.count == 1 {
            let pixelHeight = Self.pixelHeight(of: latestSample)
            lastPreviewPixelHeight = pixelHeight
            previewPresenter?.update(image: latestSample.image, status: .capturing)
            publishPreview(image: latestSample.image, pixelHeight: pixelHeight, sessionID: sessionID)
            return
        }

        pendingPreviewSamples = samples
        startPendingPreviewRender(sessionID: sessionID)
    }

    private func startPendingPreviewRender(sessionID: UUID) {
        guard !isPreviewRendering,
              let samples = pendingPreviewSamples else {
            return
        }

        pendingPreviewSamples = nil
        isPreviewRendering = true
        let generation = previewRenderGeneration
        if usesDefaultPreviewPipeline {
            Self.scheduleDefaultPreviewStitch(samples) { [weak self] result in
                self?.completePreviewRender(
                    result,
                    sessionID: sessionID,
                    generation: generation
                )
            }
            return
        }

        let stitchPreview = stitchPreview
        performPreviewStitch {
            let result = Result { try stitchPreview(samples) }
            DispatchQueue.main.async { [weak self] in
                self?.completePreviewRender(
                    result,
                    sessionID: sessionID,
                    generation: generation
                )
            }
        }
    }

    private func completePreviewRender(
        _ result: Result<ScrollingScreenshotPreviewSnapshot, Error>,
        sessionID: UUID,
        generation: Int
    ) {
        guard activeSession?.id == sessionID,
              previewRenderGeneration == generation else {
            return
        }

        isPreviewRendering = false
        switch result {
        case let .success(snapshot):
            let status: ScrollingScreenshotPreviewStatus = snapshot.pixelHeight > lastPreviewPixelHeight
                ? .capturing
                : .noNewContent
            lastPreviewPixelHeight = max(lastPreviewPixelHeight, snapshot.pixelHeight)
            previewPresenter?.update(image: snapshot.image, status: status)
            publishPreview(image: snapshot.image, pixelHeight: snapshot.pixelHeight, sessionID: sessionID)
            updateAutoScrollProgress(status, sessionID: sessionID)
        case let .failure(error):
            let status: ScrollingScreenshotPreviewStatus = error as? ScrollingScreenshotStitchingError == .noScrollProgress
                ? .noNewContent
                : .unreliableOverlap
            previewPresenter?.update(image: nil, status: status)
            updateAutoScrollProgress(status, sessionID: sessionID)
        }

        startPendingPreviewRender(sessionID: sessionID)
    }

    private func updateAutoScrollProgress(
        _ status: ScrollingScreenshotPreviewStatus,
        sessionID: UUID
    ) {
        guard var session = activeSession,
              session.id == sessionID,
              session.isAutoScrollingEnabled else {
            return
        }

        switch status {
        case .capturing:
            session.consecutiveAutoScrollNoProgressSamples = 0
        case .noNewContent:
            session.consecutiveAutoScrollNoProgressSamples += 1
            if session.consecutiveAutoScrollNoProgressSamples >= maximumConsecutiveAutoScrollNoProgressSamples {
                session.isAutoScrollingEnabled = false
                session.notice = nil
            }
        case .waiting, .unreliableOverlap:
            break
        }

        activeSession = session
        updateHUDControls()
    }

    private func publishPreview(image: NSImage, pixelHeight: Int, sessionID: UUID) {
        guard var session = activeSession,
              session.id == sessionID else {
            return
        }

        let imageWidth = max(image.size.width, 1)
        let imageHeight = max(image.size.height, 1)
        let previewSize = CGSize(
            width: imageWidth * CGFloat(pixelHeight) / imageHeight,
            height: CGFloat(pixelHeight)
        )
        let preview = CapturedScreenshot(
            id: session.outputID,
            pngData: Data(),
            image: image,
            rect: CGRect(origin: session.selection.rect.origin, size: previewSize)
        )
        session.latestPreview = preview
        activeSession = session
        session.onPreviewUpdate(preview)
    }

    private static func pixelHeight(of screenshot: CapturedScreenshot) -> Int {
        screenshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.height
            ?? Int(screenshot.image.size.height.rounded())
    }

    private func showInterface(selection: SelectionCapture, strings: AppStrings) {
        boundaryOverlayController.show(rect: selection.rect)

        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 250, height: 40)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .transient]
        panel.level = RecordingBoundaryOverlayController.controlsLevel
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.sharingType = .none

        let chrome = HUDGlassCapsule(cornerRadius: 21)
        panel.contentView = chrome
        let stackView = NSStackView()
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 0
        chrome.controls.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: chrome.controls.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: chrome.controls.centerYAnchor)
        ])

        let notice = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        notice.isReleasedWhenClosed = false
        notice.backgroundColor = .clear
        notice.isOpaque = false
        notice.ignoresMouseEvents = true
        notice.sharingType = .none
        notice.collectionBehavior = panel.collectionBehavior
        notice.level = panel.level
        notice.contentView = ScrollingCaptureToast()
        notice.hasShadow = false
        noticePanel = notice
        hudChromeView = chrome
        self.hudPanel = panel
        self.hudStackView = stackView
        updateHUDControls()
        panel.orderFrontRegardless()
    }

    private func closeInterface() {
        scrollPanel?.close()
        scrollPanel = nil
        boundaryOverlayController.close()
        hudPanel?.orderOut(nil)
        hudPanel?.close()
        hudPanel = nil
        hudStackView = nil
        hudChromeView = nil
        noticePanel?.orderOut(nil)
        noticePanel?.close()
        noticePanel = nil
    }

    private func hideInterfaceForFinalization() {
        closeInterface()
    }

    private func restoreInterfaceAfterFinalizationFailure(for session: ScrollingScreenshotSession) {
        guard showsInterface else {
            return
        }

        showInterface(selection: session.selection, strings: session.strings)
    }

    private func updateHUDControls() {
        guard let stackView = hudStackView,
              let session = activeSession else {
            return
        }

        stackView.arrangedSubviews.forEach { view in
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        guard let panel = hudPanel else { return }
        let strings = session.strings
        let waiting = session.phase == .waiting
        let chinese = strings.language == .zhHans
        let rect = session.selection.rect
        let insetControl = !waiting && session.notice != .captureFailure && !session.showsAutoScrollPermissionHelp
            && rect.width >= 144 && rect.height >= 120
        let size: CGSize
        if session.showsLabels {
            let layout = CaptureToolbarLayout.regular
            let width = layout.buttonWidth * (waiting ? 2 : (insetControl ? 3 : 4)) + 2 * layout.horizontalPadding
            size = CGSize(width: width, height: layout.height)
        } else {
            size = waiting ? Self.waitingHUDPanelSize : CGSize(width: insetControl ? 122 : 162, height: 42)
        }
        hudChromeView?.setCornerRadius(size.height / 2)
        panel.setFrame(positionedHUDFrame(near: session.selection.rect, size: size), display: true)
        stackView.addArrangedSubview(makeHUDButton(
            title: waiting ? strings.scrollingScreenshotStart : strings.scrollingScreenshotFinish,
            symbolName: waiting ? "play.fill" : "checkmark",
            action: waiting ? #selector(startButtonClicked) : #selector(finishButtonClicked), showsTitle: waiting && !session.showsLabels
        ))
        if !waiting {
            let retry = session.notice == .captureFailure && incrementalPipeline != nil
            let settings = session.showsAutoScrollPermissionHelp
            let enabled = session.notice != .captureLimit && session.notice != .automaticLimit
            let toggle: HUDIconButton
            if retry {
                toggle = makeHUDButton(title: strings.language == .zhHans ? "重试" : "Retry",
                                       symbolName: "arrow.clockwise", action: #selector(retrySample))
            } else if settings {
                toggle = makeHUDButton(title: strings.settingsOpenSystemSettings,
                                       symbolName: "gearshape", action: #selector(openAutoScrollSettings),
                                       caption: chinese ? "设置" : "Settings")
            } else if insetControl {
                let running = session.isAutoScrollingEnabled
                let resume = session.completedScrollSteps > 0 || session.didPauseAutoScroll
                let title: String
                if running {
                    title = chinese ? "暂停滚动" : "Pause Scroll"
                } else if resume {
                    title = chinese ? "继续滚动" : "Resume Scroll"
                } else {
                    title = strings.scrollingScreenshotAutoScroll
                }
                let symbol = running ? "pause.fill" : "play.fill"
                let button = HUDIconButton(symbolName: symbol, accessibilityDescription: title, iconPointSize: 12)
                button.identifier = NSUserInterfaceItemIdentifier(symbol)
                button.target = self
                button.action = #selector(autoScrollButtonClicked)
                button.hoverColor = HUDTheme(appearance: NSApp.effectiveAppearance).hoverColor
                button.configureInlineCaption(title, cornerRadius: Self.scrollCornerRadius)
                toggle = button
            } else {
                let automatic = session.isAutoScrollingEnabled
                let caption: String
                if automatic {
                    caption = chinese ? "暂停" : "Pause"
                } else if session.completedScrollSteps > 0 || session.didPauseAutoScroll {
                    caption = chinese ? "继续" : "Resume"
                } else {
                    caption = chinese ? "自动" : "Auto"
                }
                toggle = makeHUDButton(
                    title: automatic ? strings.scrollingScreenshotStopAutoScroll : strings.scrollingScreenshotAutoScroll,
                    symbolName: automatic ? "pause.fill" : "play.fill",
                    action: #selector(autoScrollButtonClicked),
                    caption: caption
                )
            }
            toggle.isEnabled = enabled
            if insetControl {
                showScrollPanel(button: toggle, in: rect)
            } else {
                scrollPanel?.close()
                scrollPanel = nil
                stackView.addArrangedSubview(toggle)
            }
            let direction = makeHUDButton(
                title: session.scrollsUp ? (chinese ? "切换为向下滚动" : "Switch to Scrolling Down")
                                         : (chinese ? "切换为向上滚动" : "Switch to Scrolling Up"),
                symbolName: session.scrollsUp ? "arrow.up" : "arrow.down",
                action: #selector(toggleScrollDirection),
                caption: session.scrollsUp ? (chinese ? "向上" : "Up") : (chinese ? "向下" : "Down")
            )
            direction.isEnabled = enabled && !retry && !settings
            stackView.addArrangedSubview(direction)
        }
        stackView.addArrangedSubview(makeHUDButton(
            title: strings.scrollingScreenshotCancel, symbolName: "xmark", action: #selector(cancelButtonClicked)
        ))
        for case let button as HUDIconButton in stackView.arrangedSubviews {
            let tint = button.isEnabled ? NSColor.labelColor : .disabledControlTextColor
            button.iconView?.contentTintColor = tint
            button.captionView?.textColor = tint
        }
        updateHUDNotice(for: session, relativeTo: panel)
    }

    private static let scrollCornerRadius: CGFloat = 8

    private func showScrollPanel(button: HUDIconButton, in rect: CGRect) {
        let height: CGFloat = 32
        let panel = scrollPanel ?? NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.sharingType = .none
        panel.level = RecordingBoundaryOverlayController.controlsLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .transient]
        let chrome = HUDGlassCapsule(cornerRadius: Self.scrollCornerRadius)
        panel.contentView = chrome
        chrome.controls.addSubview(button)
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: chrome.controls.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: chrome.controls.trailingAnchor),
            button.topAnchor.constraint(equalTo: chrome.controls.topAnchor),
            button.bottomAnchor.constraint(equalTo: chrome.controls.bottomAnchor)
        ])
        let tint = button.isEnabled ? NSColor.labelColor : .disabledControlTextColor
        button.iconView?.contentTintColor = tint
        button.captionView?.textColor = tint
        let width = button.preferredHUDWidth
        panel.setFrame(CGRect(x: (rect.midX - width / 2).rounded(), y: rect.minY + 12,
                              width: width, height: height), display: true)
        scrollPanel = panel
        panel.orderFrontRegardless()
    }

    private func updateHUDNotice(for session: ScrollingScreenshotSession, relativeTo panel: NSPanel) {
        guard let noticePanel, let toast = noticePanel.contentView as? ScrollingCaptureToast else { return }
        guard let message = hudNotice(for: session) else {
            toast.dismiss { [weak noticePanel] in noticePanel?.orderOut(nil) }
            return
        }
        let symbol = session.showsAutoScrollPermissionHelp ? "lock.circle" : session.notice?.symbol
        let size = toast.configure(message, symbol: symbol ?? "info.circle")
        let selection = session.selection.rect
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? selection
        let frame = ScrollingCaptureToast.placement(
            size: size, selection: selection, screen: screen, toolbar: panel.frame
        )
        noticePanel.setFrame(frame, display: true)
        noticePanel.orderFrontRegardless()
        toast.show()
    }

    @objc private func toggleScrollDirection() {
        guard let session = activeSession else { return }
        setScrollDirection(up: !session.scrollsUp)
    }

    func setScrollDirection(up: Bool) {
        guard var session = activeSession, session.phase == .running,
              session.notice != .captureLimit, session.notice != .automaticLimit,
              session.notice != .captureFailure else { return }
        Self.devLog?.notice("Direction up=\(up, privacy: .public) steps=\(session.completedScrollSteps, privacy: .public)")
        if session.scrollsUp != up { session.pace = ScrollPace() }
        session.scrollsUp = up
        session.consecutiveAutoScrollNoProgressSamples = 0
        activeSession = session
        if session.isAutoScrollingEnabled {
            updateHUDControls()
        } else {
            toggleAutoScroll()
        }
    }

    func hudNoticeForTesting() -> String? {
        activeSession.flatMap(hudNotice)
    }

    private func hudNotice(for session: ScrollingScreenshotSession) -> String? {
        if session.showsAutoScrollPermissionHelp,
           session.notice != .captureLimit,
           session.notice != .automaticLimit {
            return session.strings.autoScrollPermissionMessage
        }
        return session.notice?.message(strings: session.strings)
    }

    @objc func openAutoScrollSettings() {
        guard var session = activeSession, session.showsAutoScrollPermissionHelp else { return }
        session.showsAutoScrollPermissionHelp = false
        activeSession = session
        updateHUDControls()
        openAccessibilitySettings()
    }

    private func makeHUDButton(
        title: String,
        symbolName: String,
        action: Selector,
        caption: String? = nil,
        showsTitle: Bool = false
    ) -> HUDIconButton {
        let button = HUDIconButton(symbolName: symbolName, accessibilityDescription: title, iconPointSize: 15)
        button.identifier = NSUserInterfaceItemIdentifier(symbolName)
        button.target = self
        button.action = action
        button.contentTintColor = .labelColor
        button.hoverColor = HUDTheme(appearance: NSApp.effectiveAppearance).hoverColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: showsTitle ? 66 : 40).isActive = true
        button.heightAnchor.constraint(equalToConstant: 40).isActive = true
        if let session = activeSession, session.showsLabels {
            button.highlightDiameter = CaptureToolbarLayout.regular.buttonWidth
            button.configureIcon(caption: caption ?? title, language: session.strings.language)
        } else if showsTitle {
            button.title = title
            button.font = .systemFont(ofSize: 13, weight: .semibold)
            button.imagePosition = .imageLeading
        } else {
            button.toolTip = title
        }
        return button
    }

    private func positionedHUDFrame(near selectionRect: CGRect, size: CGSize) -> CGRect {
        let screenFrame = NSScreen.screens.max { firstScreen, secondScreen in
            intersectionArea(firstScreen.frame, selectionRect) < intersectionArea(secondScreen.frame, selectionRect)
        }?.frame ?? NSScreen.main?.frame ?? selectionRect
        let x = min(
            max(selectionRect.midX - size.width / 2, screenFrame.minX + 12),
            screenFrame.maxX - size.width - 12
        )
        let preferredY = selectionRect.minY - size.height - 10
        let fallbackY = selectionRect.maxY + 10
        let y = preferredY >= screenFrame.minY + 12
            ? preferredY
            : min(fallbackY, screenFrame.maxY - size.height - 12)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    private func intersectionArea(_ firstRect: CGRect, _ secondRect: CGRect) -> CGFloat {
        let intersection = firstRect.intersection(secondRect)
        guard !intersection.isNull else {
            return 0
        }

        return intersection.width * intersection.height
    }

    @objc private func startButtonClicked() {
        beginScrolling()
    }

    @objc private func finishButtonClicked() {
        finish()
    }

    @objc private func autoScrollButtonClicked() {
        toggleAutoScroll()
    }

    @objc private func cancelButtonClicked() {
        cancel()
    }

    nonisolated private static func incrementalIngestWork(
        input: ScrollingScreenshotIncrementalIngestInput,
        completion: @escaping @MainActor @Sendable (
            Result<ScrollingScreenshotProcessedSample, Error>,
            UUID
        ) -> Void
    ) -> @Sendable () -> Void {
        {
            let output = ScrollingScreenshotIncrementalIngestOutput(
                result: Result {
                    try input.pipeline.ingest(input.frame)
                }
            )
            Task { @MainActor in
                completion(output.result, input.sessionID)
            }
        }
    }

    nonisolated private static func incrementalFinalizationWork(
        input: ScrollingScreenshotIncrementalFinalizationInput,
        completion: @escaping @MainActor @Sendable (
            Result<CapturedScreenshot, Error>,
            UUID
        ) -> Void
    ) -> @Sendable () -> Void {
        {
            let output = ScrollingScreenshotIncrementalFinalizationOutput(
                result: Result {
                    try input.pipeline.finish(outputID: input.outputID)
                }
            )
            Task { @MainActor in
                completion(output.result, input.sessionID)
            }
        }
    }

    nonisolated private static func defaultStitch(_ screenshots: [CapturedScreenshot]) throws -> CapturedScreenshot {
        let frames = try scrollingFrames(from: screenshots)
        let stitchedImage = try ScrollingScreenshotStitcher().stitch(frames)
        return try capturedScreenshot(from: stitchedImage, frames: frames, screenshots: screenshots)
    }

    nonisolated private static func defaultRecoveringStitch(_ screenshots: [CapturedScreenshot]) throws -> CapturedScreenshot {
        let frames = try scrollingFrames(from: screenshots)
        let stitchedImage = try ScrollingScreenshotStitcher().stitchRecovering(
            frames,
            maximumSkippedFrames: 2
        )
        return try capturedScreenshot(from: stitchedImage, frames: frames, screenshots: screenshots)
    }

    nonisolated private static func scrollingFrames(
        from screenshots: [CapturedScreenshot]
    ) throws -> [ScrollingScreenshotFrame] {
        guard screenshots.count >= 2 else {
            throw ScrollingScreenshotStitchingError.insufficientFrames
        }

        return try screenshots.map { screenshot in
            guard let image = screenshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw ScrollingScreenshotStitchingError.outputEncodingFailed
            }

            let scale = image.width > 0 ? CGFloat(image.width) / max(screenshot.image.size.width, 1) : 1
            return ScrollingScreenshotFrame(image: image, scale: scale)
        }
    }

    nonisolated private static func capturedScreenshot(
        from stitchedImage: CGImage,
        frames: [ScrollingScreenshotFrame],
        screenshots: [CapturedScreenshot]
    ) throws -> CapturedScreenshot {
        let firstScreenshot = screenshots[0]
        let scale = frames[0].scale
        let imageSize = CGSize(
            width: CGFloat(stitchedImage.width) / max(scale, 1),
            height: CGFloat(stitchedImage.height) / max(scale, 1)
        )
        let image = NSImage(cgImage: stitchedImage, size: imageSize)
        let bitmapRepresentation = NSBitmapImageRep(cgImage: stitchedImage)
        guard let pngData = bitmapRepresentation.representation(using: .png, properties: [:]) else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }

        return CapturedScreenshot(
            pngData: pngData,
            image: image,
            rect: CGRect(origin: firstScreenshot.rect.origin, size: imageSize)
        )
    }

    nonisolated private static func defaultPreviewStitch(
        _ screenshots: [CapturedScreenshot]
    ) throws -> ScrollingScreenshotPreviewSnapshot {
        guard screenshots.count >= 2 else {
            throw ScrollingScreenshotStitchingError.insufficientFrames
        }

        var previewScale: CGFloat = 1
        let frames = try screenshots.map { screenshot in
            guard let sourceImage = screenshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw ScrollingScreenshotStitchingError.outputEncodingFailed
            }
            let scale = min(1, CGFloat(previewMaximumPixelWidth) / CGFloat(max(sourceImage.width, 1)))
            previewScale = min(previewScale, scale)
            let image = scale < 1
                ? try downsample(sourceImage, scale: scale)
                : sourceImage
            return ScrollingScreenshotFrame(image: image, scale: 1)
        }
        let stitcher = ScrollingScreenshotStitcher()
        let stitchedImage: CGImage
        do {
            stitchedImage = try stitcher.stitch(frames)
        } catch {
            do {
                stitchedImage = try stitcher.stitchRecovering(frames, maximumSkippedFrames: 2)
            } catch {
                stitchedImage = try stitchPreviewByRemovingOneInterruptedFrame(frames, stitcher: stitcher)
            }
        }
        let image = NSImage(
            cgImage: stitchedImage,
            size: CGSize(width: stitchedImage.width, height: stitchedImage.height)
        )
        return ScrollingScreenshotPreviewSnapshot(
            image: image,
            pixelHeight: Int((CGFloat(stitchedImage.height) / max(previewScale, 0.001)).rounded())
        )
    }

    nonisolated private static func stitchPreviewByRemovingOneInterruptedFrame(
        _ frames: [ScrollingScreenshotFrame],
        stitcher: ScrollingScreenshotStitcher
    ) throws -> CGImage {
        guard frames.count >= 3 else {
            throw ScrollingScreenshotStitchingError.noReliableOverlap
        }

        for skippedIndex in frames.indices.dropFirst().dropLast().reversed() {
            var candidateFrames = frames
            candidateFrames.remove(at: skippedIndex)
            if let image = try? stitcher.stitch(candidateFrames) {
                return image
            }
        }

        throw ScrollingScreenshotStitchingError.noReliableOverlap
    }

    nonisolated private static func scheduleDefaultPreviewStitch(
        _ screenshots: [CapturedScreenshot],
        completion: @escaping @MainActor @Sendable (Result<ScrollingScreenshotPreviewSnapshot, Error>) -> Void
    ) {
        let input = ScrollingScreenshotPreviewInput(screenshots: screenshots)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try defaultPreviewStitch(input.screenshots) }
            Task { @MainActor in
                completion(result)
            }
        }
    }

    nonisolated private static func scheduleDefaultFinalStitch(
        _ screenshots: [CapturedScreenshot],
        completion: @escaping @MainActor @Sendable (Result<CapturedScreenshot, Error>) -> Void
    ) {
        let input = ScrollingScreenshotFinalInput(screenshots: screenshots)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result<CapturedScreenshot, Error> {
                do {
                    return try defaultStitch(input.screenshots)
                } catch {
                    return try defaultRecoveringStitch(input.screenshots)
                }
            }
            Task { @MainActor in
                completion(result)
            }
        }
    }

    nonisolated private static func downsample(_ image: CGImage, scale: CGFloat) throws -> CGImage {
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }

        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let downsampledImage = context.makeImage() else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }
        return downsampledImage
    }

    private func captureWindowIsVisible(in rect: CGRect) -> Bool {
        if let pendingWindow {
            return frontWindowAtPoint?(CGPoint(x: rect.midX, y: rect.midY)) == pendingWindow
        }
        return targetIsVisible(in: rect)
    }

    private func resolvePendingTarget(in rect: CGRect) -> Bool {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard let pendingWindow, frontWindowAtPoint?(center) == pendingWindow,
              let hit = windowAtPoint?(center), hit.ownerProcessID == pendingWindow.ownerProcessID else {
            return false
        }
        targetWindow = hit
        self.pendingWindow = nil
        return true
    }

    private func targetIsVisible(in rect: CGRect) -> Bool {
        guard let windowAtPoint else { return directedScroll != nil }
        guard let targetWindow else { return false }
        return windowAtPoint(CGPoint(x: rect.midX, y: rect.midY)) == targetWindow
    }

    private func sendScroll(
        for session: ScrollingScreenshotSession, distance: Int32? = nil
    ) -> Bool {
        let rect = session.selection.rect
        guard targetIsVisible(in: rect),
              session.scrollPoint.map({ windowAtPoint?($0) == targetWindow }) ?? true else {
            pauseForMissingTarget(session)
            return false
        }
        guard postWheel(for: session, distance: distance) else {
            pauseForMissingTarget(session)
            return false
        }
        return true
    }

    private func postWheel(for session: ScrollingScreenshotSession, distance: Int32?) -> Bool {
        let rect = session.selection.rect
        let up = session.scrollsUp
        if let directedScroll {
            directedScroll(rect, up, session.wheelUnit)
            return true
        }
        guard let targetWindow, let event = Self.scrollEvent(
            for: rect, window: targetWindow, up: up, unit: session.wheelUnit, pixelDistance: distance, point: session.scrollPoint
        ) else { return false }
        event.postToPid(targetWindow.ownerProcessID)
        return true
    }

    private func pauseForMissingTarget(_ session: ScrollingScreenshotSession) {
        var paused = session
        paused.pendingWheelPoints = nil
        paused.isAutoScrollingEnabled = false
        paused.didPauseAutoScroll = true
        stopManualStream()
        paused.notice = .missingTarget
        activeSession = paused
        updateHUDControls()
    }

    static func scrollEvent(
        for rect: CGRect, window: WindowCandidate, up: Bool, unit: CGScrollEventUnit = .pixel,
        pixelDistance: Int32? = nil, point: CGPoint? = nil
    ) -> CGEvent? {
        let center = point ?? CGPoint(x: rect.midX, y: rect.midY)
        guard rect.contains(center), window.bounds.contains(center), window.id != 0, window.ownerProcessID > 0,
              let primary = NSScreen.screens.first else { return nil }
        // A foreign window has no local NSWindow. AppKit converts the supplied point
        // from the primary screen's bottom-left to the recipient's top-left coordinates.
        let offset = CGPoint(x: center.x - window.bounds.minX, y: window.bounds.maxY - center.y)
        let local = window.ownerProcessID == getpid()
            ? CGPoint(x: offset.x, y: center.y - window.bounds.minY)
            : CGPoint(x: offset.x, y: primary.frame.maxY - offset.y)
        let distance: Int32 = unit == .line ? 1 : (pixelDistance ?? min(20, maximumPendingWheelPoints(for: rect)))
        guard let source = CGEventSource(stateID: .privateState),
              let wheel = CGEvent(scrollWheelEvent2Source: source, units: unit, wheelCount: 2,
                                  wheel1: up ? distance : -distance, wheel2: 0, wheel3: 0),
              let event = NSEvent.mouseEvent(
                with: .mouseMoved, location: local, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: Int(window.id), context: nil, eventNumber: 0, clickCount: 0, pressure: 0
              )?.cgEvent else { return nil }

        // Preserve AppKit's window number and local hit point. Assigning event.location
        // again clears that point. Only the converted wheel is posted, never a mouse move.
        event.type = .scrollWheel
        for field: CGEventField in [.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1,
                                    .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventIsContinuous] {
            event.setDoubleValueField(field, value: wheel.getDoubleValueField(field))
        }
        return event
    }

    // Core Graphics and ScreenCaptureKit round fractional crop edges differently.
    // Keep both sources on the same grid, entirely inside the selection.
    static func samplingRect(_ rect: CGRect) -> CGRect {
        let x = ceil(rect.minX), y = ceil(rect.minY)
        let width = floor(rect.maxX) - x, height = floor(rect.maxY) - y
        guard width > 0, height > 0 else { return rect }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    static func maximumPendingWheelPoints(for rect: CGRect) -> Int32 {
        Int32(max(1, min(48, rect.height * 0.22)))
    }

    private static func defaultScheduleStep(after delay: TimeInterval, _ step: @escaping @MainActor @Sendable () -> Void) {
        Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in
            Task { @MainActor in
                step()
            }
        }
    }

    nonisolated private static func defaultPerformStitch(_ work: @escaping () -> Void) {
        let workItem = DispatchWorkItem(block: work)
        DispatchQueue.global(qos: .userInitiated).async(execute: workItem)
    }

    func boundaryOverlayFrameForTesting() -> CGRect? {
        boundaryOverlayController.frameForTesting()
    }

    func boundaryOverlaySelectionRectForTesting() -> CGRect? {
        boundaryOverlayController.selectionRectForTesting()
    }

    var hudLevelsForTesting: [NSWindow.Level] {
        [hudPanel, noticePanel].compactMap { $0?.level }
    }

    var hoverFramesForTesting: [CGRect] {
        hudPanel?.contentView?.layoutSubtreeIfNeeded()
        return hudStackView?.arrangedSubviews.compactMap { ($0 as? HUDIconButton)?.hoverFrameForTesting } ?? []
    }

    func hudUsesGlassForTesting() -> Bool {
        hudChromeView?.usesUntintedRegularGlass == true
    }

    func hudPanelExistsForTesting() -> Bool {
        hudPanel != nil
    }

    func hudPanelIsVisibleForTesting() -> Bool {
        hudPanel?.isVisible ?? false
    }

    func isAutoScrollingEnabledForTesting() -> Bool {
        activeSession?.isAutoScrollingEnabled ?? false
    }

    func usesIncrementalPipelineForTesting() -> Bool {
        incrementalPipeline != nil
    }

    var hudCaptionsForTesting: [String] {
        hudStackView?.arrangedSubviews.compactMap { ($0 as? HUDIconButton)?.captionView?.stringValue } ?? []
    }

    var scrollPanelForTesting: NSPanel? { scrollPanel }

    var hudButtonsForTesting: [NSButton] {
        hudStackView?.arrangedSubviews.compactMap { $0 as? NSButton } ?? []
    }

    var pauseButtonForTesting: NSButton? {
        let controls = (scrollPanel?.contentView as? HUDGlassCapsule)?.controls.subviews ?? hudStackView?.arrangedSubviews ?? []
        return controls.compactMap { $0 as? NSButton }
            .first { $0.identifier?.rawValue == "pause.fill" }
    }

    func clickFinishButtonForTesting() {
        let button = hudStackView?.arrangedSubviews
            .compactMap { $0 as? NSButton }
            .first { $0.identifier?.rawValue == "checkmark" }
        button?.performClick(nil)
    }

    func hudButtonAttributesForTesting() -> [(label: String, symbolName: String?, tintColor: NSColor?, imagePosition: NSControl.ImagePosition, bezelStyle: NSButton.BezelStyle)] {
        hudStackView?.arrangedSubviews
            .compactMap { $0 as? NSButton }
            .map { button in
                (
                    label: button.accessibilityLabel() ?? "",
                    symbolName: button.identifier?.rawValue,
                    tintColor: button.contentTintColor,
                    imagePosition: button.imagePosition,
                    bezelStyle: button.bezelStyle
                )
            } ?? []
    }

    private static let waitingHUDPanelSize = CGSize(width: 118, height: 42)
    private nonisolated static let previewMaximumPixelWidth = 440
}

struct ScrollingScreenshotPreviewSnapshot: @unchecked Sendable {
    let image: NSImage
    let pixelHeight: Int
}

// CapturedScreenshot contains NSImage, which is not Sendable. The preview worker
// receives an immutable session snapshot and only reads its image representations.
private struct ScrollingScreenshotPreviewInput: @unchecked Sendable {
    let screenshots: [CapturedScreenshot]
}

private struct ScrollingScreenshotFinalInput: @unchecked Sendable {
    let screenshots: [CapturedScreenshot]
}

private struct ScrollingScreenshotIncrementalIngestInput: Sendable {
    let pipeline: any ScrollingScreenshotIncrementalProcessing
    let frame: ScrollingScreenshotProcessingFrame
    let sessionID: UUID
}

private struct ScrollingScreenshotIncrementalIngestOutput: @unchecked Sendable {
    let result: Result<ScrollingScreenshotProcessedSample, Error>
}

private struct ScrollingScreenshotIncrementalFinalizationInput: Sendable {
    let pipeline: any ScrollingScreenshotIncrementalProcessing
    let outputID: UUID
    let sessionID: UUID
}

private struct ScrollingScreenshotIncrementalFinalizationOutput: @unchecked Sendable {
    let result: Result<CapturedScreenshot, Error>
}

// Pixel wheels only accept integral distances. Carry fractional points between
// timer ticks, never unused travel from a stall or a previous direction.
struct ScrollPace {
    private var factor = 0.5
    private var fraction = 0.0

    // Re-seeding after a completed sample must not add travel on top of 60 Hz.
    mutating func accountForImmediatePulse() {
        fraction = max(-1, fraction - 1)
    }

    mutating func nextPulse(height: CGFloat, remaining: Int32) -> Int32 {
        guard remaining > 0 else { return 0 }
        fraction += min(120, Double(height) * 0.6) * factor / 60
        let whole = max(0, floor(fraction + 1e-9))
        fraction -= whole
        return min(remaining, Int32(whole))
    }

    mutating func observe(processingTime: TimeInterval, confidence: Double) {
        if processingTime > 0.15 || confidence < 0.95 {
            slowDown()
        } else if processingTime < 0.10 {
            factor = min(1, factor + 0.125)
        }
    }

    mutating func slowDown() {
        factor = max(0.5, factor - 0.25)
    }
}

private struct ScrollingScreenshotSession {
    let id = UUID()
    let outputID = UUID()
    let selection: SelectionCapture
    let showsLabels: Bool
    let strings: AppStrings
    let onPreviewUpdate: (CapturedScreenshot) -> Void
    let onFinishStarted: (CapturedScreenshot?) -> Void
    let onComplete: (CapturedScreenshot) -> Void
    let onCancel: () -> Void
    let onRetryableFailure: (Error) -> Void
    let onFailure: (Error) -> Void
    var phase: ScrollingScreenshotSessionPhase = .waiting
    var samples: [CapturedScreenshot] = []
    var latestPreview: CapturedScreenshot?
    var needsFinalSample = false
    var lineStepPixels: Int?
    var pendingWheelPoints: Int32?
    var targetRetries = 0
    var visibilityRetries = 0
    var captureRetries = 0
    var triedAlternatePoint = false
    var scrollPoint: CGPoint?
    var rejectedSamples = 0
    var canvasHeight = 0
    var didWarnAboutOverlap = false
    var needsManualOverlapRetry = false
    var firstMissTime: TimeInterval?
    var pace = ScrollPace()
    var sampleStarted: TimeInterval = 0
    var sampledWheelPoints: Int32 = 0
    var scrollsUp = false
    var processedSampleCount = 0
    var didPauseAutoScroll = false
    var hasAutoScrollProgress = false
    var wheelUnit: CGScrollEventUnit = .pixel
    var completedScrollSteps = 0
    var isAutoScrollingEnabled = false
    var consecutiveAutoScrollNoProgressSamples = 0
    var notice: ScrollingScreenshotNotice?
    var showsAutoScrollPermissionHelp = false
}

private enum ScrollingScreenshotNotice {
    case manualHint
    case missingTarget
    case startupStalled
    case unmatched
    case captureFailure
    case captureLimit
    case automaticLimit

    var symbol: String {
        switch self {
        case .manualHint, .startupStalled: "hand.draw"
        case .unmatched: "arrow.uturn.backward.circle"
        case .captureFailure, .missingTarget: "exclamationmark.triangle"
        case .captureLimit, .automaticLimit: "info.circle"
        }
    }

    func message(strings: AppStrings) -> String {
        switch (strings.language, self) {
        case (.zhHans, .manualHint): "请缓慢滚动"
        case (.zhHans, .missingTarget): "请恢复原窗口后继续"
        case (.zhHans, .startupStalled): "请尝试手动滚动"
        case (.zhHans, .unmatched): "请往回滚一点"
        case (.zhHans, .captureFailure): "截图中断，请重试"
        case (.zhHans, .captureLimit): "已达长截图上限，请完成截图"
        case (.zhHans, .automaticLimit): "已达自动滚动上限，可手动继续"
        case (.en, .manualHint): "Scroll slowly"
        case (.en, .missingTarget): "Restore the original window to continue."
        case (.en, .startupStalled): "Try scrolling manually."
        case (.en, .unmatched): "Scroll back a little."
        case (.en, .captureFailure): "Capture interrupted. Try again."
        case (.en, .captureLimit): "Capture limit reached. Choose Finish."
        case (.en, .automaticLimit): "Auto-scroll limit reached. Scroll manually to continue."
        }
    }
}

private enum ScrollingScreenshotSessionPhase {
    case waiting
    case running
    case finishing
}
