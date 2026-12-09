import Sparkle
import XCTest
@testable import FrameApp

final class WebsiteUpdaterTests: XCTestCase {
    @MainActor
    func testSparkleFindsTheInstallLifecycleCallbacks() {
        let updater = WebsiteUpdater()
        XCTAssertTrue(updater.responds(to: NSSelectorFromString("updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:")))
        XCTAssertTrue(updater.responds(to: NSSelectorFromString("updater:willInstallUpdate:")))
        XCTAssertTrue(updater.responds(to: NSSelectorFromString("updater:didFinishUpdateCycleForUpdateCheck:error:")))
    }
}
