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
    var repeatedMismatch = false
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
    private var lastMismatch: MismatchSample?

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
        let mismatch = progress.state == .unreliableOverlap ? MismatchSample(frame.image) : nil
        let repeated = mismatch.map { $0.isSimilar(to: lastMismatch) } ?? false
        if !repeated { lastMismatch = mismatch }

        if progress.state == .initialized || progress.state == .appended { previewDirty = true }
        let now = uptime()
        var preview: NSImage?
        if previewDirty, now >= nextPreviewTime {
            nextPreviewTime = now + 0.2
            refreshPreview()
            preview = lastPreview
        }
        return ScrollingScreenshotProcessedSample(
            progress: progress, previewImage: preview, repeatedMismatch: repeated
        )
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

// Only rejected frames need a comparison. Keep a small sample on the stitching
// queue, separate from the accepted canvas used for matching and export.
private struct MismatchSample {
    private static let width = 48
    private static let height = 32
    private let pixels: [UInt8]

    init?(_ image: CGImage) {
        let width = Self.width, height = Self.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else { return nil }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    func isSimilar(to prior: Self?) -> Bool {
        guard let prior else { return false }
        // Ignore scrollbar gutters, small repaints and minor color changes.
        var firstChangedRow: Int?
        for y in 0..<Self.height {
            var changed = 0
            for x in 2..<(Self.width - 2) {
                let offset = (y * Self.width + x) * 4
                if (offset..<(offset + 3)).contains(where: { abs(Int(pixels[$0]) - Int(prior.pixels[$0])) > 16 }) {
                    changed += 1
                }
            }
            guard changed >= 3 else { continue }
            if let firstChangedRow {
                if y - firstChangedRow >= Self.height / 4 { return false }
            } else {
                firstChangedRow = y
            }
        }
        return true
    }
}
