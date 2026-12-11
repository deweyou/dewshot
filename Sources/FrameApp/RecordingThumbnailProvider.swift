import AppKit
import AVFoundation
import ImageIO

struct RecordingThumbnailProvider: Sendable {
    func thumbnail(for fileURL: URL) -> NSImage? {
        switch fileURL.pathExtension.lowercased() {
        case "gif":
            return thumbnailFromImageSource(fileURL)
        default:
            return movieFrame(at: fileURL).map { NSImage(cgImage: $0, size: .zero) }
        }
    }

    func historyThumbnail(for fileURL: URL) -> CGImage? {
        if fileURL.pathExtension.lowercased() == "gif" {
            return Self.downsampledImage(at: fileURL)
        }
        return movieFrame(at: fileURL)
    }

    static func downsampledImage(at fileURL: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, [
            kCGImageSourceShouldCache: false,
        ] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ] as CFDictionary)
    }

    private func movieFrame(at fileURL: URL) -> CGImage? {
        let asset = AVAsset(url: fileURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)

        do {
            return try generator.copyCGImage(at: CMTime(value: 0, timescale: 600), actualTime: nil)
        } catch {
            return nil
        }
    }

    private func thumbnailFromImageSource(_ fileURL: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        return NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
    }
}
