# Google Calendar setup

CallTock uses Google's desktop OAuth flow with PKCE and a loopback callback on `127.0.0.1`. Sign-in opens the system browser. Create a **Desktop app** OAuth client and enter its client ID in CallTock. The app does not need the client secret: desktop apps are public clients, and PKCE protects the authorization code exchange. Never put a client secret in the app.

The app asks for these read-only scopes:

- `calendar.events.readonly` to read event details.
- `calendar.calendarlist.readonly` to list calendars so you can choose which ones CallTock shows.

CallTock does not request permission to edit calendars or events. Its OAuth client ID is public app configuration, not a password; do not put a client secret or refresh token in the repository.

## Create a client ID

1. Create or select a project in Google Cloud Console.
2. Enable the Google Calendar API.
3. Configure the OAuth audience as **External** if the app should support personal Google accounts and Google Workspace accounts.
4. Add the two read-only scopes listed above to the OAuth data access configuration.
5. While the app is in **Testing**, open **Google Auth Platform → Audience → Test users → Add users** and add the exact Google account you will use in the browser. Sign-in is blocked for accounts that are not on this list.
6. Create an OAuth client with application type **Desktop app**.
7. Copy the client ID into CallTock Settings → Google Calendar → OAuth client ID.
8. Sign in with the same Google account you added as a test user. Google may show an unverified-app warning; for a listed tester, continue if you want to authorize CallTock.

Google Workspace administrators can still block or limit third-party OAuth clients, even when an account is on the test-user list. External apps in Testing are limited to 100 listed test users, and their refresh tokens expire after seven days. To support general use, the OAuth consent screen must be published and may require Google's app verification for the requested Calendar scopes. Publishing and verification are Google Cloud project tasks; CallTock cannot complete them for you.

## Local development

Use a separate Google Cloud project for development if you later create a production OAuth project. Google documents the Desktop OAuth client secret as optional. If your token endpoint requires one, CallTock's local `make run` target reads `OAUTH_CLIENT_SECRET` from an ignored `.env` file and passes it only to the token and refresh requests. The secret is not copied into the app bundle or source control. Desktop app secrets cannot be kept confidential in a distributed app; use this only for your local development build.

For local development, create `.env` from `.env.example`. `make run` also reads `OAUTH_CLIENT_ID` as the initial value for the Settings field when no client ID has already been saved.

## References

- [Google OAuth 2.0 for desktop apps](https://developers.google.com/identity/protocols/oauth2/native-app)
- [Google Calendar API authorization scopes](https://developers.google.com/workspace/calendar/api/auth)
- [Google OAuth testing and audience settings](https://support.google.com/cloud/answer/15549945)
- [Google OAuth app testing and access rules](https://developers.google.com/identity/protocols/oauth2/production-readiness/overview)
