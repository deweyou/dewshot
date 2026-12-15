import CoreGraphics
import ImageIO
import XCTest
@testable import FrameCore

final class ScrollingRowStoreTests: XCTestCase {
    func testSpillAndCompactionKeepLogicalOrder() throws {
        var files = 0
        let store = ScrollingRowStore(memoryLimit: 4) {
            files += 1
            return try ScrollingScratchFile()
        }
        try store.replace(0..<0, with: [1, 5, 6, 7])
        XCTAssertFalse(store.isFileBacked)
        try store.replace(1..<1, with: [3, 4])
        try store.replace(1..<1, with: [2])
        XCTAssertTrue(store.isFileBacked)
        for value in UInt8(7)...30 { try store.replace(6..<7, with: [value]) }
        XCTAssertGreaterThan(files, 1)
        var slice = [UInt8]()
        try store.read(1..<6, into: &slice)
        XCTAssertEqual(slice, [2, 3, 4, 5, 6])
        var bytes = [UInt8]()
        try store.forEachBlock { bytes.append(contentsOf: $0) }
        XCTAssertEqual(bytes, [1, 2, 3, 4, 5, 6, 30])
    }

    func testFailedSpillPreservesAcceptedRows() throws {
        let store = ScrollingRowStore(memoryLimit: 2) { throw POSIXError(.ENOSPC) }
        try store.replace(0..<0, with: [1, 2])
        XCTAssertThrowsError(try store.replace(1..<2, with: [3, 4]))
        var bytes = [UInt8]()
        try store.read(0..<store.count, into: &bytes)
        XCTAssertEqual(bytes, [1, 2])
    }

    func testMappedPNGOutlivesScratchFilesAndPreservesAlphaAcrossBlocks() throws {
        let width = 1537
        let height = 1800
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            arc4random_buf(bytes.baseAddress!, bytes.count)
        }
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        pixels[0..<8] = [64, 32, 0, 128, 0, 0, 0, 0]
        let png: Data = try autoreleasepool {
            let store = ScrollingRowStore()
            try store.replace(0..<0, with: pixels[...])
            XCTAssertTrue(store.isFileBacked)
            return try ScrollingPNGEncoder.encode(store, width: width, height: height)
        }
        XCTAssertGreaterThan(png.count, 8 * 1_024 * 1_024)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, width)
        XCTAssertEqual(image.height, height)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let decoded = try XCTUnwrap(context.data)
        XCTAssertTrue(pixels.withUnsafeBytes { memcmp(decoded, $0.baseAddress!, $0.count) == 0 })
    }
}
