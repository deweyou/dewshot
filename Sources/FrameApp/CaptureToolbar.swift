import Foundation

enum CaptureToolbarLayout {
    case compact, regular

    var height: CGFloat { self == .regular ? 44 : 42 }
    var buttonWidth: CGFloat { self == .regular ? 40 : 36 }

    // Only the end buttons need padding to align with the capsule arcs.
    var horizontalPadding: CGFloat { (height - buttonWidth) / 2 }
}

enum CaptureToolbarAction: String, CaseIterable, Identifiable {
    case region, fullScreen, delayed, scrolling, text, recording

    var id: Self { self }

    var symbol: String {
        switch self {
        case .region: "rectangle.dashed"
        case .fullScreen: "display"
        case .delayed: "timer"
        case .scrolling: "arrow.up.and.down.square"
        case .text: "character.textbox"
        case .recording: "record.circle"
        }
    }

    func title(_ strings: AppStrings) -> String {
        switch self {
        case .region: strings.regionCapture
        case .fullScreen: strings.language == .zhHans ? "全屏截图" : strings.menuFullScreenCapture
        case .delayed: strings.language == .zhHans ? "延迟截图" : strings.menuDelayedCapture
        case .scrolling: strings.scrollingScreenshotAction
        case .text: strings.quickAccessOCR
        case .recording: strings.menuRecordScreen
        }
    }

    func caption(_ strings: AppStrings) -> String {
        let chinese = strings.language == .zhHans
        switch self {
        case .region: return chinese ? "区域" : "Area"
        case .fullScreen: return chinese ? "全屏" : "Screen"
        case .delayed: return chinese ? "延时" : "Timer"
        case .scrolling: return chinese ? "长截图" : "Scroll"
        case .text: return chinese ? "识别" : "Text"
        case .recording: return chinese ? "录屏" : "Record"
        }
    }

    func iconSize(labeled: Bool) -> CGFloat {
        self == .scrolling ? (labeled ? 18 : 19) : (labeled ? 16 : 17)
    }
}

struct CaptureToolbarConfiguration: Hashable {
    private(set) var order: [CaptureToolbarAction]
    private(set) var hidden: Set<CaptureToolbarAction>
    var showsLabels: Bool

    init(
        order: [CaptureToolbarAction] = CaptureToolbarAction.allCases,
        hidden: Set<CaptureToolbarAction> = [],
        showsLabels: Bool = false
    ) {
        var seen = Set<CaptureToolbarAction>()
        self.order = (order + CaptureToolbarAction.allCases).filter { seen.insert($0).inserted }
        self.hidden = hidden.count == CaptureToolbarAction.allCases.count ? [] : hidden
        self.showsLabels = showsLabels
    }

    var layout: CaptureToolbarLayout { showsLabels ? .regular : .compact }

    var visible: [CaptureToolbarAction] {
        order.filter { !hidden.contains($0) }
    }

    var separatesRecording: Bool {
        visible.count > 1 && visible.last == .recording
    }

    mutating func setVisible(_ visible: Bool, for action: CaptureToolbarAction) {
        if visible {
            hidden.remove(action)
        } else if self.visible.count > 1 {
            hidden.insert(action)
        }
    }

    mutating func move(from offsets: IndexSet, to destination: Int) {
        let moving = offsets.map { order[$0] }
        let insertion = destination - offsets.count(in: 0..<destination)
        for index in offsets.reversed() { order.remove(at: index) }
        order.insert(contentsOf: moving, at: insertion)
    }
}
