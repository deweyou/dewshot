import AppKit
import XCTest
@testable import FrameApp

@MainActor
final class ScrollingScreenshotPreviewPanelControllerTests: XCTestCase {
    func testLayoutPrefersRightSideAndUsesFixedSize() throws {
        let screenFrame = CGRect(x: 0, y: 0, width: 1_200, height: 800)
        let selectionRect = CGRect(x: 100, y: 160, width: 400, height: 400)

        let layout = try XCTUnwrap(
            ScrollingScreenshotPreviewPanelController.previewLayout(
                selectionRect: selectionRect,
                screenFrame: screenFrame
            )
        )

        XCTAssertEqual(layout.size, CGSize(width: 220, height: 320))
        XCTAssertEqual(layout.frame.minX, selectionRect.maxX + 12)
        XCTAssertFalse(layout.frame.intersects(selectionRect))
    }

    func testLayoutUsesCompactBoxOnSideWithLimitedSpace() throws {
        let screenFrame = CGRect(x: 0, y: 0, width: 600, height: 700)
        let selectionRect = CGRect(x: 190, y: 150, width: 250, height: 350)

        let layout = try XCTUnwrap(
            ScrollingScreenshotPreviewPanelController.previewLayout(
                selectionRect: selectionRect,
                screenFrame: screenFrame
            )
        )

        XCTAssertEqual(layout.size, CGSize(width: 160, height: 240))
        XCTAssertEqual(layout.frame.maxX, selectionRect.minX - 12)
        XCTAssertFalse(layout.frame.intersects(selectionRect))
    }

    func testLayoutReturnsNilWhenNoFixedBoxFitsOutsideSelection() {
        let layout = ScrollingScreenshotPreviewPanelController.previewLayout(
            selectionRect: CGRect(x: 10, y: 10, width: 580, height: 680),
            screenFrame: CGRect(x: 0, y: 0, width: 600, height: 700)
        )

        XCTAssertNil(layout)
    }

    func testGrowingPreviewKeepsVisibleEdgeTwelvePointsFromSelectionOnEitherSide() throws {
        for width in [520, 1200] {
            let screen = CGRect(x: 0, y: 0, width: width, height: 800)
            let controller = ScrollingScreenshotPreviewPanelController(screenFrameProvider: { screen })
            defer { controller.close() }
            for onRight in [true, false] {
                let selection = CGRect(x: onRight ? 60 : width - 310, y: 200, width: 250, height: 400)
                let layout = try XCTUnwrap(ScrollingScreenshotPreviewPanelController.previewLayout(
                    selectionRect: selection, screenFrame: screen
                ))
                controller.show(selectionRect: selection)
                var previousWidth = CGFloat.infinity
                for height in [100, 300, 1200, 4800] {
                    let image = NSImage(size: CGSize(width: 100, height: height))
                    controller.update(image: image, status: .capturing)
                    let frames = try XCTUnwrap(controller.visibleFramesForTesting())
                    let visible = frames.preview.offsetBy(dx: layout.frame.minX, dy: layout.frame.minY)
                    let gap = onRight ? visible.minX - selection.maxX : selection.minX - visible.maxX
                    XCTAssertEqual(gap, 12, accuracy: 0.001)
                    XCTAssertEqual(visible.midY, layout.frame.midY, accuracy: 0.001)
                    XCTAssertLessThan(visible.width, previousWidth)
                    XCTAssertEqual(visible.width / visible.height, 100 / CGFloat(height), accuracy: 0.001)
                    previousWidth = visible.width
                }
            }
        }
    }

    func testPanelIsFixedNonInteractiveAndUsesFullBoxForImagePreview() throws {
        let controller = ScrollingScreenshotPreviewPanelController(
            screenFrameProvider: { CGRect(x: 0, y: 0, width: 1_200, height: 800) }
        )
        controller.show(selectionRect: CGRect(x: 100, y: 160, width: 400, height: 400))
        let image = NSImage(size: CGSize(width: 100, height: 300))
        controller.update(image: image, status: .capturing)
        controller.update(image: nil, status: .unreliableOverlap)

        XCTAssertEqual(controller.panelSizeForTesting(), CGSize(width: 220, height: 320))
        XCTAssertTrue(controller.panelIgnoresMouseEventsForTesting())
        XCTAssertGreaterThan(try XCTUnwrap(controller.panelLevelForTesting).rawValue,
                             RecordingBoundaryOverlayController.maskLevel.rawValue)
        XCTAssertIdentical(controller.previewImageForTesting(), image)
        XCTAssertEqual(controller.statusForTesting(), .unreliableOverlap)
        let visibleFrames = try XCTUnwrap(controller.visibleFramesForTesting())
        XCTAssertTrue(visibleFrames.panel.contains(visibleFrames.preview))
        XCTAssertEqual(visibleFrames.preview.height, 320)
        controller.update(image: NSImage(size: CGSize(width: 400, height: 100)), status: .capturing)
        let wide = try XCTUnwrap(controller.visibleFramesForTesting())
        XCTAssertEqual(wide.preview.width, 220, accuracy: 0.001)
        XCTAssertEqual(wide.preview.height, 55, accuracy: 0.001)
        XCTAssertEqual(wide.preview.midY, wide.panel.midY)

        controller.close()
    }
}
