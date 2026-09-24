import XCTest
@testable import OCore

final class OTests: XCTestCase {
    func testFamilyAppsCount() {
        XCTAssertEqual(FamilyAppId.allCases.count, 4)
    }

    func testFamilyAppProperties() {
        let clippo = FamilyAppId.clippo
        XCTAssertEqual(clippo.displayName, "clippo")
        XCTAssertEqual(clippo.bundleIdentifier, "com.clippo.app")
        XCTAssertEqual(clippo.shortcutNumber, "1")

        let doto = FamilyAppId.doto
        XCTAssertEqual(doto.displayName, "doto")
        XCTAssertEqual(doto.bundleIdentifier, "com.doto.app")
        XCTAssertEqual(doto.shortcutNumber, "2")

        let pomo = FamilyAppId.pomo
        XCTAssertEqual(pomo.displayName, "pomo")
        XCTAssertEqual(pomo.bundleIdentifier, "com.pomo.app")
        XCTAssertEqual(pomo.shortcutNumber, "3")

        let writo = FamilyAppId.writo
        XCTAssertEqual(writo.displayName, "writo")
        XCTAssertEqual(writo.bundleIdentifier, "com.writo.app")
        XCTAssertEqual(writo.shortcutNumber, "4")
    }

    func testFamilyAppStatus() {
        let status = FamilyAppStatus(app: .doto, isInstalled: true, isRunning: false, liveStat: "3 görev")
        XCTAssertTrue(status.isInstalled)
        XCTAssertFalse(status.isRunning)
        XCTAssertEqual(status.liveStat, "3 görev")
    }

    func testThemeMetrics() {
        XCTAssertEqual(OTheme.spacingXS, 4)
        XCTAssertEqual(OTheme.spacingS, 8)
        XCTAssertEqual(OTheme.spacingM, 12)
        XCTAssertEqual(OTheme.spacingL, 16)
        XCTAssertEqual(OTheme.spacingXL, 24)
    }
}
