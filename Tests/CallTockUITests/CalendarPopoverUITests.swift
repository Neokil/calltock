import XCTest

final class CalendarPopoverUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        let statusItem = app.statusItems.firstMatch
        XCTAssertTrue(statusItem.waitForExistence(timeout: 10), "CallTock should install its menu bar status item")
        statusItem.click()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10), "Clicking the status item should open the popover")
    }

    func testPopoverShowsTodayAgendaAndSavesScreenshot() throws {
        let window = app.windows.firstMatch
        XCTAssertTrue(window.staticTexts["Design sync"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.staticTexts["Planning review"].exists)
        saveScreenshot(window, named: "popover.png")
    }

    func testCalendarSelectionShowsAgendaAndSavesScreenshot() throws {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date.now)!
        let tomorrowLabel = tomorrow.formatted(date: .complete, time: .omitted)
        let dayButton = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", tomorrowLabel)).firstMatch
        XCTAssertTrue(dayButton.waitForExistence(timeout: 5), "Tomorrow should be available in the calendar")
        dayButton.click()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.staticTexts["Weekly planning"].waitForExistence(timeout: 5))
        saveScreenshot(window, named: "calendar-agenda.png")
    }

    private func saveScreenshot(_ window: XCUIElement, named name: String) {
        let screenshot = window.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let screenshotDirectory = repositoryRoot.appendingPathComponent("Assets/Screenshots", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: screenshotDirectory, withIntermediateDirectories: true)
            try screenshot.pngRepresentation.write(to: screenshotDirectory.appendingPathComponent(name))
        } catch {
            XCTFail("Could not save screenshot \(name): \(error)")
        }
    }
}
