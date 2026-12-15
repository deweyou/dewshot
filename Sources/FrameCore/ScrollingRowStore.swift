import Darwin
import Foundation

// An open descriptor is the only reference to the file. No screenshot path
// survives cancellation, a failed write, or process termination.
final class ScrollingScratchFile {
    private let descriptor: Int32
    private(set) var length = 0

    init() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dewshot-XXXXXX")
        var path = Array(url.path.utf8CString)
        let fd = mkstemp(&path)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard unlink(path) == 0 else {
            let error = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
        }
        descriptor = fd
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    }

    deinit { close(descriptor) }

    func append(_ bytes: UnsafeRawBufferPointer) throws {
        try transfer(bytes.count, offset: length) { done, remaining, offset in
            pwrite(descriptor, bytes.baseAddress?.advanced(by: done), remaining, offset)
        }
        length += bytes.count
    }

    func read(offset: Int, into bytes: UnsafeMutableRawBufferPointer) throws {
        try transfer(bytes.count, offset: offset) { done, remaining, position in
            pread(descriptor, bytes.baseAddress?.advanced(by: done), remaining, position)
        }
    }

    private func transfer(_ count: Int, offset: Int, operation: (Int, Int, off_t) -> Int) throws {
        var done = 0
        while done < count {
            let n = operation(done, count - done, off_t(offset + done))
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { throw POSIXError(n == 0 ? .EIO : POSIXErrorCode(rawValue: errno) ?? .EIO) }
            done += n
        }
    }

    func mappedData() throws -> Data {
        let pointer = mmap(nil, length, PROT_READ, MAP_PRIVATE, descriptor, 0)
        guard pointer != MAP_FAILED, let pointer else {
            throw ScrollingScreenshotStitchingError.outputEncodingFailed
        }
        return Data(bytesNoCopy: pointer, count: length, deallocator: .unmap)
    }
}

// Logical image order is independent of append-only storage order. A prepend
// splits the span at the pinned header without moving the rest of the canvas.
final class ScrollingRowStore {
    private let memoryLimit: Int
    private let createFile: () throws -> ScrollingScratchFile
    private var memory = Data()
    private var file: ScrollingScratchFile?
    private var spans: [Range<Int>] = []
    private(set) var count = 0
    var isFileBacked: Bool { file != nil }

    init(memoryLimit: Int = 8 * 1_024 * 1_024,
         createFile: @escaping () throws -> ScrollingScratchFile = { try ScrollingScratchFile() }) {
        self.memoryLimit = memoryLimit
        self.createFile = createFile
    }

    func replace(_ range: Range<Int>, with bytes: ArraySlice<UInt8>) throws {
        precondition(range.lowerBound >= 0 && range.upperBound <= count)
        // Compact discarded footer versions before they can grow without bound.
        if let file, file.length - count > max(memoryLimit, count) {
            let fresh = try createFile()
            try forEachBlock { try fresh.append($0) }
            self.file = fresh
            spans = [0..<count]
        }
        let offset = file?.length ?? memory.count
        if file == nil && offset + bytes.count > memoryLimit {
            let scratch = try createFile()
            try memory.withUnsafeBytes { try scratch.append($0) }
            file = scratch
            memory = Data()
        }

        // Publish the new span only after the entire write succeeds.
        if let file {
            try bytes.withUnsafeBytes { try file.append($0) }
        } else {
            memory.append(contentsOf: bytes)
        }
        let before = slices(in: 0..<range.lowerBound)
        let after = slices(in: range.upperBound..<count)
        spans = before
        if let last = spans.last, last.upperBound == offset {
            spans[spans.count - 1] = last.lowerBound..<(offset + bytes.count)
        } else {
            spans.append(offset..<(offset + bytes.count))
        }
        spans.append(contentsOf: after)
        count += bytes.count - range.count
    }

    private func slices(in range: Range<Int>) -> [Range<Int>] {
        guard !range.isEmpty else { return [] }
        var result: [Range<Int>] = []
        var position = 0
        for span in spans {
            let start = max(position, range.lowerBound)
            let end = min(position + span.count, range.upperBound)
            if start < end {
                let offset = span.lowerBound + (start - position)
                result.append(offset..<(offset + end - start))
            }
            position += span.count
            if position >= range.upperBound { break }
        }
        return result
    }

    func read(_ range: Range<Int>, into buffer: inout [UInt8]) throws {
        if buffer.count < range.count {
            buffer.append(contentsOf: repeatElement(0, count: range.count - buffer.count))
        }
        try buffer.withUnsafeMutableBytes { target in
            try read(range, into: UnsafeMutableRawBufferPointer(rebasing: target.prefix(range.count)))
        }
    }

    private func read(_ range: Range<Int>, into target: UnsafeMutableRawBufferPointer) throws {
        precondition(range.lowerBound >= 0 && range.upperBound <= count && target.count == range.count)
        var written = 0
        for span in slices(in: range) {
            let destination = UnsafeMutableRawBufferPointer(rebasing: target[written..<(written + span.count)])
            if let file {
                try file.read(offset: span.lowerBound, into: destination)
            } else {
                memory.copyBytes(to: destination, from: span)
            }
            written += span.count
        }
    }

    func forEachBlock(alignment: Int = 1, _ consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        let blockSize = max(1, 1_048_576 / alignment) * alignment
        var buffer = [UInt8](repeating: 0, count: min(blockSize, count))
        try buffer.withUnsafeMutableBytes { bytes in
            for start in stride(from: 0, to: count, by: blockSize) {
                let end = min(start + blockSize, count)
                let block = UnsafeMutableRawBufferPointer(rebasing: bytes.prefix(end - start))
                try read(start..<end, into: block)
                try consume(UnsafeRawBufferPointer(block))
            }
        }
    }
}
