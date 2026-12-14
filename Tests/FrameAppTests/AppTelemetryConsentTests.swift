import XCTest
@testable import FrameApp

final class AppTelemetryConsentTests: XCTestCase {
    @MainActor
    func testOnlyWebsiteProductionBypassesStoreVerification() {
        XCTAssertEqual(AppTelemetry.route(bundleID: "dev.deweyou.dewshot", website: true), .website)
        XCTAssertEqual(AppTelemetry.route(bundleID: "dev.deweyou.dewshot", website: false), .store)
        XCTAssertEqual(AppTelemetry.route(bundleID: "dev.deweyou.dewshot.dev", website: true), .development)
        XCTAssertEqual(AppTelemetry.route(bundleID: "unknown", website: true), .disabled)
        XCTAssertEqual(AppTelemetry.route(bundleID: nil, website: false), .disabled)
    }

    func testDragLatencyCountsOldestPendingEventAndReportsPeakOnce() {
        var latency = SelectionDragLatency()
        latency.enqueue(1)
        latency.enqueue(1.04)
        XCTAssertNil(latency.didDraw(at: 1.0625))
        latency.enqueue(5)
        XCTAssertNil(latency.finish(kind: "move"))
        XCTAssertEqual(latency.didDraw(at: 5.01), .init(kind: "move", peakMilliseconds: 62))
        XCTAssertNil(latency.didDraw(at: 6))
        XCTAssertNil(latency.finish(kind: "create"))
        latency.enqueue(8)
        XCTAssertNil(latency.didDraw(at: 7))
        XCTAssertNil(latency.finish(kind: "resize"))
        latency.enqueue(10)
        XCTAssertNil(latency.didDraw(at: 10.125))
        XCTAssertEqual(latency.finish(kind: "create"), .init(kind: "create", peakMilliseconds: 125))
    }

    @MainActor
    func testDragBucketsDistinguishShortDelaysWithoutChangingOtherTimers() {
        XCTAssertEqual(AppTelemetry.durationBucket(7, drag: true), "lt_8")
        XCTAssertEqual(AppTelemetry.durationBucket(16, drag: true), "lt_33")
        XCTAssertEqual(AppTelemetry.durationBucket(1000, drag: true), "ge_1000")
        XCTAssertEqual(AppTelemetry.durationBucket(16, drag: false), "lt_100")
        XCTAssertEqual(AppTelemetry.durationBucket(10000, drag: false), "ge_10000")
    }

    @MainActor
    func testWelcomeSharingDefaultsToOnOnlyForProductionBundleAndRespectsSavedChoice() throws {
        let suite = "WelcomeSharingTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        for bundleID in ["dev.deweyou.dewshot.dev", "unknown"] {
            XCTAssertFalse(AppTelemetry.defaultWelcomeSharing(bundleID: bundleID))
            XCTAssertFalse(AppTelemetry.applyWelcomeDefaultIfNeeded(bundleID: bundleID, defaults: defaults))
            XCTAssertNil(defaults.object(forKey: AppTelemetry.consentKey))
        }

        let store = "dev.deweyou.dewshot"
        XCTAssertTrue(AppTelemetry.defaultWelcomeSharing(bundleID: store))
        XCTAssertNil(defaults.object(forKey: AppTelemetry.consentKey))
        XCTAssertTrue(AppTelemetry.applyWelcomeDefaultIfNeeded(bundleID: store, defaults: defaults))
        XCTAssertFalse(AppTelemetry.applyWelcomeDefaultIfNeeded(bundleID: store, defaults: defaults))
        XCTAssertTrue(defaults.bool(forKey: AppTelemetry.consentKey))
        defaults.set(false, forKey: AppTelemetry.consentKey)
        XCTAssertFalse(AppTelemetry.applyWelcomeDefaultIfNeeded(bundleID: store, defaults: defaults))
        XCTAssertFalse(defaults.bool(forKey: AppTelemetry.consentKey))
    }

    @MainActor
    func testOnlyLocalDevelopmentClearsPreviousConsentAtLaunch() throws {
        let suite = "AppTelemetryConsentTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        for previouslyEnabled in [false, true] {
            for bundleID in ["dev.deweyou.dewshot", "dev.deweyou.dewshot.dev"] {
                defaults.set(previouslyEnabled, forKey: AppTelemetry.consentKey)
                AppTelemetry.resetDevelopmentConsentOnLaunch(bundleID: bundleID, defaults: defaults)
                XCTAssertEqual(defaults.bool(forKey: AppTelemetry.consentKey),
                               bundleID == "dev.deweyou.dewshot" && previouslyEnabled)
            }
        }
    }
}
