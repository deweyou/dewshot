import AppKit

final class HUDIconButton: NSButton {
    private(set) var iconView: NSImageView?
    private(set) var captionView: NSTextField?
    static let hoverDiameter = CaptureToolbarLayout.compact.buttonWidth

    let symbolName: String
    let showsSlashOverlay: Bool
    let iconPointSize: CGFloat
    var leadingGap: CGFloat = 0
    var highlightDiameter = HUDIconButton.hoverDiameter
    var preferredHUDWidth = CaptureToolbarLayout.compact.buttonWidth
    var isPrimaryAction = false {
        didSet {
            updatePrimaryAppearance()
        }
    }
    private(set) var formatView: NSTextField?
    var hoverFrameForTesting: CGRect { hoverLayer.frame }
    private var inlineCornerRadius: CGFloat?
    private let hoverLayer = CALayer()
    private let primaryLayer = CALayer()
    private let slashLayer = CAShapeLayer()
    private var trackingArea: NSTrackingArea?
    var onHoverChange: ((Bool) -> Void)?
    var hoverColor: NSColor = HUDTheme.lightContent.hoverColor {
        didSet {
            hoverLayer.backgroundColor = hoverColor.cgColor
        }
    }
    var slashColor: NSColor = HUDTheme.lightContent.foregroundColor {
        didSet {
            slashLayer.strokeColor = slashColor.cgColor
        }
    }
    private var isHovering = false {
        didSet {
            updateHoverAppearance()
        }
    }

    convenience init(action: CaptureToolbarAction, toolbar: CaptureToolbarConfiguration, strings: AppStrings) {
        self.init(
            symbolName: action.symbol,
            accessibilityDescription: action.title(strings),
            iconPointSize: action.iconSize(labeled: toolbar.showsLabels)
        )
        if action == .recording && toolbar.separatesRecording { leadingGap = 8 }
        if toolbar.showsLabels {
            configureIcon(caption: action.caption(strings), language: strings.language)
        }
    }

    func configureIcon(caption text: String?, language: ResolvedAppLanguage) {
        installIcon(offset: text == nil ? 0 : -5.5)
        if let text { installCaption(text, language: language) }
    }

    func configureRecordingFormat(_ format: String, caption: String?, language: ResolvedAppLanguage) {
        image = nil
        imagePosition = .noImage
        let value = NSTextField(labelWithString: format)
        value.font = .monospacedSystemFont(ofSize: 12, weight: .bold)
        value.alignment = .center
        addContent(value, offset: caption == nil ? 0 : -5.5)
        formatView = value
        if let caption { installCaption(caption, language: language) }
    }

    private func installCaption(_ text: String, language: ResolvedAppLanguage) {
        let caption = NSTextField(labelWithString: text)
        caption.font = .systemFont(ofSize: 8, weight: .regular, width: language == .en ? .condensed : .standard)
        caption.alignment = .center
        addContent(caption, offset: 10)
        captionView = caption
    }

    func configureInlineCaption(_ text: String, cornerRadius: CGFloat) {
        guard let image else { return }
        inlineCornerRadius = cornerRadius
        let icon = NSImageView(image: image)
        icon.symbolConfiguration = symbolConfiguration
        self.image = nil
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        let row = NSStackView(views: [icon, label])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        icon.widthAnchor.constraint(equalToConstant: 14).isActive = true
        icon.setAccessibilityElement(false)
        label.setAccessibilityElement(false)
        addContent(row, offset: 0)
        preferredHUDWidth = ceil(row.fittingSize.width) + 2 * 12
        iconView = icon
        captionView = label
    }

    func installIcon(offset: CGFloat = 0) {
        guard let image else { return }
        preferredHUDWidth = CaptureToolbarLayout.regular.buttonWidth
        let icon = NSImageView(image: image)
        icon.symbolConfiguration = symbolConfiguration
        self.image = nil
        iconView = icon
        addContent(icon, offset: offset)
        slashLayer.zPosition = 1
    }

    private func addContent(_ view: NSView, offset: CGFloat) {
        view.setAccessibilityElement(false)
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        view.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
        view.centerYAnchor.constraint(equalTo: centerYAnchor, constant: offset).isActive = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return iconView == nil && formatView == nil ? hit : self
    }

    init(
        symbolName: String,
        accessibilityDescription: String,
        iconPointSize: CGFloat = 17,
        showsSlashOverlay: Bool = false
    ) {
        self.symbolName = symbolName
        self.showsSlashOverlay = showsSlashOverlay
        self.iconPointSize = iconPointSize
        super.init(frame: .zero)

        title = ""
        image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)
            ?? NSImage(systemSymbolName: "questionmark.circle", accessibilityDescription: accessibilityDescription)
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: iconPointSize, weight: .semibold)
        bezelStyle = .regularSquare
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        wantsLayer = true
        layer?.masksToBounds = false
        primaryLayer.backgroundColor = NSColor.systemRed.cgColor
        primaryLayer.opacity = 0
        layer?.insertSublayer(primaryLayer, at: 0)
        hoverLayer.backgroundColor = hoverColor.cgColor
        hoverLayer.opacity = 0
        layer?.insertSublayer(hoverLayer, above: primaryLayer)
        slashLayer.fillColor = nil
        slashLayer.strokeColor = slashColor.cgColor
        slashLayer.lineCap = .round
        slashLayer.lineWidth = 2.5
        slashLayer.isHidden = !showsSlashOverlay
        layer?.insertSublayer(slashLayer, above: hoverLayer)
        setAccessibilityLabel(accessibilityDescription)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()

        let diameter = highlightDiameter
        let circle = CGRect(x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter)
        if isPrimaryAction && !title.isEmpty {
            // The toolbar already contributes 2 pt on the leading edge.
            primaryLayer.frame = bounds.insetBy(dx: 2, dy: 4)
            primaryLayer.cornerRadius = primaryLayer.bounds.height / 2
        } else {
            primaryLayer.cornerRadius = captionView == nil ? 16 : diameter / 2
            primaryLayer.cornerCurve = captionView == nil ? .continuous : .circular
            primaryLayer.frame = captionView == nil ? bounds.insetBy(dx: 4, dy: 5) : circle
        }
        if let inlineCornerRadius {
            hoverLayer.cornerRadius = inlineCornerRadius
            hoverLayer.frame = bounds
        } else {
            hoverLayer.cornerRadius = diameter / 2
            hoverLayer.frame = imagePosition == .imageLeading && !title.isEmpty
                ? bounds.insetBy(dx: 2, dy: (bounds.height - diameter) / 2)
                : circle
        }
        slashLayer.frame = CGRect(
            x: bounds.midX - 11,
            y: (iconView?.frame.midY ?? bounds.midY) - 11,
            width: 22,
            height: 22
        )
        let slashPath = CGMutablePath()
        slashPath.move(to: CGPoint(x: 5, y: 17))
        slashPath.addLine(to: CGPoint(x: 17, y: 5))
        slashLayer.path = slashPath
        updatePrimaryAppearance()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let newTrackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self
        )
        addTrackingArea(newTrackingArea)
        trackingArea = newTrackingArea
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        isHovering = true
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        onHoverChange?(false)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        animateHoverLayer(opacity: 0.16)
        super.mouseDown(with: event)
        updateHoverAppearance()
    }

    private func updateHoverAppearance() {
        animateHoverLayer(opacity: isPrimaryAction ? 0 : (isHovering ? 1 : 0))
    }

    private func updatePrimaryAppearance() {
        primaryLayer.opacity = isPrimaryAction ? 1 : 0
        if isPrimaryAction {
            hoverLayer.opacity = 0
        }
    }

    private func animateHoverLayer(opacity: Float) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = hoverLayer.presentation()?.opacity ?? hoverLayer.opacity
        animation.toValue = opacity
        animation.duration = 0.14
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        hoverLayer.opacity = opacity
        hoverLayer.add(animation, forKey: "opacity")
    }
}

enum HUDTheme: Equatable {
    case lightContent
    case darkContent

    init(appearance: NSAppearance) {
        self = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .lightContent
            : .darkContent
    }

    var foregroundColor: NSColor {
        switch self {
        case .lightContent:
            NSColor(white: 0.90, alpha: 1)
        case .darkContent:
            NSColor(white: 0.22, alpha: 1)
        }
    }

    var hoverColor: NSColor {
        switch self {
        case .lightContent:
            HUDChromePalette.deepGlassHoverColor
        case .darkContent:
            .init(calibratedWhite: 0.06, alpha: 0.08)
        }
    }
}

final class HUDGlassCapsule: NSView {
    let controls = NSView()
    private let material: NSView

    init(cornerRadius: CGFloat) {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            glass.contentView = controls
            material = glass
        } else {
            // The package still compiles against a lower target for Core Graphics capture.
            material = controls
        }

        super.init(frame: .zero)

        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        addSubview(material)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func setCornerRadius(_ radius: CGFloat) {
        if #available(macOS 26.0, *), let glass = material as? NSGlassEffectView {
            glass.cornerRadius = radius
        }
    }

    var usesUntintedRegularGlass: Bool {
        if #available(macOS 26.0, *), let glass = material as? NSGlassEffectView {
            return glass.style == .regular && glass.contentView === controls && glass.tintColor == nil
        }
        return false
    }
}
