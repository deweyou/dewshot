import AppKit
import XCTest
@testable import FrameApp

final class PermissionGuidePanelTests: XCTestCase {
    func testGuideNamesTheDestinationListForEachPermission() {
        let targets: [(PermissionSettingsPage, String, String)] = [
            (.screenRecording, "录屏与系统录音", "Screen & System Audio Recording"),
            (.accessibility, "辅助功能", "Accessibility"),
            (.inputMonitoring, "输入监控", "Input Monitoring")
        ]
        for (page, zh, en) in targets {
            let chinese = AppStrings(language: .zhHans).permissionGuideMessage(appName: "DewShot Dev", page: page)
            let english = AppStrings(language: .en).permissionGuideMessage(appName: "DewShot", page: page)
            XCTAssertTrue(chinese.contains("DewShot Dev 拖到上方「\(zh)」列表"))
            XCTAssertTrue(english.contains("Drag DewShot to the \(en) list above"))
        }
    }

    @MainActor
    func testGuidePinsSettingsEvenWhenAFilePickerIsLargerAndFrontmost() {
        let settings = (id: CGWindowID(15), frame: CGRect(x: 0, y: 0, width: 700, height: 600))
        let picker = (id: CGWindowID(16), frame: CGRect(x: 0, y: 0, width: 900, height: 800))
        let moved = (id: settings.id, frame: settings.frame.offsetBy(dx: 210, dy: 70))
        XCTAssertEqual(PermissionGuidePanel.settingsAnchor(in: [picker, settings], pinnedID: nil)?.id, settings.id)
        XCTAssertEqual(PermissionGuidePanel.settingsAnchor(in: [picker, moved], pinnedID: settings.id)?.frame, moved.frame)
        XCTAssertNil(PermissionGuidePanel.settingsAnchor(in: [picker], pinnedID: settings.id))
    }

    @MainActor
    func testGuideAlignsWithBottomRightOfSettingsOnExternalDisplay() {
        let screen = CGRect(x: -1440, y: 40, width: 1440, height: 840)
        let settings = CGRect(x: -1350, y: 130, width: 850, height: 710)
        let size = CGSize(width: 460, height: 100)

        let origin = PermissionGuidePanel.origin(for: size, beside: settings, in: screen)

        XCTAssertEqual(origin, CGPoint(x: -972, y: 142))
        XCTAssertTrue(settings.contains(CGRect(origin: origin, size: size)))
    }

    @MainActor
    func testGuideClampsToScreenWhenSettingsIsPartlyOffscreen() {
        let screen = CGRect(x: 0, y: 40, width: 1200, height: 860)
        let settings = CGRect(x: 510, y: -15, width: 850, height: 600)
        let size = CGSize(width: 460, height: 100)

        let origin = PermissionGuidePanel.origin(for: size, beside: settings, in: screen)

        XCTAssertEqual(origin, CGPoint(x: 728, y: 52))
    }

    @MainActor
    func testGuideStaysVisibleWhenSettingsFillsDisplay() {
        let screen = CGRect(x: 0, y: 40, width: 1200, height: 860)
        let size = CGSize(width: 460, height: 100)

        let origin = PermissionGuidePanel.origin(for: size, beside: screen, in: screen)

        XCTAssertTrue(screen.contains(CGRect(origin: origin, size: size)))
        XCTAssertEqual(origin.x, screen.maxX - size.width - 12)
    }
}
