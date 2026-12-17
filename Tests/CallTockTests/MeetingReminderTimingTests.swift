import Testing
@testable import CallTock

struct MeetingReminderTimingTests {
    @Test
    func testCountsDownInMinutesUntilUnderOneMinute() {
        #expect(MeetingReminderTiming(secondsUntilStart: 120).message == "Meeting starts in 2 minutes")
        #expect(MeetingReminderTiming(secondsUntilStart: 60).message == "Meeting starts in 1 minute")
        #expect(MeetingReminderTiming(secondsUntilStart: 59.9).message == "Meeting starts in 59 seconds")
        #expect(MeetingReminderTiming(secondsUntilStart: 0.1).message == "Meeting starts in 1 second")
    }

    @Test
    func testShowsElapsedTimeStartingAtMeetingStart() {
        #expect(!MeetingReminderTiming(secondsUntilStart: 0.1).hasStarted)
        #expect(MeetingReminderTiming(secondsUntilStart: 0).hasStarted)
        #expect(MeetingReminderTiming(secondsUntilStart: 0).message == "Meeting started just now")
        #expect(MeetingReminderTiming(secondsUntilStart: -1).message == "Meeting started 1 second ago")
        #expect(MeetingReminderTiming(secondsUntilStart: -12.9).message == "Meeting started 12 seconds ago")
    }
}
