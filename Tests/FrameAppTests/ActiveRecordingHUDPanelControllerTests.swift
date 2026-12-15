import AppKit
import XCTest
@testable import FrameApp

@MainActor
final class ActiveRecordingHUDPanelControllerTests: XCTestCase {
    func testActiveRecordingHUDShowsCompactControlsAndElapsedTime() {
        let controller = ActiveRecordingHUDPanelController(strings: AppStrings(language: .zhHans))
        defer {
            controller.close()
        }

        controller.show(
            near: CGRect(x: 20, y: 20, width: 320, height: 200),
            elapsed: 24,
            isPaused: false,
            stop: {},
            restart: {},
            delete: {}
        )

        XCTAssertEqual(controller.buttonLabelsForTesting(), ["暂停录制", "停止录制", "重新开始", "删除录制"])
        XCTAssertEqual(controller.elapsedTextForTesting(), "00:24")
        XCTAssertEqual(controller.panelSizeForTesting(), CGSize(width: 230, height: 44))
        XCTAssertEqual(controller.rootViewFrameForTesting(), CGRect(origin: .zero, size: CGSize(width: 230, height: 44)))
        XCTAssertEqual(controller.chromeViewFrameForTesting(), CGRect(origin: .zero, size: CGSize(width: 230, height: 44)))
        XCTAssertEqual(controller.panelSizeLimitsForTesting().minSize, CGSize(width: 230, height: 44))
        XCTAssertEqual(controller.panelSizeLimitsForTesting().maxSize, CGSize(width: 230, height: 44))
        XCTAssertEqual(controller.panelSizeLimitsForTesting().contentMinSize, CGSize(width: 230, height: 44))
        XCTAssertEqual(controller.panelSizeLimitsForTesting().contentMaxSize, CGSize(width: 230, height: 44))
        XCTAssertEqual(controller.horizontalPaddingForTesting(), 2)
        XCTAssertFalse(controller.panelHasSystemShadowForTesting())
        XCTAssertEqual(controller.elapsedTextColorForTesting(), ActiveRecordingHUDPanelController.recordingAccentColor)
        if #available(macOS 26.0, *) {
            XCTAssertTrue(controller.usesRegularGlassForTesting())
        }
        XCTAssertEqual(controller.buttonFramesForTesting(), [2, 42, 82, 122].map {
            CGRect(x: $0, y: 0, width: 40, height: 44)
        })
        controller.setAppearanceForTesting(NSAppearance(named: .aqua)!)
        XCTAssertLessThan(controller.buttonTintColorForTesting(accessibilityLabel: "重新开始")?.relativeLuminanceForTesting ?? 1, 0.3)
        controller.setAppearanceForTesting(NSAppearance(named: .darkAqua)!)
        XCTAssertEqual(
            controller.buttonTintColorForTesting(accessibilityLabel: "停止录制"),
            ActiveRecordingHUDPanelController.recordingAccentColor
        )
        XCTAssertGreaterThan(
            controller.buttonTintColorForTesting(accessibilityLabel: "重新开始")?.relativeLuminanceForTesting ?? 0,
            0.8
        )
        XCTAssertGreaterThan(
            controller.buttonTintColorForTesting(accessibilityLabel: "删除录制")?.relativeLuminanceForTesting ?? 0,
            0.8
        )
    }

    func testPausedRecordingHUDKeepsRecoveryActions() {
        let controller = ActiveRecordingHUDPanelController(strings: AppStrings(language: .zhHans))
        defer {
            controller.close()
        }

        controller.show(
            near: CGRect(x: 20, y: 20, width: 320, height: 200),
            elapsed: 24,
            isPaused: true,
            stop: {},
            restart: {},
            delete: {}
        )

        XCTAssertEqual(controller.buttonLabelsForTesting(), ["继续录制", "停止录制", "重新开始", "删除录制"])
    }

    func testShowReclaimsStaleOversizedPanelFrame() {
        let controller = ActiveRecordingHUDPanelController(strings: AppStrings(language: .zhHans))
        defer {
            controller.close()
        }

        controller.setPanelFrameForTesting(CGRect(x: 20, y: 20, width: 200, height: 132))
        controller.show(
            near: CGRect(x: 20, y: 20, width: 320, height: 200),
            elapsed: 24,
            isPaused: false,
            stop: {},
            restart: {},
            delete: {}
        )

        XCTAssertEqual(controller.panelSizeForTesting(), CGSize(width: 230, height: 44))
    }

    func testElapsedUpdatesDoNotRecreateButtons() {
        let controller = ActiveRecordingHUDPanelController(strings: AppStrings(language: .zhHans))
        defer {
            controller.close()
        }

        controller.show(
            near: CGRect(x: 20, y: 20, width: 320, height: 200),
            elapsed: 24,
            isPaused: false,
            stop: {},
            restart: {},
            delete: {}
        )
        let initialButtonIDs = controller.buttonObjectIDsForTesting()

        controller.update(elapsed: 25, isPaused: false)
        controller.update(elapsed: 26, isPaused: false)

        XCTAssertEqual(controller.elapsedTextForTesting(), "00:26")
        XCTAssertEqual(controller.buttonObjectIDsForTesting(), initialButtonIDs)
    }

    func testActiveRecordingHUDInvokesRecoveryActions() {
        let controller = ActiveRecordingHUDPanelController(strings: AppStrings(language: .zhHans))
        defer {
            controller.close()
        }
        var didStop = false
        var didRestart = false
        var didDelete = false

        controller.show(
            near: CGRect(x: 20, y: 20, width: 320, height: 200),
            elapsed: 24,
            isPaused: false,
            stop: { didStop = true },
            restart: { didRestart = true },
            delete: { didDelete = true }
        )

        XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "重新开始"))
        XCTAssertFalse(didRestart)
        XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "确认重录"))
        controller.update(elapsed: 24, isPaused: false)
        XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "删除录制"))
        XCTAssertFalse(didDelete)
        XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "确认删除"))
        controller.update(elapsed: 24, isPaused: false)
        XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "停止录制"))
        XCTAssertFalse(controller.performButtonActionForTesting(accessibilityLabel: "正在停止"))
        XCTAssertFalse(controller.performButtonActionForTesting(accessibilityLabel: "重新开始"))
        XCTAssertFalse(controller.performButtonActionForTesting(accessibilityLabel: "删除录制"))
        XCTAssertTrue(didStop)
        XCTAssertTrue(didRestart)
        XCTAssertTrue(didDelete)
    }

    func testConfirmationOnlyResumesPreviouslyRunningSession() {
        let controller = ActiveRecordingHUDPanelController(strings: AppStrings(language: .en))
        defer { controller.close() }
        var transitions: [Bool] = []
        for paused in [false, true] {
            controller.show(near: CGRect(x: 40, y: 40, width: 400, height: 320), elapsed: 2,
                            isPaused: paused, pauseChange: { transitions.append($0) },
                            stop: {}, restart: {}, delete: {})
            XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "Restart Recording"))
            XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "Cancel"))
            XCTAssertEqual(transitions, [true, false])
        }
    }

    func testCancelDiscardRestoresControls() {
        let controller = ActiveRecordingHUDPanelController(strings: AppStrings(language: .zhHans))
        defer {
            controller.close()
        }
        var didDelete = false

        controller.show(
            near: CGRect(x: 20, y: 20, width: 320, height: 200),
            elapsed: 24,
            isPaused: false,
            stop: {},
            restart: {},
            delete: { didDelete = true }
        )

        XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "删除录制"))
        XCTAssertTrue(controller.performButtonActionForTesting(accessibilityLabel: "取消"))
        XCTAssertFalse(didDelete)
        XCTAssertEqual(controller.buttonLabelsForTesting(), ["暂停录制", "停止录制", "重新开始", "删除录制"])
    }
}

private extension NSColor {
    var relativeLuminanceForTesting: CGFloat {
        let color = usingColorSpace(.deviceRGB) ?? self
        return 0.2126 * color.redComponent
            + 0.7152 * color.greenComponent
            + 0.0722 * color.blueComponent
    }
}
