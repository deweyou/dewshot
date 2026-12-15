import AppKit
import SwiftUI

@MainActor
enum PermissionSettingsPage {
    case screenRecording
    case accessibility
    case inputMonitoring

    var hasAccess: Bool {
        switch self {
        case .screenRecording: ScreenRecordingPermission.hasAccess
        case .accessibility: AccessibilityPermission.hasAccess
        case .inputMonitoring: InputMonitoringPermission.hasAccess
        }
    }

    func open(guide strings: AppStrings? = nil) {
        let anchor = switch self {
        case .screenRecording: "Privacy_ScreenCapture"
        case .accessibility: "Privacy_Accessibility"
        case .inputMonitoring: "Privacy_ListenEvent"
        }
        let source = NSApp.keyWindow?.frame ?? NSApp.mainWindow?.frame
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)"),
              NSWorkspace.shared.open(url),
              let strings,
              !hasAccess else { return }

        let title = switch self {
        case .screenRecording: strings.screenRecordingGuideTitle
        case .accessibility: strings.settingsAccessibilityPermission
        case .inputMonitoring: strings.settingsInputMonitoringPermission
        }
        PermissionGuidePanel.shared.show(title: title, strings: strings, source: source, hasAccess: { hasAccess })
    }
}

@MainActor
final class PermissionGuidePanel {
    static let shared = PermissionGuidePanel()
    private static let settingsBundleID = "com.apple.systempreferences"

    private var panel: NSPanel?
    private var followTask: Task<Void, Never>?

    func show(title: String, strings: AppStrings, source: CGRect?, hasAccess: @escaping () -> Bool) {
        dismiss()
        let bundle = Bundle.main
        let appName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "DewShot"
        let icon = NSWorkspace.shared.icon(forFile: bundle.bundleURL.path)
        let card = PermissionGuideCard(
            strings: strings,
            appName: appName,
            bundleURL: bundle.bundleURL,
            icon: icon,
            dismiss: { [weak self] in self?.dismiss() }
        )
        let host = NSHostingView(rootView: card)
        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: host.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.contentView = host
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        // Keep the guide on the Settings stage when Stage Manager hides the welcome window.
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .canJoinAllApplications]
        self.panel = panel

        followTask = Task { [weak self] in
            // A macOS permission prompt can delay activation while Settings is already running.
            var launchFrame = source
            var anchorID: CGWindowID?
            var settingsWasRunning = false
            let launchDeadline = ContinuousClock.now + .seconds(5)
            while !Task.isCancelled, let self {
                if hasAccess() {
                    self.dismiss()
                    return
                }

                let settings = NSWorkspace.shared.frontmostApplication
                if settings?.bundleIdentifier == Self.settingsBundleID, let settings {
                    settingsWasRunning = true
                    if !self.position(panel, beside: settings.processIdentifier, anchorID: &anchorID) {
                        panel.orderOut(nil)
                    } else if !panel.isVisible {
                        self.present(panel, from: launchFrame)
                        launchFrame = nil
                    }
                } else {
                    let settingsIsRunning = !NSRunningApplication.runningApplications(
                        withBundleIdentifier: Self.settingsBundleID
                    ).isEmpty
                    if !settingsIsRunning && (settingsWasRunning || ContinuousClock.now >= launchDeadline) {
                        self.dismiss()
                        return
                    }
                    settingsWasRunning = settingsIsRunning
                    if panel.isVisible {
                        panel.orderOut(nil)
                    }
                }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    private func present(_ panel: NSPanel, from source: CGRect?) {
        let target = panel.frame
        guard let source, panel.screen?.frame.intersects(source) == true,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.orderFrontRegardless()
            return
        }
        panel.setFrameOrigin(CGPoint(x: source.midX - target.width / 2, y: source.midY - target.height / 2))
        panel.alphaValue = 0.2
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.36
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.85, 0.32, 1.08)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }

    func dismiss() {
        followTask?.cancel()
        followTask = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func position(_ panel: NSPanel, beside settingsPID: pid_t, anchorID: inout CGWindowID?) -> Bool {
        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        let candidates: [(id: CGWindowID, frame: CGRect)] = windows.compactMap { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == settingsPID,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let frame = WindowCandidateProvider.cocoaRect(forWindowInfo: window) else { return nil }
            return (id, frame)
        }
        func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
            let intersection = a.intersection(b)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        guard let anchor = Self.settingsAnchor(in: candidates, pinnedID: anchorID),
              let screen = NSScreen.screens.max(by: {
                  overlap($0.frame, anchor.frame) < overlap($1.frame, anchor.frame)
              }) else { return false }
        anchorID = anchor.id
        let settingsWindow = anchor.frame
        let origin = Self.origin(for: panel.frame.size, beside: settingsWindow, in: screen.visibleFrame)
        if panel.frame.origin != origin {
            panel.setFrameOrigin(origin)
        }
        return true
    }

    static func settingsAnchor(in windows: [(id: CGWindowID, frame: CGRect)], pinnedID: CGWindowID?) -> (id: CGWindowID, frame: CGRect)? {
        if let pinnedID { return windows.first { $0.id == pinnedID } }
        // WindowServer lists sheets and pickers ahead of their parent. Start at the back.
        return windows.reversed().first { $0.frame.width >= 600 && $0.frame.height >= 400 }
    }

    static func origin(for size: CGSize, beside window: CGRect?, in visibleFrame: CGRect) -> CGPoint {
        let gap: CGFloat = 12
        let inset = visibleFrame.insetBy(dx: gap, dy: gap)
        guard let window else {
            return CGPoint(x: max(inset.minX, inset.maxX - size.width), y: inset.minY)
        }

        // Leave the sidebar clear and keep the drag source near the permission list.
        let x = window.maxX - gap - size.width
        let y = window.minY + gap
        return CGPoint(x: min(max(x, inset.minX), max(inset.minX, inset.maxX - size.width)),
                       y: min(max(y, inset.minY), max(inset.minY, inset.maxY - size.height)))
    }
}

private struct PermissionGuideCard: View {
    let strings: AppStrings
    let appName: String
    let bundleURL: URL
    let icon: NSImage
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(.primary.opacity(0.07), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(strings.quickAccessClose)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up").font(.system(size: 21, weight: .heavy))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(strings.permissionGuideMessage(appName: appName))
                        .font(.system(size: 13, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                    Text(appName)
                    Spacer()
                    Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 42)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.1)))
                .overlay {
                    PermissionAppDragSource(bundleURL: bundleURL, icon: icon)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .frame(width: 460)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.primary.opacity(0.10), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .fixedSize()
    }
}

private struct PermissionAppDragSource: NSViewRepresentable {
    let bundleURL: URL
    let icon: NSImage

    func makeNSView(context: Context) -> PermissionAppDragView {
        PermissionAppDragView(bundleURL: bundleURL, icon: icon)
    }

    func updateNSView(_ view: PermissionAppDragView, context: Context) {}
}

final class PermissionAppDragView: NSView, NSDraggingSource {
    let bundleURL: URL
    private let icon: NSImage

    init(bundleURL: URL, icon: NSImage) {
        self.bundleURL = bundleURL
        self.icon = icon
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let item = NSDraggingItem(pasteboardWriter: bundleURL as NSURL)
        item.setDraggingFrame(CGRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
