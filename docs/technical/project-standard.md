# Project standard

Project-specific application of the [Neokil project standard](https://github.com/Neokil/branchverse/blob/main/docs/technical/project-standard.md). Keep the baseline's engineering and security practices, with the macOS-specific choices and justified omissions below. Deliver a working product proportionate to a local menu bar app.

## Stack and structure

- **Platform:** macOS, using Swift and SwiftUI with native AppKit integration where needed for menu bar behavior, popovers, and prominent alerts.
- **Calendar provider:** Google Calendar, accessed directly from the app using Google's supported OAuth flow and read-only scopes.
- **Persistence:** Keychain for OAuth credentials. Store event data locally only when needed for refresh, display, and reliable reminders; do not introduce a server-side database.
- **Delivery:** Native macOS app bundle. Use GitHub Actions for builds and checks. Apply a license appropriate to the repository and its dependencies.
- Include a root `README.md` as the project entry point, following the repository's established README style: a concise description, key features, requirements and setup, development/build instructions, license, and links to the product and technical documentation. Keep instructions accurate to the current project state.
- Include a root `LICENSE` file using the MIT License.
- Keep product, user, developer, and architecture documentation under `docs/`. Keep the app's entry point, calendar integration, event/reminder logic, menu bar UI, and settings code in clearly separated modules as the project grows.

Suggested module boundaries (the current app uses a Swift Package executable under Sources/CallTock):

```text
Package.swift
Sources/CallTock/
  CallTockMain.swift             # App entry point and menu bar lifecycle
  AppState.swift                 # Calendar state, preferences, reminder scheduling
  CalendarModels.swift           # Calendar and event domain models
  GoogleCalendarClient.swift     # OAuth, Keychain, Google Calendar API
  CalendarPopoverView.swift      # Menu bar calendar and agenda
  SettingsAndDetails.swift       # Settings, event details, reminder view
Assets/
  CallTock-Logo.svg              # Horizontal wordmark and tagline
  CallTock-AppIcon.svg           # Square vector source for the macOS app icon
Packaging/Info.plist
Scripts/build-icon.sh            # Render the app icon source into ICNS
Scripts/package-app.sh
Scripts/run.sh
Makefile
README.md
LICENSE
docs/
  product.md
  technical/project-standard.md
  technical/google-calendar-setup.md
Tests/                           # Add Swift unit/UI tests as implementation grows
```

## Architecture and integrations

- Keep event and reminder rules independent of SwiftUI views and Google API response types.
- Isolate Google OAuth and API access behind a small calendar client interface so UI and reminder behavior can be tested without a live account.
- Keep the implementation local-first. Do not add a backend, HTTP API, SQL database, or cloud sync without a product need that cannot be met locally.
- Use bounded network requests, explicit timeouts, retry behavior for transient failures, and clear handling for expired/revoked authorization and offline use.
- Keep meeting URL detection conservative. Only expose recognized conference links as the primary join action; never open arbitrary event URLs automatically.
- Use the system browser for Google sign-in and the default browser for meeting links.

## Data and security

- Request only the Google Calendar read-only access needed for event and calendar-list display. Never request event editing or unrelated Google scopes.
- Clearly explain the requested access before sign-in. Support disconnecting the account and clearing credentials and cached event data.
- Store the OAuth client ID, client secret, and user tokens in macOS Keychain. Never place credentials, calendar contents, or meeting links in source control. The explicitly enabled local raw network log may contain OAuth codes, tokens, and calendar data for debugging; redact the client secret, keep the file owner-only, make it clearable in the UI, and document its location and contents. Never attach it to diagnostics or share it without redaction.
- Make network and stdout/stderr debug logging toggleable in Settings. Keep logs owner-only and clearable; explain that process logs can aid debugging but do not replace macOS crash reports.
- Keep cached calendar data on the Mac, minimize its contents and retention, and do not send it to analytics or another service.
- Handle OAuth callback URLs and token refresh securely. Do not embed a client secret in the app bundle; accept it at runtime, store it in Keychain, and send it only to Google's token endpoint.
- Follow macOS sandboxing and entitlements where compatible with required features. Request additional system permissions only when needed and explain their purpose in the UI.
- Pin dependencies where the project tooling supports it and review dependency updates for security and license changes.

## macOS experience

- The menu bar countdown must update correctly across event changes, sleep/wake, time changes, and refresh failures.
- The calendar popover and reminder alert must support keyboard navigation, VoiceOver labels, visible focus, readable text, and sufficient contrast.
- Handle loading, empty, offline, expired authorization, paused reminders, and recovery states explicitly.
- Prevent duplicate alerts across refreshes and app restarts. Treat recurring meetings as separate event instances and respect local time zones and daylight-saving changes.
- Prefer native controls and behaviors. Keep the menu bar popover compact and responsive; do not reproduce another app's branding or exact visual design.

## Testing and workflow

- Use Swift unit tests for event selection, countdowns, time-zone handling, reminder scheduling, snoozing, and duplicate prevention.
- Test Google API integration through an injectable client or deterministic fixtures; automated checks must not depend on a personal production calendar or send external side effects.
- Add UI tests for critical flows where stable and practical: first launch, disconnected/connected states, opening the calendar popover, and reminder actions.
- CI should run formatting or lint checks used by the project, build the app, and run relevant tests on a supported macOS runner.
- Pin tool and dependency versions where supported. Document one clean-clone build and verification command.
- A `Makefile` is optional. Add one when it gives stable, useful shortcuts such as `build`, `run`, `test`, and `check`; have its targets delegate to Swift Package Manager and its `swift` commands. Keep Package.swift as the source of truth, and avoid a Makefile that only renames one-off commands.
- Do not add web-only checks (Playwright, OpenAPI generation) unless a web frontend or service is introduced.

## Documentation

- Markdown under `docs/` is the source of truth. Update docs together with product or architecture changes.
- Document purpose, non-goals, acceptance criteria, architecture, setup, Google OAuth configuration, required entitlements, build steps, and known platform limitations.
- Record consequential decisions briefly, especially changes to OAuth scopes, local data retention, and distribution/signing.
- Keep agent instructions concise: architecture boundaries, generated-file rules, and verification commands.

## Build, signing, and releases

- Build a native `.app` bundle; do not add a Docker image or container deployment path for this local desktop product.
- Keep signing identities, notarization credentials, and OAuth configuration secrets out of source control and build logs.
- If distributing outside the developer's machine, document code signing and notarization requirements, the install/update path, and how users can verify the app.
- Release artifacts must be built from a reviewed version, and a published version must not be replaced with different contents.
- CI can verify builds and tests without release credentials. Release signing and notarization should run only in a protected release workflow when distribution is set up.

## Definition of done

- A feature works through its UI and relevant calendar/reminder logic, with meaningful tests passing.
- A clean clone builds using the documented macOS setup and passes the documented checks.
- Google access uses the documented read-only scopes, credentials are protected, and disconnect clears local account data.
- Accessibility, offline/error recovery, and relevant event/time edge cases are addressed.
- Docs and third-party notices are updated. The handoff lists checks actually run, known limitations, and required external settings.
