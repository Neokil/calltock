import AppKit
import Combine
import Foundation
import ServiceManagement
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    private let isUITesting = ProcessInfo.processInfo.arguments.contains("--ui-testing")
    private let oauthCredentials = OAuthClientCredentialsVault()
    @Published private(set) var calendars: [CalendarSource] = []
    @Published private(set) var events: [CalendarEvent] = []
    @Published private(set) var isConnected = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var hasLoadedInitialData = false
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var clockTick = Date.now
    @Published var errorMessage: String?
    @Published private(set) var selectedDate = Date.now.dayStart
    @Published var selectedEvent: CalendarEvent?
    @Published var showPastEvents = false
    @Published var isPaused = UserDefaults.standard.bool(forKey: "remindersPaused") {
        didSet { UserDefaults.standard.set(isPaused, forKey: "remindersPaused") }
    }
    @Published var reminderLeadMinutes = UserDefaults.standard.object(forKey: "reminderLeadMinutes") as? Int ?? 1 {
        didSet { UserDefaults.standard.set(reminderLeadMinutes, forKey: "reminderLeadMinutes") }
    }
    @Published var calendarRefreshIntervalMinutes = UserDefaults.standard.object(forKey: "calendarRefreshIntervalMinutes") as? Int ?? 1 {
        didSet { UserDefaults.standard.set(calendarRefreshIntervalMinutes, forKey: "calendarRefreshIntervalMinutes") }
    }
    @Published var playSound = UserDefaults.standard.object(forKey: "playReminderSound") as? Bool ?? true {
        didSet { UserDefaults.standard.set(playSound, forKey: "playReminderSound") }
    }
    @Published var reminderBackgroundTransparency = UserDefaults.standard.object(forKey: "reminderBackgroundTransparency") as? Double ?? 0.35 {
        didSet { UserDefaults.standard.set(reminderBackgroundTransparency, forKey: "reminderBackgroundTransparency") }
    }
    @Published var accentColor = AppState.loadAccentColor() {
        didSet {
            let color = (NSColor(accentColor).usingColorSpace(.deviceRGB) ?? .systemOrange)
            UserDefaults.standard.set([
                Double(color.redComponent), Double(color.greenComponent),
                Double(color.blueComponent), Double(color.alphaComponent)
            ], forKey: "accentColorComponents")
        }
    }
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var googleOAuthClientID = AppState.loadOAuthClientID() {
        didSet { saveOAuthCredential(googleOAuthClientID, isSecret: false) }
    }
    @Published var googleOAuthClientSecret = ProcessInfo.processInfo.arguments.contains("--ui-testing")
        ? ""
        : (OAuthClientCredentialsVault().loadClientSecret() ?? "") {
        didSet { saveOAuthCredential(googleOAuthClientSecret, isSecret: true) }
    }
    @Published var isDebugLoggingEnabled = UserDefaults.standard.object(forKey: "debugLoggingEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isDebugLoggingEnabled, forKey: "debugLoggingEnabled")
            StandardStreamLog.setEnabled(isDebugLoggingEnabled)
        }
    }
    @Published private(set) var oauthCredentialStorageError: String?
    @Published private(set) var pendingAlert: CalendarEvent?

    private let client: GoogleCalendarClient
    private var selectedCalendarIDs = Set(UserDefaults.standard.stringArray(forKey: "selectedCalendarIDs") ?? [])
    private var hasCalendarSelection = UserDefaults.standard.object(forKey: "selectedCalendarIDs") != nil
    private var dismissedEventIDs = Set(UserDefaults.standard.stringArray(forKey: "dismissedEventIDs") ?? [])
    private var startReminderIDs = Set(UserDefaults.standard.stringArray(forKey: "startReminderIDs") ?? [])
    private var snoozedUntil: [String: Date] = UserDefaults.standard.dictionary(forKey: "snoozedUntil") as? [String: Date] ?? [:]
    private var testReminder: (event: CalendarEvent, remindAt: Date?)?
    private var timer: Timer?
    private var reminderTimer: Timer?
    private var lastRefreshAttempt: Date = .distantPast
    private var hasTemporaryDateSelection = false
    private var dateSelectionExpiresAt: ContinuousClock.Instant?

    private static func loadOAuthClientID() -> String {
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") { return "" }
        let vault = OAuthClientCredentialsVault()
        if let saved = vault.loadClientID() { return saved }

        let legacy = UserDefaults.standard.string(forKey: "googleOAuthClientID")
            ?? ProcessInfo.processInfo.environment["OAUTH_CLIENT_ID"]
            ?? ""
        if !legacy.isEmpty, (try? vault.saveClientID(legacy)) != nil {
            UserDefaults.standard.removeObject(forKey: "googleOAuthClientID")
        }
        return legacy
    }

    private static func loadAccentColor() -> Color {
        guard let components = UserDefaults.standard.array(forKey: "accentColorComponents") as? [Double],
              components.count == 4 else {
            return Color(red: 0.96, green: 0.48, blue: 0.24)
        }
        return Color(.sRGB, red: components[0], green: components[1], blue: components[2], opacity: components[3])
    }

    private func saveOAuthCredential(_ value: String, isSecret: Bool) {
        do {
            if isSecret {
                try oauthCredentials.saveClientSecret(value)
            } else {
                try oauthCredentials.saveClientID(value)
            }
            oauthCredentialStorageError = nil
        } catch {
            oauthCredentialStorageError = error.localizedDescription
            errorMessage = error.localizedDescription
        }
    }

    init() {
        client = GoogleCalendarClient(useMockData: isUITesting)
        StandardStreamLog.setEnabled(isDebugLoggingEnabled)
        isConnected = isUITesting || client.isConnected
        if isUITesting {
            hasLoadedInitialData = true
            let now = Date.now
            let calendarID = "ui-test-calendar"
            calendars = [CalendarSource(id: calendarID, summary: "Sample Calendar", primary: true, accessRole: "owner")]
            events = [
                CalendarEvent(
                    id: "ui-test-design-sync",
                    calendarID: calendarID,
                    title: "Design sync",
                    descriptionText: "Review this week’s product work.",
                    location: "Studio A",
                    start: now.addingTimeInterval(-28 * 60),
                    end: now.addingTimeInterval(1 * 60 + 59),
                    isAllDay: false,
                    joinURL: URL(string: "https://meet.example.test/design-sync"),
                    eventURL: nil,
                    status: "confirmed"
                ),
                CalendarEvent(
                    id: "ui-test-weekly-planning",
                    calendarID: calendarID,
                    title: "Weekly planning",
                    descriptionText: "Plan the week’s priorities and focus time.",
                    location: nil,
                    start: now.addingTimeInterval(21 * 60 + 59),
                    end: now.addingTimeInterval(51 * 60 + 59),
                    isAllDay: false,
                    joinURL: nil,
                    eventURL: nil,
                    status: "confirmed"
                )
            ]
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-notification") {
                pendingAlert = events.first
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-error") {
                errorMessage = "Google sign-in expired. Sign in again to refresh your calendars."
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.clockTick = .now
                if Date.now.timeIntervalSince(self.lastRefreshAttempt) >= TimeInterval(self.calendarRefreshIntervalMinutes * 60) { await self.refresh() }
            }
        }
        reminderTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.evaluateReminders() }
        }
        Task { await refresh() }
    }

    deinit {
        timer?.invalidate()
        reminderTimer?.invalidate()
    }

    var statusLine: String {
        if errorMessage != nil { return "ERROR" }
        if isConnected && !hasLoadedInitialData { return "Loading..." }
        if let active = activeMeeting {
            let remaining = max(0, Int(ceil(active.end.timeIntervalSinceNow / 60)))
            if let next = nextMeeting(after: active).flatMap({ Calendar.current.isDateInToday($0.start) ? $0 : nil }) {
                let gap = max(0, Int(next.start.timeIntervalSince(active.end) / 60))
                let nextIn = max(0, Int(ceil(next.start.timeIntervalSinceNow / 60)))
                return "Ends \(remaining)m · Next \(nextIn)m · \(gap)m break"
            }
            return "Ends in \(remaining)m"
        }
        guard let next = upcomingEvents.first(where: { Calendar.current.isDateInToday($0.start) }) else {
            return isConnected ? "Done for today" : "Connect Google Calendar"
        }
        let minutes = max(0, Int(ceil(next.start.timeIntervalSinceNow / 60)))
        return minutes < 60 ? "Next in \(minutes)m" : "Next in \(minutes / 60)h \(minutes % 60)m"
    }

    var statusAccessibilityLabel: String {
        if errorMessage != nil { return "CallTock error. Open the calendar for details." }
        if let active = activeMeeting {
            let next = nextMeeting(after: active)
            if let next {
                let gap = max(0, Int(next.start.timeIntervalSince(active.end) / 60))
                return "\(active.title), ends \(active.end.formatted(date: .omitted, time: .shortened)). Next: \(next.title) at \(next.start.formatted(date: .omitted, time: .shortened)), with \(gap) minutes between meetings."
            }
            return "\(active.title), ends at \(active.end.formatted(date: .omitted, time: .shortened))."
        }
        guard let next = nextMeeting() else { return statusLine }
        return "Next meeting: \(next.title), \(next.start.formatted(date: .omitted, time: .shortened))."
    }

    var activeMeeting: CalendarEvent? {
        events.first { !$0.isAllDay && $0.start <= .now && $0.end > .now }
    }

    var upcomingEvents: [CalendarEvent] {
        events.filter { !$0.isAllDay && $0.start > .now && !$0.isDeclined }
    }

    var selectedDayEvents: [CalendarEvent] {
        let day = Calendar.current.startOfDay(for: selectedDate)
        guard let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: day) else { return [] }
        return events.filter { $0.start < endOfDay && $0.end > day }
    }

    var visibleSelectedDayEvents: [CalendarEvent] {
        let list = selectedDayEvents
        return Calendar.current.isDateInToday(selectedDate) && !showPastEvents ? list.filter { !$0.hasEnded } : list
    }

    var eventDays: Set<Date> {
        Set(events.map { Calendar.current.startOfDay(for: $0.start) })
    }

    var selectedCalendars: Set<String> {
        hasCalendarSelection ? selectedCalendarIDs : []
    }

    func selectDate(_ date: Date, today: Date = .now) {
        let calendar = Calendar.current
        selectedDate = calendar.startOfDay(for: date)
        hasTemporaryDateSelection = !calendar.isDate(date, inSameDayAs: today)
        showPastEvents = false
        selectedEvent = nil
    }

    func prepareCalendarPopover(today: Date = .now, instant: ContinuousClock.Instant = .now) {
        let expiresAt = dateSelectionExpiresAt
        dateSelectionExpiresAt = nil
        if let expiresAt, instant < expiresAt { return }
        hasTemporaryDateSelection = false
        guard selectedDate != today.dayStart else { return }
        selectDate(today, today: today)
    }

    func calendarPopoverDidClose(at instant: ContinuousClock.Instant = .now) {
        dateSelectionExpiresAt = hasTemporaryDateSelection ? instant.advanced(by: .seconds(120)) : nil
    }

    func isCalendarEnabled(_ calendar: CalendarSource) -> Bool {
        selectedCalendars.contains(calendar.id)
    }

    func toggleCalendar(_ calendar: CalendarSource) {
        if !hasCalendarSelection {
            selectedCalendarIDs = []
            hasCalendarSelection = true
        }
        if selectedCalendarIDs.contains(calendar.id) {
            selectedCalendarIDs.remove(calendar.id)
        } else {
            selectedCalendarIDs.insert(calendar.id)
        }
        UserDefaults.standard.set(Array(selectedCalendarIDs), forKey: "selectedCalendarIDs")
        Task { await refreshEvents() }
    }

    func connect() async {
        guard oauthCredentialStorageError == nil else {
            errorMessage = oauthCredentialStorageError
            return
        }
        guard !googleOAuthClientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "Enter the OAuth client secret from Google Cloud before signing in."
            return
        }
        do {
            try await client.connect(
                clientID: googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines),
                clientSecret: googleOAuthClientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            isConnected = true
            await refresh()
        } catch {
            isConnected = client.isConnected
            errorMessage = error.localizedDescription
        }
    }

    func disconnect() {
        client.disconnect()
        isConnected = false
        calendars = []
        events = []
        testReminder = nil
        pendingAlert = nil
        selectedEvent = nil
        dismissedEventIDs = []
        startReminderIDs = []
        snoozedUntil = [:]
        UserDefaults.standard.removeObject(forKey: "selectedCalendarIDs")
        UserDefaults.standard.removeObject(forKey: "dismissedEventIDs")
        UserDefaults.standard.removeObject(forKey: "startReminderIDs")
        UserDefaults.standard.removeObject(forKey: "snoozedUntil")
        lastRefresh = nil
        errorMessage = nil
    }

    func refresh() async {
        lastRefreshAttempt = .now
        if isUITesting {
            hasLoadedInitialData = true
            return
        }
        guard isConnected else { return }
        isRefreshing = true
        do {
            calendars = try await client.calendars()
            if !hasCalendarSelection {
                selectedCalendarIDs = []
                hasCalendarSelection = true
                UserDefaults.standard.set([String](), forKey: "selectedCalendarIDs")
            } else {
                selectedCalendarIDs.formIntersection(calendars.map(\.id))
            }
            try await fetchEvents()
            lastRefresh = .now
            errorMessage = nil
            evaluateReminders()
        } catch {
            errorMessage = error.localizedDescription
            if case GoogleCalendarError.missingCredentials = error { isConnected = false }
        }
        hasLoadedInitialData = true
        isRefreshing = false
    }

    func refreshEvents() async {
        guard isConnected else { return }
        isRefreshing = true
        do {
            try await fetchEvents()
            lastRefresh = .now
            errorMessage = nil
            evaluateReminders()
        } catch {
            errorMessage = error.localizedDescription
        }
        isRefreshing = false
    }

    private func fetchEvents() async throws {
        guard !selectedCalendars.isEmpty else { events = []; return }
        let from = Calendar.current.date(byAdding: .day, value: -1, to: Date.now.dayStart) ?? .now
        let through = Calendar.current.date(byAdding: .day, value: 60, to: from) ?? .now
        events = try await client.events(calendarIDs: Array(selectedCalendars), from: from, through: through)
    }

    func nextMeeting(after event: CalendarEvent? = nil) -> CalendarEvent? {
        if let event {
            return events
                .filter { !$0.isAllDay && !$0.isDeclined && $0.id != event.id && $0.start > event.start && $0.end > .now }
                .min { $0.start < $1.start }
        }
        return upcomingEvents.first
    }

    func setPaused(_ value: Bool) { isPaused = value }

    func showTestPopup() {
        guard pendingAlert == nil else { return }
        let start = Date.now.addingTimeInterval(TimeInterval(max(1, reminderLeadMinutes)) * 60)
        let event = CalendarEvent(
            id: UUID().uuidString,
            calendarID: "",
            title: "Test meeting",
            descriptionText: "",
            location: nil,
            start: start,
            end: start.addingTimeInterval(30 * 60),
            isAllDay: false,
            joinURL: nil,
            eventURL: nil,
            status: "confirmed"
        )
        testReminder = (event, nil)
        pendingAlert = event
    }

    func isTestReminder(_ event: CalendarEvent) -> Bool {
        testReminder?.event.id == event.id
    }

    func dismissAlert() {
        guard let event = pendingAlert else { return }
        if isTestReminder(event) {
            testReminder = nil
        } else {
            dismissedEventIDs.insert(event.id)
            persistHandledState()
        }
        pendingAlert = nil
    }

    func joinAlert() {
        guard let event = pendingAlert else { return }
        if !isTestReminder(event) {
            guard let url = event.joinURL else { return }
            NSWorkspace.shared.open(url)
        }
        dismissAlert()
    }

    func snoozeAlert(seconds: Int) {
        guard let event = pendingAlert else { return }
        let proposed = Date.now.addingTimeInterval(TimeInterval(seconds))
        guard proposed < event.start else { return }
        if isTestReminder(event) {
            testReminder?.remindAt = proposed
        } else {
            snoozedUntil[event.id] = proposed
            UserDefaults.standard.set(snoozedUntil, forKey: "snoozedUntil")
        }
        pendingAlert = nil
    }

    func remindAtStart() {
        guard let event = pendingAlert, Date.now < event.start else { return }
        if isTestReminder(event) {
            testReminder?.remindAt = event.start
        } else {
            startReminderIDs.insert(event.id)
            UserDefaults.standard.set(Array(startReminderIDs), forKey: "startReminderIDs")
            snoozedUntil.removeValue(forKey: event.id)
            UserDefaults.standard.set(snoozedUntil, forKey: "snoozedUntil")
        }
        pendingAlert = nil
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            launchAtLogin = enabled
        } catch {
            errorMessage = "Could not change launch-at-login: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func evaluateReminders() {
        if let pendingAlert, !isTestReminder(pendingAlert) { return }
        let now = Date.now
        if let event = nextScheduledReminder(at: now) {
            testReminder = nil
            pendingAlert = event
        } else if let testReminder, let remindAt = testReminder.remindAt, now >= remindAt {
            self.testReminder?.remindAt = nil
            pendingAlert = testReminder.event
        }
    }

    private func nextScheduledReminder(at now: Date) -> CalendarEvent? {
        guard !isPaused, reminderLeadMinutes > 0 else { return nil }
        for event in events where !event.isAllDay && !event.isDeclined && event.end > now {
            guard !dismissedEventIDs.contains(event.id) else { continue }
            if let snooze = snoozedUntil[event.id] {
                if now >= snooze && now < event.start { return event }
                continue
            }
            if startReminderIDs.contains(event.id) {
                if now >= event.start && now < event.start.addingTimeInterval(30) {
                    startReminderIDs.remove(event.id)
                    UserDefaults.standard.set(Array(startReminderIDs), forKey: "startReminderIDs")
                    return event
                }
                continue
            }
            let trigger = event.start.addingTimeInterval(TimeInterval(-reminderLeadMinutes * 60))
            if now >= trigger && now < event.start { return event }
        }
        return nil
    }

    private func persistHandledState() {
        UserDefaults.standard.set(Array(dismissedEventIDs), forKey: "dismissedEventIDs")
    }
}
