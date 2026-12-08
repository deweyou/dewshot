import Foundation
import XCTest
@testable import FrameApp

final class WebsiteUpdateTests: XCTestCase {
    func testComparesNumericVersionsBeforeBuildNumber() throws {
        let installed = try XCTUnwrap(WebsiteReleaseVersion(version: "1.9.0", build: 100))
        let next = try XCTUnwrap(WebsiteReleaseVersion(version: "1.10.0", build: 1))
        XCTAssertEqual(try check(version: next.version, build: next.build, installed: installed), .available(next))
        XCTAssertEqual(try check(version: "1.8.0", build: 101, installed: installed), .current)
    }

    func testOnlyNewerBuildOfSameVersionUpdates() throws {
        let installed = try XCTUnwrap(WebsiteReleaseVersion(version: "1.0.0", build: 4))
        let newer = try XCTUnwrap(WebsiteReleaseVersion(version: "1.0.0", build: 5))
        XCTAssertEqual(try check(version: "1.0.0", build: 5, installed: installed), .available(newer))
        XCTAssertEqual(try check(version: "1.0.0", build: 4, installed: installed), .current)
        XCTAssertEqual(try check(version: "1.0.0", build: 3, installed: installed), .current)
    }

    func testHandlesUnpublishedAndInvalidManifests() throws {
        let installed = try XCTUnwrap(WebsiteReleaseVersion(version: "1.0.0", build: 4))
        XCTAssertEqual(try WebsiteUpdate.evaluate(Data(#"{"release":null}"#.utf8), installed: installed), .noPublishedRelease)
        XCTAssertThrowsError(try WebsiteUpdate.evaluate(Data("{}".utf8), installed: installed))
        XCTAssertThrowsError(try check(version: "1.0.1-beta", build: 5, installed: installed))
        XCTAssertThrowsError(try check(version: "1..1", build: 5, installed: installed))
        XCTAssertThrowsError(try check(version: "1.0.1", build: 0, installed: installed))
        XCTAssertThrowsError(try check(version: "1.0.1", build: 5, installed: installed, url: "http://example.com/app.dmg"))
    }

    private func check(version: String, build: Int, installed: WebsiteReleaseVersion,
                       url: String = "https://example.com/app.dmg") throws -> WebsiteUpdateResult {
        let manifest = #"{"release":{"version":"\#(version)","build":\#(build),"downloadURL":"\#(url)"}}"#
        return try WebsiteUpdate.evaluate(Data(manifest.utf8), installed: installed)
    }
}
