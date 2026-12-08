# CallTock, Watches the clock... so you are on time

<p align="left"><img src="Assets/CallTock-Logo.svg" alt="CallTock — watches the clock so you are on time" width="100%"></p>

CallTock is a native macOS menu bar companion for Google Calendar. It keeps the current meeting and the break before the next one in view, with a compact month calendar, event details, and prominent reminders.

## Screenshots

<p align="left">
  <img src="Assets/Screenshots/popover.png" alt="CallTock menu bar popover with a sample day agenda" width="600">
  <img src="Assets/Screenshots/fullscreen-notification.png" alt="CallTock full-screen meeting reminder" width="600">
</p>

## Features

- Menu bar countdown to the next meeting; during a meeting, shows its remaining time and the gap before the next one.
- Month calendar and daily agenda, with past meetings collapsed for today.
- Choose which Google calendars appear in the agenda and trigger reminders.
- Event details with time, location, description, and a supported meeting link when available.
- Configurable global reminder time, including a one-minute default and a reminder at meeting start.
- Full-screen reminders across connected displays, with join, snooze, and dismiss actions.
- Read-only Google Calendar access; the OAuth client ID, client secret, and user tokens are stored in macOS Keychain.

## Requirements

- macOS 14 or later.
- Swift 6.0 or later with the macOS SDK available through Xcode or the Command Line Tools.
- A Google OAuth Desktop app client ID and client secret. See [Google Calendar setup](docs/technical/google-calendar-setup.md).

## Build and run

```sh
make build
make run
```

`make run` keeps the app attached to the launching shell. If it exits abnormally, the run script copies any new macOS crash report into `~/Library/Logs/CallTock/crash-reports/`.

The app is currently an unsigned local development build. Enter your OAuth client ID and secret in CallTock settings before connecting Google Calendar. OAuth publishing and verification may be required for accounts beyond the project's test users.

Run the macOS UI tests and generate sample screenshots with `make ui-test`. The UI test launch mode uses synthetic events and does not read Google credentials or calendar data. To update the checked-in screenshots from GitHub Actions, run **Actions → Update Screenshots** on the branch you want to update; the workflow commits and pushes the new captures to that branch.

## Product and technical docs

- [Product specification](docs/product.md)
- [Google Calendar setup](docs/technical/google-calendar-setup.md)
- [Project standard](docs/technical/project-standard.md)
- [Original Neokil project standard](https://github.com/Neokil/branchverse/blob/main/docs/technical/project-standard.md)

## Privacy

Calendar event data is fetched directly from Google and held in memory while CallTock runs. The OAuth client ID and secret, plus refresh tokens, are stored in macOS Keychain. CallTock does not send calendar data to a backend or analytics service.

Debug logging can be enabled or disabled in Settings. When enabled, CallTock writes OAuth and Google Calendar exchanges to `~/Library/Logs/CallTock/network.log` (with the OAuth client secret redacted) and process stdout/stderr plus timestamped app, popover, and reminder-window lifecycle messages to `~/Library/Logs/CallTock/app.log`. Running through `make run` also copies new macOS crash reports to `~/Library/Logs/CallTock/crash-reports/`. The network log can contain authorization codes, access and refresh tokens, and calendar data; crash reports can contain system and process details. Review and redact logs before sharing.

## License

This project is licensed under the [MIT License](LICENSE).
