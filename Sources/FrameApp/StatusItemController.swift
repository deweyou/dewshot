import AppKit
import FrameCore

enum StatusItemRecordingState {
    case idle
    case recording
    case paused
}

@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let onCaptureAction: () -> Void
    private let onCaptureModeAction: ((SelectionOverlayInitialMode) -> Void)?
    private let onRecordAction: () -> Void
    private let onOpenImageAction: (() -> Void)?
    private let onOpenClipboardImageAction: (() -> Void)?
    private let onHistoryAction: () -> Void
    private let onSettingsAction: () -> Void
    private let onToggleRecordingAction: () -> Void
    private let onStopRecordingAction: () -> Void
    private var strings: AppStrings
    private var screenshotShortcut: ScreenshotShortcut?
    private let isDevelopment: Bool
    private var recordingShortcut: ScreenshotShortcut?
    private var recordingState: StatusItemRecordingState = .idle

    init(
        statusItem: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength),
        strings: AppStrings = AppStrings.current(),
        screenshotShortcut: ScreenshotShortcut? = SettingsStore.screenshotShortcut(),
        recordingShortcut: ScreenshotShortcut? = SettingsStore.recordingShortcut(),
        isDevelopment: Bool = false,
        onCapture: @escaping () -> Void,
        onCaptureMode: ((SelectionOverlayInitialMode) -> Void)? = nil,
        onRecord: @escaping () -> Void = {},
        onHistory: @escaping () -> Void,
        onSettings: @escaping () -> Void,
        onToggleRecording: @escaping () -> Void = {},
        onStopRecording: @escaping () -> Void = {},
        onOpenImage: (() -> Void)? = nil,
        onOpenClipboardImage: (() -> Void)? = nil
    ) {
        self.statusItem = statusItem
        self.strings = strings
        self.screenshotShortcut = screenshotShortcut
        self.recordingShortcut = recordingShortcut
        self.isDevelopment = isDevelopment
        self.onCaptureAction = onCapture
        self.onCaptureModeAction = onCaptureMode
        self.onRecordAction = onRecord
        self.onHistoryAction = onHistory
        self.onSettingsAction = onSettings
        self.onToggleRecordingAction = onToggleRecording
        self.onStopRecordingAction = onStopRecording
        self.onOpenImageAction = onOpenImage
        self.onOpenClipboardImageAction = onOpenClipboardImage

        super.init()

        configureStatusItem()
    }

    func removeFromMenuBar() {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    func reloadMenu(strings: AppStrings) {
        self.strings = strings
        configureStatusItem()
    }

    func setRecordingState(_ recordingState: StatusItemRecordingState) {
        self.recordingState = recordingState
        configureStatusItem()
    }

    func updateShortcuts(
        screenshotShortcut: ScreenshotShortcut?,
        recordingShortcut: ScreenshotShortcut?
    ) {
        self.screenshotShortcut = screenshotShortcut
        self.recordingShortcut = recordingShortcut
        configureStatusItem()
    }

    private func configureStatusItem() {
        if let statusButton = statusItem.button {
            let image = recordingState == .idle ? loadStatusIcon() : makeRecordingIcon()
            image?.isTemplate = recordingState == .idle
            image?.size = NSSize(width: 18, height: 18)
            statusButton.image = image
            statusButton.toolTip = isDevelopment ? "DewShot Dev" : "DewShot"
            statusButton.title = isDevelopment ? "Dev" : (image == nil ? "DewShot" : "")
            statusButton.imagePosition = image == nil ? .noImage : (isDevelopment ? .imageLeft : .imageOnly)
        }

        let menu = NSMenu()
        if recordingState != .idle {
            menu.addItem(menuItem(title: strings.menuStopRecording, action: #selector(onStopRecording(_:))))
            menu.addItem(menuItem(title: recordingState == .paused ? strings.resumeRecording : strings.pauseRecording,
                                  action: #selector(toggleRecording)))
            menu.addItem(.separator())
        }
        menu.addItem(menuItem(
            title: strings.menuCapture,
            action: #selector(onCapture(_:)),
            shortcut: screenshotShortcut
        ))
        menu.addItem(menuItem(
            title: strings.menuRecordScreen,
            action: #selector(onRecord(_:)),
            shortcut: recordingShortcut
        ))
        menu.addItem(.separator())
        if onCaptureModeAction != nil {
            let commands: [(String, SelectionOverlayInitialMode)] = [
                (strings.menuFullScreenCapture, .fullScreen),
                (strings.menuDelayedCapture, .delayedScreenshot),
                (strings.scrollingScreenshotAction, .scrollingScreenshot),
                (strings.quickAccessOCR, .recognizeText),
            ]
            for (title, mode) in commands {
                let item = menuItem(title: title, action: #selector(onCaptureMode(_:)))
                item.representedObject = mode
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        if onOpenImageAction != nil {
            menu.addItem(menuItem(title: strings.editorLabel("打开图片…", "Open Image…"), action: #selector(onOpenImage(_:))))
        }
        if onOpenClipboardImageAction != nil {
            menu.addItem(menuItem(title: strings.editorLabel("从剪贴板打开图片", "Open Clipboard Image"), action: #selector(onOpenClipboardImage(_:))))
        }
        menu.addItem(menuItem(title: strings.menuCaptureHistory, action: #selector(onHistory(_:))))
        menu.addItem(menuItem(title: strings.menuSettings, action: #selector(onSettings(_:))))
        menu.addItem(.separator())
        menu.addItem(menuItem(title: strings.menuQuit, action: #selector(onQuit(_:))))

        statusItem.menu = menu
    }

    @objc private func onCaptureMode(_ sender: NSMenuItem) {
        if let mode = sender.representedObject as? SelectionOverlayInitialMode {
            onCaptureModeAction?(mode)
        }
    }

    private func menuItem(
        title: String,
        action: Selector,
        shortcut: ScreenshotShortcut? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(
            title: title,
            action: action,
            keyEquivalent: shortcut?.key.displayName.lowercased() ?? ""
        )
        item.target = self
        if let shortcut {
            item.keyEquivalentModifierMask = shortcut.appKitModifierFlags
        }
        return item
    }

    private func loadStatusIcon() -> NSImage? {
        if let image = NSImage(named: "FrameStatusIconTemplate") {
            return image
        }

        guard let imageURL = Bundle.main.url(
            forResource: "FrameStatusIconTemplate",
            withExtension: "png",
            subdirectory: "menubar"
        ) else {
            return nil
        }

        return NSImage(contentsOf: imageURL)
    }

    private func makeRecordingIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        (recordingState == .paused ? NSColor.systemOrange : .systemRed).setFill()
        NSBezierPath(ovalIn: CGRect(x: 4, y: 4, width: 10, height: 10)).fill()
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    @objc private func onCapture(_ sender: NSMenuItem) {
        onCaptureAction()
    }

    @objc private func onRecord(_ sender: NSMenuItem) {
        onRecordAction()
    }

    @objc private func toggleRecording() { onToggleRecordingAction() }

    @objc private func onStopRecording(_ sender: NSMenuItem) {
        onStopRecordingAction()
    }

    @objc private func onOpenImage(_ sender: NSMenuItem) { onOpenImageAction?() }

    @objc private func onOpenClipboardImage(_ sender: NSMenuItem) { onOpenClipboardImageAction?() }

    @objc private func onHistory(_ sender: NSMenuItem) {
        onHistoryAction()
    }

    @objc private func onSettings(_ sender: NSMenuItem) {
        onSettingsAction()
    }

    @objc private func onQuit(_ sender: NSMenuItem) {
        NSApp.terminate(nil)
    }
}

private extension ScreenshotShortcut {
    var appKitModifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) {
            flags.insert(.command)
        }
        if modifiers.contains(.option) {
            flags.insert(.option)
        }
        if modifiers.contains(.control) {
            flags.insert(.control)
        }
        if modifiers.contains(.shift) {
            flags.insert(.shift)
        }
        return flags
    }
}
