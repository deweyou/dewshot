import AppKit
import FrameCore
import XCTest
@testable import FrameApp

@MainActor
final class StatusItemControllerTests: XCTestCase {
    func testMenuRoutesDirectCaptureModesInOrder() throws {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        var modes: [SelectionOverlayInitialMode] = []
        let controller = StatusItemController(
            statusItem: statusItem,
            strings: AppStrings(language: .zhHans),
            onCapture: {},
            onCaptureMode: { modes.append($0) },
            onHistory: {},
            onSettings: {}
        )
        let items = try XCTUnwrap(statusItem.menu?.items.filter { !$0.isSeparatorItem })
        XCTAssertEqual(items.map(\.title), [
            "截屏", "录屏", "全屏截屏", "延时截屏", "滚动长截图", "识别文字",
            "历史记录", "设置…", "退出",
        ])
        for item in items[2..<6] {
            NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
        }
        XCTAssertEqual(modes, [.fullScreen, .delayedScreenshot, .scrollingScreenshot, .recognizeText])
        withExtendedLifetime(controller) {}
    }

    func testParallelDevMenuIsLabeledAndKeepsCaptureActionsWithoutShortcuts() throws {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(statusItem) }
        var didCapture = false
        let controller = StatusItemController(
            statusItem: statusItem,
            strings: AppStrings(language: .en),
            screenshotShortcut: nil,
            recordingShortcut: nil,
            isDevelopment: true,
            onCapture: { didCapture = true },
            onHistory: {},
            onSettings: {}
        )

        XCTAssertEqual(statusItem.button?.title, "Dev")
        XCTAssertEqual(statusItem.button?.toolTip, "DewShot Dev")
        let capture = try XCTUnwrap(statusItem.menu?.item(withTitle: "Capture Screenshot"))
        let record = try XCTUnwrap(statusItem.menu?.item(withTitle: "Record Screen"))
        XCTAssertEqual(capture.keyEquivalent, "")
        XCTAssertEqual(record.keyEquivalent, "")
        NSApp.sendAction(try XCTUnwrap(capture.action), to: capture.target, from: capture)
        XCTAssertTrue(didCapture)
        withExtendedLifetime(controller) {}
    }

    func testMenuIncludesCaptureHistoryItem() {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(statusItem)
        }

        _ = StatusItemController(
            statusItem: statusItem,
            strings: AppStrings(language: .en),
            onCapture: {},
            onHistory: {},
            onSettings: {}
        )

        let titles = statusItem.menu?.items.map(\.title) ?? []
        XCTAssertTrue(titles.contains("History"))
        XCTAssertLessThan(
            titles.firstIndex(of: "History") ?? Int.max,
            titles.firstIndex(of: "Settings...") ?? Int.max
        )
    }

    func testMenuExposesSeparateScreenshotAndRecordingActionsWithConfiguredShortcuts() throws {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        var didCapture = false
        var didRecord = false

        let controller = StatusItemController(
            statusItem: statusItem,
            strings: AppStrings(language: .en),
            screenshotShortcut: .default,
            recordingShortcut: .defaultRecording,
            onCapture: { didCapture = true },
            onRecord: { didRecord = true },
            onHistory: {},
            onSettings: {}
        )

        let captureItem = try XCTUnwrap(statusItem.menu?.items.first { $0.title == "Capture Screenshot" })
        let recordItem = try XCTUnwrap(statusItem.menu?.items.first { $0.title == "Record Screen" })
        XCTAssertEqual(captureItem.keyEquivalent, "a")
        XCTAssertEqual(captureItem.keyEquivalentModifierMask, [.command, .shift])
        XCTAssertEqual(recordItem.keyEquivalent, "r")
        XCTAssertEqual(recordItem.keyEquivalentModifierMask, [.command, .shift])

        controller.updateShortcuts(screenshotShortcut: nil, recordingShortcut: nil)
        let clearedCapture = try XCTUnwrap(statusItem.menu?.items.first { $0.title == "Capture Screenshot" })
        let clearedRecord = try XCTUnwrap(statusItem.menu?.items.first { $0.title == "Record Screen" })
        XCTAssertEqual(clearedCapture.keyEquivalent, "")
        XCTAssertEqual(clearedRecord.keyEquivalent, "")

        NSApp.sendAction(try XCTUnwrap(clearedCapture.action), to: clearedCapture.target, from: clearedCapture)
        NSApp.sendAction(try XCTUnwrap(clearedRecord.action), to: clearedRecord.target, from: clearedRecord)
        XCTAssertTrue(didCapture)
        XCTAssertTrue(didRecord)
        withExtendedLifetime(controller) {}
    }

    func testUnsetRecordingShortcutKeepsRecordMenuItemWithoutKeyEquivalent() throws {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(statusItem)
        }

        _ = StatusItemController(
            statusItem: statusItem,
            strings: AppStrings(language: .en),
            screenshotShortcut: .default,
            recordingShortcut: nil,
            onCapture: {},
            onHistory: {},
            onSettings: {}
        )

        let recordItem = try XCTUnwrap(statusItem.menu?.items.first { $0.title == "Record Screen" })
        XCTAssertEqual(recordItem.keyEquivalent, "")
    }

    func testRecordingStateShowsStopRecordingItemBeforeCapture() throws {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        var didStop = false

        let controller = StatusItemController(
            statusItem: statusItem,
            strings: AppStrings(language: .en),
            onCapture: {},
            onHistory: {},
            onSettings: {},
            onStopRecording: { didStop = true }
        )
        controller.setRecordingState(.recording)

        let titles = statusItem.menu?.items.map(\.title) ?? []
        XCTAssertEqual(titles.first, "Stop Recording")
        XCTAssertEqual(titles[1], "Pause Recording")
        controller.setRecordingState(.paused)
        XCTAssertEqual(statusItem.menu?.items[1].title, "Resume Recording")

        let stopItem = try XCTUnwrap(statusItem.menu?.items.first)
        NSApp.sendAction(try XCTUnwrap(stopItem.action), to: stopItem.target, from: stopItem)
        XCTAssertTrue(didStop)
    }
}
