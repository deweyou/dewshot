import AppKit

/// A small interactive panel leaves the rest of the boundary click-through.
@MainActor
final class RecordingPreparationPanel {
    private let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 208, height: 44),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    private let label = NSTextField(labelWithString: "")
    private let cancel = NSButton()
    private var onCancel: (() -> Void)?

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.sharingType = .none
        panel.isReleasedWhenClosed = false
        let chrome = HUDGlassCapsule(cornerRadius: 22)
        chrome.frame = panel.contentRect(forFrameRect: panel.frame)
        panel.contentView = chrome
        label.alignment = .center
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        cancel.isBordered = false
        cancel.contentTintColor = .secondaryLabelColor
        cancel.target = self
        cancel.action = #selector(cancelClicked)
        for view in [label, cancel] {
            chrome.controls.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: chrome.controls.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: cancel.leadingAnchor),
            label.centerYAnchor.constraint(equalTo: chrome.controls.centerYAnchor),
            cancel.trailingAnchor.constraint(equalTo: chrome.controls.trailingAnchor, constant: -8),
            cancel.centerYAnchor.constraint(equalTo: chrome.controls.centerYAnchor),
            cancel.widthAnchor.constraint(equalToConstant: 60),
            cancel.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    func show(in rect: CGRect, strings: AppStrings, onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
        cancel.title = strings.cancel
        let visible = NSScreen.screens.first { $0.frame.intersects(rect) }?.visibleFrame ?? rect
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(
            x: max(visible.minX, min(rect.midX - size.width / 2, visible.maxX - size.width)),
            y: max(visible.minY, min(rect.midY - size.height / 2, visible.maxY - size.height))
        ))
        panel.orderFrontRegardless()
    }

    func update(_ text: String) { label.stringValue = text }

    func close() {
        onCancel = nil
        panel.orderOut(nil)
    }

    @objc func cancelClicked() { onCancel?() }
}
