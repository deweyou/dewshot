import AppKit
import FrameCore

struct ScrollingScreenshotProcessingFrame: @unchecked Sendable {
    let image: CGImage
    let scale: CGFloat
    let rect: CGRect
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
    private let fullResolutionAccumulator: ScrollingScreenshotAccumulator
    private var firstFrameScale: CGFloat?
    private var selectionRect: CGRect?

    init(
        previewMaximumPixelWidth: Int = 440,
        fullResolutionConfiguration: ScrollingScreenshotAccumulatorConfiguration = .init()
    ) {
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
            ScrollingScreenshotFrame(image: frame.image, scale: frame.scale)
        )
        guard progress.state == .initialized || progress.state == .appended else {
            return ScrollingScreenshotProcessedSample(progress: progress, previewImage: nil)
        }

        let previewImage = try? fullResolutionAccumulator.makePreview(
            maximumWidth: previewMaximumPixelWidth, maximumHeight: 640
        )

        return ScrollingScreenshotProcessedSample(
            progress: progress,
            previewImage: previewImage.map { NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)) }
        )
    }

    func finish(outputID: UUID) throws -> CapturedScreenshot {
        guard let selectionRect,
              let firstFrameScale else {
            throw ScrollingScreenshotStitchingError.insufficientFrames
        }

        let stitchedImage = try fullResolutionAccumulator.makeImage()
        let imageSize = CGSize(
            width: CGFloat(stitchedImage.width) / firstFrameScale,
            height: CGFloat(stitchedImage.height) / firstFrameScale
        )
        let image = NSImage(cgImage: stitchedImage, size: imageSize)
        let bitmapRepresentation = NSBitmapImageRep(cgImage: stitchedImage)
        guard let pngData = bitmapRepresentation.representation(
            using: .png,
            properties: [:]
        ) else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }

        return CapturedScreenshot(
            id: outputID,
            pngData: pngData,
            image: image,
            rect: CGRect(origin: selectionRect.origin, size: imageSize)
        )
    }
}
