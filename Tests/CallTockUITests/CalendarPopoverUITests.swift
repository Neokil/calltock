import XCTest

final class CalendarPopoverUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testPopoverShowsTodayAgendaAndSavesScreenshot() throws {
        launchApp()
        let window = app.windows.matching(identifier: "CallTock.UITestPopover").firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "The test harness should show the calendar popover")
        let designSync = window.descendants(matching: .any)["event-ui-test-design-sync"]
        let weeklyPlanning = window.descendants(matching: .any)["event-ui-test-weekly-planning"]
        XCTAssertTrue(designSync.waitForExistence(timeout: 5), "Missing Design sync row. UI hierarchy: \(window.debugDescription)")
        XCTAssertTrue(weeklyPlanning.exists, "Missing Weekly planning row. UI hierarchy: \(window.debugDescription)")
        saveScreenshot(window, named: "popover.png")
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

    private func saveScreenshot(_ window: XCUIElement, named name: String) {
        let screenshot = window.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
