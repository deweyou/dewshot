import AppKit

@MainActor
final class ActiveRecordingHUDPanelController {
    static let recordingAccentColor = NSColor.systemRed
    private static let layout = CaptureToolbarLayout.regular
    private static let buttonGroupWidth = 3 * layout.buttonWidth
    private static let timerSpacing: CGFloat = 4
    private static let timerWidth: CGFloat = 54
    private static let trailingPadding: CGFloat = 10
    private static let panelSize = CGSize(
        width: layout.horizontalPadding + buttonGroupWidth + timerSpacing + timerWidth + trailingPadding,
        height: layout.height
    )

    private let panel = NSPanel(
        contentRect: CGRect(origin: .zero, size: panelSize),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    private let rootView = RecordingHUDRootView()
    private let chromeView = HUDGlassCapsule(cornerRadius: layout.height / 2)
    private let buttonStackView = NSStackView()
    private let elapsedLabel = NSTextField(labelWithString: "00:00")
    private var onStop: () -> Void = {}
    private var onRestart: () -> Void = {}
    private var onDelete: () -> Void = {}
    private var isStopping = false
    private var renderedButtonState: ButtonState?

    private struct ButtonState: Equatable {
        let isStopping: Bool
    }

    init() {
        configurePanel()
        configureContent()
    }

    func show(
        near selectionRect: CGRect,
        elapsed: TimeInterval,
        isPaused: Bool,
        stop: @escaping () -> Void,
        restart: @escaping () -> Void,
        delete: @escaping () -> Void
    ) {
        onStop = stop
        onRestart = restart
        onDelete = delete
        isStopping = false
        renderedButtonState = nil
        resizePanelToContent()
        update(elapsed: elapsed, isPaused: isPaused)
        position(near: selectionRect)
        refreshPanelRendering()
        panel.orderFrontRegardless()
        enforcePanelFrameSize(display: true)
        refreshPanelRendering()
        Task { @MainActor [weak self] in
            self?.enforcePanelFrameSize(display: true)
            self?.refreshPanelRendering()
        }
    }

    func update(elapsed: TimeInterval, isPaused: Bool) {
        elapsedLabel.stringValue = formattedElapsed(elapsed)
        installButtonsIfNeeded()
    }

    func setStopping(_ isStopping: Bool) {
        guard self.isStopping != isStopping else {
            return
        }

        self.isStopping = isStopping
        installButtonsIfNeeded()
    }

    func close() {
        panel.orderOut(nil)
    }

    func buttonLabelsForTesting() -> [String] {
        buttonStackView.arrangedSubviews
            .compactMap { $0 as? NSButton }
            .compactMap { $0.accessibilityLabel() }
    }

    func elapsedTextForTesting() -> String {
        elapsedLabel.stringValue
    }

    func elapsedTextColorForTesting() -> NSColor? {
        elapsedLabel.textColor
    }

    func buttonTintColorForTesting(accessibilityLabel: String) -> NSColor? {
        buttonStackView.arrangedSubviews
            .compactMap { $0 as? NSButton }
            .first { $0.accessibilityLabel() == accessibilityLabel }?
            .contentTintColor
    }

    func panelSizeForTesting() -> CGSize {
        panel.frame.size
    }

    func panelSizeLimitsForTesting() -> (minSize: CGSize, maxSize: CGSize, contentMinSize: CGSize, contentMaxSize: CGSize) {
        (
            minSize: panel.minSize,
            maxSize: panel.maxSize,
            contentMinSize: panel.contentMinSize,
            contentMaxSize: panel.contentMaxSize
        )
    }

    func panelHasSystemShadowForTesting() -> Bool {
        panel.hasShadow
    }

    func usesRegularGlassForTesting() -> Bool {
        chromeView.usesUntintedRegularGlass
    }

    func buttonFramesForTesting() -> [CGRect] {
        buttonStackView.arrangedSubviews.map { $0.convert($0.bounds, to: rootView) }
    }

    func setAppearanceForTesting(_ appearance: NSAppearance) {
        panel.appearance = appearance
        refreshPanelRendering()
    }

    func rootViewFrameForTesting() -> CGRect {
        rootView.frame
    }

    func chromeViewFrameForTesting() -> CGRect {
        chromeView.frame
    }

    func horizontalPaddingForTesting() -> CGFloat {
        Self.layout.horizontalPadding
    }

    func buttonObjectIDsForTesting() -> [ObjectIdentifier] {
        buttonStackView.arrangedSubviews
            .compactMap { $0 as? NSButton }
            .map(ObjectIdentifier.init)
    }

    func setPanelFrameForTesting(_ frame: CGRect) {
        panel.setFrame(frame, display: false)
    }

    func performButtonActionForTesting(accessibilityLabel: String) -> Bool {
        guard let button = buttonStackView.arrangedSubviews
            .compactMap({ $0 as? NSButton })
            .first(where: { $0.accessibilityLabel() == accessibilityLabel }) else {
            return false
        }

        guard button.isEnabled, let action = button.action else { return false }
        return NSApp.sendAction(action, to: button.target, from: button)
    }

    private func configurePanel() {
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        panel.sharingType = .none
        panel.minSize = Self.panelSize
        panel.maxSize = Self.panelSize
        panel.contentMinSize = Self.panelSize
        panel.contentMaxSize = Self.panelSize
    }

    private func configureContent() {
        rootView.frame = CGRect(origin: .zero, size: Self.panelSize)
        rootView.autoresizingMask = [.width, .height]
        rootView.wantsLayer = true
        rootView.layer?.isOpaque = false
        rootView.layer?.backgroundColor = NSColor.clear.cgColor

        chromeView.frame = CGRect(origin: .zero, size: Self.panelSize)
        chromeView.translatesAutoresizingMaskIntoConstraints = false
        chromeView.wantsLayer = true
        chromeView.layer?.isOpaque = false

        buttonStackView.orientation = .horizontal
        buttonStackView.alignment = .centerY
        buttonStackView.distribution = .fillEqually
        buttonStackView.spacing = 0
        buttonStackView.translatesAutoresizingMaskIntoConstraints = false

        elapsedLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        elapsedLabel.alignment = .center
        elapsedLabel.lineBreakMode = .byTruncatingTail
        elapsedLabel.textColor = Self.recordingAccentColor
        elapsedLabel.translatesAutoresizingMaskIntoConstraints = false

        let controls = chromeView.controls
        controls.addSubview(buttonStackView)
        controls.addSubview(elapsedLabel)
        rootView.onAppearanceChange = { [weak self] in self?.applyTheme() }
        rootView.chromeView = chromeView
        rootView.addSubview(chromeView)
        panel.contentView = rootView

        NSLayoutConstraint.activate([
            chromeView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            chromeView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            chromeView.widthAnchor.constraint(equalToConstant: Self.panelSize.width),
            chromeView.heightAnchor.constraint(equalToConstant: Self.panelSize.height),

            buttonStackView.leadingAnchor.constraint(equalTo: controls.leadingAnchor, constant: Self.layout.horizontalPadding),
            buttonStackView.topAnchor.constraint(equalTo: controls.topAnchor),
            buttonStackView.bottomAnchor.constraint(equalTo: controls.bottomAnchor),
            buttonStackView.widthAnchor.constraint(equalToConstant: Self.buttonGroupWidth),

            elapsedLabel.leadingAnchor.constraint(equalTo: buttonStackView.trailingAnchor, constant: Self.timerSpacing),
            elapsedLabel.trailingAnchor.constraint(equalTo: controls.trailingAnchor, constant: -Self.trailingPadding),
            elapsedLabel.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
        ])
        resizePanelToContent()
    }

    private func installButtonsIfNeeded() {
        let nextButtonState = ButtonState(isStopping: isStopping)
        guard renderedButtonState != nextButtonState else {
            return
        }

        renderedButtonState = nextButtonState
        buttonStackView.arrangedSubviews.forEach { view in
            buttonStackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let stopButton = makeButton(
            title: isStopping ? "正在停止" : "停止录制",
            symbolName: isStopping ? "hourglass" : "stop.fill",
            action: #selector(stopClicked)
        )
        stopButton.isEnabled = !isStopping
        buttonStackView.addArrangedSubview(stopButton)
        let restartButton = makeButton(title: "重新开始", symbolName: "arrow.clockwise", action: #selector(restartClicked))
        restartButton.isEnabled = !isStopping
        buttonStackView.addArrangedSubview(restartButton)
        let deleteButton = makeButton(
            title: "删除录制",
            symbolName: "trash",
            action: #selector(deleteClicked)
        )
        deleteButton.isEnabled = !isStopping
        buttonStackView.addArrangedSubview(deleteButton)
        applyTheme()
    }

    private func applyTheme() {
        let theme = HUDTheme(appearance: rootView.effectiveAppearance)
        for case let button as HUDIconButton in buttonStackView.arrangedSubviews {
            let tint = button.action == #selector(stopClicked) ? Self.recordingAccentColor : theme.foregroundColor
            button.contentTintColor = button.isEnabled ? tint : .disabledControlTextColor
            button.iconView?.contentTintColor = button.contentTintColor
            button.hoverColor = theme.hoverColor
        }
    }

    private func resizePanelToContent() {
        panel.setContentSize(Self.panelSize)
        rootView.frame = CGRect(origin: .zero, size: Self.panelSize)
        chromeView.frame = CGRect(origin: .zero, size: Self.panelSize)
        enforcePanelFrameSize(display: false)
    }

    private func refreshPanelRendering() {
        rootView.needsLayout = true
        rootView.layoutSubtreeIfNeeded()
        rootView.needsDisplay = true
        rootView.layer?.setNeedsDisplay()
        chromeView.needsDisplay = true
        chromeView.layer?.setNeedsDisplay()
        panel.contentView?.needsDisplay = true
        panel.displayIfNeeded()
    }

    private func makeButton(title: String, symbolName: String, action: Selector) -> NSButton {
        let button = HUDIconButton(symbolName: symbolName, accessibilityDescription: title, iconPointSize: 16)
        button.installIcon()
        button.highlightDiameter = Self.layout.buttonWidth
        button.target = self
        button.action = action
        button.toolTip = title
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: Self.layout.height).isActive = true
        return button
    }

    private func position(near selectionRect: CGRect) {
        let visibleFrame = NSScreen.screens
            .first { $0.frame.intersects(selectionRect) }?
            .visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? .zero
        let panelSize = panel.frame.size
        let spacing: CGFloat = 10
        let inset: CGFloat = 12
        let belowY = selectionRect.minY - panelSize.height - spacing
        let aboveY = selectionRect.maxY + spacing
        let y = if belowY >= visibleFrame.minY + inset {
            belowY
        } else if aboveY + panelSize.height <= visibleFrame.maxY - inset {
            aboveY
        } else {
            min(max(selectionRect.minY + inset, visibleFrame.minY + inset), visibleFrame.maxY - panelSize.height - inset)
        }
        let x = min(
            max(selectionRect.midX - panelSize.width / 2, visibleFrame.minX + inset),
            visibleFrame.maxX - panelSize.width - inset
        )
        panel.setFrame(
            CGRect(origin: CGPoint(x: x, y: y), size: Self.panelSize),
            display: true
        )
    }

    private func enforcePanelFrameSize(display: Bool) {
        guard panel.frame.size != Self.panelSize else {
            return
        }

        panel.setFrame(
            CGRect(origin: panel.frame.origin, size: Self.panelSize),
            display: display
        )
    }

    private func formattedElapsed(_ elapsed: TimeInterval) -> String {
        let wholeSeconds = max(0, Int(elapsed.rounded(.down)))
        return String(format: "%02d:%02d", wholeSeconds / 60, wholeSeconds % 60)
    }

    @objc private func stopClicked(_ sender: NSButton) {
        guard !isStopping else {
            return
        }
        setStopping(true)
        onStop()
    }

    @objc private func restartClicked(_ sender: NSButton) {
        onRestart()
    }

    @objc private func deleteClicked(_ sender: NSButton) {
        onDelete()
    }
}

private final class RecordingHUDRootView: NSView {
    weak var chromeView: NSView?
    var onAppearanceChange: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }

    override var isOpaque: Bool {
        false
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let chromeView,
              chromeView.frame.contains(point) else {
            return nil
        }

        return super.hitTest(point)
    }
}
