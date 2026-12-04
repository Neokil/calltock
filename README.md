# CallTock for macOS

<p align="center">Keeps an eye on the clock, so you don’t miss a meeting.</p>

CallTock is a planned macOS menu bar app for Google Calendar. It will show the time remaining in the current meeting and the break before the next one, provide a compact calendar and agenda, and show prominent reminders with a quick way to join calls.

## Features

- Menu bar countdown to the next meeting, including time left in an active meeting and the gap before the next one.
- Compact month calendar and agenda popover with selectable Google calendars.
- Event details with time, location, description, and meeting link when available.
- Configurable reminders, including a one-minute default and a reminder at meeting start.
- Alerts on all connected displays that remain visible until dismissed or joined.
- Direct Google sign-in with read-only calendar access.

## Project status

This repository currently contains the product specification and project standards. The macOS app has not been implemented yet, so there is no runnable build at this stage.

## Product and technical docs

- [Product specification](docs/product.md)
- [Project standard](docs/technical/project-standard.md)
- [Original Neokil project standard](https://github.com/Neokil/branchverse/blob/main/docs/technical/project-standard.md)

## Development

The planned implementation uses Swift, SwiftUI, and native macOS APIs. Build and run instructions, including any Xcode or Swift version requirements, will be added when the app project is scaffolded.

## License

This project is licensed under the [MIT License](LICENSE).
