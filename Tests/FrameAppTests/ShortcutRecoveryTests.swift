import XCTest
@testable import FrameApp

@MainActor
final class ShortcutRecoveryTests: XCTestCase {
    func testManualAndSystemRecoveryRebuildExistingBindings() {
        var attempts: [Bool] = []
        let recovery = ShortcutRecovery(attempt: { attempts.append($0); return nil })
        recovery.recover(.launch)
        recovery.recover(.wake)
        recovery.recover(.session)
        recovery.recover(.menu)
        recovery.recover(.settings)
        XCTAssertEqual(attempts, [false, true, true, true, true])
        XCTAssertEqual(recovery.state, .registered)
    }

    func testRetriesPreserveWorkingBindingsAndStopOnSuccess() async {
        var attempts: [Bool] = []
        let recovery = ShortcutRecovery(delays: [.zero, .zero, .zero], attempt: {
            attempts.append($0)
            return attempts.count < 3 ? "busy" : nil
        })
        let retry = recovery.recover(.settings)
        XCTAssertEqual(recovery.state, .retrying)
        await retry?.value
        XCTAssertEqual(attempts, [true, false, false])
        XCTAssertEqual(recovery.state, .registered)
    }

    func testPersistentLaunchConflictReportedOnceAfterThreeRetries() async {
        var count = 0
        var messages: [String] = []
        let recovery = ShortcutRecovery(delays: [.zero, .zero, .zero], attempt: { _ in
            count += 1
            return "conflict"
        }, launchFailure: { messages.append($0) })
        await recovery.recover(.launch)?.value
        XCTAssertEqual(count, 4)
        XCTAssertEqual(messages, ["conflict"])
        XCTAssertEqual(recovery.state, .failed("conflict"))
    }

    func testEditingCancelsRetriesAndBlocksSystemRecoveryUntilResume() async {
        var count = 0
        let recovery = ShortcutRecovery(delays: [.zero], attempt: { _ in
            count += 1
            return count == 1 ? "busy" : nil
        })
        let pending = recovery.recover(.launch)
        recovery.suspend()
        recovery.recover(.wake)
        recovery.recover(.menu)
        await pending?.value
        XCTAssertEqual(count, 1)
        recovery.resume()
        XCTAssertEqual(count, 2)
        XCTAssertEqual(recovery.state, .idle)
    }
}
