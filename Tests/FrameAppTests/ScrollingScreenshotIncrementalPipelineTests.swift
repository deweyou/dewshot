import os
import AppKit
import XCTest
@testable import FrameApp

final class ScrollingScreenshotIncrementalPipelineTests: XCTestCase {
    @MainActor
    func testManualStreamCoalescesFramesAndIgnoresLateCallbacksAfterStop() async throws {
        var notifications = 0
        let stream = ScrollingFrameStream { _ in notifications += 1 }
        func buffer(width: Int) throws -> CVPixelBuffer {
            var result: CVPixelBuffer?
            let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
            let status = CVPixelBufferCreate(nil, width, 32, kCVPixelFormatType_32BGRA, attributes, &result)
            XCTAssertEqual(status, kCVReturnSuccess)
            return try XCTUnwrap(result)
        }

        var initial: CVPixelBuffer? = try buffer(width: 32)
        weak var discarded = initial
        stream.offer(try XCTUnwrap(initial))
        initial = nil
        for width in 33...64 { stream.offer(try buffer(width: width)) }
        XCTAssertNil(discarded)
        await Task.yield()
        XCTAssertEqual(notifications, 1)
        XCTAssertEqual(stream.take()?.width, 64)
        XCTAssertNil(stream.take())
        stream.offer(try buffer(width: 32))
        stream.stop()
        stream.offer(try buffer(width: 32))
        await Task.yield()
        XCTAssertNil(stream.take())
        XCTAssertEqual(notifications, 1)
    }

    func testIngestCanRunFromDetachedBackgroundTask() async throws {
        let pipeline = UncheckedSendableBox(
            ScrollingScreenshotIncrementalPipeline(previewMaximumPixelWidth: 4)
        )
        let frame = try makeFrame(rows: [.red, .green, .blue, .yellow])

        let sample = try await Task.detached {
            try pipeline.value.ingest(frame)
        }.value

        XCTAssertEqual(sample.progress.state, .initialized)
        XCTAssertNotNil(sample.previewImage)
    }

    func testPendingPreviewFlushesWhenMotionStops() throws {
        let clock = OSAllocatedUnfairLock(initialState: 0.0)
        let pipeline = ScrollingScreenshotIncrementalPipeline(
            previewMaximumPixelWidth: 4, uptime: { clock.withLock { $0 } }
        )
        let second = try makeFrame(rows: [.blue, .yellow, .cyan, .magenta])
        _ = try pipeline.ingest(makeFrame(rows: [.red, .green, .blue, .yellow]))
        XCTAssertNil(try pipeline.ingest(second).previewImage)
        clock.withLock { $0 = 0.21 }
        XCTAssertEqual(try pipeline.ingest(second).previewImage?.size.height, 6)
        XCTAssertNil(try pipeline.ingest(second).previewImage)
    }

    func testAcceptedFramesProducePreviewAndFinishEncodesAcceptedCanvas() throws {
        let pipeline = ScrollingScreenshotIncrementalPipeline(previewMaximumPixelWidth: 4, uptime: { 0 })
        let first = try makeFrame(rows: [.red, .green, .blue, .yellow])
        let second = try makeFrame(rows: [.blue, .yellow, .cyan, .magenta])

        let initial = try pipeline.ingest(first)
        let appended = try pipeline.ingest(second)
        let output = try pipeline.finish(outputID: UUID())

        XCTAssertEqual(initial.progress.state, .initialized)
        XCTAssertNotNil(initial.previewImage)
        XCTAssertEqual(appended.progress.state, .appended)
        XCTAssertEqual(appended.progress.totalPixelHeight, 6)
        XCTAssertNil(appended.previewImage)
        XCTAssertEqual(output.scrollingPreview?.size.height, 6)
        XCTAssertFalse(output.pngData.isEmpty)
        XCTAssertEqual(output.image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.height, 6)
    }

    @MainActor
    func testRetinaPreviewAndDeferredClipboardKeepFullResolution() throws {
        let pipeline = ScrollingScreenshotIncrementalPipeline(previewMaximumPixelWidth: 4)
        let frame = try makeFrame(rows: [.red, .green, .blue, .yellow], width: 16)
        let sample = try pipeline.ingest(.init(image: frame.image, scale: 2, rect: frame.rect))
        let output = try pipeline.finish(outputID: UUID())
        XCTAssertTrue(output.previewImage === sample.previewImage)
        XCTAssertEqual(output.previewImage.size.width, 4)
        XCTAssertEqual(output.image.size, CGSize(width: 8, height: 2))
        let board = NSPasteboard(name: .init("FrameTests.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        try autoreleasepool { try ClipboardWriter(pasteboard: board).write(output) }
        XCTAssertEqual(board.data(forType: .png), output.pngData)
        let tiff = try XCTUnwrap(board.data(forType: .tiff))
        XCTAssertEqual(NSBitmapImageRep(data: tiff)?.pixelsWide, 16)
    }

    func testTallCardKeepsMoreDetailThanTheWholePageSidePreview() throws {
        let pipeline = ScrollingScreenshotIncrementalPipeline()
        let frame = try makeFrame(rows: Array(repeating: .green, count: 4000), width: 400)
        let sample = try pipeline.ingest(frame)
        let output = try pipeline.finish(outputID: UUID())
        XCTAssertEqual(sample.previewImage?.size, CGSize(width: 64, height: 640))
        XCTAssertEqual(output.previewImage.size, CGSize(width: 100, height: 1000))
        XCTAssertEqual(output.image.size, CGSize(width: 400, height: 4000))
    }

    func testRejectedSamplesIgnoreSmallRepaintsAndResetAfterRecovery() throws {
        let pipeline = ScrollingScreenshotIncrementalPipeline()
        let initial = try makeFrame(rows: Array(repeating: .red, count: 32), width: 48)
        _ = try pipeline.ingest(initial)
        let gap = try makeFrame(rows: Array(repeating: .white, count: 32), width: 48)
        let rejected = try pipeline.ingest(gap)
        XCTAssertEqual(rejected.progress.state, .unreliableOverlap)
        XCTAssertFalse(rejected.repeatedMismatch)
        XCTAssertTrue(try pipeline.ingest(gap).repeatedMismatch)

        var rows = Array(repeating: TestColor.white, count: 32)
        rows[14] = .black
        XCTAssertTrue(try pipeline.ingest(makeFrame(rows: rows, width: 48)).repeatedMismatch)
        rows[30] = .black
        XCTAssertFalse(try pipeline.ingest(makeFrame(rows: rows, width: 48)).repeatedMismatch)
        XCTAssertEqual(try pipeline.ingest(initial).progress.state, .noProgress)
        XCTAssertFalse(try pipeline.ingest(makeFrame(rows: rows, width: 48)).repeatedMismatch)
    }

    func testRejectedFramePreservesLastAcceptedPreviewAndFinalCanvas() throws {
        let pipeline = ScrollingScreenshotIncrementalPipeline(previewMaximumPixelWidth: 4)
        _ = try pipeline.ingest(try makeFrame(rows: [.red, .green, .blue, .yellow]))

        let rejected = try pipeline.ingest(
            try makeFrame(rows: [.white, .black, .cyan, .magenta])
        )
        let output = try pipeline.finish(outputID: UUID())

        XCTAssertEqual(rejected.progress.state, .unreliableOverlap)
        XCTAssertNil(rejected.previewImage)
        XCTAssertEqual(output.image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.height, 4)
    }

    private func makeFrame(rows: [TestColor], width: Int = 4) throws -> ScrollingScreenshotProcessingFrame {
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: rows.count * bytesPerRow)
        for (rowIndex, color) in rows.enumerated() {
            for column in 0..<width {
                let offset = rowIndex * bytesPerRow + column * bytesPerPixel
                pixels[offset] = color.r
                pixels[offset + 1] = color.g
                pixels[offset + 2] = color.b
                pixels[offset + 3] = 255
            }
        }
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: rows.count,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = context.makeImage() else {
            throw TestError.imageCreationFailed
        }
        return ScrollingScreenshotProcessingFrame(
            image: image,
            scale: 1,
            rect: CGRect(x: 10, y: 20, width: width, height: rows.count)
        )
    }
}

private struct TestColor {
    let r: UInt8
    let g: UInt8
    let b: UInt8

    static let red = TestColor(r: 255, g: 0, b: 0)
    static let green = TestColor(r: 0, g: 255, b: 0)
    static let blue = TestColor(r: 0, g: 0, b: 255)
    static let yellow = TestColor(r: 255, g: 255, b: 0)
    static let cyan = TestColor(r: 0, g: 255, b: 255)
    static let magenta = TestColor(r: 255, g: 0, b: 255)
    static let black = TestColor(r: 0, g: 0, b: 0)
    static let white = TestColor(r: 255, g: 255, b: 255)
}

private enum TestError: Error {
    case imageCreationFailed
}

private final class UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
