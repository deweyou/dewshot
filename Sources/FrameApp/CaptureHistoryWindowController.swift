import AppKit

enum CaptureHistoryFilter: Int, CaseIterable {
    case all
    case screenshots
    case recordings

    var kind: CaptureHistoryKind? {
        switch self {
        case .all:
            nil
        case .screenshots:
            .screenshot
        case .recordings:
            .recording
        }
    }
}

@MainActor
final class CaptureHistoryWindowController: NSObject, NSToolbarDelegate {
    private static let filterItemID = NSToolbarItem.Identifier("CaptureHistoryFilter")
    private static let moreItemID = NSToolbarItem.Identifier("CaptureHistoryMore")
    private let store: CaptureHistoryStore
    private let thumbnailProvider: RecordingThumbnailProvider
    private let thumbnailCache = NSCache<NSURL, CGImage>()
    private let thumbnailQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()
    private let open: (CaptureHistoryRecord) -> Void
    private let restore: (CaptureHistoryRecord) -> Void
    private let copy: (CaptureHistoryRecord) -> Void
    private let save: (CaptureHistoryRecord) -> Void
    private let delete: (CaptureHistoryRecord) -> Void
    private let isHistoryEnabled: () -> Bool
    private let startCapture: (CaptureHistoryFilter) -> Void
    private let openHistorySettings: () -> Void
    private let confirmDelete: (CaptureHistoryRecord, AppStrings) -> Bool
    private let confirmClear: @MainActor (AppStrings) -> Bool
    private var window: NSWindow?
    private var gridView: CaptureHistoryGridView?
    private var emptyStateView: NSStackView?
    private var emptyTitle: NSTextField?
    private var emptyMessage: NSTextField?
    private var emptyAction: NSButton?
    private var filterControl: CaptureHistoryFilterControl?
    private weak var clearHistoryMenuItem: NSMenuItem?
    private var tileViewsByRecordID: [UUID: CaptureHistoryTileView] {
        gridView?.tilesByRecordID ?? [:]
    }
    private var activeHoverRecordID: UUID?
    private var records: [CaptureHistoryRecord] = []
    private var hasStoredRecords = false
    private var strings = AppStrings.current()

    private(set) var selectedFilter: CaptureHistoryFilter = .all

    init(
        store: CaptureHistoryStore,
        thumbnailProvider: RecordingThumbnailProvider = RecordingThumbnailProvider(),
        open: @escaping (CaptureHistoryRecord) -> Void = { _ in },
        restore: @escaping (CaptureHistoryRecord) -> Void = { _ in },
        copy: @escaping (CaptureHistoryRecord) -> Void = { _ in },
        save: @escaping (CaptureHistoryRecord) -> Void = { _ in },
        delete: @escaping (CaptureHistoryRecord) -> Void = { _ in },
        isHistoryEnabled: @escaping () -> Bool = { SettingsStore.isCaptureHistoryEnabled() },
        startCapture: @escaping (CaptureHistoryFilter) -> Void = { _ in },
        openHistorySettings: @escaping () -> Void = {},
        confirmDelete: @escaping (CaptureHistoryRecord, AppStrings) -> Bool = { _, strings in
            CaptureHistoryDeletionConfirmation.confirm(strings: strings)
        },
        confirmClear: @escaping @MainActor (AppStrings) -> Bool = CaptureHistoryDeletionConfirmation.confirmClear
    ) {
        self.store = store
        self.thumbnailProvider = thumbnailProvider
        self.open = open
        self.restore = restore
        self.copy = copy
        self.save = save
        self.delete = delete
        self.isHistoryEnabled = isHistoryEnabled
        self.startCapture = startCapture
        self.openHistorySettings = openHistorySettings
        self.confirmDelete = confirmDelete
        self.confirmClear = confirmClear
        super.init()
        thumbnailCache.totalCostLimit = 32 * 1024 * 1024
    }

    var isWindowVisible: Bool {
        window?.isVisible == true
    }

    var visibleWindow: NSWindow? {
        isWindowVisible ? window : nil
    }

    func show(strings: AppStrings) {
        self.strings = strings
        reloadRecords()

        if let window {
            window.title = strings.captureHistoryTitle
            reloadGrid()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = strings.captureHistoryTitle
        window.minSize = NSSize(width: 520, height: 360)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.titleVisibility = .visible
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = true
        window.acceptsMouseMovedEvents = true
        let toolbar = NSToolbar(identifier: "dewShotCaptureHistory")
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.delegate = self
        window.toolbar = toolbar
        configureContent(in: window)
        window.initialFirstResponder = gridView
        window.center()
        self.window = window

        reloadGrid()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        thumbnailQueue.cancelAllOperations()
        window?.makeFirstResponder(nil)
        window?.contentView = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
        gridView = nil
        emptyStateView = nil
        emptyTitle = nil
        emptyMessage = nil
        emptyAction = nil
        filterControl = nil
        clearHistoryMenuItem = nil
        activeHoverRecordID = nil
    }

    func setFilter(_ filter: CaptureHistoryFilter) {
        selectedFilter = filter
        filterControl?.selectedFilter = filter
        reloadRecords()
        reloadGrid()
    }

    func refreshRecords() {
        guard isWindowVisible else { return }
        reloadRecords()
        reloadGrid()
    }

    func visibleRecords() -> [CaptureHistoryRecord] {
        records
    }

    func visibleColumnIdentifiers() -> [NSUserInterfaceItemIdentifier] {
        []
    }

    func visibleTileCount() -> Int {
        tileViewsByRecordID.count
    }

    func areActionsVisible(for record: CaptureHistoryRecord) -> Bool {
        tileViewsByRecordID[record.id]?.areActionsVisible == true
    }

    func setActionsVisible(_ isVisible: Bool, for record: CaptureHistoryRecord) {
        setActionsVisible(isVisible, forRecordID: record.id)
    }

    func visibleActionButtons() -> [NSButton] {
        tileViewsByRecordID.values.flatMap(\.actionButtons)
    }

    func actionButtonFrame(title: String, for record: CaptureHistoryRecord) -> NSRect? {
        tileViewsByRecordID[record.id]?.actionButtonFrame(title: title)
    }

    func previewFrame(for record: CaptureHistoryRecord) -> NSRect? {
        window?.contentView?.layoutSubtreeIfNeeded()
        guard let tileView = tileViewsByRecordID[record.id] else {
            return nil
        }

        tileView.layoutSubtreeIfNeeded()
        return tileView.previewFrame()
    }

    func previewImageSize(for record: CaptureHistoryRecord) -> CGSize? {
        tileViewsByRecordID[record.id]?.previewImageSizeForTesting()
    }

    func tileShadowOpacity(for record: CaptureHistoryRecord) -> Float? {
        tileViewsByRecordID[record.id]?.shadowOpacity
    }

    func tileBackgroundAlpha(for record: CaptureHistoryRecord) -> CGFloat? {
        tileViewsByRecordID[record.id]?.backgroundAlpha
    }

    func tileShadowBounds(for record: CaptureHistoryRecord) -> CGRect? {
        tileViewsByRecordID[record.id]?.shadowBounds
    }

    func restoreRecord(_ record: CaptureHistoryRecord) {
        restore(record)
    }

    func copyRecord(_ record: CaptureHistoryRecord) {
        copy(record)
    }

    func saveRecord(_ record: CaptureHistoryRecord) {
        save(record)
    }

    @discardableResult
    func deleteRecord(_ record: CaptureHistoryRecord) -> Bool {
        guard confirmDelete(record, strings) else {
            return false
        }

        delete(record)
        reloadRecords()
        reloadGrid()
        return true
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.filterItemID, .space, Self.moreItemID]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        if itemIdentifier == Self.moreItemID {
            return makeMoreItem(willBeInserted: flag)
        }
        guard itemIdentifier == Self.filterItemID else { return nil }
        let filterControl = CaptureHistoryFilterControl(strings: strings)
        filterControl.selectedFilter = selectedFilter
        filterControl.onSelectionChange = { [weak self] filter in
            self?.setFilter(filter)
        }
        if flag {
            self.filterControl = filterControl
        }

        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = strings.captureHistoryFilterAccessibilityLabel
        item.view = filterControl
        return item
    }

    private func makeMoreItem(willBeInserted: Bool) -> NSToolbarItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let clearItem = NSMenuItem(
            title: strings.settingsCaptureHistoryClear + "…",
            action: #selector(clearHistory),
            keyEquivalent: ""
        )
        clearItem.target = self
        clearItem.isEnabled = hasStoredRecords
        menu.addItem(clearItem)
        if willBeInserted {
            clearHistoryMenuItem = clearItem
        }

        let title = strings.captureHistoryMoreActions
        let image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: title) ?? NSImage()
        let button = NSPopUpButton(image: image, pullDownMenu: menu)
        if #available(macOS 26.0, *) {
            button.bezelStyle = .glass
        } else {
            button.bezelStyle = .rounded
        }
        (button.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 42),
            button.heightAnchor.constraint(equalToConstant: 32),
        ])

        let item = NSToolbarItem(itemIdentifier: Self.moreItemID)
        item.label = title
        item.view = button
        let overflowItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        overflowItem.submenu = menu
        item.menuFormRepresentation = overflowItem
        return item
    }

    @objc private func clearHistory() {
        guard hasStoredRecords, confirmClear(strings) else { return }
        do {
            try store.clear()
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = strings.settingsCaptureHistoryClearFailed(errorDescription: error.localizedDescription)
            alert.runModal()
        }
        reloadRecords()
        reloadGrid()
    }

    private func configureContent(in window: NSWindow) {
        let materialView = NSVisualEffectView()
        materialView.material = .windowBackground
        materialView.blendingMode = .behindWindow
        materialView.state = .active
        window.contentView = materialView
        let contentTop = (window.contentLayoutGuide as? NSLayoutGuide)?.topAnchor ?? materialView.topAnchor

        let gridView = CaptureHistoryGridView()
        gridView.translatesAutoresizingMaskIntoConstraints = false
        self.gridView = gridView
        gridView.makeTile = { [weak self] record in self?.makeTile(for: record) }
        gridView.onOpen = open
        gridView.onRemoveTile = { [weak self] record in
            self?.setActionsVisible(false, forRecordID: record.id)
        }

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.documentView = gridView

        let emptyIcon = NSImageView(image: NSImage(systemSymbolName: "clock", accessibilityDescription: nil) ?? NSImage())
        emptyIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 25, weight: .light)
        emptyIcon.contentTintColor = .secondaryLabelColor
        emptyIcon.setAccessibilityElement(false)

        let emptyTitle = NSTextField(labelWithString: "")
        emptyTitle.font = .systemFont(ofSize: 17, weight: .semibold)
        emptyTitle.alignment = .center
        let emptyMessage = NSTextField(wrappingLabelWithString: "")
        emptyMessage.font = .systemFont(ofSize: 13)
        emptyMessage.textColor = .secondaryLabelColor
        emptyMessage.alignment = .center
        let emptyAction = NSButton(title: "", target: self, action: #selector(performEmptyAction))
        emptyAction.bezelStyle = .rounded
        emptyAction.identifier = NSUserInterfaceItemIdentifier("CaptureHistoryEmptyAction")

        let emptyState = NSStackView(views: [emptyIcon, emptyTitle, emptyMessage, emptyAction])
        emptyState.orientation = .vertical
        emptyState.alignment = .centerX
        emptyState.spacing = 9
        emptyState.translatesAutoresizingMaskIntoConstraints = false
        emptyState.isHidden = true
        self.emptyStateView = emptyState
        self.emptyTitle = emptyTitle
        self.emptyMessage = emptyMessage
        self.emptyAction = emptyAction

        materialView.addSubview(scrollView)
        materialView.addSubview(emptyState)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: materialView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: materialView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: contentTop),
            scrollView.bottomAnchor.constraint(equalTo: materialView.bottomAnchor),

            gridView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            gridView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            gridView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            gridView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            emptyState.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            emptyState.leadingAnchor.constraint(greaterThanOrEqualTo: materialView.leadingAnchor, constant: 24),
            emptyState.trailingAnchor.constraint(lessThanOrEqualTo: materialView.trailingAnchor, constant: -24),
        ])
    }

    private func reloadGrid() {
        gridView?.setRecords(records)
        updateEmptyState()
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    private func makeTile(for record: CaptureHistoryRecord) -> CaptureHistoryTileView {
        let symbol = record.kind == .screenshot ? "photo" : "video"
        let placeholder = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
        let tile = CaptureHistoryTileView(
            record: record,
            image: placeholder,
            timeText: record.createdAt.formatted(date: .abbreviated, time: .shortened),
            metadata: metadataText(for: record),
            accessibilityTitle: kindTitle(for: record.kind),
            strings: strings
        )
        tile.onSelect = { [weak self] record in self?.gridView?.select(recordID: record.id) }
        tile.onOpen = { [weak self] record in self?.open(record) }
        tile.onRestore = { [weak self] record in self?.restoreRecord(record) }
        tile.onCopy = { [weak self] record in self?.copyRecord(record) }
        tile.onSave = { [weak self] record in self?.saveRecord(record) }
        tile.onDelete = { [weak self] record in self?.deleteRecord(record) }
        tile.onHoverChanged = { [weak self] record, isHovered in
            self?.setActionsVisible(isHovered, forRecordID: record.id)
        }
        loadThumbnail(for: tile)
        return tile
    }

    private func loadThumbnail(for tile: CaptureHistoryTileView) {
        let url = store.fileURL(for: tile.record)
        if let image = thumbnailCache.object(forKey: url as NSURL) {
            tile.setThumbnail(image)
            return
        }

        let isRecording = tile.record.kind == .recording
        let operation = BlockOperation { [weak self, weak tile, thumbnailProvider] in
            let image = isRecording
                ? thumbnailProvider.historyThumbnail(for: url)
                : RecordingThumbnailProvider.downsampledImage(at: url)
            guard let image else { return }
            Task { @MainActor in
                guard let self, let tile, tile.superview != nil else { return }
                self.thumbnailCache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
                tile.setThumbnail(image)
            }
        }
        tile.thumbnailOperation = operation
        thumbnailQueue.addOperation(operation)
    }

    private enum EmptyReason {
        case disabled
        case filter(CaptureHistoryKind)
        case noCaptures
    }

    private var emptyReason: EmptyReason {
        if !isHistoryEnabled() { return .disabled }
        if let kind = selectedFilter.kind, hasStoredRecords {
            return .filter(kind)
        }
        return .noCaptures
    }

    private func updateEmptyState() {
        emptyStateView?.isHidden = !records.isEmpty
        guard records.isEmpty else { return }
        emptyMessage?.isHidden = false
        emptyAction?.isHidden = false
        switch emptyReason {
        case .disabled:
            emptyTitle?.stringValue = strings.captureHistoryDisabledTitle
            emptyMessage?.stringValue = strings.captureHistoryDisabledMessage
            emptyAction?.title = strings.settingsTitle
        case .filter(let kind):
            emptyTitle?.stringValue = strings.captureHistoryFilterEmptyTitle(for: kind)
            emptyMessage?.isHidden = true
            emptyAction?.isHidden = true
        case .noCaptures:
            emptyTitle?.stringValue = strings.captureHistoryEmpty
            emptyMessage?.stringValue = strings.captureHistoryEmptyMessage
            emptyAction?.title = selectedFilter == .recordings ? strings.menuRecordScreen : strings.menuCapture
        }
    }

    @objc private func performEmptyAction() {
        switch emptyReason {
        case .disabled: openHistorySettings()
        case .filter: break
        case .noCaptures: startCapture(selectedFilter)
        }
    }

    private func reloadRecords() {
        let storedRecords = (try? store.records()) ?? []
        hasStoredRecords = !storedRecords.isEmpty
        clearHistoryMenuItem?.isEnabled = hasStoredRecords
        if let kind = selectedFilter.kind {
            records = storedRecords.filter { $0.kind == kind }
        } else {
            records = storedRecords
        }
    }

    private func metadataText(for record: CaptureHistoryRecord) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(record.byteSize), countStyle: .file)
        let dimensions = "\(record.pixelWidth) × \(record.pixelHeight)"
        return "\(dimensions) · \(size)"
    }

    private func kindTitle(for kind: CaptureHistoryKind) -> String {
        switch kind {
        case .screenshot:
            strings.captureHistoryKindScreenshot
        case .recording:
            strings.captureHistoryKindRecording
        }
    }

    private func setActionsVisible(_ isVisible: Bool, forRecordID recordID: UUID) {
        let previous = activeHoverRecordID
        guard isVisible ? previous != recordID : previous == recordID else { return }
        activeHoverRecordID = isVisible ? recordID : nil

        if let previous {
            tileViewsByRecordID[previous]?.setActionsVisible(false)
        }
        if isVisible {
            tileViewsByRecordID[recordID]?.setActionsVisible(true)
        }
    }
}

private final class CaptureHistoryFilterControl: NSVisualEffectView {
    private enum Metrics {
        static let horizontalInset: CGFloat = 3
        static let verticalInset: CGFloat = 3
        static let stackSpacing: CGFloat = 2
    }

    var onSelectionChange: ((CaptureHistoryFilter) -> Void)?
    var selectedFilter: CaptureHistoryFilter = .all {
        didSet {
            updateSelection()
        }
    }

    private var buttons: [CaptureHistoryFilterButton] = []

    init(strings: AppStrings) {
        super.init(frame: .zero)
        setAccessibilityLabel(strings.captureHistoryFilterAccessibilityLabel)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        alphaValue = 1
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.38).cgColor
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.04).cgColor

        let stackView = NSStackView()
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.distribution = .fill
        stackView.spacing = Metrics.stackSpacing
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        let items: [(CaptureHistoryFilter, String)] = [
            (.all, strings.captureHistoryFilterAll),
            (.screenshots, strings.captureHistoryFilterScreenshots),
            (.recordings, strings.captureHistoryFilterRecordings),
        ]

        buttons = items.map { filter, title in
            let button = CaptureHistoryFilterButton(title: title, filter: filter)
            button.target = self
            button.action = #selector(filterButtonClicked(_:))
            stackView.addArrangedSubview(button)
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
            return button
        }

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.horizontalInset),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.horizontalInset),
            stackView.topAnchor.constraint(equalTo: topAnchor, constant: Metrics.verticalInset),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Metrics.verticalInset),
        ])

        updateSelection()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        let buttonsWidth = buttons.reduce(CGFloat.zero) { width, button in
            width + button.intrinsicContentSize.width
        }
        let spacing = Metrics.stackSpacing * CGFloat(max(0, buttons.count - 1))
        return NSSize(width: buttonsWidth + spacing + Metrics.horizontalInset * 2, height: 32)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    @objc private func filterButtonClicked(_ sender: CaptureHistoryFilterButton) {
        selectedFilter = sender.filter
        onSelectionChange?(sender.filter)
    }

    private func updateSelection() {
        for button in buttons {
            button.isFilterSelected = button.filter == selectedFilter
        }
    }
}

@MainActor
private enum CaptureHistoryDeletionConfirmation {
    static func confirmClear(strings: AppStrings) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = strings.settingsCaptureHistoryClearConfirmationTitle
        alert.informativeText = strings.settingsCaptureHistoryClearConfirmationMessage
        alert.addButton(withTitle: strings.cancel)
        let clearButton = alert.addButton(withTitle: strings.settingsCaptureHistoryClear)
        clearButton.hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    static func confirm(strings: AppStrings) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = strings.captureHistoryDeleteConfirmationTitle
        alert.informativeText = strings.captureHistoryDeleteConfirmationMessage
        alert.addButton(withTitle: strings.captureHistoryDelete)
        alert.addButton(withTitle: strings.cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }
}

private final class CaptureHistoryFilterButton: NSButton {
    private enum Metrics {
        static let horizontalPadding: CGFloat = 16
        static let minimumWidth: CGFloat = 40
    }

    let filter: CaptureHistoryFilter

    private let hoverLayer = CALayer()
    private var trackingArea: NSTrackingArea?
    private var isHovering = false {
        didSet {
            updateAppearance()
        }
    }
    var isFilterSelected = false {
        didSet {
            updateAppearance()
        }
    }

    init(title: String, filter: CaptureHistoryFilter) {
        self.filter = filter
        super.init(frame: .zero)
        self.title = title
        configure()
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        let textWidth = title.size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width
        return NSSize(width: max(Metrics.minimumWidth, ceil(textWidth) + Metrics.horizontalPadding), height: 26)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()
        hoverLayer.frame = bounds
        hoverLayer.cornerRadius = bounds.height / 2
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let newTrackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .inVisibleRect],
            owner: self
        )
        addTrackingArea(newTrackingArea)
        trackingArea = newTrackingArea
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isEnabled {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else {
            super.mouseEntered(with: event)
            return
        }

        NSCursor.pointingHand.set()
        isHovering = true
        super.mouseEntered(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        guard isEnabled else {
            super.mouseMoved(with: event)
            return
        }

        NSCursor.pointingHand.set()
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        super.mouseExited(with: event)
    }

    private func configure() {
        isBordered = false
        bezelStyle = .regularSquare
        setButtonType(.momentaryPushIn)
        font = .systemFont(ofSize: 13, weight: .semibold)
        focusRingType = .none
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = false
        hoverLayer.opacity = 0
        layer?.insertSublayer(hoverLayer, at: 0)
    }

    private func updateAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            hoverLayer.backgroundColor = backgroundColor.cgColor
        }
        hoverLayer.opacity = isFilterSelected || isHovering ? 1 : 0
        contentTintColor = isFilterSelected ? .controlAccentColor : .labelColor
    }

    private var backgroundColor: NSColor {
        if isFilterSelected {
            return NSColor.controlAccentColor.withAlphaComponent(0.18)
        }

        return NSColor.labelColor.withAlphaComponent(0.08)
    }
}

private final class CaptureHistoryGridView: NSView {
    private var records: [CaptureHistoryRecord] = []
    private(set) var tilesByRecordID: [UUID: CaptureHistoryTileView] = [:]
    var makeTile: ((CaptureHistoryRecord) -> CaptureHistoryTileView?)?
    var onOpen: ((CaptureHistoryRecord) -> Void)?
    var onRemoveTile: ((CaptureHistoryRecord) -> Void)?
    private var selectedRecordID: UUID?
    private let contentInsets = NSEdgeInsets(top: 14, left: 18, bottom: 22, right: 18)
    private let horizontalSpacing: CGFloat = 14
    private let verticalSpacing: CGFloat = 22
    private let minTileWidth: CGFloat = 200
    private let maxTileWidth: CGFloat = 260
    private let metadataHeight: CGFloat = 33
    private var previewAspectRatio: CGFloat {
        CapturePreviewMetrics.desktopAspectRatio()
    }

    override var isFlipped: Bool {
        true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: requiredHeight(for: bounds.width))
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func keyDown(with event: NSEvent) {
        let index = selectedRecordID.flatMap { id in records.firstIndex { $0.id == id } }
        let columns = layoutMetrics(for: bounds.width).columns
        let nextIndex: Int
        switch event.keyCode {
        case 36, 76:
            if let index {
                onOpen?(records[index])
            }
            return
        case 123:
            nextIndex = index.map { $0 - 1 } ?? 0
        case 124:
            nextIndex = index.map { $0 + 1 } ?? 0
        case 125:
            nextIndex = index.map { $0 + columns } ?? 0
        case 126:
            nextIndex = index.map { $0 - columns } ?? 0
        default:
            super.keyDown(with: event)
            return
        }

        guard records.indices.contains(nextIndex) else { return }
        select(recordID: records[nextIndex].id)
        scrollToVisible(tileFrame(at: nextIndex, metrics: layoutMetrics(for: bounds.width)))
    }

    func select(recordID: UUID) {
        if let selectedRecordID {
            tilesByRecordID[selectedRecordID]?.setSelected(false)
        }
        selectedRecordID = recordID
        tilesByRecordID[recordID]?.setSelected(true)
    }

    func setRecords(_ records: [CaptureHistoryRecord]) {
        for id in Array(tilesByRecordID.keys) {
            removeTile(id: id)
        }
        self.records = records
        if let selectedRecordID, !records.contains(where: { $0.id == selectedRecordID }) {
            self.selectedRecordID = nil
        }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = requiredHeight(for: bounds.width)
        if frame.height != height {
            frame.size.height = height
        }
        updateVisibleTiles()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        if let clipView = superview as? NSClipView {
            postsFrameChangedNotifications = true
            clipView.postsBoundsChangedNotifications = true
            center.addObserver(
                self, selector: #selector(clipBoundsChanged),
                name: NSView.boundsDidChangeNotification, object: clipView
            )
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = frame.width != newSize.width
        super.setFrameSize(newSize)
        if widthChanged {
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    @objc private func clipBoundsChanged() {
        updateVisibleTiles()
    }

    private func updateVisibleTiles() {
        guard !records.isEmpty, bounds.width > 0,
              let clipView = superview as? NSClipView else { return }
        let viewport = clipView.documentVisibleRect
        guard viewport.height > 0 else { return }
        let metrics = layoutMetrics(for: bounds.width)
        let rowStride = metrics.tileHeight + verticalSpacing
        let lastRow = (records.count - 1) / metrics.columns
        // Keep one extra row on either side to absorb small scroll movements.
        let firstRow = min(lastRow, max(0, Int(floor((viewport.minY - contentInsets.top) / rowStride)) - 1))
        let endRow = min(lastRow, max(firstRow, Int(floor((viewport.maxY - contentInsets.top) / rowStride)) + 1))
        let indices = (firstRow * metrics.columns)..<min(records.count, (endRow + 1) * metrics.columns)
        let nearbyIDs = Set(records[indices].map(\.id))

        for id in tilesByRecordID.keys.filter({ !nearbyIDs.contains($0) }) {
            removeTile(id: id)
        }
        for index in indices {
            let record = records[index]
            let frame = tileFrame(at: index, metrics: metrics)
            if let tile = tilesByRecordID[record.id] {
                if tile.frame != frame {
                    tile.frame = frame
                }
            } else if let tile = makeTile?(record) {
                tile.frame = frame
                tile.setSelected(record.id == selectedRecordID)
                tilesByRecordID[record.id] = tile
                addSubview(tile)
            }
        }
    }

    private func removeTile(id: UUID) {
        guard let tile = tilesByRecordID[id] else { return }
        onRemoveTile?(tile.record)
        tilesByRecordID.removeValue(forKey: id)
        tile.thumbnailOperation?.cancel()
        tile.removeFromSuperview()
    }

    private func tileFrame(at index: Int, metrics: LayoutMetrics) -> NSRect {
        let row = index / metrics.columns
        let column = index % metrics.columns
        let x = contentInsets.left + CGFloat(column) * (metrics.tileWidth + horizontalSpacing)
        let y = contentInsets.top + CGFloat(row) * (metrics.tileHeight + verticalSpacing)
        return NSRect(x: x, y: y, width: metrics.tileWidth, height: metrics.tileHeight)
    }

    private func requiredHeight(for width: CGFloat) -> CGFloat {
        guard !records.isEmpty else {
            return contentInsets.top + contentInsets.bottom
        }

        let metrics = layoutMetrics(for: width)
        let rowCount = Int(ceil(Double(records.count) / Double(metrics.columns)))
        return contentInsets.top
            + CGFloat(rowCount) * metrics.tileHeight
            + CGFloat(max(0, rowCount - 1)) * verticalSpacing
            + contentInsets.bottom
    }

    private func layoutMetrics(for width: CGFloat) -> LayoutMetrics {
        let availableWidth = max(minTileWidth, width - contentInsets.left - contentInsets.right)
        let possibleColumns = max(1, Int((availableWidth + horizontalSpacing) / (minTileWidth + horizontalSpacing)))
        let columns = max(1, possibleColumns)
        let unconstrainedTileWidth = (availableWidth - CGFloat(columns - 1) * horizontalSpacing) / CGFloat(columns)
        let tileWidth = min(maxTileWidth, max(minTileWidth, floor(unconstrainedTileWidth)))
        let previewHeight = floor(tileWidth * previewAspectRatio)
        return LayoutMetrics(columns: columns, tileWidth: tileWidth, tileHeight: previewHeight + metadataHeight + 6)
    }

    private struct LayoutMetrics {
        let columns: Int
        let tileWidth: CGFloat
        let tileHeight: CGFloat
    }
}

private final class CaptureHistoryTileView: NSView {
    let record: CaptureHistoryRecord
    var thumbnailOperation: Operation?
    private let previewShadowView = NSView()
    private let imageView: CaptureHistoryPreviewImageView
    private let actionsView: NSVisualEffectView
    private let deleteActionView: NSVisualEffectView
    private let imageHeightConstraint: NSLayoutConstraint
    private var trackingArea: NSTrackingArea?
    private var buttons: [NSButton] = []
    private var currentBackgroundAlpha: CGFloat = 0.18
    private var currentShadowOpacity: Float = 0.12
    private var currentShadowRadius: CGFloat = 8
    private var currentShadowOffset = CGSize(width: 0, height: -3)

    var onSelect: ((CaptureHistoryRecord) -> Void)?
    var onOpen: ((CaptureHistoryRecord) -> Void)?
    var onRestore: ((CaptureHistoryRecord) -> Void)?
    var onCopy: ((CaptureHistoryRecord) -> Void)?
    var onSave: ((CaptureHistoryRecord) -> Void)?
    var onDelete: ((CaptureHistoryRecord) -> Void)?
    var onHoverChanged: ((CaptureHistoryRecord, Bool) -> Void)?

    var areActionsVisible: Bool {
        !actionsView.isHidden
    }

    var actionButtons: [NSButton] {
        buttons
    }

    var shadowOpacity: Float {
        currentShadowOpacity
    }

    var backgroundAlpha: CGFloat {
        currentBackgroundAlpha
    }

    var shadowBounds: CGRect {
        previewShadowView.layoutSubtreeIfNeeded()
        return previewShadowView.layer?.shadowPath?.boundingBoxOfPath ?? previewShadowView.bounds
    }

    func actionButtonFrame(title: String) -> NSRect? {
        guard let button = buttons.first(where: { $0.toolTip == title }) else {
            return nil
        }

        layoutSubtreeIfNeeded()
        return button.convert(button.bounds, to: self)
    }

    func previewFrame() -> NSRect {
        layoutSubtreeIfNeeded()
        return previewShadowView.frame
    }

    func setThumbnail(_ image: CGImage) {
        imageView.image = NSImage(cgImage: image, size: .zero)
    }

    func previewImageSizeForTesting() -> CGSize {
        imageView.imageSizeForTesting
    }

    init(
        record: CaptureHistoryRecord,
        image: NSImage,
        timeText: String,
        metadata: String,
        accessibilityTitle: String,
        strings: AppStrings
    ) {
        self.record = record
        imageView = CaptureHistoryPreviewImageView(image: image)
        actionsView = NSVisualEffectView()
        deleteActionView = NSVisualEffectView()
        imageHeightConstraint = imageView.heightAnchor.constraint(equalToConstant: 0)
        super.init(frame: .zero)

        identifier = NSUserInterfaceItemIdentifier(record.id.uuidString)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(accessibilityTitle), \(timeText), \(metadata)")
        setAccessibilityHelp(record.kind == .screenshot ? strings.quickAccessOpen : strings.captureHistoryOpen)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        previewShadowView.translatesAutoresizingMaskIntoConstraints = false
        previewShadowView.wantsLayer = true
        previewShadowView.layer?.cornerRadius = 12
        previewShadowView.layer?.cornerCurve = .continuous
        previewShadowView.layer?.masksToBounds = false
        previewShadowView.layer?.shadowColor = NSColor.black.cgColor
        previewShadowView.layer?.shadowRadius = 8
        previewShadowView.layer?.shadowOffset = CGSize(width: 0, height: -3)

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 12
        imageView.layer?.cornerCurve = .continuous
        imageView.layer?.masksToBounds = true
        imageView.layer?.borderWidth = 0.5
        imageView.layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        applyHoverAppearance(false)

        actionsView.material = .hudWindow
        actionsView.blendingMode = .withinWindow
        actionsView.state = .active
        actionsView.translatesAutoresizingMaskIntoConstraints = false
        actionsView.wantsLayer = true
        actionsView.layer?.cornerRadius = 14
        actionsView.layer?.cornerCurve = .continuous
        actionsView.layer?.masksToBounds = true
        actionsView.isHidden = true

        deleteActionView.material = .hudWindow
        deleteActionView.blendingMode = .withinWindow
        deleteActionView.state = .active
        deleteActionView.translatesAutoresizingMaskIntoConstraints = false
        deleteActionView.wantsLayer = true
        deleteActionView.layer?.cornerRadius = 12
        deleteActionView.layer?.cornerCurve = .continuous
        deleteActionView.layer?.masksToBounds = true
        deleteActionView.isHidden = true

        let actionsStack = NSStackView()
        actionsStack.orientation = .horizontal
        actionsStack.alignment = .centerY
        actionsStack.distribution = .fillEqually
        actionsStack.spacing = 5
        actionsStack.translatesAutoresizingMaskIntoConstraints = false

        let saveButton = makeIconButton(title: strings.quickAccessSave, symbolName: "square.and.arrow.down") { [weak self] in
            guard let self else { return }
            self.onSave?(self.record)
        }
        let copyButton = makeIconButton(title: strings.quickAccessCopy, symbolName: "doc.on.doc") { [weak self] in
            guard let self else { return }
            self.onCopy?(self.record)
        }
        let restoreButton = makeIconButton(title: strings.captureHistoryRestore, symbolName: "arrow.uturn.backward") { [weak self] in
            guard let self else { return }
            self.onRestore?(self.record)
        }
        let deleteButton = makeIconButton(title: strings.captureHistoryDelete, symbolName: "trash") { [weak self] in
            guard let self else { return }
            self.onDelete?(self.record)
        }
        buttons = [saveButton, copyButton, restoreButton, deleteButton]
        for button in [saveButton, copyButton, restoreButton] {
            actionsStack.addArrangedSubview(button)
        }

        let timeLabel = NSTextField(labelWithString: timeText)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        timeLabel.font = .systemFont(ofSize: 12, weight: .medium)
        timeLabel.lineBreakMode = .byTruncatingTail

        let metadataLabel = NSTextField(labelWithString: metadata)
        metadataLabel.translatesAutoresizingMaskIntoConstraints = false
        metadataLabel.font = .systemFont(ofSize: 11, weight: .regular)
        metadataLabel.textColor = .secondaryLabelColor
        metadataLabel.lineBreakMode = .byTruncatingTail
        metadataLabel.maximumNumberOfLines = 1

        addSubview(previewShadowView)
        addSubview(timeLabel)
        addSubview(metadataLabel)
        previewShadowView.addSubview(imageView)
        imageView.addSubview(actionsView)
        imageView.addSubview(deleteActionView)
        actionsView.addSubview(actionsStack)
        deleteActionView.addSubview(deleteButton)

        NSLayoutConstraint.activate([
            previewShadowView.leadingAnchor.constraint(equalTo: leadingAnchor),
            previewShadowView.trailingAnchor.constraint(equalTo: trailingAnchor),
            previewShadowView.topAnchor.constraint(equalTo: topAnchor),
            imageHeightConstraint,

            imageView.leadingAnchor.constraint(equalTo: previewShadowView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: previewShadowView.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: previewShadowView.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: previewShadowView.bottomAnchor),

            metadataLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            metadataLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            timeLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            timeLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            timeLabel.topAnchor.constraint(equalTo: previewShadowView.bottomAnchor, constant: 6),
            metadataLabel.topAnchor.constraint(equalTo: timeLabel.bottomAnchor, constant: 3),

            actionsView.centerXAnchor.constraint(equalTo: imageView.centerXAnchor),
            actionsView.bottomAnchor.constraint(equalTo: imageView.bottomAnchor, constant: -7),
            actionsView.widthAnchor.constraint(equalToConstant: 96),
            actionsView.heightAnchor.constraint(equalToConstant: 28),

            actionsStack.leadingAnchor.constraint(equalTo: actionsView.leadingAnchor, constant: 7),
            actionsStack.trailingAnchor.constraint(equalTo: actionsView.trailingAnchor, constant: -7),
            actionsStack.topAnchor.constraint(equalTo: actionsView.topAnchor, constant: 4),
            actionsStack.bottomAnchor.constraint(equalTo: actionsView.bottomAnchor, constant: -4),

            deleteActionView.trailingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: -7),
            deleteActionView.topAnchor.constraint(equalTo: imageView.topAnchor, constant: 7),
            deleteActionView.widthAnchor.constraint(equalToConstant: 24),
            deleteActionView.heightAnchor.constraint(equalToConstant: 24),

            deleteButton.leadingAnchor.constraint(equalTo: deleteActionView.leadingAnchor, constant: 4),
            deleteButton.trailingAnchor.constraint(equalTo: deleteActionView.trailingAnchor, constant: -4),
            deleteButton.topAnchor.constraint(equalTo: deleteActionView.topAnchor, constant: 4),
            deleteButton.bottomAnchor.constraint(equalTo: deleteActionView.bottomAnchor, constant: -4),
        ])
    }

    override func layout() {
        imageHeightConstraint.constant = floor(bounds.width * CapturePreviewMetrics.desktopAspectRatio())
        super.layout()
        applyLayerAppearance()
        previewShadowView.layer?.shadowPath = CGPath(
            roundedRect: previewShadowView.bounds,
            cornerWidth: 12,
            cornerHeight: 12,
            transform: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard trackingArea == nil else { return }

        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        self.trackingArea = trackingArea
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(superview)
        onSelect?(record)
        if event.clickCount == 2 {
            openRecord()
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onSelect?(record)
        openRecord()
        return true
    }

    func setSelected(_ isSelected: Bool) {
        imageView.layer?.borderColor = isSelected ? NSColor.controlAccentColor.cgColor : NSColor.clear.cgColor
        imageView.layer?.borderWidth = isSelected ? 2 : 0
        setAccessibilitySelected(isSelected)
    }

    func openRecord() {
        onOpen?(record)
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        updateHover(at: event.locationInWindow)
    }

    private func updateHover(at windowPoint: NSPoint) {
        let isHovered = bounds.intersection(visibleRect).contains(convert(windowPoint, from: nil))
        onHoverChanged?(record, isHovered)
    }

    func setActionsVisible(_ isVisible: Bool) {
        actionsView.isHidden = !isVisible
        deleteActionView.isHidden = !isVisible
        applyHoverAppearance(isVisible)
    }

    private func applyHoverAppearance(_ isHovered: Bool) {
        currentBackgroundAlpha = isHovered ? 0.36 : 0.18
        currentShadowOpacity = isHovered ? 0.24 : 0.12
        currentShadowRadius = isHovered ? 12 : 8
        currentShadowOffset = CGSize(width: 0, height: isHovered ? -4 : -3)
        applyLayerAppearance()
    }

    private func applyLayerAppearance() {
        imageView.layer?.backgroundColor = NSColor.controlBackgroundColor
            .withAlphaComponent(currentBackgroundAlpha)
            .cgColor
        previewShadowView.layer?.shadowOpacity = currentShadowOpacity
        previewShadowView.layer?.shadowRadius = currentShadowRadius
        previewShadowView.layer?.shadowOffset = currentShadowOffset
    }

    private func makeIconButton(title: String, symbolName: String, action: @escaping () -> Void) -> NSButton {
        let button = CaptureHistoryActionButton(
            image: NSImage(systemSymbolName: symbolName, accessibilityDescription: title) ?? NSImage(),
            action: action
        )
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        button.contentTintColor = .labelColor
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.setAccessibilityHelp(title)
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }
}

private final class CaptureHistoryPreviewImageView: NSView {
    var image: NSImage {
        didSet { needsDisplay = true }
    }

    var imageSizeForTesting: CGSize {
        image.size
    }

    init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        guard image.size.width > 0, image.size.height > 0, bounds.width > 0, bounds.height > 0 else {
            return
        }

        let drawRect = CapturePreviewMetrics.aspectFillDrawRect(
            imageSize: image.size,
            in: bounds
        )

        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
    }
}

private final class CaptureHistoryActionButton: NSButton {
    private let actionHandler: () -> Void
    private var trackingArea: NSTrackingArea?

    init(image: NSImage, action: @escaping () -> Void) {
        actionHandler = action
        super.init(frame: .zero)
        self.image = image
        target = self
        self.action = #selector(runAction)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func runAction() {
        actionHandler()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        self.trackingArea = trackingArea
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.pointingHand.set()
        super.mouseEntered(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.pointingHand.set()
        super.mouseMoved(with: event)
    }
}
