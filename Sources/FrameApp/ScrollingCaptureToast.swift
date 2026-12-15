import AppKit

@MainActor
final class ScrollingCaptureToast: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(wrappingLabelWithString: "")
    private var presented = false

    init() {
        super.init(frame: .zero)
        isHidden = true
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.94).cgColor
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        layer?.borderWidth = 0.5
        icon.contentTintColor = .white
        icon.symbolConfiguration = .init(pointSize: 15, weight: .medium)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.isSelectable = false
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(_ message: String, symbol: String) -> CGSize {
        label.stringValue = message
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let font = label.font ?? .systemFont(ofSize: 13, weight: .medium)
        let textWidth = (message as NSString).size(withAttributes: [.font: font]).width
        let width = min(300, ceil(textWidth) + 6)
        let textBounds = CGRect(x: 0, y: 0, width: width, height: 200)
        let height = ceil(label.cell?.cellSize(forBounds: textBounds).height ?? 17)
        let size = CGSize(width: width + 54, height: max(38, height + 20))
        icon.frame = CGRect(x: 14, y: floor((size.height - 18) / 2), width: 18, height: 18)
        label.frame = CGRect(x: 40, y: floor((size.height - height) / 2), width: width, height: height)
        return size
    }

    static func placement(size: CGSize, selection: CGRect, screen: CGRect, toolbar: CGRect) -> CGRect {
        let safe = screen.insetBy(dx: 12, dy: 12)
        let x = min(max((selection.midX - size.width / 2).rounded(), safe.minX), safe.maxX - size.width)
        let candidates = [
            selection.maxY + 16,
            max(selection.maxY, toolbar.maxY) + 16,
            selection.minY - size.height - 16,
            min(selection.minY, toolbar.minY) - size.height - 16
        ]
        for y in candidates {
            let rect = CGRect(x: x, y: min(y.rounded(), safe.maxY - size.height), width: size.width, height: size.height)
            if safe.contains(rect), !rect.intersects(toolbar.insetBy(dx: -8, dy: -8)),
               !rect.intersects(selection) { return rect }
        }
        // Edge-to-edge selections have no room outside the capture.
        let top = toolbar.midY > selection.midY ? min(toolbar.minY - 16, safe.maxY) : safe.maxY
        return CGRect(x: x, y: max(safe.minY, top - size.height), width: size.width, height: size.height)
    }

    func show() {
        guard !presented else { return }
        presented = true
        if isHidden { alphaValue = 0 }
        isHidden = false
        fade(to: 1)
    }

    func dismiss(animated: Bool = true, completion: @escaping @MainActor () -> Void = {}) {
        guard presented else { return }
        presented = false
        guard animated else {
            isHidden = true
            completion()
            return
        }
        fade(to: 0) { [weak self] in
            guard let self, !self.presented else { return }
            self.isHidden = true
            completion()
        }
    }

    private func fade(to value: CGFloat, completion: @escaping @MainActor () -> Void = {}) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            alphaValue = value
            completion()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            animator().alphaValue = value
        } completionHandler: {
            MainActor.assumeIsolated { completion() }
        }
    }
}
