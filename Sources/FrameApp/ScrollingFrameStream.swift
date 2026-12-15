import AppKit
import ScreenCaptureKit
import VideoToolbox

/// The output queue owns no backlog. While stitching, replace the waiting surface.
final class ScrollingFrameStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var latest: CVPixelBuffer?
    private var closed = false
    private let notify: @MainActor @Sendable (ScrollingFrameStream) -> Void
    @MainActor private var stream: SCStream?
    @MainActor private var stopped: Bool { lock.withLock { closed } }
    @MainActor private(set) var ready = false

    init(notify: @escaping @MainActor @Sendable (ScrollingFrameStream) -> Void) {
        self.notify = notify
    }

    @MainActor
    func start(rect: CGRect, width: Int, height: Int) async {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(rect) }),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard !stopped, let display = content.displays.first(where: { $0.displayID == number.uint32Value })
            else { return }
            let apps = content.applications.filter { $0.processID == getpid() }
            let documents = content.windows.filter { $0.owningApplication?.processID == getpid() && $0.windowLayer == 0 }
            let filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: documents)
            let config = SCStreamConfiguration()
            config.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                       width: rect.width, height: rect.height)
            config.width = width
            config.height = height
            config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            config.queueDepth = 4
            config.showsCursor = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            let capture = SCStream(filter: filter, configuration: config, delegate: self)
            try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "DewShot.scroll"))
            try await capture.startCapture()
            guard !stopped else {
                try? await capture.stopCapture()
                return
            }
            stream = capture
        } catch {
            stop() // The controller keeps sampling snapshots if streaming is unavailable.
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let info = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              info.first?[.status] as? Int == SCFrameStatus.complete.rawValue,
              let buffer = sampleBuffer.imageBuffer else { return }
        offer(buffer)
    }

    func offer(_ buffer: CVPixelBuffer) {
        let wake = lock.withLock {
            guard !closed else { return false }
            let wasEmpty = latest == nil
            latest = buffer
            return wasEmpty
        }
        if wake {
            Task { @MainActor [weak self] in
                guard let self, !stopped else { return }
                notify(self)
            }
        }
    }

    @MainActor
    func take() -> CGImage? {
        guard !stopped, let buffer = lock.withLock({
            defer { latest = nil }
            return latest
        }) else { return nil }
        var image: CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image) == noErr else {
            stop()
            return nil
        }
        ready = true
        return image
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in self?.stop() }
    }

    @MainActor
    func stop() {
        ready = false
        lock.withLock {
            closed = true
            latest = nil
        }
        if let stream {
            self.stream = nil
            stream.stopCapture { _ in }
        }
    }
}
