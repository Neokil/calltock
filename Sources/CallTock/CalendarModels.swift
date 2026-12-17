import Foundation

struct CalendarSource: Identifiable, Hashable, Decodable {
    let id: String
    let summary: String
    let primary: Bool?
    let accessRole: String?

    var title: String { summary.isEmpty ? id : summary }
}

struct CalendarEvent: Identifiable, Hashable {
    let id: String
    let calendarID: String
    let title: String
    let descriptionText: String
    let location: String?
    let start: Date
    let end: Date
    let isAllDay: Bool
    let joinURL: URL?
    let eventURL: URL?
    let status: String

    var isDeclined: Bool { status == "declined" }
    var isTentative: Bool { status == "tentative" }
    var hasEnded: Bool { end < .now }
}

struct MeetingReminderTiming {
    let secondsUntilStart: TimeInterval

    var hasStarted: Bool { secondsUntilStart <= 0 }

    var message: String {
        if hasStarted {
            let seconds = Int(-secondsUntilStart)
            if seconds == 0 { return "Meeting started just now" }
            return "Meeting started \(seconds) second\(seconds == 1 ? "" : "s") ago"
        }
        if secondsUntilStart < 60 {
            let seconds = max(1, Int(secondsUntilStart))
            return "Meeting starts in \(seconds) second\(seconds == 1 ? "" : "s")"
        }
        let minutes = Int(ceil(secondsUntilStart / 60))
        return "Meeting starts in \(minutes) minute\(minutes == 1 ? "" : "s")"
    }
}

enum GoogleCalendarError: LocalizedError {
    case missingClientID
    case missingCredentials
    case invalidResponse
    case authorization(String)
    case api(String)

    var errorDescription: String? {
        switch self {
        case .missingClientID:
            "Add your Google OAuth client ID and client secret in CallTock settings before connecting."
        case .missingCredentials:
            "Connect a Google account to load calendars."
        case .invalidResponse:
            "Google returned a response CallTock could not read."
        case .authorization(let message), .api(let message):
            message
        }
    }
}

extension Date {
    var dayStart: Date { Calendar.current.startOfDay(for: self) }
}
