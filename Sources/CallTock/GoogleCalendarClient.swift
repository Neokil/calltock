import AppKit
import CryptoKit
import Foundation
import Network
import Security

private struct OAuthTokens: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}

private final class TokenVault {
    private let service = "com.neokil.calltock.google-oauth"
    private let account = "refresh-token"

    func load() -> OAuthTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(OAuthTokens.self, from: data)
    }

    func save(_ tokens: OAuthTokens) throws {
        let data = try JSONEncoder().encode(tokens)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insertion = query
            insertion[kSecValueData as String] = data
            insertion[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(insertion as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw GoogleCalendarError.authorization("Could not securely save the Google sign-in token (Keychain error \(addStatus)).") }
        } else if status != errSecSuccess {
            throw GoogleCalendarError.authorization("Could not update the Google sign-in token (Keychain error \(status)).")
        }
    }

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

@MainActor
final class GoogleCalendarClient {
    static let eventScope = "https://www.googleapis.com/auth/calendar.events.readonly"
    static let calendarListScope = "https://www.googleapis.com/auth/calendar.calendarlist.readonly"

    private let vault = TokenVault()
    private var tokens: OAuthTokens? { didSet { if let tokens { try? vault.save(tokens) } } }
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        self.session = URLSession(configuration: configuration)
        self.tokens = vault.load()
    }

    var isConnected: Bool { tokens != nil }

    func disconnect() {
        tokens = nil
        vault.clear()
    }

    func connect(clientID: String) async throws {
        guard !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GoogleCalendarError.missingClientID
        }
        let verifier = try Self.randomURLSafeString(count: 64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8)))
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let state = try Self.randomURLSafeString(count: 32)
        let (listener, redirectURI, code) = try await authorizationCode(
            clientID: clientID,
            verifier: verifier,
            challenge: challenge,
            state: state
        )
        listener.cancel()
        tokens = try await exchange(code: code, verifier: verifier, redirectURI: redirectURI, clientID: clientID)
    }

    func calendars() async throws -> [CalendarSource] {
        let token = try await validAccessToken()
        var nextPage: String?
        var result: [CalendarSource] = []
        repeat {
            var components = URLComponents(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList")!
            components.queryItems = [URLQueryItem(name: "maxResults", value: "250"), URLQueryItem(name: "fields", value: "items(id,summary,primary,accessRole),nextPageToken")]
            if let nextPage { components.queryItems?.append(URLQueryItem(name: "pageToken", value: nextPage)) }
            let response: CalendarListResponse = try await get(components.url!, token: token)
            result += response.items ?? []
            nextPage = response.nextPageToken
        } while nextPage != nil
        return result.sorted {
            if ($0.primary ?? false) != ($1.primary ?? false) { return $0.primary ?? false }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    func events(calendarIDs: [String], from: Date, through: Date) async throws -> [CalendarEvent] {
        let token = try await validAccessToken()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let timeMin = formatter.string(from: from)
        let timeMax = formatter.string(from: through)
        var result: [CalendarEvent] = []
        for calendarID in calendarIDs {
            var encodedID = calendarID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? calendarID
            encodedID = encodedID.replacingOccurrences(of: "@", with: "%40")
            var nextPage: String?
            repeat {
                var components = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedID)/events")!
                components.queryItems = [
                    URLQueryItem(name: "timeMin", value: timeMin),
                    URLQueryItem(name: "timeMax", value: timeMax),
                    URLQueryItem(name: "singleEvents", value: "true"),
                    URLQueryItem(name: "orderBy", value: "startTime"),
                    URLQueryItem(name: "showDeleted", value: "false"),
                    URLQueryItem(name: "maxResults", value: "2500"),
                    URLQueryItem(name: "fields", value: "items(id,summary,description,location,start,end,status,attendees(self,responseStatus),htmlLink,conferenceData(entryPoints(uri,entryPointType))),nextPageToken")
                ]
                if let nextPage { components.queryItems?.append(URLQueryItem(name: "pageToken", value: nextPage)) }
                let response: EventListResponse = try await get(components.url!, token: token)
                result += (response.items ?? []).compactMap { $0.model(calendarID: calendarID) }
                nextPage = response.nextPageToken
            } while nextPage != nil
        }
        return result.filter { !$0.isDeclined }.sorted { $0.start < $1.start }
    }

    private func authorizationCode(clientID: String, verifier: String, challenge: String, state: String) async throws -> (NWListener, String, String) {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.acceptLocalOnly = true
        let listener = try NWListener(using: parameters)
        let queue = DispatchQueue(label: "com.neokil.calltock.oauth-loopback")
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { stateValue in
                switch stateValue {
                case .ready:
                    guard let port = listener.port?.rawValue else {
                        continuation.resume(throwing: GoogleCalendarError.authorization("Could not start the local sign-in callback."))
                        return
                    }
                    continuation.resume(returning: port)
                case .failed(let error):
                    continuation.resume(throwing: GoogleCalendarError.authorization("Could not start the local sign-in callback: \(error.localizedDescription)"))
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        let redirectURI = "http://127.0.0.1:\(port)"

        var auth = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        auth.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "\(Self.eventScope) \(Self.calendarListScope)"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state)
        ]
        guard let authURL = auth.url else { throw GoogleCalendarError.authorization("Could not create the Google sign-in URL.") }

        let code: String = try await withCheckedThrowingContinuation { continuation in
            listener.newConnectionHandler = { connection in
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, error in
                    guard error == nil, let data, let request = String(data: data, encoding: .utf8),
                          let firstLine = request.components(separatedBy: "\r\n").first,
                          let rawPath = firstLine.split(separator: " ").dropFirst().first,
                          let callbackURL = URL(string: "http://127.0.0.1:\(port)\(rawPath)"),
                          let parts = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
                        Self.reply("Sign-in failed. Return to CallTock and try again.", on: connection, queue: queue)
                        continuation.resume(throwing: GoogleCalendarError.authorization("Google sign-in returned an invalid response."))
                        return
                    }
                    var values: [String: String] = [:]
                    for item in parts.queryItems ?? [] { values[item.name] = item.value ?? "" }
                    Self.reply("Sign-in complete. You can close this browser tab and return to CallTock.", on: connection, queue: queue)
                    guard values["state"] == state else {
                        continuation.resume(throwing: GoogleCalendarError.authorization("Google sign-in state did not match. Please try again."))
                        return
                    }
                    if let oauthError = values["error"] {
                        continuation.resume(throwing: GoogleCalendarError.authorization("Google sign-in was not completed (\(oauthError))."))
                    } else if let code = values["code"] {
                        continuation.resume(returning: code)
                    } else {
                        continuation.resume(throwing: GoogleCalendarError.authorization("Google did not return an authorization code."))
                    }
                }
            }
            DispatchQueue.main.async { NSWorkspace.shared.open(authURL) }
        }
        return (listener, redirectURI, code)
    }

    nonisolated private static func reply(_ message: String, on connection: NWConnection, queue: DispatchQueue) {
        let body = "<!doctype html><meta charset=utf-8><title>CallTock</title><p>\(message)</p>"
        let bytes = Data(body.utf8)
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + bytes, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func exchange(code: String, verifier: String, redirectURI: String, clientID: String) async throws -> OAuthTokens {
        try await tokenRequest([
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code"
        ], previousRefreshToken: nil)
    }

    private func validAccessToken() async throws -> String {
        guard let tokens else { throw GoogleCalendarError.missingCredentials }
        if tokens.expiresAt > Date.now.addingTimeInterval(60) { return tokens.accessToken }
        let clientID = UserDefaults.standard.string(forKey: "googleOAuthClientID") ?? ""
        let refreshed = try await tokenRequest([
            "client_id": clientID,
            "refresh_token": tokens.refreshToken,
            "grant_type": "refresh_token"
        ], previousRefreshToken: tokens.refreshToken)
        self.tokens = refreshed
        return refreshed.accessToken
    }

    private func tokenRequest(_ parameters: [String: String], previousRefreshToken: String?) async throws -> OAuthTokens {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = parameters.map { "\($0.key)=\($0.value.formEncoded)" }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GoogleCalendarError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw GoogleCalendarError.authorization("Google token exchange failed (HTTP \(http.statusCode)). Check the OAuth client ID and consent screen configuration.")
        }
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        guard let refresh = decoded.refreshToken ?? previousRefreshToken else {
            throw GoogleCalendarError.authorization("Google did not return a refresh token. Disconnect the account and connect again.")
        }
        return OAuthTokens(accessToken: decoded.accessToken, refreshToken: refresh, expiresAt: .now.addingTimeInterval(TimeInterval(decoded.expiresIn)))
    }

    private func get<T: Decodable>(_ url: URL, token: String) async throws -> T {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GoogleCalendarError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            throw GoogleCalendarError.api(message ?? "Google Calendar returned HTTP \(http.statusCode). Try refreshing or reconnecting.")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func randomURLSafeString(count: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw GoogleCalendarError.authorization("Could not generate secure sign-in state. Please try again.")
        }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private struct TokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

private struct CalendarListResponse: Decodable {
    let items: [CalendarSource]?
    let nextPageToken: String?
    enum CodingKeys: String, CodingKey { case items, nextPageToken }
}

private struct EventListResponse: Decodable {
    let items: [GoogleEvent]?
    let nextPageToken: String?
    enum CodingKeys: String, CodingKey { case items, nextPageToken }
}

private struct GoogleEvent: Decodable {
    let id: String
    let summary: String?
    let description: String?
    let location: String?
    let start: GoogleEventDate
    let end: GoogleEventDate
    let status: String?
    let attendees: [GoogleAttendee]?
    let htmlLink: String?
    let conferenceData: ConferenceData?

    func model(calendarID: String) -> CalendarEvent? {
        guard let startDate = start.date, let endDate = end.date else { return nil }
        let urls = (conferenceData?.entryPoints ?? []).compactMap { URL(string: $0.uri) }
            + Self.urls(in: description ?? "")
            + Self.urls(in: location ?? "")
        let eventTitle = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let eventLocation = location?.trimmingCharacters(in: .whitespacesAndNewlines)
        let selfResponse = attendees?.first(where: { $0.isSelf == true })?.responseStatus
        let eventStatus = selfResponse == "declined" ? "declined" : (selfResponse == "tentative" ? "tentative" : (status ?? "confirmed"))
        return CalendarEvent(
            id: id,
            calendarID: calendarID,
            title: eventTitle.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled event",
            descriptionText: description ?? "",
            location: eventLocation.flatMap { $0.isEmpty ? nil : $0 },
            start: startDate,
            end: endDate,
            isAllDay: start.dateTime == nil,
            joinURL: urls.first(where: Self.isConferenceURL),
            eventURL: htmlLink.flatMap(URL.init(string:)),
            status: eventStatus
        )
    }

    private static func urls(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap { $0.url }
    }

    private static func isConferenceURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "gotomeet.me", "bluejeans.com", "meet.jit.si"]
            .contains(where: { host == $0 || host.hasSuffix(".\($0)") })
    }
}

private struct GoogleEventDate: Decodable {
    let dateTime: String?
    let dateOnly: String?
    enum CodingKeys: String, CodingKey {
        case dateTime
        case dateOnly = "date"
    }
    var date: Date? {
        if let dateTime {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let value = fractional.date(from: dateTime) { return value }
            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            return standard.date(from: dateTime)
        }
        guard let date = dateOnly else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: date)
    }
}

private struct GoogleAttendee: Decodable {
    let isSelf: Bool?
    let responseStatus: String?
    enum CodingKeys: String, CodingKey {
        case isSelf = "self"
        case responseStatus
    }
}

private struct ConferenceData: Decodable {
    let entryPoints: [ConferenceEntryPoint]?
}

private struct ConferenceEntryPoint: Decodable {
    let uri: String
}

private extension String {
    var formEncoded: String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return addingPercentEncoding(withAllowedCharacters: allowed)?.replacingOccurrences(of: "%20", with: "+") ?? self
    }
}
