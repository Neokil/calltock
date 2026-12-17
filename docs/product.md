# Product: CallTock for macOS

## Summary

A lightweight macOS menu bar app that helps people keep track of upcoming Google Calendar meetings. It shows a live countdown to the next meeting, provides a compact calendar and agenda on click, and displays a prominent full-screen alert when a meeting is about to start.

The product takes inspiration from the small menu bar calendar pattern in [Itsycal](https://mowglii.com/itsycal/) and the interruptive meeting reminders in [In Your Face](https://www.inyourface.app/). It should have its own visual design and behavior.

## Problem

People can lose track of time while working and miss meetings even when calendar notifications are enabled. Standard notifications are easy to overlook, while opening a full calendar app just to check the next event adds friction.

## Target user

Mac users who use Google Calendar for work and want a quick, persistent view of the next meeting plus a reminder that is difficult to miss.

## Product goals

- Make the time until the next meeting visible at a glance from the menu bar.
- Make it quick to inspect today's agenda and navigate a compact calendar.
- Provide configurable, prominent meeting reminders with a direct join action when an event has a supported meeting URL.
- Keep calendar access local to the app and use Google's supported sign-in flow.

## Non-goals for the first version

- Supporting Outlook, Apple Calendar, or other calendar providers.
- Editing, creating, or deleting Google Calendar events.
- Mobile or Windows apps, team features, or cloud synchronization.
- Recreating all features or appearance of Itsycal or In Your Face.

## Core experience

### First launch and Google sign-in

1. The app explains that it needs read-only access to the user's Google Calendar events to show the agenda and reminders.
2. The user signs in with Google using OAuth in the system browser.
3. The app requests the narrowest suitable read-only Calendar scope. It must not request permission to edit calendars or events.
4. On success, the app returns to the menu bar and loads upcoming events. On cancellation or failure, it remains usable in a disconnected state and offers a retry.
5. The user can disconnect their Google account from settings. Disconnecting removes stored credentials and cached event data.

### Menu bar item

- A persistent menu bar icon opens the app's calendar popover.
- The item shows a concise countdown to the next upcoming event (for example, `12m`); available space and macOS menu bar behavior may require a compact icon-plus-text treatment.
- When no upcoming event is available, show a neutral state such as a calendar icon without a countdown.
- When CallTock encounters an error, the menu bar shows `ERROR` and a macOS alert prompts the user to investigate. The calendar popover shows the full error. Automatic refresh retries keep the error visible until recovery and avoid repeating the alert while the error persists.
- During an active event, show how much time remains. If another meeting is next, also show when it starts and the free time between the current event's end and the next event. For example: `Ends in 12m · Next in 27m · 15m break`. Handle overlapping events without showing a negative break.
- Update the countdown once per minute and immediately after calendar refreshes, event starts, or event ends.
- Make the item accessible to VoiceOver with a label that describes the active event's remaining time and, when available, the next event title, start time, and break length.

### Calendar popover

Clicking the menu bar item opens a compact popover, inspired by Itsycal's menu bar calendar and agenda pattern:

- Show a month grid with clear previous/next month navigation and an obvious today marker.
- Mark dates that contain events.
- Selecting a date shows that day's agenda in chronological order. The popover opens on today by default. If you select another day, reopening within two minutes of closing keeps that date and shows its month. On today's agenda, events that have ended are collapsed by default, with a way to expand them.
- Each agenda item shows its time, title, location when available, and a join action when a meeting URL is available.
- Selecting an event shows its details, including description, start/end time, and location when available. Show a Join button in the details; disable it and explain why when no meeting link is available.
- Include a refresh status and a way to open Google Calendar for the selected event/day.
- Keep the popover compact and usable with keyboard navigation. It should close when focus moves outside it, while allowing normal menu bar interaction.
- Keep the popover below the menu bar, size it to its content, and cap it at half the usable height of the screen.

The popover is for quick inspection, not a full calendar editor.

### Meeting reminders

- Show a full-screen or screen-filling alert before an upcoming event, with the event title, start time, and time remaining.
- Update the countdown live, switching from minutes to seconds under one minute. After the start time, show elapsed seconds in red.
- Default reminder timing: 1 minute before the event. The user can change the global reminder lead time in settings; per-event reminder overrides are out of scope for v1.
- Provide **Join meeting** when the event includes a valid web meeting URL. Open the link in the default browser.
- Provide **Dismiss** and **Remind me later** actions. Snooze should offer a small set of useful intervals and must not schedule an alert after the event begins. Include **Remind me at start**, which shows the same alert at the event's start time.
- If no meeting link exists, omit the join action while keeping the event reminder useful.
- Keep the alert visible until the user chooses **Dismiss** or **Join meeting**. Joining opens the meeting link and closes the alert on all displays. Do not auto-dismiss at the event start or after a timeout.
- Do not repeatedly alert for the same event after the user dismisses it. Persist dismissal/snooze state for the current event instance.
- Show the alert on all connected displays. Dismissing or joining it on one display closes it on the others.
- Provide a global pause control and a visible paused state in the popover.

If macOS does not allow the app to place a true full-screen window above other apps under the chosen distribution/signing configuration, use the strongest supported prominent alert style and clearly expose the necessary macOS notification/display settings.

## Settings

First-version settings should include:

- Google account status, reconnect, and disconnect.
- Reminder lead time (including off).
- Alert sound and mute control.
- **Test popup** opens a sample reminder using the current popup settings, including when scheduled reminders are paused or off.
- Pause alerts until resumed, with a clear indication when paused.
- Calendar refresh interval, with a sensible default and manual refresh.
- Launch at login (opt-in).

Avoid a large theme/customization system until the core workflow is validated.

## Event and calendar behavior

- Use the user's local time zone for display and countdowns; respect event time zones and daylight-saving transitions.
- Include only events where the signed-in user is listed as an attendee from selected Google calendars. Default all calendars to disabled after sign-in, and provide a way to choose which calendars are included in the agenda, countdown, and reminders.
- Ignore events scheduled for longer than three hours, including all-day events. Do not trigger timed full-screen reminders for any all-day event.
- Exclude declined events by default; indicate tentative events distinctly if Google supplies that status.
- Handle recurring events as their individual instances.
- Refresh on startup, after sign-in, periodically, and when the user requests it. Show the last successful refresh time and a useful error if offline or authorization has expired.
- Do not assume every URL in an event is a meeting link. Identify common conferencing URLs and allow opening the event's available conference link; do not silently open arbitrary links.

## Privacy and security

- Calendar content is personal data. Keep cached event data on the Mac and use it only to power the features described here.
- Store the OAuth client ID, client secret, and user tokens in macOS Keychain. Never write these credentials to source control; raw local network logs redact the OAuth client secret.
- Provide a setting to enable or disable local network and stdout/stderr debug logs. Keep both log files owner-only and clearable from Settings.
- Use read-only Google Calendar authorization. Explain the scope before sign-in and provide a clear disconnect/revoke path.
- Avoid collecting analytics or sending event data to any service.
- Minimize cached data and clear it on disconnect.

## Accessibility and reliability

- Support keyboard navigation and VoiceOver in the popover and alert.
- Use readable text, sufficient contrast, and controls that do not rely on color alone.
- Keep the countdown and alert scheduling correct across sleep/wake, time changes, network outages, and app restarts.
- Do not show duplicate reminders after refresh or restart.
- If calendar data is stale or unavailable, keep the app open and communicate the connection state rather than showing a misleading countdown.

## MVP acceptance criteria

1. A user can sign in with a personal Google account or a Google Workspace account when permitted by Google and their administrator, granting read-only calendar access.
2. The menu bar shows the countdown to the next timed event and, during an event, its remaining time plus the next meeting start and break length when available.
3. Clicking the menu bar item opens a compact month grid and the selected day's agenda; ended events on today's agenda are collapsed by default.
4. The user can navigate dates, select calendars, and see event times, titles, locations, and event details; dates containing events are identifiable.
5. Events with a recognized conference URL have a working join action.
6. A global reminder lead time defaults to one minute and is configurable. The alert appears on all connected displays, stays visible until dismissed or joined, and supports snooze including **Remind me at start**. Paused reminders do not appear.
7. Sign-out removes cached event data and stored credentials.
8. The app explains offline, expired authorization, and no-upcoming-event states.

## Account support

The app should support personal Google accounts and Google Workspace accounts, subject to Google's OAuth verification requirements and any Workspace administrator policies. Reminder timing is a global setting in v1; per-event overrides are out of scope.
