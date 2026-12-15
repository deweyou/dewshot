import Accelerate
import Foundation
import zlib

/// PNG scanlines share one deflate stream, even across IDAT boundaries.
final class ScrollingPNGEncoder {
    private var output = Data()
    private var file: ScrollingScratchFile?
    private var compressed = [UInt8](repeating: 0, count: 65_536)
    private let failure = ScrollingScreenshotStitchingError.outputEncodingFailed

    static func encode(_ rows: ScrollingRowStore, width: Int, height: Int) throws -> Data {
        try ScrollingPNGEncoder().encode(rows: rows, width: width, height: height)
    }

    private func encode(rows: ScrollingRowStore, width: Int, height: Int) throws -> Data {
        output.append(contentsOf: [137, 80, 78, 71, 13, 10, 26, 10])
        var header = Data()
        header.appendUInt32(UInt32(width))
        header.appendUInt32(UInt32(height))
        header.append(contentsOf: [8, 6, 0, 0, 0])
        try header.withUnsafeBytes { try chunk("IHDR", bytes: $0) }
        try Data([0]).withUnsafeBytes { try chunk("sRGB", bytes: $0) }

        var state = z_stream()
        try withUnsafeMutablePointer(to: &state) { stream in
            guard deflateInit_(stream, Z_BEST_SPEED, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
            else { throw failure }
            defer { deflateEnd(stream) }
            let stride = width * 4
            var scanlines = [UInt8]()
            try rows.forEachBlock(alignment: stride) { block in
                let count = block.count / stride
                let size = count * (stride + 1)
                if scanlines.count < size { scanlines = [UInt8](repeating: 0, count: size) }
                try scanlines.withUnsafeMutableBytes { buffer in
                    // Leave a zero (None filter) byte before each straight-alpha RGBA row.
                    var source = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: block.baseAddress),
                                               height: UInt(count), width: UInt(width), rowBytes: stride)
                    var target = vImage_Buffer(data: buffer.baseAddress?.advanced(by: 1),
                                               height: UInt(count), width: UInt(width), rowBytes: stride + 1)
                    guard vImageUnpremultiplyData_RGBA8888(&source, &target, vImage_Flags(kvImageNoFlags)) == kvImageNoError
                    else { throw failure }
                    stream.pointee.next_in = buffer.baseAddress?.assumingMemoryBound(to: Bytef.self)
                    stream.pointee.avail_in = uInt(size)
                    try compress(stream, finish: false)
                }
            }
            stream.pointee.next_in = nil
            try compress(stream, finish: true)
        }
        try chunk("IEND", bytes: UnsafeRawBufferPointer(start: nil, count: 0))
        return try file?.mappedData() ?? output
    }

    private func compress(_ stream: UnsafeMutablePointer<z_stream>, finish: Bool) throws {
        repeat {
            let status = compressed.withUnsafeMutableBufferPointer { buffer in
                stream.pointee.next_out = buffer.baseAddress
                stream.pointee.avail_out = uInt(buffer.count)
                return deflate(stream, finish ? Z_FINISH : Z_NO_FLUSH)
            }
            guard status == Z_OK || status == Z_STREAM_END else { throw failure }
            let size = compressed.count - Int(stream.pointee.avail_out)
            if size > 0 {
                try compressed.withUnsafeBytes {
                    try chunk("IDAT", bytes: UnsafeRawBufferPointer(rebasing: $0.prefix(size)))
                }
            }
            if status == Z_STREAM_END { break }
        } while finish || stream.pointee.avail_in > 0
    }

    private func chunk(_ type: String, bytes: UnsafeRawBufferPointer) throws {
        var data = Data(capacity: bytes.count + 12)
        data.appendUInt32(UInt32(bytes.count))
        data.append(contentsOf: type.utf8)
        data.append(contentsOf: bytes)
        let checksum = data.withUnsafeBytes { buffer in
            crc32(0, buffer.bindMemory(to: Bytef.self).baseAddress?.advanced(by: 4), uInt(bytes.count + 4))
        }
        data.appendUInt32(UInt32(checksum))
        if file == nil && output.count + data.count > 8 * 1_024 * 1_024 {
            let scratch = try ScrollingScratchFile()
            try output.withUnsafeBytes { try scratch.append($0) }
            file = scratch
            output = Data()
        }
        if let file {
            try data.withUnsafeBytes { try file.append($0) }
        } else {
            output.append(data)
        }
    }
}

private extension Data {
    mutating func appendUInt32(_ value: UInt32) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
