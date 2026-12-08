import XCTest

final class CalendarPopoverUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        let hasWindow = app.windows.firstMatch.waitForExistence(timeout: 10)
        XCTAssertTrue(hasWindow, "The test harness should show the calendar popover. UI hierarchy: \(app.debugDescription)")
    }

    func testPopoverShowsTodayAgendaAndSavesScreenshot() throws {
        let window = app.windows.firstMatch
        let designSync = window.descendants(matching: .any)["event-ui-test-design-sync"]
        let planningReview = window.descendants(matching: .any)["event-ui-test-planning-review"]
        XCTAssertTrue(designSync.waitForExistence(timeout: 5), "Missing Design sync row. UI hierarchy: \(window.debugDescription)")
        XCTAssertTrue(planningReview.exists, "Missing Planning review row. UI hierarchy: \(window.debugDescription)")
        saveScreenshot(window, named: "popover.png")
    }

    func testCalendarSelectionShowsAgendaAndSavesScreenshot() throws {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date.now)!
        let tomorrowLabel = tomorrow.formatted(date: .complete, time: .omitted)
        let dayButton = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", tomorrowLabel)).firstMatch
        XCTAssertTrue(dayButton.waitForExistence(timeout: 5), "Tomorrow should be available in the calendar")
        dayButton.click()

        let window = app.windows.firstMatch
        let weeklyPlanning = window.descendants(matching: .any)["event-ui-test-weekly-planning"]
        XCTAssertTrue(weeklyPlanning.waitForExistence(timeout: 5), "Missing Weekly planning row. UI hierarchy: \(window.debugDescription)")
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
