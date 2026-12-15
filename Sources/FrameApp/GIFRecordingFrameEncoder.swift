import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// ImageIO quantizes one opaque screen frame at a time. Each image carries its
/// own palette, so no global palette pass or unbounded frame array is needed.
final class GIFRecordingFrameEncoder: RecordingFrameEncoding {
    var pausedDuration: TimeInterval = 0
    var endTime: TimeInterval?
    var hasFrames: Bool { previous != nil }
    func cancel() { try? file.close() }

    private let outputURL: URL
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let file: FileHandle
    private var previous: Data?
    private var pixels = Data()
    private var canvas: CGSize?
    private var firstTime: Double?
    private var writtenTicks = 0
    private var lastTime = 0.0
    private let failure = RecordingServiceError.outputFailed("GIF 写入失败。")

    init(outputURL: URL) throws {
        self.outputURL = outputURL
        try Data().write(to: outputURL, options: .withoutOverwriting)
        file = try FileHandle(forWritingTo: outputURL)
    }

    func append(_ sampleBuffer: CMSampleBuffer, overlayRenderer: RecordingOverlayRenderer?) throws {
        try autoreleasepool {
            guard let source = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let buffer = overlayRenderer?.render(pixelBuffer: source, at: time) ?? source
            lastTime = time.seconds - (firstTime ?? time.seconds) - pausedDuration
            guard let region = try changedRegion(buffer) else { return }
            let input = CIImage(cvPixelBuffer: buffer)
            let frame = input.settingAlphaOne(in: input.extent)
            // GIF offsets are top-down, Core Image extents are bottom-up.
            var crop = region
            crop.origin.y = frame.extent.height - region.maxY
            guard let image = context.createCGImage(frame, from: crop) else { throw failure }
            let bytes = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(bytes, UTType.gif.identifier as CFString, 1, nil)
            else { throw failure }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw failure }
            let data = bytes as Data
            var block = try imageBlock(data)
            let x = Int(region.minX)
            let y = Int(region.minY)
            block[1] = UInt8(x & 255)
            block[2] = UInt8(x >> 8)
            block[3] = UInt8(y & 255)
            block[4] = UInt8(y >> 8)
            if firstTime == nil {
                firstTime = time.seconds
                var header = Data("GIF89a".utf8)
                header.append(data[6..<10])
                header.append(contentsOf: [0x70, 0, 0, 0x21, 0xff, 11])
                header.append(contentsOf: "NETSCAPE2.0".utf8)
                header.append(contentsOf: [3, 1, 0, 0, 0])
                try file.write(contentsOf: header)
            }
            guard previous != block else { return }
            try flush(until: lastTime)
            previous = block
        }
    }

    // Keep one tight BGRA snapshot independent of the capture pool. Compare
    // rows first, then trim unchanged 16-pixel strips on each side.
    private func changedRegion(_ buffer: CVPixelBuffer) throws -> CGRect? {
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let size = CGSize(width: width, height: height)
        guard width <= 65535, height <= 65535, canvas == nil || canvas == size,
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { throw failure }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let source = CVPixelBufferGetBaseAddress(buffer) else { throw failure }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = width * 4
        let initial = canvas == nil
        if initial {
            canvas = size
            pixels = Data(count: bytes * height)
        }
        return pixels.withUnsafeMutableBytes { old -> CGRect? in
            guard let base = old.baseAddress else { return nil }
            var left = bytes, right = 0, top = height, bottom = 0
            for row in 0..<height {
                let current = source.advanced(by: row * stride)
                let prior = base.advanced(by: row * bytes)
                if !initial && memcmp(current, prior, bytes) == 0 { continue }
                var start = 0, end = bytes
                if !initial {
                    while start + 64 <= left && memcmp(current + start, prior + start, 64) == 0 { start += 64 }
                    while end - 64 >= right && memcmp(current + end - 64, prior + end - 64, 64) == 0 { end -= 64 }
                }
                left = min(left, start)
                right = max(right, end)
                top = min(top, row)
                bottom = row + 1
                memcpy(prior, current, bytes)
            }
            guard top < bottom else { return nil }
            return CGRect(x: left / 4, y: top, width: (right - left) / 4, height: bottom - top)
        }
    }

    // Convert the standalone GIF's global color table into a local one.
    private func imageBlock(_ data: Data) throws -> Data {
        guard data.count > 13, data.last == 0x3b else { throw failure }
        let packed = data[10]
        let paletteEnd = 13 + (packed & 128 == 0 ? 0 : 6 << Int(packed & 7))
        var offset = paletteEnd
        while offset < data.count, data[offset] == 0x21 {
            offset += 2
            while offset < data.count {
                let length = Int(data[offset])
                offset += length + 1
                if length == 0 { break }
            }
        }
        guard offset + 10 < data.count, data[offset] == 0x2c else { throw failure }
        let flags = data[offset + 9]
        if flags & 128 != 0 { return data.subdata(in: offset..<(data.count - 1)) }
        guard paletteEnd > 13 else { throw failure }
        var block = data.subdata(in: offset..<(offset + 9))
        block.append(0x80 | (flags & 0x40) | (packed & 7))
        block.append(data[13..<paletteEnd])
        block.append(data[(offset + 10)..<(data.count - 1)])
        return block
    }

    private func flush(until time: Double) throws {
        guard let previous else { return }
        // Round the cumulative clock to avoid accumulating centisecond drift.
        let end = max(writtenTicks + 2, Int((time * 100).rounded()))
        while writtenTicks < end {
            let delay = min(end - writtenTicks, 65535)
            try file.write(contentsOf: Data([0x21, 0xf9, 4, 4, UInt8(delay & 255), UInt8(delay >> 8), 0, 0]))
            try file.write(contentsOf: previous)
            writtenTicks += delay
        }
    }

    func finish() async throws -> URL {
        guard previous != nil else { throw failure }
        try flush(until: endTime ?? (lastTime + 1.0 / 15))
        try file.write(contentsOf: Data([0x3b]))
        try file.close()
        return outputURL
    }
}
