import AppKit
import Combine
import FrameCore
import Observation
import SwiftUI

enum FirstRunSetupProgress: String {
    case new
    case inProgress
    case finished

    var requiresSetup: Bool { self != .finished }
}

@MainActor
@Observable
final class FirstRunSetupState {
    enum Phase {
        case needsPermission
        case waitingForPermission
        case ready
    }

    var showingTutorial = false
    private(set) var phase: Phase
    private(set) var grantedOptionalPermissions: Set<PermissionSettingsPage>
    private let hasAccess: () -> Bool
    private let readOptionalPermissions: () -> Set<PermissionSettingsPage>
    private let requestAccess: () -> Void
    private let openSettings: () -> Void
    private var isRequesting = false

    init(
        hasAccess: @escaping () -> Bool,
        requestAccess: @escaping () -> Void,
        openSettings: @escaping () -> Void,
        readOptionalPermissions: @escaping () -> Set<PermissionSettingsPage> = { [] }
    ) {
        self.hasAccess = hasAccess
        self.requestAccess = requestAccess
        self.openSettings = openSettings
        self.readOptionalPermissions = readOptionalPermissions
        phase = hasAccess() ? .ready : .needsPermission
        grantedOptionalPermissions = readOptionalPermissions()
    }

    func refresh() {
        if hasAccess() {
            if phase != .ready { AppTelemetry.setup(granted: true, transition: true) }
            phase = .ready
        } else if phase == .ready {
            phase = .needsPermission
            showingTutorial = false
        }
        grantedOptionalPermissions = readOptionalPermissions()
    }

    func requestPermission() {
        guard !isRequesting else { return }
        refresh()
        guard phase != .ready else { return }
        isRequesting = true
        defer { isRequesting = false }

        if phase == .needsPermission {
            phase = .waitingForPermission
            requestAccess()
            refresh()
        }
        if phase == .waitingForPermission {
            openSettings()
        }
    }
}

@MainActor
final class FirstRunSetupWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show(
        strings: AppStrings,
        screenshotShortcut: ScreenshotShortcut?,
        recordingShortcut: ScreenshotShortcut?,
        requiresShortcuts: Bool,
        shortcutControls: FirstRunShortcutControls,
        hasAccess: @escaping () -> Bool,
        canFinish: @escaping () -> Bool,
        onStartCapture: @escaping () -> Void
    ) {
        if let window {
            present(window)
            return
        }

        SettingsStore.setFirstRunSetupProgress(.inProgress)
        let state = FirstRunSetupState(
            hasAccess: hasAccess,
            requestAccess: { _ = ScreenRecordingPermission.requestAccess() },
            openSettings: { ScreenRecordingPermission.openSettings(strings: strings) },
            readOptionalPermissions: {
                Set([PermissionSettingsPage.accessibility, .inputMonitoring].filter(\.hasAccess))
            }
        )
        let view = FirstRunSetupView(
            strings: strings,
            screenshotShortcut: screenshotShortcut,
            recordingShortcut: recordingShortcut,
            state: state,
            requiresShortcuts: requiresShortcuts,
            shortcutControls: shortcutControls,
            onStartCapture: { [weak self] in
                guard canFinish() else {
                    state.showingTutorial = false
                    state.refresh()
                    return
                }
                let appliedDefault = AppTelemetry.applyWelcomeDefaultIfNeeded(bundleID: Bundle.main.bundleIdentifier, defaults: .standard)
                AppTelemetry.refresh()
                if appliedDefault { AppTelemetry.setup(granted: hasAccess()) }
                self?.finishIfVisible()
                onStartCapture()
            }
        )
        let host = NSHostingController(rootView: view)
        let frame = CGRect(origin: .zero, size: host.view.fittingSize)
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = strings.firstRunTitle
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.setFrame(frame, display: false)
        window.delegate = self
        window.center()
        self.window = window
        present(window)
    }

    private func finishIfVisible() {
        guard let window else { return }
        SettingsStore.setFirstRunSetupProgress(.finished)
        window.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.terminate(nil)
        return false
    }

    func windowWillClose(_ notification: Notification) {
        PermissionGuidePanel.shared.dismiss()
        window = nil
    }

    private func present(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor @Observable
final class ShortcutRegistrationStatus {
    var messages: [HotKeyController.HotKeyKind: String] = [:]
}

@MainActor
struct FirstRunShortcutControls {
    var status = ShortcutRegistrationStatus()
    var apply: (HotKeyController.HotKeyKind, ScreenshotShortcut?) -> String? = { _, _ in nil }
    var recordingChanged: (Bool) -> Void = { _ in }
    var configuredShortcuts: (() -> (ScreenshotShortcut?, ScreenshotShortcut?))?
}

struct FirstRunSetupView: View {
    let strings: AppStrings
    @State var screenshotShortcut: ScreenshotShortcut?
    @State var recordingShortcut: ScreenshotShortcut?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: FirstRunSetupState
    var requiresShortcuts = true
    var shortcutControls = FirstRunShortcutControls()
    let onStartCapture: () -> Void
    @State private var shortcutErrors: [HotKeyController.HotKeyKind: String] = [:]

    @State private var editingShortcut = false
    private let permissionRefresh = Timer.publish(every: 0.7, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            WelcomeLandscape()
                .drawingGroup(opaque: true)
                .blur(radius: state.showingTutorial ? 0 : 14, opaque: true)
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.28), .clear],
                                   startPoint: UnitPoint(x: 0.5, y: 0.21),
                                   endPoint: UnitPoint(x: 0.5, y: 0.48))
                        .opacity(state.showingTutorial ? 0 : 1)
                }
                .accessibilityHidden(true)

            if state.showingTutorial {
                CaptureLesson(strings: strings, toolbar: SettingsStore.captureToolbar())
                    .overlay(alignment: .bottom) {
                        primaryButton
                            .environment(\.colorScheme, .dark)
                            .padding(.bottom, 48)
                    }
                    .overlay(alignment: .bottomLeading) {
                        backButton.padding(14)
                    }
            } else {
                VStack(spacing: 0) {
                    hero.fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        setupCards
                            .padding(.horizontal, 48)
                            .padding(.top, 32)
                            .padding(.bottom, 12)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    primaryButton
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(14)
                }
                .environment(\.colorScheme, .dark)
            }
        }
        .frame(width: 580, height: 610)
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.38), value: state.showingTutorial)
        .ignoresSafeArea()
        .onAppear { AppTelemetry.setup(granted: state.phase == .ready) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if let shortcuts = shortcutControls.configuredShortcuts?() {
                screenshotShortcut = shortcuts.0
                recordingShortcut = shortcuts.1
            }
        }
        .onReceive(permissionRefresh) { _ in state.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refresh()
        }
    }

    private var chinese: Bool { strings.language == .zhHans }

    private static let logo = Bundle.main.url(forResource: "dewshot-logo", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    @ViewBuilder
    private var welcomeIcon: some View {
        if let logo = Self.logo {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            let mark = Image(nsImage: logo)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.82)],
                                                 startPoint: .top, endPoint: .bottom))
                .frame(width: 30, height: 30)
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                .frame(width: 56, height: 56)
            if #available(macOS 26, *) {
                mark.glassEffect(.regular, in: shape)
            } else {
                mark.background(.thinMaterial, in: shape)
            }
        } else {
            Image(nsImage: NSApp.applicationIconImage).resizable()
        }
    }

    private static let wordmark = Bundle.main.url(forResource: "dewshot-wordmark", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    private var hero: some View {
        VStack(spacing: 7) {
            welcomeIcon
                .frame(width: 62, height: 62)
                .accessibilityHidden(true)
            HStack(alignment: .center, spacing: 8) {
                Text(chinese ? "准备好使用" : "Get ready to use")
                if let wordmark = Self.wordmark {
                    Image(nsImage: wordmark)
                        .renderingMode(.template)
                        .resizable().scaledToFit().frame(height: 24)
                } else {
                    Text(verbatim: "DewShot")
                }
            }
            .font(.system(size: 27, weight: .bold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chinese ? "准备好使用 DewShot" : "Get ready to use DewShot")
            .accessibilityAddTraits(.isHeader)
            Text(chinese ? "在系统设置中开启以下权限，充分体验 DewShot。" :
                "Enable these permissions in System Settings to get the most out of DewShot.")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.9))
        }
        .padding(.top, 38)
    }

    private var shortcutCard: some View {
        HStack(spacing: 16) {
            cardIcon("keyboard", tint: .gray)
            shortcutEditor(.screenshot, title: chinese ? strings.firstRunScreenshot : "Capture")
            Spacer(minLength: 0)
            shortcutEditor(.recording, title: chinese ? strings.firstRunRecording : "Record")
        }
        .padding(.horizontal, 20)
        .frame(height: 66)
        .background(cardBackground)
    }

    private func shortcutEditor(_ kind: HotKeyController.HotKeyKind, title: String) -> some View {
        let isScreenshot = kind == .screenshot
        let current = isScreenshot ? screenshotShortcut : recordingShortcut
        let message = shortcutErrors[kind] ?? shortcutControls.status.messages[kind]
        return HStack(spacing: 8) {
            Text(title).font(.system(size: 14, weight: .medium)).fixedSize()
            ShortcutRecorderControl(
                strings: strings, accessibilityLabel: chinese ? title + "快捷键" : title + " shortcut", shortcut: current,
                validationMessage: message,
                reservedShortcuts: [],
                duplicateShortcut: isScreenshot ? recordingShortcut : screenshotShortcut,
                onShortcutChange: { value in
                    if let error = shortcutControls.apply(kind, value) {
                        shortcutErrors[kind] = error
                        return false
                    }
                    if isScreenshot { screenshotShortcut = value } else { recordingShortcut = value }
                    shortcutErrors[kind] = nil
                    return true
                },
                onValidationFailure: { failure in
                    if let failure { shortcutErrors[kind] = strings.settingsShortcutRecorderError(failure) }
                },
                onRecordingChange: { active in
                    editingShortcut = active
                    if active {
                        shortcutErrors[kind] = nil
                    }
                    shortcutControls.recordingChanged(active)
                }
            ).fixedSize()
            .overlay {
                if message != nil {
                    RoundedRectangle(cornerRadius: SettingsShortcutRecorderMetrics.cornerRadius)
                        .strokeBorder(Color(nsColor: .systemRed).opacity(0.85), lineWidth: 1)
                        .overlay(alignment: .leading) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 10)).foregroundStyle(Color(nsColor: .systemRed))
                                .padding(.leading, 5)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var setupCards: some View {
        VStack(spacing: 10) {
            if requiresShortcuts {
                shortcutCard
                Divider().overlay(.white.opacity(0.15)).padding(.vertical, 10)
            }
            permissionRow(
                .screenRecording, title: chinese ? "屏幕录制" : "Screen Recording",
                purpose: chinese ? "允许 DewShot 截图和录制屏幕。" : "Let DewShot take screenshots and record your screen.",
                icon: "camera.viewfinder"
            )
            permissionRow(
                .accessibility, title: chinese ? "辅助功能" : "Accessibility",
                purpose: chinese ? "允许 DewShot 在滚动截图时自动滚动。" : "Let DewShot scroll automatically during capture.",
                icon: "figure.arms.open"
            )
            permissionRow(
                .inputMonitoring, title: chinese ? "输入监控" : "Input Monitoring",
                purpose: chinese ? "允许 DewShot 在录屏时显示按键。" : "Let DewShot show keystrokes in recordings.",
                icon: "keyboard.badge.eye"
            )
        }
    }

    private func cardIcon(_ icon: String, tint: Color) -> some View {
        Image(systemName: icon)
            .font(.system(size: 22, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 11))
            .accessibilityHidden(true)
    }

    private func permissionRow(
        _ page: PermissionSettingsPage,
        title: String,
        purpose: String,
        icon: String
    ) -> some View {
        let tint: Color = switch page {
        case .screenRecording: .indigo
        case .accessibility: .blue
        case .inputMonitoring: .teal
        }
        return HStack(spacing: 16) {
            cardIcon(icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 16, weight: .semibold))
                    if page != .screenRecording {
                        Text(strings.language == .zhHans ? "可选" : "Optional")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                }
                Text(purpose)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if page == .screenRecording ? state.phase == .ready : state.grantedOptionalPermissions.contains(page) {
                HStack(spacing: 5) {
                    Text(chinese ? "已完成" : "Done")
                    Image(systemName: "checkmark")
                }
                .font(.system(size: 13, weight: .medium))
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title), \(strings.settingsPermissionGranted)")
            } else {
                Button {
                    if page == .screenRecording { state.requestPermission() } else { page.open(guide: strings) }
                } label: {
                    Text(chinese ? "开启" : "Enable")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title), \(strings.settingsOpenSystemSettings)")
            }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 66)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(.white.opacity(0.085)))
            .overlay(shape.strokeBorder(.white.opacity(0.24), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.07), radius: 8, y: 3)
    }

    var canStartCapture: Bool {
        guard state.phase == .ready else { return false }
        guard requiresShortcuts else { return true }
        return (screenshotShortcut == nil || screenshotShortcut != recordingShortcut) && !editingShortcut
            && shortcutErrors.isEmpty && shortcutControls.status.messages.isEmpty
    }

    private var permissionMessage: String {
        switch state.phase {
        case .needsPermission: strings.firstRunPermissionExplanation
        case .waitingForPermission: strings.firstRunPermissionWaiting
        case .ready: canStartCapture ? strings.firstRunReady : (strings.language == .zhHans ? "请完成快捷键设置，或清空快捷键。" : "Finish editing or clear the conflicting shortcut.")
        }
    }

    private var backButton: some View {
        Button {
            state.showingTutorial = false
        } label: {
            let arrow = Image(systemName: "chevron.left")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 30)
                .contentShape(Circle())
            if #available(macOS 26, *) {
                arrow.glassEffect(.regular.interactive(), in: Circle())
            } else {
                arrow.background(.white.opacity(0.12), in: Circle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chinese ? "返回" : "Back")
    }

    private var primaryButton: some View {
        let tutorial = state.showingTutorial
        let button = Button {
            if tutorial {
                if canStartCapture { onStartCapture() }
            } else {
                state.refresh()
                state.showingTutorial = canStartCapture
            }
        } label: {
            Text(tutorial ? strings.firstRunStartCapture : (chinese ? "继续" : "Continue"))
                .font(.system(size: tutorial ? 17 : 14, weight: tutorial ? .semibold : .medium))
                .frame(minWidth: tutorial ? 142 : 54, minHeight: tutorial ? 46 : 30)
        }
        return Group {
            if #available(macOS 26, *) {
                button.buttonStyle(WelcomeGlassButtonStyle())
            } else {
                button.buttonStyle(.bordered).tint(.primary)
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .keyboardShortcut(.defaultAction)
        .disabled(!canStartCapture)
        .help(permissionMessage)
    }
}

@available(macOS 26, *)
private struct WelcomeGlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 13)
            .foregroundStyle(isEnabled ? Color.white : Color.secondary)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive(isEnabled), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
