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
            let input = CIImage(cvPixelBuffer: buffer)
            let frame = input.settingAlphaOne(in: input.extent)
            guard let image = context.createCGImage(frame, from: frame.extent) else { throw failure }
            let bytes = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(bytes, UTType.gif.identifier as CFString, 1, nil)
            else { throw failure }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw failure }
            let data = bytes as Data
            let block = try imageBlock(data)
            if firstTime == nil {
                firstTime = time.seconds
                var header = Data("GIF89a".utf8)
                header.append(data[6..<10])
                header.append(contentsOf: [0x70, 0, 0, 0x21, 0xff, 11])
                header.append(contentsOf: "NETSCAPE2.0".utf8)
                header.append(contentsOf: [3, 1, 0, 0, 0])
                try file.write(contentsOf: header)
            }
            lastTime = time.seconds - (firstTime ?? time.seconds) - pausedDuration
            guard previous != block else { return }
            try flush(until: lastTime)
            previous = block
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
