import AVFoundation
import ImageIO
import XCTest
@testable import FrameApp

final class RecordingFrameEncoderTests: XCTestCase {
    private func sample(_ tick: Int, shade: UInt8) throws -> CMSampleBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 128, 72, kCVPixelFormatType_32BGRA, nil, &buffer)
        let image = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(image, [])
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(image)).assumingMemoryBound(to: UInt32.self)
        for i in 0..<(CVPixelBufferGetDataSize(image) / 4) {
            pixels[i] = 0xff000000 | UInt32(shade) * 0x10101
        }
        CVPixelBufferUnlockBaseAddress(image, [])
        var description: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image, formatDescriptionOut: &description)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 15),
                                        presentationTimeStamp: CMTime(value: Int64(tick), timescale: 15),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image,
            formatDescription: try XCTUnwrap(description), sampleTiming: &timing, sampleBufferOut: &sample)
        return try XCTUnwrap(sample)
    }

    func testGIFMergesStaticFramesAndAssignsDelayToPrecedingFrame() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
        defer { try? FileManager.default.removeItem(at: url) }
        let encoder = try GIFRecordingFrameEncoder(outputURL: url)
        try encoder.append(sample(0, shade: 0), overlayRenderer: nil)
        try encoder.append(sample(1, shade: 0), overlayRenderer: nil)
        encoder.pausedDuration = 5
        try encoder.append(sample(90, shade: 255), overlayRenderer: nil)
        encoder.endTime = 1.5
        _ = try await encoder.finish()
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        for i in 0...1 {
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, i, nil) as NSDictionary?)
            let gif = try XCTUnwrap(properties[kCGImagePropertyGIFDictionary] as? NSDictionary)
            XCTAssertEqual(gif[kCGImagePropertyGIFDelayTime] as? Double, i == 0 ? 1 : 0.5)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, i, nil))
            let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            XCTAssertEqual(context.data?.load(as: UInt8.self), i == 0 ? 0 : 255)
        }
    }

    func testSmallGIFUpdateKeepsUnchangedAreaAndTopLeftOffsets() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gif")
        defer { try? FileManager.default.removeItem(at: url) }
        let encoder = try GIFRecordingFrameEncoder(outputURL: url)
        try encoder.append(sample(0, shade: 255), overlayRenderer: nil)
        let next = try sample(1, shade: 255)
        let image = try XCTUnwrap(CMSampleBufferGetImageBuffer(next))
        CVPixelBufferLockBaseAddress(image, [])
        let address = try XCTUnwrap(CVPixelBufferGetBaseAddress(image))
        let stride = CVPixelBufferGetBytesPerRow(image)
        for row in 7..<15 {
            address.advanced(by: row * stride + 89 * 4).storeBytes(of: UInt32(0xff000000), as: UInt32.self)
        }
        CVPixelBufferUnlockBaseAddress(image, [])
        try encoder.append(next, overlayRenderer: nil)
        _ = try await encoder.finish()
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let result = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 1, nil))
        let context = try XCTUnwrap(CGContext(data: nil, width: 128, height: 72, bitsPerComponent: 8,
            bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(result, in: CGRect(x: 0, y: 0, width: 128, height: 72))
        let decoded = try XCTUnwrap(context.data)
        XCTAssertEqual(decoded.load(fromByteOffset: 7 * 512 + 89 * 4, as: UInt8.self), 0)
        XCTAssertEqual(decoded.load(fromByteOffset: 7 * 512 + 90 * 4, as: UInt8.self), 255)
        XCTAssertEqual(decoded.load(fromByteOffset: 50 * 512, as: UInt32.self), UInt32.max)
    }

    func testMP4ExcludesFiveSecondPause() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let encoder = try MP4RecordingFrameEncoder(outputURL: url, pixelSize: CGSize(width: 128, height: 72))
        for i in 0..<6 {
            if i == 3 { encoder.pausedDuration = 5 }
            try encoder.append(sample(i + (i >= 3 ? 75 : 0), shade: UInt8(i * 20)), overlayRenderer: nil)
            try await Task.sleep(for: .milliseconds(30))
        }
        _ = try await encoder.finish()
        let duration = try await AVURLAsset(url: url).load(.duration)
        XCTAssertEqual(duration.seconds, 0.4, accuracy: 0.08)
    }
}
