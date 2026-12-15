import AVFoundation
import CoreImage
import CoreMedia
import Foundation
import FrameCore

protocol RecordingFrameEncoding: AnyObject {
    var pausedDuration: TimeInterval { get set }
    var endTime: TimeInterval? { get set }
    var hasFrames: Bool { get }
    func cancel()
    func append(_ sampleBuffer: CMSampleBuffer, overlayRenderer: RecordingOverlayRenderer?) throws
    func finish() async throws -> URL
}

final class MP4RecordingFrameEncoder: RecordingFrameEncoding {
    var pausedDuration: TimeInterval = 0
    var endTime: TimeInterval?
    private(set) var hasFrames = false

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }

    private let outputURL: URL
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var didStartSession = false
    private var firstPresentationTime: CMTime?

    init(outputURL: URL, pixelSize: CGSize) throws {
        self.outputURL = outputURL
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: max(1, Int(pixelSize.width.rounded())),
                AVVideoHeightKey: max(1, Int(pixelSize.height.rounded())),
            ]
        )
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else {
            throw RecordingServiceError.outputFailed("无法创建 MP4 写入器。")
        }
        writer.add(input)
        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: max(1, Int(pixelSize.width.rounded())),
                kCVPixelBufferHeightKey as String: max(1, Int(pixelSize.height.rounded())),
            ]
        )
    }

    func append(_ sampleBuffer: CMSampleBuffer, overlayRenderer: RecordingOverlayRenderer?) throws {
        guard CMSampleBufferDataIsReady(sampleBuffer) else {
            return
        }

        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if writer.status == .unknown {
            guard writer.startWriting() else {
                throw RecordingServiceError.outputFailed(writer.error?.localizedDescription ?? "MP4 写入启动失败。")
            }
        }

        if !didStartSession {
            writer.startSession(atSourceTime: .zero)
            didStartSession = true
        }

        guard writer.status == .writing else {
            throw RecordingServiceError.outputFailed(writer.error?.localizedDescription ?? "MP4 写入失败。")
        }

        if input.isReadyForMoreMediaData {
            let adjusted = presentationTime - CMTime(seconds: pausedDuration, preferredTimescale: 60000)
            if firstPresentationTime == nil { firstPresentationTime = adjusted }
            let normalizedPresentationTime = adjusted - (firstPresentationTime ?? adjusted)
            let outputBuffer = overlayRenderer?.render(pixelBuffer: imageBuffer, at: presentationTime) ?? imageBuffer
            guard adaptor.append(outputBuffer, withPresentationTime: normalizedPresentationTime) else {
                throw RecordingServiceError.outputFailed(writer.error?.localizedDescription ?? "MP4 帧写入失败。")
            }
            hasFrames = true
        }
    }

    func finish() async throws -> URL {
        guard hasFrames else {
            throw RecordingServiceError.outputFailed("MP4 没有可写入的录屏帧。")
        }

        if let endTime, endTime > 0, writer.status == .writing {
            writer.endSession(atSourceTime: CMTime(seconds: endTime, preferredTimescale: 60000))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw RecordingServiceError.outputFailed(writer.error?.localizedDescription ?? "MP4 写入完成失败。")
        }
        return outputURL
    }
}
