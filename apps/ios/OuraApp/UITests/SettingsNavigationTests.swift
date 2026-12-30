import XCTest

final class SettingsNavigationTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("These flows are for an isolated simulator.")
        #else
        continueAfterFailure = false
        #endif
    }

    @MainActor
    private func launchOverview() {
        app.launch()
        XCTAssertTrue(app.buttons["home-tab-ring"].waitForExistence(timeout: 12))
    }

    @MainActor
    func testTrendPeriodAndReturnToToday() {
        launchOverview()
        app.buttons["home-tab-trends"].tap()
        let hrv = app.buttons["trend-hrv"]
        XCTAssertTrue(hrv.waitForExistence(timeout: 6))
        hrv.tap()
        let week = app.segmentedControls.buttons["7d"]
        XCTAssertTrue(week.waitForExistence(timeout: 5))
        week.tap()
        XCTAssertTrue(week.isSelected)
        let back = app.buttons["Back to overview"]
        if back.exists { back.tap() }
        app.buttons["home-tab-today"].tap()
        XCTAssertTrue(app.buttons["home-tab-today"].isSelected)
    }

    @MainActor
    func testReportSwitchAndReturn() {
        app.launchArguments = ["-openDay", "2026-12-30"]
        app.launch()
        let export = app.buttons["Export sleep data as JSON"]
        XCTAssertTrue(export.waitForExistence(timeout: 12))
        let expand = app.buttons["Show full report"]
        let split = expand.exists
        if split {
            XCTAssertTrue(app.buttons["home-tab-today"].exists)
            expand.tap()
        }
        let activity = app.segmentedControls.buttons["Activity"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        activity.tap()
        XCTAssertTrue(app.buttons["Export activity data as JSON"].waitForExistence(timeout: 5))
        if split {
            app.buttons["Show split view"].tap()
            XCTAssertTrue(app.buttons["Export activity data as JSON"].waitForExistence(timeout: 5))
        } else {
            app.buttons["Back"].tap()
        }
        XCTAssertTrue(app.buttons["home-tab-today"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testProfileKeepsAppleHealthControls() {
        launchOverview()
        app.buttons["home-profile"].tap()
        XCTAssertTrue(app.buttons["Import from Apple Health"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Write ring data to Apple Health"].exists)
        capture("Apple Health")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["home-tab-today"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRingKeepsBluetoothDiagnosticsAndResetCancellation() {
        launchOverview()
        app.buttons["home-tab-ring"].tap()
        let pairing = app.descendants(matching: .any).matching(identifier: "ring-bluetooth").firstMatch
        XCTAssertTrue(pairing.waitForExistence(timeout: 6))
        capture("Bluetooth and pairing")
        let reports = app.buttons["ring-technical"]
        for _ in 0..<5 where !reports.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(reports.isHittable)
        capture("Help and diagnostics")
        reports.tap()
        XCTAssertTrue(app.buttons["Check data"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Share report"].exists)
        capture("Technical reports")
        let sideBack = app.toolbars.buttons["BackButton"]
        if sideBack.exists {
            sideBack.tap()
        } else {
            app.navigationBars.buttons.firstMatch.tap()
        }
        let reset = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reset local sync data")).firstMatch
        for _ in 0..<4 where !reset.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(reset.isHittable)
        reset.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 4))
        alert.buttons["Cancel"].tap()
        let done = app.buttons["Done"].firstMatch
        for _ in 0..<4 where !done.isHittable { app.scrollViews.firstMatch.swipeDown() }
        done.tap()
        XCTAssertTrue(app.buttons["home-tab-today"].waitForExistence(timeout: 5))
    }
}
