import AppKit

enum ScrollingScreenshotPreviewStatus: Equatable {
    case waiting
    case capturing
    case noNewContent
    case unreliableOverlap
}

@MainActor
protocol ScrollingScreenshotPreviewPresenting: AnyObject {
    func show(selectionRect: CGRect)
    func update(image: NSImage?, status: ScrollingScreenshotPreviewStatus)
    func close()
}

@MainActor
final class ScrollingScreenshotPreviewPanelController: ScrollingScreenshotPreviewPresenting {
    struct Layout: Equatable {
        let frame: CGRect
        let size: CGSize
    }

    private let screenFrameProvider: (() -> CGRect?)?
    private var panel: NSPanel?
    private var previewImageView: ScrollingScreenshotPreviewImageView?
    private var previewOnRight = true
    private var status: ScrollingScreenshotPreviewStatus = .waiting

    init(screenFrameProvider: (() -> CGRect?)? = nil) {
        self.screenFrameProvider = screenFrameProvider
    }

    func show(selectionRect: CGRect) {
        close()
        let screenFrame = screenFrameProvider?() ?? Self.screenFrame(containing: selectionRect)
        guard let screenFrame,
              let layout = Self.previewLayout(selectionRect: selectionRect, screenFrame: screenFrame)
        else {
            return
        }

        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: layout.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .transient]
        panel.level = RecordingBoundaryOverlayController.controlsLevel
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.sharingType = .none

        let rootView = NSView(frame: CGRect(origin: .zero, size: layout.size))
        let previewImageView = ScrollingScreenshotPreviewImageView(frame: rootView.bounds)
        previewImageView.wantsLayer = true
        previewImageView.layer?.borderWidth = 0.5
        previewImageView.layer?.borderColor = NSColor.separatorColor.cgColor
        previewImageView.layer?.cornerRadius = 6
        previewImageView.layer?.masksToBounds = true
        rootView.addSubview(previewImageView)
        panel.contentView = rootView

        previewOnRight = layout.frame.minX >= selectionRect.maxX
        self.panel = panel
        self.previewImageView = previewImageView
        update(image: nil, status: .waiting)
        panel.setFrame(layout.frame, display: false)
        panel.orderFrontRegardless()
    }

    func update(image: NSImage?, status: ScrollingScreenshotPreviewStatus) {
        guard panel != nil else {
            return
        }
        self.status = status
        if let image, let bounds = panel?.contentView?.bounds {
            previewImageView?.frame = ScrollingScreenshotPreviewImageView.destinationRect(
                imageSize: image.size, bounds: bounds, previewOnRight: previewOnRight
            )
            previewImageView?.image = image
            panel?.invalidateShadow()
        }
        previewImageView?.needsDisplay = true
    }

    func close() {
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        previewImageView = nil
        status = .waiting
    }

    static func previewLayout(selectionRect: CGRect, screenFrame: CGRect) -> Layout? {
        let gap: CGFloat = 12
        let horizontalInset: CGFloat = 12
        let verticalInset: CGFloat = 12
        let leftSpace = selectionRect.minX - screenFrame.minX - gap - horizontalInset
        let rightSpace = screenFrame.maxX - selectionRect.maxX - gap - horizontalInset
        let preferredRight = rightSpace >= leftSpace

        for size in [preferredSize, compactSize] {
            let canUseRight = rightSpace >= size.width
            let canUseLeft = leftSpace >= size.width
            guard canUseRight || canUseLeft else {
                continue
            }

            let useRight = preferredRight ? canUseRight : !canUseLeft
            let originX = useRight
                ? selectionRect.maxX + gap
                : selectionRect.minX - gap - size.width
            let centeredY = selectionRect.midY - size.height / 2
            let originY = min(
                max(centeredY, screenFrame.minY + verticalInset),
                screenFrame.maxY - size.height - verticalInset
            )
            let frame = CGRect(origin: CGPoint(x: originX, y: originY), size: size)
            guard screenFrame.contains(frame), !frame.intersects(selectionRect) else {
                continue
            }
            return Layout(frame: frame, size: size)
        }

        return nil
    }

    private static func screenFrame(containing selectionRect: CGRect) -> CGRect? {
        NSScreen.screens.max { firstScreen, secondScreen in
            firstScreen.frame.intersection(selectionRect).area
                < secondScreen.frame.intersection(selectionRect).area
        }?.frame ?? NSScreen.main?.frame
    }

    var panelLevelForTesting: NSWindow.Level? { panel?.level }

    func panelSizeForTesting() -> CGSize? {
        panel?.frame.size
    }

    func panelIgnoresMouseEventsForTesting() -> Bool {
        panel?.ignoresMouseEvents ?? false
    }

    func previewImageForTesting() -> NSImage? {
        previewImageView?.image
    }

    func statusForTesting() -> ScrollingScreenshotPreviewStatus {
        status
    }

    func visibleFramesForTesting() -> (preview: CGRect, panel: CGRect)? {
        guard let previewImageView, let contentView = panel?.contentView else { return nil }
        return (previewImageView.frame, contentView.bounds)
    }

    private static let preferredSize = CGSize(width: 220, height: 320)
    private static let compactSize = CGSize(width: 160, height: 240)
}

final class ScrollingScreenshotPreviewImageView: NSView {
    var image: NSImage?

    override var isOpaque: Bool {
        false
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let image,
              image.size.width > 0,
              image.size.height > 0
        else {
            return
        }

        image.draw(
            in: bounds,
            from: CGRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }

    static func destinationRect(imageSize: CGSize, bounds: CGRect, previewOnRight: Bool) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.height > 0 else {
            return .zero
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let scaledSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: previewOnRight ? bounds.minX : bounds.maxX - scaledSize.width,
            y: bounds.midY - scaledSize.height / 2,
            width: scaledSize.width,
            height: scaledSize.height
        )
    }
}

private extension CGRect {
    var area: CGFloat {
        guard !isNull else {
            return 0
        }
        return width * height
    }
}
