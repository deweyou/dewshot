import CoreGraphics
import ImageIO
import XCTest
@testable import FrameCore

final class ScrollingScreenshotAccumulatorTests: XCTestCase {
    func testPaleDetailsInShortViewportSurviveReversalAndUpwardExtension() throws {
        let width = 1572, height = 214
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let accumulator = ScrollingScreenshotAccumulator()
        func capture(_ offset: Int, prediction: Int) throws -> ScrollingScreenshotIngestResult {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(gray: 0.92, alpha: 1)
            for line in 0..<22 {
                context.fill(CGRect(x: 160, y: line * 19 - 80 + offset, width: 180 + line * 13, height: 4))
            }
            context.setFillColor(gray: 0.90, alpha: 1)
            context.fill(CGRect(x: 960, y: 85, width: 72, height: 12))
            let frame = ScrollingScreenshotFrame(image: try XCTUnwrap(context.makeImage()), scale: 2)
            return try accumulator.ingest(frame, expectedPixelShift: prediction)
        }

        _ = try capture(0, prediction: 0)
        XCTAssertEqual(try capture(20, prediction: 20).verticalDisplacement, 20)
        XCTAssertEqual(try capture(0, prediction: -24).state, .retracing)
        XCTAssertEqual(try capture(-20, prediction: -26).verticalDisplacement, -20)
        XCTAssertEqual(try capture(-20, prediction: -20).state, .noProgress)
        XCTAssertEqual(accumulator.totalPixelHeight, height + 40)
    }

    func testShortListManualScrollAndReturnOnlyAddNewRows() throws {
        let width = 452, height = 288
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: 1200, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(gray: 0.94, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: 1200))
        for i in 0..<9 {
            let y = i * 130
            context.setFillColor(gray: CGFloat(i) / 12, alpha: 1)
            context.fill(CGRect(x: 12, y: y + 28, width: 72, height: 72))
            context.fill(CGRect(x: 106, y: y + 68, width: 95 + i * 11, height: 24))
            context.fill(CGRect(x: 106, y: y + 32, width: 240 - i * 13, height: 16))
        }
        let page = try XCTUnwrap(context.makeImage())
        let accumulator = ScrollingScreenshotAccumulator()
        let path = Array(0...20) + Array((0..<20).reversed())
        for (index, step) in path.enumerated() {
            let area = CGRect(x: 0, y: 96 + step * 24, width: width, height: height)
            let image = try XCTUnwrap(page.cropping(to: area))
            let result = try accumulator.ingest(.init(image: image, scale: 2))
            XCTAssertEqual(result.totalPixelHeight, height + min(index, 20) * 24)
            if index > 0 { XCTAssertEqual(result.verticalDisplacement, index <= 20 ? 24 : -24) }
            if index > 20 { XCTAssertEqual(result.state, .retracing) }
        }
    }

    func testSmallStepsAcrossFeedWithHoverAndScrollbar() throws {
        let width = 320, height = 480
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: 1600, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: 1600))
        for i in 0..<20 {
            context.setFillColor(gray: CGFloat(i % 7) / 10, alpha: 1)
            context.fill(CGRect(x: 12, y: i * 80 + 18, width: 44, height: 44))
            context.fill(CGRect(x: 68, y: i * 80 + 22, width: 60 + i * 7, height: 12))
            context.fill(CGRect(x: 68, y: i * 80 + 42, width: 140 - i * 4, height: 11))
        }
        let page = try XCTUnwrap(context.makeImage())
        for direction in [1, -1] {
            let accumulator = ScrollingScreenshotAccumulator()
            let path = Array(0...20) + Array((-2...19).reversed())
            for (index, step) in path.enumerated() {
                let offset = 480 + direction * (step - 10) * 40
                let shift = (index <= 20 ? direction : -direction) * 40
                let sample = try XCTUnwrap(page.cropping(to: CGRect(x: 0, y: offset, width: width, height: height)))
                context.draw(sample, in: CGRect(x: 0, y: 0, width: width, height: height))
                context.setFillColor(gray: 0.4, alpha: 1)
                context.fill(CGRect(x: 310, y: 310 - offset / 4, width: 10, height: 155))
                context.setFillColor(gray: 0, alpha: 0.06)
                context.fill(CGRect(x: 0, y: 160 + offset % 80, width: 310, height: 80))
                let image = try XCTUnwrap(context.makeImage()?.cropping(to: CGRect(x: 0, y: 1120, width: width, height: height)))
                // Some snapshots land one wheel pulse before or after the requested offset.
                let prediction = shift + [0, -2, 2][index % 3]
                let result = try accumulator.ingest(.init(image: image, scale: 2), expectedPixelShift: prediction)
                if index > 0 { XCTAssertEqual(result.verticalDisplacement, shift) }
                if index > 20 && step >= 0 { XCTAssertEqual(result.state, .retracing) }
                let span = index <= 20 ? step : 20 - min(0, step)
                guard result.totalPixelHeight == height + span * 40 else {
                    XCTFail("direction \(direction), step \(step), result \(result)")
                    break
                }
            }
        }
    }

    func testRetraceBothWaysAndCrossBoundaryByOnlyOneRow() throws {
        let colors = (0..<16).map { TestColor(r: UInt8($0 * 16), g: 100, b: 200) }
        for pinned in [false, true] {
            let accumulator = ScrollingScreenshotAccumulator()
            func sample(_ offset: Int, _ shift: Int) throws -> ScrollingScreenshotIngestResult {
                let rows = Array(colors[offset..<(offset + 8)])
                let frame = try makeFrame(rows: pinned ? [.white] + rows + [.black] : rows)
                return try accumulator.ingest(frame, expectedPixelShift: shift)
            }
            _ = try sample(3, 0)
            XCTAssertEqual(try sample(6, 3).appendedPixelHeight, 3)
            XCTAssertEqual(try sample(4, -2).state, .retracing)
            XCTAssertEqual(try sample(4, -2).state, .noProgress)
            XCTAssertEqual(try sample(6, 2).state, .retracing)
            XCTAssertEqual(try sample(3, -3).state, .retracing)
            XCTAssertEqual(try sample(5, 2).state, .retracing)
            let top = try sample(2, -3)
            XCTAssertEqual(top.verticalDisplacement, -3)
            XCTAssertEqual(top.appendedPixelHeight, 1)
            XCTAssertEqual(try sample(5, 3).state, .retracing)
            XCTAssertEqual(try sample(7, 2).appendedPixelHeight, 1)
            let expected = Array(colors[2..<15])
            XCTAssertEqual(try rowColors(in: accumulator.makeImage()), pinned ? [.white] + expected + [.black] : expected)
        }
    }

    func testWheelHintCannotForceAReverseOrLargeJump() throws {
        let anchor: [TestColor] = [.red, .blue, .green, .yellow, .red, .blue, .yellow, .green]
        let accumulator = ScrollingScreenshotAccumulator()
        _ = try accumulator.ingest(makeFrame(rows: anchor))
        let reverse = try makeFrame(rows: [.blue] + anchor.dropLast())
        XCTAssertEqual(try accumulator.ingest(reverse, expectedPixelShift: 1).state, .unreliableOverlap)
        let jump = try makeFrame(rows: anchor.suffix(3) + [.blue, .yellow, .red, .green, .blue])
        XCTAssertEqual(try accumulator.ingest(jump, expectedPixelShift: 1).state, .unreliableOverlap)
        XCTAssertEqual(try rowColors(in: accumulator.makeImage()), anchor)
        XCTAssertEqual(try accumulator.ingest(reverse).verticalDisplacement, -1)
    }

    func testTextBetweenFingerprintRowsIsNotMistakenForHistory() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 256, height: 512, bitsPerComponent: 8, bytesPerRow: 1024,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 256, height: 512))
        context.setFillColor(gray: 0, alpha: 1)
        for line in 0..<64 {
            context.fill(CGRect(x: 8, y: line * 8 + 2, width: 20 + line * 3, height: 4))
        }
        let page = try XCTUnwrap(context.makeImage())
        for offset in stride(from: 0, through: 224, by: 56) {
            let image = try XCTUnwrap(page.cropping(to: CGRect(x: 0, y: offset, width: 256, height: 256)))
            let result = try accumulator.ingest(.init(image: image, scale: 1))
            XCTAssertEqual(result.totalPixelHeight, 256 + offset)
        }
    }

    func testLocalAnimationOverRepeatedRowsDoesNotExtendStationaryPage() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 320, height: 480, bitsPerComponent: 8, bytesPerRow: 1280,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 480))
        context.setFillColor(gray: 0, alpha: 1)
        for line in 0..<24 {
            context.fill(CGRect(x: 8, y: line * 20 + 2, width: 60 + (line % 6) * 35, height: 12))
        }
        let accumulator = ScrollingScreenshotAccumulator()
        _ = try accumulator.ingest(.init(image: XCTUnwrap(context.makeImage()), scale: 2))
        for index in 0..<3 {
            context.setFillColor(gray: CGFloat(index) / 4, alpha: 1)
            context.fill(CGRect(x: 150, y: 182, width: 20, height: 16))
            let result = try accumulator.ingest(.init(image: XCTUnwrap(context.makeImage()), scale: 2))
            XCTAssertEqual(result.state, .noProgress)
            XCTAssertEqual(result.totalPixelHeight, 480)
        }
    }

    func testInitialFrameCreatesCanvasWithoutReportingScrollProgress() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        let frame = try makeFrame(rows: [.red, .green, .blue, .yellow])

        let progress = try accumulator.ingest(frame)

        XCTAssertEqual(progress.state, .initialized)
        XCTAssertEqual(progress.appendedPixelHeight, 4)
        XCTAssertEqual(progress.totalPixelHeight, 4)
        XCTAssertNil(progress.verticalDisplacement)
        XCTAssertFalse(accumulator.hasScrollProgress)
    }

    func testReliableFrameAppendsOnlyNewRows() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        _ = try accumulator.ingest(try makeFrame(rows: [.red, .green, .blue, .yellow]))

        let progress = try accumulator.ingest(
            try makeFrame(rows: [.blue, .yellow, .cyan, .magenta])
        )

        XCTAssertEqual(progress.state, .appended)
        XCTAssertEqual(progress.appendedPixelHeight, 2)
        XCTAssertEqual(progress.totalPixelHeight, 6)
        XCTAssertEqual(progress.verticalDisplacement, 2)
        XCTAssertGreaterThan(progress.confidence, 0.9)
        XCTAssertTrue(accumulator.hasScrollProgress)
        XCTAssertEqual(
            try rowColors(in: accumulator.makeImage()),
            [.red, .green, .blue, .yellow, .cyan, .magenta]
        )
    }

    func testIdenticalFrameReportsNoProgressWithoutChangingCanvas() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        let frame = try makeFrame(rows: [.red, .green, .blue, .yellow])
        _ = try accumulator.ingest(frame)

        let progress = try accumulator.ingest(frame)

        XCTAssertEqual(progress.state, .noProgress)
        XCTAssertEqual(progress.appendedPixelHeight, 0)
        XCTAssertEqual(progress.totalPixelHeight, 4)
        XCTAssertEqual(try rowColors(in: accumulator.makeImage()), [.red, .green, .blue, .yellow])
    }

    func testUnmatchedFrameDoesNotPoisonAcceptedCanvas() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        _ = try accumulator.ingest(try makeFrame(rows: [.red, .green, .blue, .yellow]))

        let rejected = try accumulator.ingest(
            try makeFrame(rows: [.white, .black, .cyan, .magenta])
        )
        let recovered = try accumulator.ingest(
            try makeFrame(rows: [.blue, .yellow, .cyan, .magenta])
        )

        XCTAssertEqual(rejected.state, .unreliableOverlap)
        XCTAssertEqual(rejected.totalPixelHeight, 4)
        XCTAssertEqual(recovered.state, .appended)
        XCTAssertEqual(
            try rowColors(in: accumulator.makeImage()),
            [.red, .green, .blue, .yellow, .cyan, .magenta]
        )
    }

    func testTwoPointPulsesKeepDenseTextAlignedAcrossShadeChanges() throws {
        let width = 400, height = 320
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let accumulator = ScrollingScreenshotAccumulator()
        func sample(_ top: Int, shift: Int, shade: CGFloat) throws -> ScrollingScreenshotIngestResult {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            for line in 0..<13 {
                let y = height + top - 20 - line * 34
                for column in 0..<(16 + line % 5) {
                    let x = 24 + column * 17
                    context.setFillColor(gray: 0.1, alpha: 1)
                    context.fill(CGRect(x: x, y: y, width: 7, height: 14))
                    context.setFillColor(gray: shade, alpha: 1)
                    context.fill(CGRect(x: x + 7, y: y, width: 1, height: 14))
                }
            }
            let frame = ScrollingScreenshotFrame(image: try XCTUnwrap(context.makeImage()), scale: 2)
            return try accumulator.ingest(frame, expectedPixelShift: shift)
        }
        _ = try sample(0, shift: 0, shade: 0.4)
        XCTAssertEqual(try sample(44, shift: 44, shade: 0.55).verticalDisplacement, 44)
        let back = try sample(4, shift: -40, shade: 0.4)
        XCTAssertEqual(back.state, .retracing)
        XCTAssertEqual(back.verticalDisplacement, -40)
        XCTAssertEqual(back.totalPixelHeight, height + 44)
    }

    func testRetraceThroughTextWithLocalizedRenderingChanges() throws {
        let width = 400, height = 320
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let accumulator = ScrollingScreenshotAccumulator()
        func sample(_ top: Int, _ prediction: Int, changed: Bool = false) throws -> ScrollingScreenshotIngestResult {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(gray: 0.1, alpha: 1)
            for line in 0..<11 {
                for column in 0..<(8 + line % 5) {
                    let y = height + top - 18 - line * 39
                    context.fill(CGRect(x: 26 + column * 16, y: y, width: 6 + line % 3, height: 12))
                }
            }
            if changed {
                context.setFillColor(gray: 0.5, alpha: 1)
                context.fill(CGRect(x: 236, y: 174, width: 36, height: 12))
            }
            let frame = ScrollingScreenshotFrame(image: try XCTUnwrap(context.makeImage()), scale: 2)
            return try accumulator.ingest(frame, expectedPixelShift: prediction)
        }
        _ = try sample(0, 0)
        XCTAssertEqual(try sample(20, 20).appendedPixelHeight, 20)
        XCTAssertEqual(try sample(42, 22).appendedPixelHeight, 22)
        let back = try sample(18, -24, changed: true)
        XCTAssertEqual(back.state, .retracing)
        XCTAssertEqual(back.verticalDisplacement, -24)
        XCTAssertEqual(back.totalPixelHeight, height + 42)
        let crossed = try sample(-4, -22)
        XCTAssertEqual(crossed.appendedPixelHeight, 4)
        XCTAssertEqual(crossed.totalPixelHeight, height + 46)
    }

    func testAutomaticRetraceAllowsSmallPredictionErrorsAcrossPinnedRows() throws {
        let rows = (0..<52).map { TestColor(r: UInt8($0 * 4), g: UInt8($0 * 47 % 256), b: 100) }
        let accumulator = ScrollingScreenshotAccumulator()
        func sample(_ top: Int, _ predicted: Int) throws -> ScrollingScreenshotIngestResult {
            let visible = [.white] + Array(rows[top..<(top + 10)]) + [.black]
            return try accumulator.ingest(makeFrame(rows: visible), expectedPixelShift: predicted)
        }
        for top in stride(from: 4, through: 40, by: 4) {
            _ = try sample(top, 4)
        }
        for top in stride(from: 37, through: 7, by: -3) {
            let result = try sample(top, -4)
            XCTAssertEqual(result.state, .retracing)
            XCTAssertEqual(result.verticalDisplacement, -3)
            XCTAssertEqual(result.totalPixelHeight, 48)
        }
        XCTAssertEqual(try sample(3, -3).appendedPixelHeight, 1)
        XCTAssertEqual(try sample(6, 2).state, .retracing)
        let expected = [.white] + Array(rows[3..<50]) + [.black]
        XCTAssertEqual(try rowColors(in: accumulator.makeImage()), expected)
    }

    func testManualJumpToDistantEdgeRequiresReliableOverlap() throws {
        let rows = (0..<24).map { TestColor(r: UInt8($0 * 9), g: UInt8($0 * 47 % 256), b: 100) }
        let accumulator = ScrollingScreenshotAccumulator()
        for top in stride(from: 2, through: 14, by: 4) {
            _ = try accumulator.ingest(makeFrame(rows: Array(rows[top..<(top + 8)])))
        }
        XCTAssertEqual(accumulator.totalPixelHeight, 20)
        let similar = rows.prefix(8).map { TestColor(r: $0.r, g: $0.g, b: 116) }
        let mismatch = try accumulator.ingest(makeFrame(rows: similar))
        XCTAssertEqual(mismatch.state, .unreliableOverlap)
        XCTAssertEqual(mismatch.totalPixelHeight, 20)
        let exact = try accumulator.ingest(makeFrame(rows: Array(rows.prefix(8))))
        XCTAssertEqual(exact.appendedPixelHeight, 2)
        XCTAssertEqual(try rowColors(in: accumulator.makeImage()), Array(rows.prefix(22)))
    }

    func testManualReturnBeyondThreeViewsThenResumeAutomatically() throws {
        let rows = (0..<48).map { TestColor(r: UInt8($0 * 5), g: UInt8($0 * 47 % 256), b: 100) }
        let accumulator = ScrollingScreenshotAccumulator()
        func frame(_ top: Int) throws -> ScrollingScreenshotFrame {
            try makeFrame(rows: Array(rows[top..<(top + 8)]))
        }
        for top in stride(from: 0, through: 40, by: 4) {
            _ = try accumulator.ingest(frame(top))
        }
        for top in stride(from: 38, through: 2, by: -3) {
            let sample = try accumulator.ingest(frame(top))
            XCTAssertEqual(sample.state, .retracing)
            XCTAssertEqual(sample.totalPixelHeight, 48)
        }
        XCTAssertEqual(try accumulator.ingest(frame(4), expectedPixelShift: 2).state, .retracing)
        XCTAssertEqual(try rowColors(in: accumulator.makeImage()), rows)
    }

    func testManualReturnTracksPositionWithoutDuplicatingRows() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        let first = try makeFrame(rows: [.red, .green, .blue, .yellow])
        _ = try accumulator.ingest(first)
        _ = try accumulator.ingest(try makeFrame(rows: [.blue, .yellow, .cyan, .magenta]))

        let progress = try accumulator.ingest(first)

        XCTAssertEqual(progress.state, .retracing)
        XCTAssertEqual(progress.verticalDisplacement, -2)
        let partial = try makeFrame(rows: [.green, .blue, .yellow, .cyan])
        XCTAssertEqual(try accumulator.ingest(partial, expectedPixelShift: 1).state, .retracing)
        XCTAssertEqual(progress.totalPixelHeight, 6)
        XCTAssertEqual(
            try rowColors(in: accumulator.makeImage()),
            [.red, .green, .blue, .yellow, .cyan, .magenta]
        )
    }

    func testPinnedHeaderAndTallFooterStayOnceInEitherDirection() throws {
        let top = try makeFrame(rows: [.white, .red, .green, .blue, .black, .white])
        let bottom = try makeFrame(rows: [.white, .green, .blue, .cyan, .black, .white])
        for frames in [[top, bottom], [bottom, top]] {
            let accumulator = ScrollingScreenshotAccumulator()
            for frame in frames { _ = try accumulator.ingest(frame) }
            let expected: [TestColor] = [.white, .red, .green, .blue, .cyan, .black, .white]
            XCTAssertEqual(try rowColors(in: accumulator.makeImage()), expected)
            let png = try accumulator.makePNGData()
            let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
            let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(try rowColors(in: decoded), expected)
            XCTAssertEqual(try rowColors(in: accumulator.makePreview(maximumWidth: 8, maximumHeight: 8)), expected)
        }
    }

    func testStaticBottomBandIsKeptOnceAndExcludedFromOverlap() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        _ = try accumulator.ingest(
            try makeFrame(rows: [.red, .green, .blue, .yellow, .black])
        )

        let progress = try accumulator.ingest(
            try makeFrame(rows: [.blue, .yellow, .cyan, .magenta, .black])
        )

        XCTAssertEqual(progress.state, .appended)
        XCTAssertEqual(
            try rowColors(in: accumulator.makeImage()),
            [.red, .green, .blue, .yellow, .cyan, .magenta, .black]
        )
    }

    func testFinalSnapshotRemainsValidIfCaptureResumes() throws {
        let accumulator = ScrollingScreenshotAccumulator()
        _ = try accumulator.ingest(try makeFrame(rows: [.red, .green, .blue, .yellow]))
        let snapshot = try accumulator.makeImage()
        _ = try accumulator.ingest(try makeFrame(rows: [.blue, .yellow, .cyan, .magenta]))
        XCTAssertEqual(try rowColors(in: snapshot), [.red, .green, .blue, .yellow])
        XCTAssertEqual(try accumulator.makeImage().height, 6)
    }

    func testReducedPreviewKeepsPinnedEdgesAndOddOffsetsInBothDirections() throws {
        let a = try makeFrame(rows: [.white, .red, .green, .blue, .black], width: 64)
        let b = try makeFrame(rows: [.white, .green, .blue, .cyan, .black], width: 64)
        let c = try makeFrame(rows: [.white, .blue, .cyan, .magenta, .black], width: 64)
        let expected: [TestColor] = [.white, .red, .green, .blue, .cyan, .magenta, .black]
        for frames in [[a, b, c], [c, b, a], [b, c, a], [b, a, c]] {
            for skipMiddle in [false, true] {
                let canvas = ScrollingScreenshotAccumulator()
                for (index, frame) in frames.enumerated() {
                    _ = try canvas.ingest(frame)
                    if index == 1 && skipMiddle { continue }
                    let preview = try canvas.makePreview(maximumWidth: 16, maximumHeight: 32)
                    let reference = ScrollingScreenshotAccumulator()
                    _ = try reference.ingest(.init(image: canvas.makeImage(), scale: 1))
                    let fresh = try reference.makePreview(maximumWidth: 16, maximumHeight: 32)
                    XCTAssertEqual(try rowColors(in: preview), try rowColors(in: fresh))
                }
                XCTAssertEqual(try rowColors(in: canvas.makeImage()), expected)
            }
        }
    }

    func testResourceLimitRejectsAppendWithoutChangingCanvas() throws {
        let accumulator = ScrollingScreenshotAccumulator(
            configuration: ScrollingScreenshotAccumulatorConfiguration(
                maximumCanvasBytes: 80,
                maximumHistoricalFingerprints: 8
            )
        )
        _ = try accumulator.ingest(try makeFrame(rows: [.red, .green, .blue, .yellow]))

        XCTAssertThrowsError(
            try accumulator.ingest(
                try makeFrame(rows: [.blue, .yellow, .cyan, .magenta])
            )
        ) { error in
            XCTAssertEqual(error as? ScrollingScreenshotStitchingError, .resourceLimitExceeded)
        }
        XCTAssertEqual(accumulator.totalPixelHeight, 4)
        XCTAssertEqual(try rowColors(in: accumulator.makeImage()), [.red, .green, .blue, .yellow])
    }

    func testLongCaptureKeepsHistoricalMetadataBounded() throws {
        let accumulator = ScrollingScreenshotAccumulator(
            configuration: ScrollingScreenshotAccumulatorConfiguration(
                maximumCanvasBytes: 1_024 * 1_024,
                maximumHistoricalFingerprints: 4
            )
        )

        for startRow in stride(from: 0, through: 80, by: 5) {
            var rows: [TestColor] = []
            for value in startRow..<(startRow + 20) {
                rows.append(TestColor(
                    r: UInt8(value),
                    g: UInt8(255 - value),
                    b: UInt8((value * 3) % 255)
                ))
            }
            _ = try accumulator.ingest(try makeFrame(rows: rows, width: 8))
        }

        XCTAssertEqual(accumulator.totalPixelHeight, 100)
        XCTAssertEqual(accumulator.retainedHistoricalFingerprintCountForTesting, 4)
    }

    private func makeFrame(rows: [TestColor], width: Int = 4) throws -> ScrollingScreenshotFrame {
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

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: rows.count,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = context.makeImage() else {
            throw TestError.imageCreationFailed
        }
        return ScrollingScreenshotFrame(image: image, scale: 1)
    }

    private func rowColors(in image: CGImage) throws -> [TestColor] {
        let bytesPerPixel = 4
        let bytesPerRow = image.width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: image.height * bytesPerRow)
        guard let context = CGContext(
            data: &pixels,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw TestError.imageCreationFailed
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (0..<image.height).map { row in
            let offset = row * bytesPerRow
            return TestColor(
                r: pixels[offset],
                g: pixels[offset + 1],
                b: pixels[offset + 2]
            )
        }
    }
}

private struct TestColor: Equatable {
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
