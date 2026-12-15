import AppKit
import SwiftUI

enum CallTockStyle {
    static var accent: Color {
        guard let components = UserDefaults.standard.array(forKey: "accentColorComponents") as? [Double],
              components.count == 4 else {
            return Color(red: 0.96, green: 0.48, blue: 0.24)
        }
        return Color(.sRGB, red: components[0], green: components[1], blue: components[2], opacity: components[3])
    }
    static let muted = Color.secondary
    static let card = Color.primary.opacity(0.045)
}

struct CalendarPopoverView: View {
    @ObservedObject var state: AppState
    let maxHeight: CGFloat
    let onPreferredHeightChange: (CGFloat) -> Void
    @State private var displayedMonth: Date

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    init(state: AppState, maxHeight: CGFloat, onPreferredHeightChange: @escaping (CGFloat) -> Void) {
        self.state = state
        self.maxHeight = maxHeight
        self.onPreferredHeightChange = onPreferredHeightChange
        _displayedMonth = State(initialValue: state.selectedDate)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        if let error = state.errorMessage {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        monthPicker
                        monthGrid
                        agenda
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 9)
                    .padding(.bottom, 8)
                }
                footer
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .sheet(item: $state.selectedEvent) { event in
                EventDetailView(event: event, state: state)
                    .frame(minWidth: 380, minHeight: 420)
            }
        }
        .frame(width: 380, height: preferredHeight)
        .onChange(of: preferredHeight) { _, height in onPreferredHeightChange(height) }
    }

    var preferredHeight: CGFloat {
        let rows = CGFloat(monthDates.count / 7)
        let calendarHeight = 12 + 14 + rows * 25 + max(0, rows - 1) * 2 + 12
        let eventCount = state.visibleSelectedDayEvents.count
        let agendaContent = eventCount == 0 ? 48 : CGFloat(eventCount) * 41 + CGFloat(max(0, eventCount - 1)) * 4
        let agendaHeight = 20 + 8 + agendaContent + (state.isConnected ? 0 : 88)
        let errorHeight: CGFloat = state.errorMessage == nil ? 0 : 34
        // Keep a little spare room for the hosting view's measured header, footer, and row spacing.
        let naturalHeight = 46 + 17 + 27 + 8 + calendarHeight + 8 + agendaHeight + errorHeight + 45 + 42
        return min(maxHeight, naturalHeight)
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "clock.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(CallTockStyle.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("CallTock")
                    .font(.system(size: 15, weight: .semibold))
                Text(state.statusLine)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(CallTockStyle.muted)
                    .lineLimit(1)
            }
            Spacer()
            if state.isConnected {
                Button {
                    state.setPaused(!state.isPaused)
                } label: {
                    Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.bordered)
                .help(state.isPaused ? "Resume meeting reminders" : "Pause meeting reminders")
                NavigationLink(destination: SettingsView(state: state)) {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.bordered)
                .help("Settings")
            } else {
                NavigationLink(destination: SettingsView(state: state)) {
                    Text("Connect")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(CallTockStyle.accent)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.025))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
    }

    private var monthPicker: some View {
        HStack {
            Button {
                changeMonth(-1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous month")
            Text(displayedMonth.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
            Button("Today") {
                let today = Date.now
                displayedMonth = today
                state.selectDate(today, today: today)
            }
            .font(.system(size: 12, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(CallTockStyle.accent)
            Button {
                changeMonth(1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next month")
        }
    }

    private var monthGrid: some View {
        VStack(spacing: 4) {
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(CallTockStyle.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 14)
                }
            }
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(Array(monthDates.enumerated()), id: \.offset) { item in
                    if let day = item.element {
                        dayButton(day)
                    } else {
                        Color.clear.frame(height: 25)
                    }
                }
            }
        }
        .padding(6)
        .background(CallTockStyle.card, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private func dayButton(_ date: Date) -> some View {
        let isSelected = Calendar.current.isDate(date, inSameDayAs: state.selectedDate)
        let isToday = Calendar.current.isDateInToday(date)
        let hasEvents = state.eventDays.contains(Calendar.current.startOfDay(for: date))
        Button { state.selectDate(date) } label: {
            VStack(spacing: 2) {
                Text(date.formatted(.dateTime.day()))
                    .font(.system(size: 11, weight: isSelected || isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                Circle()
                    .fill(hasEvents ? (isSelected ? Color.white.opacity(0.9) : CallTockStyle.accent) : .clear)
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 25)
            .background {
                if isSelected { RoundedRectangle(cornerRadius: 9).fill(CallTockStyle.accent) }
                else if isToday { RoundedRectangle(cornerRadius: 9).stroke(CallTockStyle.accent.opacity(0.75), lineWidth: 1) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + (hasEvents ? ", has events" : ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.selectedDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(state.selectedDayEvents.count) EVENTS")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(CallTockStyle.muted)
            }
            if Calendar.current.isDateInToday(state.selectedDate) && state.selectedDayEvents.contains(where: \.hasEnded) {
                Button(state.showPastEvents ? "Hide past events" : "Show past events") {
                    state.showPastEvents.toggle()
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(CallTockStyle.muted)
            }
            if state.visibleSelectedDayEvents.isEmpty {
                emptyAgenda
            } else {
                LazyVStack(spacing: 4) {
                    ForEach(state.visibleSelectedDayEvents) { event in
                        Button { state.selectedEvent = event } label: {
                            CalendarEventRow(event: event, isSelected: state.selectedEvent?.id == event.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(event.title)
                        .accessibilityIdentifier("event-\(event.id)")
                    }
                }
            }
            if !state.isConnected {
                connectCard
            }
        }
    }

    private var emptyAgenda: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(emptyAgendaTitle)
                .font(.system(size: 13, weight: .medium))
            Text(emptyAgendaMessage)
                .font(.system(size: 11))
                .foregroundStyle(CallTockStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(CallTockStyle.card, in: RoundedRectangle(cornerRadius: 11))
    }

    private var emptyAgendaTitle: String {
        guard state.isConnected else { return "Your meetings will show up here" }
        return state.selectedCalendars.isEmpty ? "No calendars selected" : "Nothing on the calendar"
    }

    private var emptyAgendaMessage: String {
        guard state.isConnected else { return "Connect Google Calendar to get started." }
        return state.selectedCalendars.isEmpty
            ? "Enable calendars in Settings to show invited meetings."
            : "Enjoy the open time."
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Keep your next meeting in view")
                .font(.system(size: 14, weight: .semibold))
            Text("CallTock reads your calendars with read-only access. Your events stay on this Mac.")
                .font(.system(size: 11))
                .foregroundStyle(CallTockStyle.muted)
            NavigationLink(destination: SettingsView(state: state)) {
                Label("Set up Google Calendar", systemImage: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(CallTockStyle.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(CallTockStyle.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }

    private var footer: some View {
        VStack(spacing: 5) {
            HStack(spacing: 7) {
                Circle()
                    .fill(state.errorMessage == nil ? (state.isConnected ? Color.green : Color.gray) : Color.orange)
                    .frame(width: 6, height: 6)
                Text(footerStatus)
                    .font(.system(size: 10))
                    .foregroundStyle(CallTockStyle.muted)
                Spacer()
                Button {
                    let components = Calendar.current.dateComponents([.year, .month, .day], from: state.selectedDate)
                    if let year = components.year, let month = components.month, let day = components.day,
                       let url = URL(string: "https://calendar.google.com/calendar/u/0/r/day/\(year)/\(month)/\(day)") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open selected day in Google Calendar")
                Button {
                    Task { await state.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .rotationEffect(.degrees(state.isRefreshing ? 90 : 0))
                }
                .buttonStyle(.plain)
                .disabled(!state.isConnected || state.isRefreshing)
                .accessibilityLabel("Refresh calendars")
            }
            HStack {
                Spacer()
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("Quit CallTock", systemImage: "power")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CallTockStyle.muted)
                }
                .buttonStyle(.plain)
                .help("Quit CallTock")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }
    }

    private var footerStatus: String {
        if state.isPaused { return "Reminders paused" }
        guard let last = state.lastRefresh else { return state.isConnected ? "Loading calendar…" : "Not connected" }
        return "Updated \(last.formatted(date: .omitted, time: .shortened))"
    }

    private var weekdaySymbols: [String] {
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        let start = Calendar.current.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start]).map { String($0.prefix(2)) }
    }

    private var monthDates: [Date?] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth) else { return [] }
        let dayCount = calendar.range(of: .day, in: .month, for: displayedMonth)?.count ?? 0
        let firstWeekday = calendar.component(.weekday, from: interval.start)
        let leading = (firstWeekday - calendar.firstWeekday + 7) % 7
        var dates = Array<Date?>(repeating: nil, count: leading)
        for day in 0..<dayCount {
            dates.append(calendar.date(byAdding: .day, value: day, to: interval.start))
        }
        while dates.count % 7 != 0 { dates.append(nil) }
        return dates
    }

    private func changeMonth(_ offset: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: offset, to: displayedMonth) else { return }
        displayedMonth = next
    }
}

private struct CalendarEventRow: View {
    let event: CalendarEvent
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.hasEnded ? Color.gray.opacity(0.4) : CallTockStyle.accent)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if event.isTentative {
                        Text("TENTATIVE")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    if event.joinURL != nil {
                        Image(systemName: "video.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(CallTockStyle.accent)
                    }
                }
                HStack(spacing: 5) {
                    Text(event.isAllDay ? "All day" : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                    if let location = event.location, !location.isEmpty {
                        Text("·")
                        Label(location, systemImage: "mappin")
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(CallTockStyle.muted)
            }
            Spacer(minLength: 0)
            if event.joinURL != nil {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CallTockStyle.muted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 41, alignment: .leading)
        .padding(.horizontal, 8)
        .background(isSelected ? CallTockStyle.accent.opacity(0.10) : CallTockStyle.card, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .opacity(event.hasEnded ? 0.58 : 1)
    }
}
