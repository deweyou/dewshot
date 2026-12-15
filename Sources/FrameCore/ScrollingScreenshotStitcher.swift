import Accelerate
import CoreGraphics
import Foundation

public struct ScrollingScreenshotFrame {
    public let image: CGImage
    public let scale: CGFloat

    public init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
    }
}

public enum ScrollingScreenshotStitchingError: Error, Equatable {
    case insufficientFrames
    case noScrollProgress
    case noReliableOverlap
    case outputEncodingFailed
    case resourceLimitExceeded
}

public struct ScrollingScreenshotAccumulatorConfiguration: Equatable {
    public let maximumCanvasBytes: Int
    public let maximumHistoricalFingerprints: Int

    public init(
        maximumCanvasBytes: Int = 256 * 1_024 * 1_024,
        maximumHistoricalFingerprints: Int = 256
    ) {
        self.maximumCanvasBytes = max(1, maximumCanvasBytes)
        self.maximumHistoricalFingerprints = max(1, maximumHistoricalFingerprints)
    }
}

public enum ScrollingScreenshotIngestState: Equatable {
    case initialized
    case appended
    case retracing
    case noProgress
    case historicalRepeat
    case unreliableOverlap
}

public struct ScrollingScreenshotIngestResult: Equatable {
    public let state: ScrollingScreenshotIngestState
    public let appendedPixelHeight: Int
    public let totalPixelHeight: Int
    public let verticalDisplacement: Int?
    public let confidence: Double

    public init(
        state: ScrollingScreenshotIngestState,
        appendedPixelHeight: Int,
        totalPixelHeight: Int,
        verticalDisplacement: Int?,
        confidence: Double
    ) {
        self.state = state
        self.appendedPixelHeight = appendedPixelHeight
        self.totalPixelHeight = totalPixelHeight
        self.verticalDisplacement = verticalDisplacement
        self.confidence = confidence
    }
}

public final class ScrollingScreenshotAccumulator {
    private let configuration: ScrollingScreenshotAccumulatorConfiguration
    private let rows = ScrollingRowStore()
    private var window = [UInt8]()
    private var outputWidth = 0
    private var previewRows = [UInt8]()
    private var cachedHeight = 0
    private var changedEdge = (top: false, rows: 0)
    private var viewportTop = 0
    private var previousAcceptedFrame: PixelFrame?
    private var historicalFingerprints: [PixelFrameFingerprint] = []

    public private(set) var totalPixelHeight = 0
    public private(set) var hasScrollProgress = false
    var retainedHistoricalFingerprintCountForTesting: Int {
        historicalFingerprints.count
    }

    public init(configuration: ScrollingScreenshotAccumulatorConfiguration = .init()) {
        self.configuration = configuration
    }

    public func ingest(
        _ frame: ScrollingScreenshotFrame, expectedPixelShift: Int? = nil
    ) throws -> ScrollingScreenshotIngestResult {
        let pixelFrame = try PixelFrame(frame)
        guard let previousAcceptedFrame else {
            try validateCanvasSize(width: pixelFrame.width, height: pixelFrame.height)
            try rows.replace(0..<0, with: pixelFrame.pixels[...])
            outputWidth = pixelFrame.width
            totalPixelHeight = pixelFrame.height
            self.previousAcceptedFrame = pixelFrame
            rememberFingerprint(of: pixelFrame)
            return progress(
                state: .initialized,
                appendedPixelHeight: pixelFrame.height,
                verticalDisplacement: nil,
                confidence: 1
            )
        }

        guard pixelFrame.width == outputWidth,
              pixelFrame.height > 1 else {
            return progress(state: .unreliableOverlap)
        }

        if previousAcceptedFrame.hasSamePixels(as: pixelFrame)
            || previousAcceptedFrame.hasOnlyLocalChanges(comparedTo: pixelFrame) {
            return progress(state: .noProgress, confidence: 1)
        }

        let fingerprint = PixelFrameFingerprint(pixelFrame)
        let historical = historicalFingerprints.dropLast().contains(fingerprint)
        let shift = expectedPixelShift ?? 0
        let covered = shift < 0 ? viewportTop : totalPixelHeight - pixelFrame.height - viewportTop
        if historical && shift != 0 && covered <= 0 {
            return progress(state: .historicalRepeat, confidence: 1)
        }

        // Verify the wheel step before trimming identical margins. White gaps
        // between rows can otherwise look like fixed headers.
        // The compositor may present a snapshot a pulse early or late. Check
        // nearby whole-point offsets before falling back to the full search.
        let point = frame.scale >= 1.5 ? 2 : 1
        let offsets = [0, -1, 1, -2, 2, -3, 3, -4, 4]
        var candidates = offsets.compactMap { offset -> Int? in
            guard shift != 0, shift.magnitude <= pixelFrame.height / 2 else { return nil }
            let candidate = shift + offset * point
            guard candidate.signum() == shift.signum(), (abs(candidate) + 3) / 4 <= abs(shift) else { return nil }
            return candidate
        }
        if shift == 0, let measured = previousAcceptedFrame.manualShift(to: pixelFrame) {
            candidates = [measured]
        }
        for candidate in candidates {
            if let confidence = previousAcceptedFrame.confidence(forShift: candidate, to: pixelFrame) {
                let captured = candidate < 0 ? viewportTop : totalPixelHeight - pixelFrame.height - viewportTop
                if historical && captured <= 0 { return progress(state: .historicalRepeat, confidence: 1) }
                return try advance(with: pixelFrame, fingerprint: fingerprint, shift: candidate,
                                   covered: captured, fixedRows: 0, confidence: confidence)
            }
        }

        let maximumStaticTopRows = max(1, pixelFrame.height / 3)
        let fixedTopRows = min(
            previousAcceptedFrame.commonTopRowCount(with: pixelFrame),
            maximumStaticTopRows
        )
        let maximumStaticBottomRows = max(1, pixelFrame.height / 3)
        let fixedBottomRows = min(
            previousAcceptedFrame.commonBottomRowCount(with: pixelFrame),
            maximumStaticBottomRows
        )
        let contentFrame = pixelFrame.droppingEdgeRows(
            top: fixedTopRows,
            bottom: fixedBottomRows
        )
        guard contentFrame.height > 1 else {
            return progress(state: .noProgress, confidence: 1)
        }

        let bytesPerRow = outputWidth * PixelFrame.bytesPerPixel
        // Sparse views and pinned headers may fail the full-frame motion check.
        // Verify the predicted intersection with the canvas before crossing it.
        if covered > 0, previousAcceptedFrame.height == pixelFrame.height,
           let movement = try retracedShift(matching: contentFrame, candidates: candidates,
                                             top: fixedTopRows, bottom: fixedBottomRows) {
            return try advance(with: pixelFrame, fingerprint: fingerprint, shift: movement,
                               covered: covered, fixedRows: movement < 0 ? fixedTopRows : fixedBottomRows,
                               confidence: 1)
        }
        if historical && shift != 0 { return progress(state: .historicalRepeat, confidence: 1) }

        let outputContentHeight = totalPixelHeight - fixedBottomRows
        let end = outputContentHeight * bytesPerRow
        // Follow a manual return through the canvas, even far from the tail.
        // Reuse the tail read when it already covers the neighbouring viewports.
        let tailHeight = min(outputContentHeight, contentFrame.height * 3)
        let tailStart = outputContentHeight - tailHeight
        let searchStart = shift == 0
            ? min(tailStart, max(0, viewportTop + fixedTopRows - contentFrame.height))
            : tailStart
        try rows.read((searchStart * bytesPerRow)..<((searchStart + tailHeight) * bytesPerRow), into: &window)
        if let row = PixelFrame.containedRow(
            in: window, width: outputWidth, height: tailHeight, matching: contentFrame
        ) {
            let top = searchStart + row - fixedTopRows
            if shift == 0, top >= 0, top + pixelFrame.height <= totalPixelHeight, top != viewportTop {
                let movement = top - viewportTop
                viewportTop = top
                self.previousAcceptedFrame = pixelFrame
                return progress(state: .retracing, verticalDisplacement: movement, confidence: 1)
            }
            return progress(state: .historicalRepeat, confidence: 1)
        }
        if historical { return progress(state: .historicalRepeat, confidence: 1) }
        if searchStart != tailStart {
            try rows.read((tailStart * bytesPerRow)..<end, into: &window)
            if PixelFrame.containedRow(in: window, width: outputWidth, height: tailHeight, matching: contentFrame) != nil {
                return progress(state: .historicalRepeat, confidence: 1)
            }
        }

        let preferredOverlap = expectedPixelShift.map { max(1, contentFrame.height - Int(clamping: $0.magnitude)) }
            ?? PixelFrame.preferredOverlap(for: pixelFrame.height - fixedBottomRows, fixedTopRows: fixedTopRows)
        let appendCandidate = PixelFrame.verticalOverlap(
            betweenPreviousPixels: window,
            previousWidth: outputWidth,
            previousHeight: tailHeight,
            and: contentFrame,
            preferredOverlap: preferredOverlap
        )
        let headHeight = min(outputContentHeight, fixedTopRows + contentFrame.height)
        if tailHeight != outputContentHeight {
            try rows.read(0..<(headHeight * bytesPerRow), into: &window)
        }
        let prependCandidate = PixelFrame.verticalPrependOverlap(
            betweenPreviousPixels: window,
            previousWidth: outputWidth,
            previousHeight: headHeight,
            fixedTopRows: fixedTopRows,
            and: contentFrame,
            preferredOverlap: preferredOverlap
        )

        if let appendCandidate, appendCandidate.isBetter(than: prependCandidate) {
            let distance = contentFrame.height - appendCandidate.overlap
            return try extend(with: pixelFrame, fingerprint: fingerprint, displacement: distance,
                              fixedRows: fixedBottomRows, confidence: appendCandidate.confidence,
                              expectedPixelShift: expectedPixelShift)
        }
        if let prependCandidate {
            let distance = prependCandidate.overlap - contentFrame.height
            return try extend(with: pixelFrame, fingerprint: fingerprint, displacement: distance,
                              fixedRows: fixedTopRows, confidence: prependCandidate.confidence,
                              expectedPixelShift: expectedPixelShift)
        }

        return progress(state: .unreliableOverlap)
    }

    // Scale the accepted pixels directly. No second overlap decision or full-size copy.
    public func makePreview(maximumWidth: Int, maximumHeight: Int) throws -> CGImage {
        guard outputWidth > 0, totalPixelHeight > 0 else {
            throw ScrollingScreenshotStitchingError.insufficientFrames
        }
        let scale = min(1, Double(maximumWidth) / Double(outputWidth),
                        Double(maximumHeight) / Double(totalPixelHeight))
        let width = max(1, Int((Double(outputWidth) * scale).rounded()))
        let height = max(1, Int((Double(totalPixelHeight) * scale).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw ScrollingScreenshotStitchingError.outputEncodingFailed }

        var target = vImage_Buffer(data: context.data, height: vImagePixelCount(height),
                                   width: vImagePixelCount(width), rowBytes: context.bytesPerRow)
        // Cache at most one quarter of the full-resolution pixel count.
        let reducedWidth = outputWidth / 4
        let result: vImage_Error
        if width <= reducedWidth {
            try updatePreviewRows(width: reducedWidth)
            result = previewRows.withUnsafeMutableBytes { bytes in
                var source = vImage_Buffer(data: bytes.baseAddress, height: vImagePixelCount(totalPixelHeight),
                                           width: vImagePixelCount(reducedWidth), rowBytes: reducedWidth * 4)
                return vImageScale_ARGB8888(&source, &target, nil, vImage_Flags(kvImageNoFlags))
            }
        } else {
            try rows.read(0..<rows.count, into: &window)
            result = window.withUnsafeMutableBytes { bytes in
                var source = vImage_Buffer(data: bytes.baseAddress, height: vImagePixelCount(totalPixelHeight),
                                           width: vImagePixelCount(outputWidth), rowBytes: outputWidth * 4)
                return vImageScale_ARGB8888(&source, &target, nil, vImage_Flags(kvImageNoFlags))
            }
        }
        guard result == kvImageNoError, let image = context.makeImage() else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }
        return image
    }

    // Store one reduced row per source row, so odd scroll distances never
    // accumulate rounding errors. Only the newly exposed edge needs resampling.
    private func updatePreviewRows(width: Int) throws {
        guard cachedHeight != totalPixelHeight else { return }
        let stride = width * PixelFrame.bytesPerPixel
        let delta = totalPixelHeight - cachedHeight
        let top = changedEdge.top
        let count = cachedHeight == 0 ? totalPixelHeight : changedEdge.rows
        let start = top ? 0 : totalPixelHeight - count
        if cachedHeight == 0 {
            previewRows.removeAll(keepingCapacity: true)
        }
        previewRows.insert(contentsOf: repeatElement(0, count: delta * stride), at: top ? 0 : previewRows.count)
        let sourceStride = outputWidth * PixelFrame.bytesPerPixel
        cachedHeight = 0
        let blockRows = max(1, 1_048_576 / sourceStride)
        for row in Swift.stride(from: start, to: start + count, by: blockRows) {
            let blockHeight = min(blockRows, start + count - row)
            try rows.read((row * sourceStride)..<((row + blockHeight) * sourceStride), into: &window)
            let result = window.withUnsafeMutableBytes { pixels in
                previewRows.withUnsafeMutableBytes { reduced in
                    var source = vImage_Buffer(
                        data: pixels.baseAddress, height: vImagePixelCount(blockHeight),
                        width: vImagePixelCount(outputWidth), rowBytes: sourceStride
                    )
                    var target = vImage_Buffer(
                        data: reduced.baseAddress?.advanced(by: row * stride), height: vImagePixelCount(blockHeight),
                        width: vImagePixelCount(width), rowBytes: stride
                    )
                    return vImageScale_ARGB8888(&source, &target, nil, vImage_Flags(kvImageNoFlags))
                }
            }
            guard result == kvImageNoError else {
                throw ScrollingScreenshotStitchingError.outputEncodingFailed
            }
        }
        cachedHeight = totalPixelHeight
    }

    // Quick Access center-crops its card. Keep more horizontal detail than the
    // side preview, without reading the entire original for a taller thumbnail.
    public func makeCardPreview(maximumWidth: Int) throws -> CGImage {
        try makePreview(maximumWidth: min(maximumWidth, max(1, outputWidth / 4)), maximumHeight: 8_192)
    }

    public func makePNGData() throws -> Data {
        guard totalPixelHeight > 0 else { throw ScrollingScreenshotStitchingError.insufficientFrames }
        window = []
        previewRows = []
        cachedHeight = 0
        return try ScrollingPNGEncoder.encode(rows, width: outputWidth, height: totalPixelHeight)
    }

    public func makeImage() throws -> CGImage {
        guard outputWidth > 0,
              totalPixelHeight > 0,
              rows.count > 0 else {
            throw ScrollingScreenshotStitchingError.insufficientFrames
        }

        // The provider owns the snapshot, including while a later retry mutates the canvas.
        var snapshot = Data(capacity: rows.count)
        try rows.forEachBlock { snapshot.append(contentsOf: $0) }
        guard let provider = CGDataProvider(data: snapshot as CFData),
              let image = CGImage(
                width: outputWidth, height: totalPixelHeight,
                bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: outputWidth * PixelFrame.bytesPerPixel,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }
        return image
    }

    // A return can land between earlier snapshots, far from the canvas tail.
    // Read all candidate intersections once, excluding the fixed header and footer.
    private func retracedShift(matching content: PixelFrame, candidates: [Int], top: Int, bottom: Int) throws -> Int? {
        let offsets = candidates.filter { abs($0) <= content.height / 2 }
        guard let first = offsets.min(), let last = offsets.max() else { return nil }
        let stride = outputWidth * PixelFrame.bytesPerPixel
        let origin = viewportTop + top
        let lower = max(top, origin + first)
        let upper = min(totalPixelHeight - bottom, origin + last + content.height)
        try rows.read((lower * stride)..<(upper * stride), into: &window)
        for candidate in offsets {
            let start = origin + candidate
            let from = max(lower, start)
            let to = min(upper, start + content.height)
            let source = ((from - lower) * stride)..<((to - lower) * stride)
            let target = ((from - start) * stride)..<((to - start) * stride)
            if window[source].elementsEqual(content.pixels[target]) { return candidate }
        }
        return nil
    }

    private func advance(
        with frame: PixelFrame, fingerprint: PixelFrameFingerprint, shift: Int,
        covered: Int, fixedRows: Int, confidence: Double
    ) throws -> ScrollingScreenshotIngestResult {
        // A single step can cross the old boundary. Only store the exposed strip.
        if abs(shift) <= covered {
            viewportTop += shift
            previousAcceptedFrame = frame
            return progress(state: .retracing, verticalDisplacement: shift, confidence: confidence)
        }
        let extra = shift.signum() * (abs(shift) - covered)
        return try extend(with: frame, fingerprint: fingerprint, displacement: extra,
                          fixedRows: fixedRows, confidence: confidence, viewportShift: shift)
    }

    private func extend(
        with frame: PixelFrame, fingerprint: PixelFrameFingerprint,
        displacement: Int, fixedRows: Int, confidence: Double, expectedPixelShift: Int? = nil,
        viewportShift: Int? = nil
    ) throws -> ScrollingScreenshotIngestResult {
        // Repeating rows can produce plausible matches a whole page away. A single
        // outstanding pixel wheel step cannot justify reversing or skipping that far.
        let count = abs(displacement)
        if let expectedPixelShift,
           displacement.signum() != expectedPixelShift.signum() || (count + 3) / 4 > expectedPixelShift.magnitude {
            return progress(state: .unreliableOverlap)
        }
        // A jump to the opposite end can bypass the previous viewport entirely.
        // Require the stricter contained-frame tolerance for that distant edge.
        let covered = displacement < 0 ? viewportTop : totalPixelHeight - frame.height - viewportTop
        if expectedPixelShift == nil, viewportShift == nil, covered >= frame.height,
           confidence < 1 - PixelFrame.maximumAverageContainedChannelDifference / PixelFrame.maximumAverageChannelDifference {
            return progress(state: .unreliableOverlap)
        }
        // A narrow blank strip between list rows is not proof of page overlap.
        if frame.height >= 128, count > frame.height * 4 / 5 {
            return progress(state: .unreliableOverlap)
        }
        let nextHeight = totalPixelHeight + count
        try validateCanvasSize(width: outputWidth, height: nextHeight)
        let stride = outputWidth * PixelFrame.bytesPerPixel
        if displacement < 0 {
            let start = fixedRows * stride
            try rows.replace(start..<start, with: frame.pixels[start..<(start + count * stride)])
        } else {
            let end = (totalPixelHeight - fixedRows) * stride
            try rows.replace(end..<rows.count, with: frame.pixels.suffix((count + fixedRows) * stride))
        }
        viewportTop = displacement < 0 ? 0 : nextHeight - frame.height
        changedEdge = (displacement < 0, count + fixedRows)
        accept(frame, outputHeight: nextHeight, fingerprint: fingerprint)
        return progress(state: .appended, appendedPixelHeight: count,
                        verticalDisplacement: viewportShift ?? displacement, confidence: confidence)
    }

    private func validateCanvasSize(width: Int, height: Int) throws {
        let (pixelCount, pixelOverflow) = width.multipliedReportingOverflow(by: height)
        let (byteCount, byteOverflow) = pixelCount.multipliedReportingOverflow(by: PixelFrame.bytesPerPixel)
        guard !pixelOverflow,
              !byteOverflow,
              byteCount <= configuration.maximumCanvasBytes else {
            throw ScrollingScreenshotStitchingError.resourceLimitExceeded
        }
    }

    private func accept(
        _ frame: PixelFrame,
        outputHeight: Int,
        fingerprint: PixelFrameFingerprint
    ) {
        // A skipped preview leaves more than one edge to refresh. Rebuild on demand.
        if cachedHeight != totalPixelHeight { cachedHeight = 0 }
        totalPixelHeight = outputHeight
        previousAcceptedFrame = frame
        hasScrollProgress = true
        historicalFingerprints.append(fingerprint)
        if historicalFingerprints.count > configuration.maximumHistoricalFingerprints {
            historicalFingerprints.removeFirst(
                historicalFingerprints.count - configuration.maximumHistoricalFingerprints
            )
        }
    }

    private func rememberFingerprint(of frame: PixelFrame) {
        historicalFingerprints = [PixelFrameFingerprint(frame)]
    }

    private func progress(
        state: ScrollingScreenshotIngestState,
        appendedPixelHeight: Int = 0,
        verticalDisplacement: Int? = nil,
        confidence: Double = 0
    ) -> ScrollingScreenshotIngestResult {
        ScrollingScreenshotIngestResult(
            state: state,
            appendedPixelHeight: appendedPixelHeight,
            totalPixelHeight: totalPixelHeight,
            verticalDisplacement: verticalDisplacement,
            confidence: confidence
        )
    }
}

public final class ScrollingScreenshotStitcher {
    public init() {}

    public func stitch(_ frames: [ScrollingScreenshotFrame]) throws -> CGImage {
        try stitch(frames, maximumSkippedFrames: 0, requiresRecentFrame: false)
    }

    public func stitchRecovering(
        _ frames: [ScrollingScreenshotFrame],
        maximumSkippedFrames: Int
    ) throws -> CGImage {
        try stitch(
            frames,
            maximumSkippedFrames: max(0, maximumSkippedFrames),
            requiresRecentFrame: true
        )
    }

    private func stitch(
        _ frames: [ScrollingScreenshotFrame],
        maximumSkippedFrames: Int,
        requiresRecentFrame: Bool
    ) throws -> CGImage {
        guard frames.count >= 2 else {
            throw ScrollingScreenshotStitchingError.insufficientFrames
        }

        var acceptedFrames: [(sourceIndex: Int, frame: PixelFrame)] = []
        var resolvedSourceIndexes: Set<Int> = []
        for (sourceIndex, frame) in try frames.map(PixelFrame.init).enumerated() {
            guard !acceptedFrames.isEmpty else {
                acceptedFrames.append((sourceIndex, frame))
                resolvedSourceIndexes.insert(sourceIndex)
                continue
            }

            // A page can jump back to an earlier position after reaching its end.
            // Deduplicating only the adjacent sample lets that entire cycle be appended again.
            if acceptedFrames.contains(where: { $0.frame.hasSamePixels(as: frame) }) {
                resolvedSourceIndexes.insert(sourceIndex)
                continue
            }

            acceptedFrames.append((sourceIndex, frame))
        }

        guard acceptedFrames.count >= 2 else {
            throw ScrollingScreenshotStitchingError.noScrollProgress
        }

        var outputPixels = acceptedFrames[0].frame.pixels
        var outputHeight = acceptedFrames[0].frame.height
        let outputWidth = acceptedFrames[0].frame.width
        var previousResolvedFrame = acceptedFrames[0].frame
        var skippedFrameCount = 0
        var hasOutputProgress = false

        for acceptedFrame in acceptedFrames.dropFirst() {
            let originalFrame = acceptedFrame.frame
            guard originalFrame.width == outputWidth else {
                guard skippedFrameCount < maximumSkippedFrames else {
                    throw ScrollingScreenshotStitchingError.noReliableOverlap
                }
                skippedFrameCount += 1
                continue
            }

            let fixedTopRows = previousResolvedFrame.commonTopRowCount(with: originalFrame)
            let frame = originalFrame.droppingTopRows(fixedTopRows)
            if PixelFrame.containedRow(in: outputPixels, width: outputWidth, height: outputHeight, matching: frame) != nil {
                previousResolvedFrame = originalFrame
                resolvedSourceIndexes.insert(acceptedFrame.sourceIndex)
                continue
            }

            let preferredOverlap = PixelFrame.preferredOverlap(for: originalFrame.height, fixedTopRows: fixedTopRows)
            let appendCandidate = PixelFrame.verticalOverlap(
                betweenPreviousPixels: outputPixels,
                previousWidth: outputWidth,
                previousHeight: outputHeight,
                and: frame,
                preferredOverlap: preferredOverlap
            )

            let prependCandidate = PixelFrame.verticalPrependOverlap(
                betweenPreviousPixels: outputPixels,
                previousWidth: outputWidth,
                previousHeight: outputHeight,
                fixedTopRows: fixedTopRows,
                and: frame,
                preferredOverlap: preferredOverlap
            )

            if let appendCandidate,
               appendCandidate.isBetter(than: prependCandidate) {
                outputPixels.append(contentsOf: frame.pixels(fromRow: appendCandidate.overlap))
                outputHeight += frame.height - appendCandidate.overlap
                previousResolvedFrame = originalFrame
                resolvedSourceIndexes.insert(acceptedFrame.sourceIndex)
                hasOutputProgress = true
                continue
            }

            if let prependCandidate {
                outputPixels = PixelFrame.prepending(
                    frame.pixels(upToRow: frame.height - prependCandidate.overlap),
                    to: outputPixels,
                    width: outputWidth,
                    fixedTopRows: fixedTopRows
                )
                outputHeight += frame.height - prependCandidate.overlap
                previousResolvedFrame = originalFrame
                resolvedSourceIndexes.insert(acceptedFrame.sourceIndex)
                hasOutputProgress = true
                continue
            }

            guard skippedFrameCount < maximumSkippedFrames else {
                throw ScrollingScreenshotStitchingError.noReliableOverlap
            }
            skippedFrameCount += 1
        }

        guard hasOutputProgress else {
            throw ScrollingScreenshotStitchingError.noScrollProgress
        }

        if requiresRecentFrame {
            let recentStartIndex = max(0, frames.count - 2)
            guard (recentStartIndex..<frames.count).contains(where: resolvedSourceIndexes.contains) else {
                throw ScrollingScreenshotStitchingError.noReliableOverlap
            }
        }

        return try makeImage(width: outputWidth, height: outputHeight, pixels: &outputPixels)
    }

    private func makeImage(width: Int, height: Int, pixels: inout [UInt8]) throws -> CGImage {
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * PixelFrame.bytesPerPixel,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
            let image = context.makeImage()
        else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }

        return image
    }
}

private struct PixelFrame {
    static let bytesPerPixel = 4
    static let maximumAverageChannelDifference: Double = 6
    static let maximumAverageIdenticalChannelDifference: Double = 2
    static let maximumAverageContainedChannelDifference: Double = 2
    static let meaningfulPixelDifference = 16
    static let maximumIdenticalFrameChangedPixelFraction = 0.00005
    static let maximumContainedFrameChangedPixelFraction = 0.00005
    static let candidateDifferenceTieTolerance: Double = 0.25
    static let expectedScrollFraction: Double = 0.45

    let width: Int
    let height: Int
    let pixels: [UInt8]

    init(_ frame: ScrollingScreenshotFrame) throws {
        width = frame.image.width
        height = frame.image.height
        let bytesPerRow = width * Self.bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }

        context.draw(frame.image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.pixels = pixels
    }

    init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    // A blinking caret or hover animation can make a stationary, periodic list
    // look like a perfect match one period away. Keep the last accepted anchor
    // until changes extend beyond a small patch in either dimension.
    func hasOnlyLocalChanges(comparedTo other: PixelFrame) -> Bool {
        guard width == other.width, height == other.height, width >= 128, height >= 128 else {
            return false
        }
        var minX = width, maxX = 0, minY = height
        for row in 0..<height {
            let start = row * width * Self.bytesPerPixel
            let range = start..<(start + width * Self.bytesPerPixel)
            if pixels[range].elementsEqual(other.pixels[range]) { continue }
            for column in 0..<width {
                let offset = start + column * Self.bytesPerPixel
                for channel in offset..<(offset + 3) {
                    guard abs(Int(pixels[channel]) - Int(other.pixels[channel])) > Self.meaningfulPixelDifference else {
                        continue
                    }
                    minX = min(minX, column)
                    maxX = max(maxX, column)
                    minY = min(minY, row)
                    if maxX - minX > width / 5 || row - minY > height / 5 { return false }
                    break
                }
            }
        }
        return minY < height
    }

    // Estimate manual motion against the last accepted viewport, before trimming
    // margins or comparing with distant canvas edges. Verify the winner in RGB.
    func manualShift(to next: PixelFrame) -> Int? {
        guard width == next.width, height == next.height, width >= 128, height >= 128 else { return nil }
        let limit = min(height / 2, 512)
        var bestError = Double.infinity
        var bestShift = 0
        let gutter = width / 25
        let xStep = max(1, width / 32)
        let yStep = max(1, height / 64)
        for shift in -limit...limit {
            let overlap = height - abs(shift)
            var error = 0, samples = 0
            for y in stride(from: 0, to: overlap, by: yStep) {
                let old = (y + max(0, shift)) * width
                let new = (y + max(0, -shift)) * width
                for x in stride(from: gutter, to: width - gutter, by: xStep) {
                    let a = pixels[(old + x) * Self.bytesPerPixel + 1]
                    let b = next.pixels[(new + x) * Self.bytesPerPixel + 1]
                    error += abs(Int(a) - Int(b))
                    samples += 1
                }
            }
            let mean = Double(error) / Double(samples)
            if mean < bestError || (mean == bestError && abs(shift) < abs(bestShift)) {
                bestError = mean
                bestShift = shift
            }
        }
        return bestShift == 0 ? nil : bestShift
    }

    // A wheel delta is a hypothesis, not a measurement. Require matching detail
    // across the viewport and substantially less error than a stationary frame.
    // Ignore narrow scrollbar gutters and small hover tint changes.
    func confidence(forShift shift: Int, to next: PixelFrame) -> Double? {
        guard width == next.width, height == next.height, width >= 128, height >= 128,
              shift != 0, shift.magnitude <= height / 2 else { return nil }
        let overlap = height - abs(shift)
        let gutter = width / 25
        let xStep = max(1, width / 128)
        let yStep = max(1, overlap / 256)
        var evidence = 0, faintEvidence = 0
        var hasStationaryBand = false
        var worstErrorRate = 0.0
        var totalShifted = 0, totalStationary = 0, totalSamples = 0
        var shiftedError = 0, stationaryError = 0
        for band in 0..<8 {
            let priorMoved = shiftedError, priorStill = stationaryError
            var stationary = 0, shifted = 0, samples = 0, strongMismatch = 0
            for y in stride(from: band * overlap / 8, to: (band + 1) * overlap / 8, by: yStep) {
                let old = (y + max(0, shift)) * width
                let new = (y + max(0, -shift)) * width
                for x in stride(from: gutter, to: width - gutter, by: xStep) {
                    let a = (old + x) * Self.bytesPerPixel
                    let b = (new + x) * Self.bytesPerPixel
                    for channel in 0..<3 {
                        let value = Int(next.pixels[b + channel])
                        let moved = abs(Int(pixels[a + channel]) - value)
                        let still = abs(Int(pixels[b + channel]) - value)
                        shiftedError += moved
                        stationaryError += still
                        if moved > 24 { shifted += 1 }
                        if moved > 32 { strongMismatch += 1 }
                        if still > 24 { stationary += 1 }
                    }
                    samples += 3
                }
            }
            // A small repaint in one band can exceed the normal 2% limit.
            // Never ignore a large mismatch or a band that clearly stayed fixed.
            guard shifted * 100 <= samples * 12 else { return nil }
            if shifted * 50 > samples, shifted > stationary * 2 {
                guard strongMismatch * 1000 <= samples else { return nil }
                hasStationaryBand = true
            }
            totalShifted += shifted
            totalStationary += stationary
            totalSamples += samples
            if stationary * 100 >= samples, stationary > shifted * 5 { evidence += 1 }
            // Pale images can move across most bands without any edges
            // crossing the 24-level threshold. Count only decisive local wins.
            let stillError = stationaryError - priorStill
            if stillError * 10 >= samples, stillError > (shiftedError - priorMoved) * 8 {
                faintEvidence += 1
            }
            worstErrorRate = max(worstErrorRate, Double(shifted) / Double(samples))
        }
        // A translucent watermark may stay fixed over moving content.
        if faintEvidence >= 4, worstErrorRate <= 0.10, shiftedError <= totalSamples,
           stationaryError * 2 > shiftedError * 3 { return 1 - worstErrorRate }

        guard !hasStationaryBand else { return nil }
        if evidence >= 4, worstErrorRate <= 0.02 { return 1 - worstErrorRate }
        // Sparse chat text needs positive evidence in multiple bands and a
        // stronger whole-frame win over the stationary hypothesis.
        if evidence >= 2, worstErrorRate <= 0.06, totalShifted * 100 <= totalSamples,
           totalStationary > totalShifted * 8 { return 1 - worstErrorRate }

        // Dense text can repaint many antialiased edges by a few shades.
        // Require broad support and low absolute error before trusting the step.
        guard evidence >= 3, shiftedError <= totalSamples * 2,
              stationaryError > shiftedError * 8 else { return nil }
        return 1 - worstErrorRate
    }

    func hasSamePixels(as otherFrame: PixelFrame) -> Bool {
        guard width == otherFrame.width,
              height == otherFrame.height else {
            return false
        }

        if pixels == otherFrame.pixels { return true }
        return Self.regionsAreNearlyIdentical(
            pixels,
            startRow: 0,
            to: otherFrame.pixels,
            otherStartRow: 0,
            rowCount: height,
            width: width,
            maximumAverageDifference: Self.maximumAverageIdenticalChannelDifference,
            maximumChangedPixelFraction: Self.maximumIdenticalFrameChangedPixelFraction
        )
    }

    static func verticalOverlap(
        betweenPreviousPixels previousPixels: [UInt8],
        previousWidth: Int,
        previousHeight: Int,
        and nextFrame: PixelFrame,
        preferredOverlap: Int? = nil
    ) -> OverlapCandidate? {
        guard previousWidth == nextFrame.width else {
            return nil
        }

        let maximumOverlap = min(previousHeight, nextFrame.height) - 1
        guard maximumOverlap > 0 else {
            return nil
        }
        let minimumOverlap = min(
            maximumOverlap,
            max(1, nextFrame.height / 20)
        )

        let candidateOverlaps = prioritizedOverlaps(
            previousPixels: previousPixels,
            previousStartRow: max(0, previousHeight - maximumOverlap),
            previousHeight: maximumOverlap,
            nextPixels: nextFrame.pixels,
            nextStartRow: 0,
            nextHeight: nextFrame.height,
            width: previousWidth,
            minimumOverlap: minimumOverlap,
            maximumOverlap: maximumOverlap,
            preferredOverlap: preferredOverlap
        )

        var bestCandidate: OverlapCandidate?
        for overlap in candidateOverlaps {
            guard rowsMatch(
                previousPixels,
                row: previousHeight - overlap,
                otherPixels: nextFrame.pixels,
                otherRow: 0,
                width: previousWidth
            ),
                rowsMatch(
                    previousPixels,
                    row: previousHeight - 1,
                    otherPixels: nextFrame.pixels,
                    otherRow: overlap - 1,
                    width: previousWidth
                )
            else {
                continue
            }

            let difference = averageChannelDifference(
                from: previousPixels,
                startRow: previousHeight - overlap,
                to: nextFrame.pixels,
                otherStartRow: 0,
                rowCount: overlap,
                width: previousWidth
            )
            guard difference <= Self.maximumAverageChannelDifference else {
                continue
            }

            let candidate = OverlapCandidate(
                overlap: overlap,
                difference: difference,
                preferredDistance: preferredOverlap.map { abs(overlap - $0) } ?? 0
            )
            if candidate.isBetter(than: bestCandidate) {
                bestCandidate = candidate
            }
        }

        return bestCandidate
    }

    static func verticalPrependOverlap(
        betweenPreviousPixels previousPixels: [UInt8],
        previousWidth: Int,
        previousHeight: Int,
        fixedTopRows: Int,
        and nextFrame: PixelFrame,
        preferredOverlap: Int? = nil
    ) -> OverlapCandidate? {
        guard previousWidth == nextFrame.width else {
            return nil
        }

        let contentStartRow = min(max(fixedTopRows, 0), previousHeight)
        let contentHeight = previousHeight - contentStartRow
        let maximumOverlap = min(contentHeight, nextFrame.height) - 1
        guard maximumOverlap > 0 else {
            return nil
        }
        let minimumOverlap = min(
            maximumOverlap,
            max(1, nextFrame.height / 20)
        )

        // Only the first viewport of the canvas can participate in a prepend.
        let candidateOverlaps = prioritizedOverlaps(
            previousPixels: nextFrame.pixels,
            previousStartRow: nextFrame.height - maximumOverlap,
            previousHeight: maximumOverlap,
            nextPixels: previousPixels,
            nextStartRow: contentStartRow,
            nextHeight: maximumOverlap,
            width: previousWidth,
            minimumOverlap: minimumOverlap,
            maximumOverlap: maximumOverlap,
            preferredOverlap: preferredOverlap
        )

        var bestCandidate: OverlapCandidate?
        for overlap in candidateOverlaps {
            guard rowsMatch(
                nextFrame.pixels,
                row: nextFrame.height - overlap,
                otherPixels: previousPixels,
                otherRow: contentStartRow,
                width: previousWidth
            ),
                rowsMatch(
                    nextFrame.pixels,
                    row: nextFrame.height - 1,
                    otherPixels: previousPixels,
                    otherRow: contentStartRow + overlap - 1,
                    width: previousWidth
                )
            else {
                continue
            }

            let difference = averageChannelDifference(
                from: nextFrame.pixels,
                startRow: nextFrame.height - overlap,
                to: previousPixels,
                otherStartRow: contentStartRow,
                rowCount: overlap,
                width: previousWidth
            )
            guard difference <= Self.maximumAverageChannelDifference else {
                continue
            }

            let candidate = OverlapCandidate(
                overlap: overlap,
                difference: difference,
                preferredDistance: preferredOverlap.map { abs(overlap - $0) } ?? 0
            )
            if candidate.isBetter(than: bestCandidate) {
                bestCandidate = candidate
            }
        }

        return bestCandidate
    }

    static func preferredOverlap(for originalHeight: Int, fixedTopRows: Int) -> Int? {
        let scrolledRows = max(1, Int((Double(originalHeight) * expectedScrollFraction).rounded()))
        let overlap = originalHeight - fixedTopRows - scrolledRows
        guard overlap > 0 else {
            return nil
        }

        return overlap
    }

    private static func prioritizedOverlaps(
        previousPixels: [UInt8],
        previousStartRow: Int,
        previousHeight: Int,
        nextPixels: [UInt8],
        nextStartRow: Int,
        nextHeight: Int,
        width: Int,
        minimumOverlap: Int,
        maximumOverlap: Int,
        preferredOverlap: Int?
    ) -> [Int] {
        let previousSignatures = rowSignatures(
            in: previousPixels,
            width: width,
            startRow: previousStartRow,
            rowCount: previousHeight
        )
        let nextSignatures = rowSignatures(
            in: nextPixels,
            width: width,
            startRow: nextStartRow,
            rowCount: nextHeight
        )
        guard previousSignatures.count >= maximumOverlap,
              nextSignatures.count >= maximumOverlap else {
            return Array(stride(from: maximumOverlap, through: minimumOverlap, by: -1))
        }

        var ranked: [RowSignatureOverlapCandidate] = []
        for overlap in minimumOverlap...maximumOverlap {
            let previousOffset = previousSignatures.count - overlap
            var totalDifference = 0
            for row in 0..<overlap {
                totalDifference += previousSignatures[previousOffset + row]
                    .difference(from: nextSignatures[row])
            }
            let candidate = RowSignatureOverlapCandidate(
                overlap: overlap,
                averageDifference: Double(totalDifference) / Double(overlap),
                preferredDistance: preferredOverlap.map { abs(overlap - $0) } ?? 0
            )
            ranked.append(candidate)
        }

        ranked.sort()
        var selected = ranked.prefix(maximumDetailedOverlapCandidates).map(\.overlap)
        if let preferredOverlap {
            selected.append(min(max(preferredOverlap, minimumOverlap), maximumOverlap))
        }
        return Array(Set(selected)).sorted(by: >)
    }

    private static func rowSignatures(
        in pixels: [UInt8],
        width: Int,
        startRow: Int,
        rowCount: Int
    ) -> [RowSignature] {
        guard width > 0,
              startRow >= 0,
              rowCount > 0,
              (startRow + rowCount) * width * bytesPerPixel <= pixels.count else {
            return []
        }

        let bytesPerRow = width * bytesPerPixel
        return pixels.withUnsafeBufferPointer { buffer in
            (0..<rowCount).map { relativeRow in
                let rowStart = (startRow + relativeRow) * bytesPerRow
                var sum = SIMD4<UInt64>.zero
                // Four independent channel sums. Each is bounded by 255 × image width.
                for column in 0..<width {
                    let offset = rowStart + column * bytesPerPixel
                    sum &+= SIMD4(UInt64(buffer[offset]), UInt64(buffer[offset + 1]),
                                  UInt64(buffer[offset + 2]), UInt64(buffer[offset + 3]))
                }
                return RowSignature(
                    red: Int(sum.x) / width,
                    green: Int(sum.y) / width,
                    blue: Int(sum.z) / width,
                    alpha: Int(sum.w) / width
                )
            }
        }
    }

    func commonTopRowCount(with otherFrame: PixelFrame) -> Int {
        guard width == otherFrame.width else {
            return 0
        }

        let maximumRows = min(height, otherFrame.height) - 1
        guard maximumRows > 0 else {
            return 0
        }

        var commonRows = 0
        for row in 0..<maximumRows {
            if Self.averageChannelDifference(
                from: pixels,
                startRow: row,
                to: otherFrame.pixels,
                otherStartRow: row,
                rowCount: 1,
                width: width
            ) <= Self.maximumAverageIdenticalChannelDifference {
                commonRows += 1
            } else {
                break
            }
        }

        return commonRows
    }

    func commonBottomRowCount(with otherFrame: PixelFrame) -> Int {
        guard width == otherFrame.width else {
            return 0
        }

        let maximumRows = min(height, otherFrame.height) - 1
        guard maximumRows > 0 else {
            return 0
        }

        var commonRows = 0
        for offset in 0..<maximumRows {
            let row = height - offset - 1
            let otherRow = otherFrame.height - offset - 1
            if Self.averageChannelDifference(
                from: pixels,
                startRow: row,
                to: otherFrame.pixels,
                otherStartRow: otherRow,
                rowCount: 1,
                width: width
            ) <= Self.maximumAverageIdenticalChannelDifference {
                commonRows += 1
            } else {
                break
            }
        }
        return commonRows
    }

    func droppingTopRows(_ rowCount: Int) -> PixelFrame {
        guard rowCount > 0, rowCount < height else {
            return self
        }

        return PixelFrame(
            width: width,
            height: height - rowCount,
            pixels: pixels(fromRow: rowCount)
        )
    }

    func droppingEdgeRows(top: Int, bottom: Int) -> PixelFrame {
        let topRowCount = min(max(top, 0), height)
        let bottomRowCount = min(max(bottom, 0), height - topRowCount)
        let remainingHeight = height - topRowCount - bottomRowCount
        guard remainingHeight > 0 else {
            return PixelFrame(width: width, height: 0, pixels: [])
        }

        let bytesPerRow = width * Self.bytesPerPixel
        let startOffset = topRowCount * bytesPerRow
        let endOffset = startOffset + remainingHeight * bytesPerRow
        return PixelFrame(
            width: width,
            height: remainingHeight,
            pixels: Array(pixels[startOffset..<endOffset])
        )
    }

    static func containedRow(
        in previousPixels: [UInt8],
        width: Int,
        height: Int,
        matching otherFrame: PixelFrame
    ) -> Int? {
        guard width == otherFrame.width,
              otherFrame.height <= height else {
            return nil
        }

        let searchHeight = min(height, otherFrame.height * 3)
        let firstSearchRow = height - searchHeight
        let maximumStartRow = height - otherFrame.height
        guard firstSearchRow <= maximumStartRow else {
            return nil
        }

        for startRow in firstSearchRow...maximumStartRow {
            guard rowsMatch(
                previousPixels,
                row: startRow,
                otherPixels: otherFrame.pixels,
                otherRow: 0,
                width: width
            ),
                rowsMatch(
                    previousPixels,
                    row: startRow + otherFrame.height - 1,
                    otherPixels: otherFrame.pixels,
                    otherRow: otherFrame.height - 1,
                    width: width
                ),
                rowsMatch(
                    previousPixels,
                    row: startRow + otherFrame.height / 2,
                    otherPixels: otherFrame.pixels,
                    otherRow: otherFrame.height / 2,
                    width: width
                )
            else {
                continue
            }

            if regionsAreNearlyIdentical(
                previousPixels,
                startRow: startRow,
                to: otherFrame.pixels,
                otherStartRow: 0,
                rowCount: otherFrame.height,
                width: width,
                maximumAverageDifference: Self.maximumAverageContainedChannelDifference,
                maximumChangedPixelFraction: Self.maximumContainedFrameChangedPixelFraction
            ) {
                return startRow
            }
        }

        return nil
    }

    func pixels(fromRow firstRow: Int) -> [UInt8] {
        let bytesPerRow = width * Self.bytesPerPixel
        let startOffset = firstRow * bytesPerRow
        guard startOffset < pixels.count else {
            return []
        }

        return Array(pixels[startOffset...])
    }

    func pixels(upToRow lastExcludedRow: Int) -> [UInt8] {
        let rowCount = min(max(lastExcludedRow, 0), height)
        guard rowCount > 0 else {
            return []
        }

        return Array(pixels[..<(rowCount * width * Self.bytesPerPixel)])
    }

    static func prepending(
        _ prependedPixels: [UInt8],
        to outputPixels: [UInt8],
        width: Int,
        fixedTopRows: Int
    ) -> [UInt8] {
        guard !prependedPixels.isEmpty else {
            return outputPixels
        }

        let fixedByteCount = min(max(fixedTopRows, 0) * width * bytesPerPixel, outputPixels.count)
        return Array(outputPixels[..<fixedByteCount])
            + prependedPixels
            + Array(outputPixels[fixedByteCount...])
    }

    private static func rowsMatch(
        _ firstPixels: [UInt8],
        row: Int,
        otherPixels: [UInt8],
        otherRow: Int,
        width: Int
    ) -> Bool {
        averageChannelDifference(
            from: firstPixels,
            startRow: row,
            to: otherPixels,
            otherStartRow: otherRow,
            rowCount: 1,
            width: width
        ) <= maximumAverageChannelDifference
    }

    private static func averageChannelDifference(
        from firstPixels: [UInt8],
        startRow: Int,
        to secondPixels: [UInt8],
        otherStartRow: Int,
        rowCount: Int,
        width: Int
    ) -> Double {
        guard startRow >= 0,
              otherStartRow >= 0,
              rowCount > 0 else {
            return .infinity
        }

        let bytesPerRow = width * Self.bytesPerPixel
        let startOffset = startRow * bytesPerRow
        let otherStartOffset = otherStartRow * bytesPerRow
        let byteCount = rowCount * bytesPerRow
        guard startOffset + byteCount <= firstPixels.count,
              otherStartOffset + byteCount <= secondPixels.count else {
            return .infinity
        }

        if firstPixels[startOffset..<(startOffset + byteCount)]
            .elementsEqual(secondPixels[otherStartOffset..<(otherStartOffset + byteCount)]) {
            return 0
        }
        var totalDifference = 0
        for offset in 0..<byteCount {
            totalDifference += abs(Int(firstPixels[startOffset + offset]) - Int(secondPixels[otherStartOffset + offset]))
        }

        return Double(totalDifference) / Double(byteCount)
    }

    private static func regionsAreNearlyIdentical(
        _ firstPixels: [UInt8],
        startRow: Int,
        to secondPixels: [UInt8],
        otherStartRow: Int,
        rowCount: Int,
        width: Int,
        maximumAverageDifference: Double,
        maximumChangedPixelFraction: Double
    ) -> Bool {
        guard startRow >= 0,
              otherStartRow >= 0,
              rowCount > 0 else {
            return false
        }

        let bytesPerRow = width * bytesPerPixel
        let startOffset = startRow * bytesPerRow
        let otherStartOffset = otherStartRow * bytesPerRow
        let byteCount = rowCount * bytesPerRow
        guard startOffset + byteCount <= firstPixels.count,
              otherStartOffset + byteCount <= secondPixels.count else {
            return false
        }

        let maximumTotalDifference = Int(maximumAverageDifference * Double(byteCount))
        let maximumChangedPixelCount = Int(Double(width * rowCount) * maximumChangedPixelFraction)
        var totalDifference = 0
        var changedPixelCount = 0
        for relativePixelOffset in stride(from: 0, to: byteCount, by: bytesPerPixel) {
            var hasMeaningfulDifference = false
            for channelOffset in 0..<bytesPerPixel {
                let firstIndex = startOffset + relativePixelOffset + channelOffset
                let secondIndex = otherStartOffset + relativePixelOffset + channelOffset
                let difference = abs(Int(firstPixels[firstIndex]) - Int(secondPixels[secondIndex]))
                totalDifference += difference
                hasMeaningfulDifference = hasMeaningfulDifference || difference > meaningfulPixelDifference
            }
            if totalDifference > maximumTotalDifference {
                return false
            }
            if hasMeaningfulDifference {
                changedPixelCount += 1
                if changedPixelCount > maximumChangedPixelCount {
                    return false
                }
            }
        }

        return true
    }

    struct OverlapCandidate {
        let overlap: Int
        let difference: Double
        let preferredDistance: Int

        var confidence: Double {
            max(0, min(1, 1 - difference / maximumAverageChannelDifference))
        }

        func isBetter(than other: OverlapCandidate?) -> Bool {
            guard let other else {
                return true
            }

            if difference + candidateDifferenceTieTolerance < other.difference {
                return true
            }

            if abs(difference - other.difference) <= candidateDifferenceTieTolerance {
                return preferredDistance < other.preferredDistance
            }

            return false
        }
    }

    private struct RowSignature {
        let red: Int
        let green: Int
        let blue: Int
        let alpha: Int

        func difference(from other: RowSignature) -> Int {
            abs(red - other.red)
                + abs(green - other.green)
                + abs(blue - other.blue)
                + abs(alpha - other.alpha)
        }
    }

    private struct RowSignatureOverlapCandidate: Comparable {
        let overlap: Int
        let averageDifference: Double
        let preferredDistance: Int

        static func < (lhs: RowSignatureOverlapCandidate, rhs: RowSignatureOverlapCandidate) -> Bool {
            if abs(lhs.averageDifference - rhs.averageDifference) > candidateDifferenceTieTolerance {
                return lhs.averageDifference < rhs.averageDifference
            }
            return lhs.preferredDistance < rhs.preferredDistance
        }
    }

    private static let maximumDetailedOverlapCandidates = 8
}

// A regular sampling grid can land entirely between lines of text.
// Hash every row for history, leaving near-duplicate checks to containedRow.
private struct PixelFrameFingerprint: Equatable {
    let width: Int
    let digest: Int

    init(_ frame: PixelFrame) {
        width = frame.width
        var hasher = Hasher()
        frame.pixels.withUnsafeBytes { hasher.combine(bytes: $0) }
        digest = hasher.finalize()
    }
}
