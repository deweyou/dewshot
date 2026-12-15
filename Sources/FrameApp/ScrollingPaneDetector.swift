import AppKit
import ApplicationServices
import FrameCore

/// Query only hit-test geometry and scrollbar metadata. Never read the target's content.
enum ScrollingPaneDetector {
    @MainActor
    static func detect(at point: CGPoint, in window: WindowCandidate) async -> CGRect? {
        guard window.ownerProcessID != getpid(), AXIsProcessTrusted() else { return nil }
        let quartz = CaptureService.quartzCaptureRect(for: CGRect(origin: point, size: CGSize(width: 1, height: 1)))
        guard let frame = await Probe.shared.frame(pid: window.ownerProcessID, point: quartz.origin) else { return nil }
        let cocoa = WindowCandidateProvider.cocoaRect(fromQuartzWindowRect: frame)
        return clippedPane(cocoa, at: point, window: window.bounds)
    }

    static func clippedPane(_ pane: CGRect, at point: CGPoint, window: CGRect) -> CGRect? {
        let visible = pane.intersection(window).integral
        guard visible.contains(point), visible.width >= 80, visible.height >= 96 else { return nil }
        return visible
    }

    // Some web views expose a scroll area around a list and its fixed header.
    // Prefer the first tall group directly enclosing a full-width row.
    static func listViewport(groups: [CGRect], in area: CGRect) -> CGRect? {
        for (row, list) in zip(groups, groups.dropFirst()) {
            guard list.height >= max(160, area.height * 0.5), list.height <= area.height,
                  list.width >= area.width * 0.6, area.insetBy(dx: -1, dy: -1).contains(list),
                  row.height >= 16, row.height <= list.height * 0.33,
                  abs(row.minX - list.minX) <= 2, abs(row.maxX - list.maxX) <= 2 else { continue }
            return list
        }
        return nil
    }

    // Keep IPC off the main thread and serialize requests to slow applications.
    private actor Probe {
        static let shared = Probe()

        func frame(pid: pid_t, point: CGPoint) -> CGRect? {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.06)
            var hit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
                  var node = hit else { return nil }
            let deadline = ContinuousClock.now + .milliseconds(140)
            var groups: [CGRect] = []
            var webArea = false
            for _ in 0..<24 {
                guard !Task.isCancelled, ContinuousClock.now < deadline else { return nil }
                AXUIElementSetMessagingTimeout(node, 0.04)
                let role = value(node, kAXRoleAttribute) as? String
                if role == kAXWindowRole || role == kAXApplicationRole { break }
                if role == "AXWebArea" { webArea = true }
                if role == kAXGroupRole, !webArea, let frame = bounds(node), frame.contains(point) {
                    groups.append(frame)
                }
                if role == kAXScrollAreaRole, webArea,
                   let area = bounds(node), let viewport = ScrollingPaneDetector.listViewport(groups: groups, in: area) {
                    return viewport
                }
                if let bar = value(node, kAXVerticalScrollBarAttribute),
                   CFGetTypeID(bar) == AXUIElementGetTypeID() {
                    let scrollbar = bar as! AXUIElement
                    AXUIElementSetMessagingTimeout(scrollbar, 0.04)
                    if (value(scrollbar, kAXEnabledAttribute) as? Bool) != false,
                       let frame = bounds(node), frame.contains(point) {
                        return frame
                    }
                }
                guard let parent = value(node, kAXParentAttribute),
                      CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
                node = parent as! AXUIElement
            }
            return nil
        }

        private func value(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
            var result: CFTypeRef?
            guard AXUIElementCopyAttributeValue(node, key as CFString, &result) == .success else { return nil }
            return result
        }

        private func bounds(_ node: AXUIElement) -> CGRect? {
            guard let position = value(node, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
                  let size = value(node, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
            var origin = CGPoint.zero
            var dimensions = CGSize.zero
            guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { return nil }
            return CGRect(origin: origin, size: dimensions)
        }
    }
}
