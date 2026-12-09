import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var transparencyPreviewPresenter = ReminderTransparencyPreviewPresenter()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to calendar")
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1) }

            Form {
                Section("Appearance") {
                    ColorPicker("Accent color", selection: $state.accentColor, supportsOpacity: false)
                        .accessibilityIdentifier("accent-color-picker")
                }

                Section("Google Calendar") {
                    LabeledContent("Account", value: state.isConnected ? "Connected" : "Not connected")
                    VStack(alignment: .leading, spacing: 5) {
                        Text("OAuth client ID")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("123456789.apps.googleusercontent.com", text: $state.googleOAuthClientID)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("OAuth client secret")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SecureField("Enter the Desktop app client secret", text: $state.googleOAuthClientSecret)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    }
                    Text("Enter the client ID and secret from your Desktop app OAuth client in Google Cloud. CallTock saves both in your macOS Keychain and sends the secret only to Google’s token endpoint.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if state.isConnected {
                        Text("After changing either value, reconnect to Google to apply the updated client credentials.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        if state.isConnected {
                            Button("Reconnect") { Task { await state.connect() } }
                            Button("Disconnect", role: .destructive) { state.disconnect() }
                        } else {
                            Button {
                                Task { await state.connect() }
                            } label: {
                                Label("Sign in with Google", systemImage: "person.crop.circle.badge.checkmark")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(CallTockStyle.accent)
                            .disabled(
                                state.googleOAuthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || state.googleOAuthClientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                        }
                    }
                    if state.isConnected {
                        Link("Manage CallTock access in your Google Account", destination: URL(string: "https://myaccount.google.com/permissions")!)
                            .font(.caption)
                        Text("CallTock requests read-only access to event details and your calendar list.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if state.isConnected {
                    Section("Calendars to show") {
                        if state.calendars.isEmpty {
                            Text("Loading calendars…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Calendars start disabled. Turn on the ones you want CallTock to include.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(state.calendars) { calendar in
                                Toggle(isOn: Binding(
                                    get: { state.isCalendarEnabled(calendar) },
                                    set: { _ in state.toggleCalendar(calendar) }
                                )) {
                                    HStack(spacing: 6) {
                                        Text(calendar.title)
                                        if calendar.primary == true {
                                            Text("PRIMARY")
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section("Calendar refresh") {
                        Picker("Automatically refresh", selection: $state.calendarRefreshIntervalMinutes) {
                            Text("Every minute").tag(1)
                            Text("Every 5 minutes").tag(5)
                            Text("Every 15 minutes").tag(15)
                            Text("Every 30 minutes").tag(30)
                        }
                    }

                    Section("Meeting reminders") {
                        Picker("Remind me", selection: $state.reminderLeadMinutes) {
                            Text("Off").tag(0)
                            ForEach([1, 2, 3, 5, 10, 15, 30], id: \.self) { minutes in
                                Text("\(minutes) minute\(minutes == 1 ? "" : "s") before").tag(minutes)
                            }
                        }
                        Toggle("Play a sound", isOn: $state.playSound)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Background transparency")
                                Spacer()
                                Text("\(Int(state.reminderBackgroundTransparency * 100))%")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $state.reminderBackgroundTransparency, in: 0...1) { isEditing in
                                if isEditing {
                                    transparencyPreviewPresenter.show(state: state, settingsWindow: NSApp.keyWindow)
                                } else {
                                    transparencyPreviewPresenter.dismiss()
                                }
                            }
                            HStack {
                                Text("Opaque")
                                Spacer()
                                Text("Transparent")
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                        Toggle("Pause all reminders", isOn: $state.isPaused)
                        Toggle("Launch at login", isOn: Binding(
                            get: { state.launchAtLogin },
                            set: { state.setLaunchAtLogin($0) }
                        ))
                    }
                }

                if let error = state.errorMessage {
                    Section("Connection status") {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Section("Debug logs") {
                    Toggle("Enable debug logging", isOn: $state.isDebugLoggingEnabled)
                    Text("Network exchanges are saved to ~/Library/Logs/CallTock/network.log. The OAuth client secret is redacted, but this log can contain authorization codes, access and refresh tokens, and calendar data.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        NSWorkspace.shared.open(NetworkExchangeLog.prepareFile())
                    } label: {
                        Label("Open network log", systemImage: "network")
                    }
                    Button("Clear network log", role: .destructive) { NetworkExchangeLog.clear() }
                        .disabled(!NetworkExchangeLog.hasFile)

                    Text("Standard output and error plus timestamped app, popover, and reminder-window lifecycle messages are saved to ~/Library/Logs/CallTock/app.log. When launched with make run, new macOS crash reports are copied to ~/Library/Logs/CallTock/crash-reports/.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        NSWorkspace.shared.open(StandardStreamLog.prepareFile())
                    } label: {
                        Label("Open stdout/stderr log", systemImage: "terminal")
                    }
                    Button("Clear stdout/stderr log", role: .destructive) { StandardStreamLog.clear() }
                        .disabled(!StandardStreamLog.hasFile)
                }

                Section {
                    Text("Calendar details stay on this Mac. Google sign-in opens in your default browser.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            .controlSize(.small)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear { transparencyPreviewPresenter.dismiss() }
    }
}

@MainActor
private final class ReminderTransparencyPreviewPresenter {
    private var windows: [NSWindow] = []
    private weak var settingsWindow: NSWindow?
    private var originalSettingsWindowLevel: NSWindow.Level?

    func show(state: AppState, settingsWindow: NSWindow?) {
        guard windows.isEmpty else { return }
        self.settingsWindow = settingsWindow
        if let settingsWindow {
            originalSettingsWindowLevel = settingsWindow.level
            settingsWindow.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            settingsWindow.orderFrontRegardless()
        }

        for screen in NSScreen.screens {
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false,
                screen: screen
            )
            window.isReleasedWhenClosed = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.contentView = NSHostingView(rootView: ReminderTransparencyPreview(state: state))
            window.orderFrontRegardless()
            windows.append(window)
        }
    }

    func dismiss() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        if let originalSettingsWindowLevel {
            settingsWindow?.level = originalSettingsWindowLevel
            settingsWindow?.orderFrontRegardless()
        }
        settingsWindow = nil
        originalSettingsWindowLevel = nil
    }
}

private struct ReminderTransparencyPreview: View {
    @ObservedObject var state: AppState

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.16, green: 0.12, blue: 0.11), Color(red: 0.035, green: 0.04, blue: 0.055)],
                center: .center,
                startRadius: 10,
                endRadius: 700
            )
            .opacity(1 - state.reminderBackgroundTransparency)

            VStack(spacing: 13) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(CallTockStyle.accent)
                Text("Your meeting is coming up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Text("Team planning")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("10:30 AM")
                    .font(.system(size: 18, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.72))
                Text("Starts in 1 minute")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                HStack(spacing: 9) {
                    Label("Join meeting", systemImage: "video.fill")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(CallTockStyle.accent, in: RoundedRectangle(cornerRadius: 10))
                    Label("Dismiss", systemImage: "xmark")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            }
            .padding(34)
            .frame(maxWidth: 660)
            .background(Color(red: 0.035, green: 0.04, blue: 0.055), in: RoundedRectangle(cornerRadius: 24))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
        .accessibilityLabel("Live meeting reminder transparency preview")
    }
}

struct EventDetailView: View {
    let event: CalendarEvent
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(event.title)
                        .font(.system(size: 22, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(event.isAllDay ? event.start.formatted(date: .complete, time: .omitted) : "\(event.start.formatted(date: .complete, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close event details")
                .accessibilityIdentifier("close-event-details")
                Image(systemName: "calendar")
                    .font(.system(size: 18))
                    .foregroundStyle(CallTockStyle.accent)
            }

            if let location = event.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 12))
                    .textSelection(.enabled)
            }

            if !event.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ScrollView {
                    Text(event.descriptionText)
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 210)
                .padding(12)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            } else {
                Text("No description")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Button {
                if let url = event.joinURL { NSWorkspace.shared.open(url) }
            } label: {
                Label("Join meeting", systemImage: "video.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(CallTockStyle.accent)
            .disabled(event.joinURL == nil)
            if event.joinURL == nil {
                Text("No supported meeting link was found in this event.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let eventURL = event.eventURL {
                Button("Open event in Google Calendar") { NSWorkspace.shared.open(eventURL) }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }
            Spacer(minLength: 0)
        }
        .padding(22)
    }
}

struct MeetingReminderView: View {
    let event: CalendarEvent
    @ObservedObject var state: AppState

    private var remaining: Int { max(0, Int(ceil(event.start.timeIntervalSinceNow / 60))) }
    private var secondsRemaining: TimeInterval { event.start.timeIntervalSinceNow }

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 22) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(CallTockStyle.accent)
                VStack(spacing: 7) {
                    Text("Your meeting is coming up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(event.title)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("reminder-event-title")
                    Text(event.start.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                    if remaining > 0 {
                        Text("Starts in \(remaining) minute\(remaining == 1 ? "" : "s")")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    } else {
                        Text("Starting now")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    if let location = event.location, !location.isEmpty {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.top, 3)
                    }
                }
                HStack(spacing: 9) {
                    if event.joinURL != nil {
                        Button {
                            state.joinAlert()
                        } label: {
                            Label("Join meeting", systemImage: "video.fill")
                                .frame(minWidth: 150)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(CallTockStyle.accent)
                        .keyboardShortcut(.defaultAction)
                    }
                    Menu {
                        if secondsRemaining > 30 {
                            Button("Remind me in 30 seconds") { state.snoozeAlert(seconds: 30) }
                        }
                        if secondsRemaining > 60 {
                            Button("Remind me in 1 minute") { state.snoozeAlert(seconds: 60) }
                        }
                        if secondsRemaining > 300 {
                            Button("Remind me in 5 minutes") { state.snoozeAlert(seconds: 300) }
                        }
                        if secondsRemaining > 600 {
                            Button("Remind me in 10 minutes") { state.snoozeAlert(seconds: 600) }
                        }
                        Button("Remind me at start") { state.remindAtStart() }
                    } label: {
                        Label("Remind me later", systemImage: "clock.arrow.circlepath")
                            .frame(minWidth: 145)
                    }
                    .menuStyle(.borderlessButton)
                    Button("Dismiss") { state.dismissAlert() }
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.cancelAction)
                }
                .controlSize(.large)
            }
            .padding(34)
            .frame(maxWidth: 660)
            .background(
                Color(red: 0.035, green: 0.04, blue: 0.055),
                in: RoundedRectangle(cornerRadius: 24)
            )
            Spacer()
        }
        .padding(42)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RadialGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.11), Color(red: 0.035, green: 0.04, blue: 0.055)], center: .center, startRadius: 20, endRadius: 700)
                .opacity(1 - state.reminderBackgroundTransparency)
        )
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
    }
}
