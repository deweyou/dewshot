import AppKit
import FrameCore
import ImageIO

struct ScrollingScreenshotProcessingFrame: @unchecked Sendable {
    let image: CGImage
    let scale: CGFloat
    let rect: CGRect
    var expectedPixelShift: Int? = nil
}

struct ScrollingScreenshotProcessedSample: @unchecked Sendable {
    let progress: ScrollingScreenshotIngestResult
    let previewImage: NSImage?
}

protocol ScrollingScreenshotIncrementalProcessing: AnyObject, Sendable {
    func ingest(_ frame: ScrollingScreenshotProcessingFrame) throws -> ScrollingScreenshotProcessedSample
    func finish(outputID: UUID) throws -> CapturedScreenshot
}

final class ScrollingScreenshotIncrementalPipeline: ScrollingScreenshotIncrementalProcessing, @unchecked Sendable {
    private let previewMaximumPixelWidth: Int
    private let previewMaximumPixelHeight = 640
    private let fullResolutionAccumulator: ScrollingScreenshotAccumulator
    private var firstFrameScale: CGFloat?
    private var lastPreview: NSImage?
    private var previewDirty = false
    private var nextPreviewTime: TimeInterval = 0
    private let uptime: @Sendable () -> TimeInterval
    private var selectionRect: CGRect?

    init(
        previewMaximumPixelWidth: Int = 440,
        uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        fullResolutionConfiguration: ScrollingScreenshotAccumulatorConfiguration = .init()
    ) {
        self.uptime = uptime
        self.previewMaximumPixelWidth = max(1, previewMaximumPixelWidth)
        fullResolutionAccumulator = ScrollingScreenshotAccumulator(
            configuration: fullResolutionConfiguration
        )
    }

    func ingest(_ frame: ScrollingScreenshotProcessingFrame) throws -> ScrollingScreenshotProcessedSample {
        if firstFrameScale == nil {
            firstFrameScale = max(frame.scale, 0.001)
            selectionRect = frame.rect
        }

        let progress = try fullResolutionAccumulator.ingest(
            ScrollingScreenshotFrame(image: frame.image, scale: frame.scale), expectedPixelShift: frame.expectedPixelShift
        )
        if progress.state == .initialized || progress.state == .appended { previewDirty = true }
        let now = uptime()
        guard previewDirty, now >= nextPreviewTime else {
            return ScrollingScreenshotProcessedSample(progress: progress, previewImage: nil)
        }

        nextPreviewTime = now + 0.2
        refreshPreview()
        return ScrollingScreenshotProcessedSample(progress: progress, previewImage: lastPreview)
    }

    private func refreshPreview() {
        let previewImage = try? fullResolutionAccumulator.makePreview(
            maximumWidth: previewMaximumPixelWidth, maximumHeight: previewMaximumPixelHeight
        )

        lastPreview = previewImage.map { NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)) }
        previewDirty = false
    }

    func finish(outputID: UUID) throws -> CapturedScreenshot {
        guard let selectionRect,
              let firstFrameScale else {
            throw ScrollingScreenshotStitchingError.insufficientFrames
        }

        if previewDirty { refreshPreview() }
        var cardPreview = lastPreview
        if lastPreview == nil || lastPreview?.size.height == CGFloat(previewMaximumPixelHeight),
           let card = try? fullResolutionAccumulator.makeCardPreview(maximumWidth: previewMaximumPixelWidth),
           CGFloat(card.width) > (lastPreview?.size.width ?? 0) {
            cardPreview = NSImage(cgImage: card, size: CGSize(width: card.width, height: card.height))
        }
        let pngData = try fullResolutionAccumulator.makePNGData()
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(pngData as CFData, options),
              let stitchedImage = CGImageSourceCreateImageAtIndex(source, 0, options) else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }
        let imageSize = CGSize(
            width: CGFloat(stitchedImage.width) / firstFrameScale,
            height: CGFloat(stitchedImage.height) / firstFrameScale
        )
        let image = NSImage(cgImage: stitchedImage, size: imageSize)
        return CapturedScreenshot(
            id: outputID,
            pngData: pngData,
            image: image,
            rect: CGRect(origin: selectionRect.origin, size: imageSize),
            scrollingPreview: cardPreview
        )
    }
}
