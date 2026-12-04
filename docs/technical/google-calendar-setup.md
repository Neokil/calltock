# Google Calendar setup

CallTock uses Google's desktop OAuth flow with PKCE and a loopback callback on `127.0.0.1`. Sign-in opens the system browser. Create a **Desktop app** OAuth client and enter both its client ID and client secret in CallTock. Both values are saved in macOS Keychain. The secret is sent to Google's token endpoint and redacted from CallTock's raw network log.

The app asks for these read-only scopes:

- `calendar.events.readonly` to read event details.
- `calendar.calendarlist.readonly` to list calendars so you can choose which ones CallTock shows.

CallTock does not request permission to edit calendars or events. The Desktop OAuth client secret is not a confidential secret in the same way as a server-side credential, but CallTock still protects it at rest in Keychain. Never put it or a refresh token in the repository.

## Create a client ID

1. Create or select a project in Google Cloud Console.
2. Enable the Google Calendar API.
3. Configure the OAuth audience as **External** if the app should support personal Google accounts and Google Workspace accounts.
4. Add the two read-only scopes listed above to the OAuth data access configuration.
5. While the app is in **Testing**, open **Google Auth Platform → Audience → Test users → Add users** and add the exact Google account you will use in the browser. Sign-in is blocked for accounts that are not on this list.
6. Create an OAuth client with application type **Desktop app**.
7. Copy the client ID and client secret into CallTock Settings → Google Calendar.
8. Sign in with the same Google account you added as a test user. Google may show an unverified-app warning; for a listed tester, continue if you want to authorize CallTock.

Google Workspace administrators can still block or limit third-party OAuth clients, even when an account is on the test-user list. External apps in Testing are limited to 100 listed test users, and their refresh tokens expire after seven days. To support general use, the OAuth consent screen must be published and may require Google's app verification for the requested Calendar scopes. Publishing and verification are Google Cloud project tasks; CallTock cannot complete them for you.

## Local development

Use a separate Google Cloud project for development if you later create a production OAuth project. For CallTock, create a client with application type **Desktop app** and enter both values from that client. CallTock uses PKCE and sends the client secret because Google's token endpoint returned `client_secret is missing` when the secret was omitted, despite the documentation marking it optional for Desktop clients.

For local development, create `.env` from `.env.example`. `make run` reads only `OAUTH_CLIENT_ID` as an initial client ID when no client ID has already been saved in Keychain. Enter the client secret directly in Settings; do not put it in `.env`. CallTock migrates an existing saved client ID from UserDefaults to Keychain on launch.

## References

- [Google OAuth 2.0 for desktop apps](https://developers.google.com/identity/protocols/oauth2/native-app)
- [Google Calendar API authorization scopes](https://developers.google.com/workspace/calendar/api/auth)
- [Google OAuth testing and audience settings](https://support.google.com/cloud/answer/15549945)
- [Google OAuth app testing and access rules](https://developers.google.com/identity/protocols/oauth2/production-readiness/overview)
