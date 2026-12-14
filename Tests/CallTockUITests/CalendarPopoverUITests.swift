import XCTest

final class CalendarPopoverUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testPopoverShowsTodayAgendaAndSavesScreenshot() throws {
        launchApp()
        let popover = app.descendants(matching: .any)["CallTock.Popover"]
        XCTAssertTrue(popover.waitForExistence(timeout: 10), "The menu bar popover should be visible. UI hierarchy: \(app.debugDescription)")
        let designSync = popover.descendants(matching: .any)["event-ui-test-design-sync"]
        let weeklyPlanning = popover.descendants(matching: .any)["event-ui-test-weekly-planning"]
        XCTAssertTrue(designSync.waitForExistence(timeout: 5), "Missing Design sync row. UI hierarchy: \(popover.debugDescription)")
        XCTAssertTrue(weeklyPlanning.exists, "Missing Weekly planning row. UI hierarchy: \(popover.debugDescription)")
        saveFullscreenScreenshot(named: "popover.png")
    }

    func testErrorAlertsWithPopoverClosedAndShowsFullDetails() {
        launchApp(arguments: ["--ui-testing-error"])
        let showDetails = app.buttons["Show Details"]
        XCTAssertTrue(showDetails.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["CallTock needs attention"].exists)

        let popover = app.descendants(matching: .any)["CallTock.Popover"]
        XCTAssertFalse(popover.exists)
        showDetails.click()
        XCTAssertTrue(popover.waitForExistence(timeout: 5))
        XCTAssertTrue(popover.staticTexts["ERROR"].exists)
        XCTAssertTrue(popover.staticTexts["Google sign-in expired. Sign in again to refresh your calendars."].exists)
    }

    func testFullscreenNotificationSavesScreenshot() throws {
        launchApp(arguments: ["--ui-testing-notification"])
        let title = app.staticTexts["reminder-event-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "The full-screen reminder should show the meeting title. UI hierarchy: \(app.debugDescription)")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "fullscreen-notification.png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launchApp(arguments: [String] = []) {
        app.launchArguments = ["--ui-testing"] + arguments
        app.launch()
    }

    private func saveFullscreenScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
