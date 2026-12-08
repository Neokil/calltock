import AppKit
import CryptoKit
import Foundation
import Darwin
import Security

private struct OAuthTokens: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}

final class OAuthClientCredentialsVault {
    private let service = "com.neokil.calltock.oauth-client"

    func loadClientID() -> String? { load(account: "client-id") }
    func loadClientSecret() -> String? { load(account: "client-secret") }

    func saveClientID(_ value: String) throws { try save(value, account: "client-id") }
    func saveClientSecret(_ value: String) throws { try save(value, account: "client-secret") }

    private func load(account: String) -> String? {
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
        return String(data: data, encoding: .utf8)
    }

    private func save(_ value: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        guard !value.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw GoogleCalendarError.authorization("Could not clear the Google OAuth credential from Keychain (error \(status)).")
            }
            return
        }

        let dataAttribute: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(query as CFDictionary, dataAttribute as CFDictionary)
        if status == errSecItemNotFound {
            var insertion = query
            dataAttribute.forEach { insertion[$0.key] = $0.value }
            insertion[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(insertion as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw GoogleCalendarError.authorization("Could not securely save the Google OAuth credential (Keychain error \(addStatus)).")
            }
        } else if status != errSecSuccess {
            throw GoogleCalendarError.authorization("Could not update the Google OAuth credential (Keychain error \(status)).")
        }
    }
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
    private let clientCredentials = OAuthClientCredentialsVault()
    private var tokens: OAuthTokens? { didSet { if let tokens { try? vault.save(tokens) } } }
    private let session: URLSession

    init(useMockData: Bool = false) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        self.session = URLSession(configuration: configuration)
        self.tokens = useMockData ? nil : vault.load()
    }

    var isConnected: Bool { tokens != nil }

    func disconnect() {
        tokens = nil
        vault.clear()
    }

    func connect(clientID: String, clientSecret: String) async throws {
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
        let (redirectURI, code) = try await authorizationCode(
            clientID: clientID,
            verifier: verifier,
            challenge: challenge,
            state: state
        )
        tokens = try await exchange(
            code: code,
            verifier: verifier,
            redirectURI: redirectURI,
            clientID: clientID,
            clientSecret: clientSecret
        )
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

    private func authorizationCode(clientID: String, verifier: String, challenge: String, state: String) async throws -> (String, String) {
        let (listenerFD, port) = try Self.makeLoopbackListener()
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
        guard let authURL = auth.url else {
            close(listenerFD)
            throw GoogleCalendarError.authorization("Could not create the Google sign-in URL.")
        }

        NetworkExchangeLog.recordAuthorizationRequest(authURL)
        let code: String = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let code = try Self.receiveAuthorizationCode(on: listenerFD, port: port, expectedState: state)
                    continuation.resume(returning: code)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            DispatchQueue.main.async { NSWorkspace.shared.open(authURL) }
        }
        return (redirectURI, code)
    }

    nonisolated private static func makeLoopbackListener() throws -> (Int32, UInt16) {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            throw GoogleCalendarError.authorization("Could not create the local sign-in callback socket: \(String(cString: strerror(errno))).")
        }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: in_addr_t(INADDR_LOOPBACK).bigEndian)
        let bindResult = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let message = String(cString: strerror(errno))
            close(descriptor)
            throw GoogleCalendarError.authorization("Could not bind the local sign-in callback to 127.0.0.1: \(message).")
        }
        guard listen(descriptor, 4) == 0 else {
            let message = String(cString: strerror(errno))
            close(descriptor)
            throw GoogleCalendarError.authorization("Could not listen for the local sign-in callback: \(message).")
        }

        var boundAddress = sockaddr_in()
        var addressLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddress) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(descriptor, $0, &addressLength)
            }
        }
        guard nameResult == 0 else {
            let message = String(cString: strerror(errno))
            close(descriptor)
            throw GoogleCalendarError.authorization("Could not determine the local sign-in callback port: \(message).")
        }
        return (descriptor, UInt16(bigEndian: boundAddress.sin_port))
    }

    nonisolated private static func receiveAuthorizationCode(on listenerFD: Int32, port: UInt16, expectedState: String) throws -> String {
        defer { close(listenerFD) }

        var peerAddress = sockaddr_in()
        var peerLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let clientFD = withUnsafeMutablePointer(to: &peerAddress) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                accept(listenerFD, $0, &peerLength)
            }
        }
        guard clientFD >= 0 else {
            throw GoogleCalendarError.authorization("Could not accept Google's local sign-in callback: \(String(cString: strerror(errno))).")
        }
        defer { close(clientFD) }

        var noSigPipe: Int32 = 1
        _ = setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        guard peerAddress.sin_family == sa_family_t(AF_INET),
              peerAddress.sin_addr.s_addr == in_addr_t(INADDR_LOOPBACK).bigEndian else {
            Self.reply("Sign-in failed. The callback must come from this Mac.", on: clientFD)
            throw GoogleCalendarError.authorization("The Google sign-in callback did not come from this Mac.")
        }

        var requestData = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while requestData.count < 16_384, requestData.range(of: Data("\r\n".utf8)) == nil {
            let received = buffer.withUnsafeMutableBytes { rawBuffer in
                recv(clientFD, rawBuffer.baseAddress, rawBuffer.count, 0)
            }
            guard received > 0 else {
                Self.reply("Sign-in failed. Return to CallTock and try again.", on: clientFD)
                throw GoogleCalendarError.authorization("Google sign-in returned an empty response.")
            }
            requestData.append(contentsOf: buffer.prefix(received))
        }

        NetworkExchangeLog.recordLocalCallbackRequest(requestData)
        guard let request = String(data: requestData, encoding: .utf8),
              let firstLine = request.components(separatedBy: "\r\n").first else {
            Self.reply("Sign-in failed. Return to CallTock and try again.", on: clientFD)
            throw GoogleCalendarError.authorization("Google sign-in returned an invalid response.")
        }
        let requestParts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        guard requestParts.count >= 2,
              requestParts[0] == "GET",
              requestParts[1].hasPrefix("/"),
              let callbackURL = URL(string: "http://127.0.0.1:\(port)\(requestParts[1])"),
              let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
            Self.reply("Sign-in failed. Return to CallTock and try again.", on: clientFD)
            throw GoogleCalendarError.authorization("Google sign-in returned an invalid response.")
        }

        var values: [String: String] = [:]
        for item in components.queryItems ?? [] { values[item.name] = item.value ?? "" }
        guard values["state"] == expectedState else {
            Self.reply("Sign-in failed. Return to CallTock and try again.", on: clientFD)
            throw GoogleCalendarError.authorization("Google sign-in state did not match. Please try again.")
        }
        if let oauthError = values["error"] {
            Self.reply("Sign-in was not completed. You can close this browser tab and return to CallTock.", on: clientFD)
            throw GoogleCalendarError.authorization("Google sign-in was not completed (\(oauthError)).")
        }
        guard let code = values["code"], !code.isEmpty else {
            Self.reply("Sign-in failed. Return to CallTock and try again.", on: clientFD)
            throw GoogleCalendarError.authorization("Google did not return an authorization code.")
        }
        Self.reply("Sign-in complete. You can close this browser tab and return to CallTock.", on: clientFD)
        return code
    }

    nonisolated private static func reply(_ message: String, on descriptor: Int32) {
        let body = "<!doctype html><meta charset=utf-8><title>CallTock</title><p>\(message)</p>"
        let bytes = Data(body.utf8)
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        let response = Data(header.utf8) + bytes
        NetworkExchangeLog.recordLocalCallbackResponse(String(decoding: response, as: UTF8.self))
        _ = response.withUnsafeBytes { rawBuffer in
            send(descriptor, rawBuffer.baseAddress, rawBuffer.count, 0)
        }
    }

    private func exchange(code: String, verifier: String, redirectURI: String, clientID: String, clientSecret: String) async throws -> OAuthTokens {
        var parameters = [
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code"
        ]
        if !clientSecret.isEmpty { parameters["client_secret"] = clientSecret }
        return try await tokenRequest(parameters, previousRefreshToken: nil)
    }

    private func validAccessToken() async throws -> String {
        guard let tokens else { throw GoogleCalendarError.missingCredentials }
        if tokens.expiresAt > Date.now.addingTimeInterval(60) { return tokens.accessToken }
        let clientID = clientCredentials.loadClientID() ?? ""
        var parameters = [
            "client_id": clientID,
            "refresh_token": tokens.refreshToken,
            "grant_type": "refresh_token"
        ]
        if let clientSecret = clientCredentials.loadClientSecret(), !clientSecret.isEmpty {
            parameters["client_secret"] = clientSecret
        }
        let refreshed = try await tokenRequest(parameters, previousRefreshToken: tokens.refreshToken)
        self.tokens = refreshed
        return refreshed.accessToken
    }

    private func tokenRequest(_ parameters: [String: String], previousRefreshToken: String?) async throws -> OAuthTokens {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = parameters.map { "\($0.key)=\($0.value.formEncoded)" }.joined(separator: "&").data(using: .utf8)
        let (data, http) = try await perform(request)
        guard (200..<300).contains(http.statusCode) else {
            let oauthError = try? JSONDecoder().decode(OAuthTokenErrorResponse.self, from: data)
            let detail = [oauthError?.error, oauthError?.errorDescription]
                .compactMap { $0 }
                .joined(separator: ": ")
            let suffix = detail.isEmpty ? "" : " — \(detail)"
            let hint = oauthError?.error == "invalid_grant"
                ? " Start a fresh sign-in; Google rejected the authorization code, redirect URI, or PKCE verifier."
                : " Check the OAuth client ID and consent screen configuration."
            throw GoogleCalendarError.authorization("Google token exchange failed (HTTP \(http.statusCode)\(suffix)).\(hint)")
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
        let (data, http) = try await perform(request)
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            throw GoogleCalendarError.api(message ?? "Google Calendar returned HTTP \(http.statusCode). Try refreshing or reconnecting.")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let exchangeID = NetworkExchangeLog.recordRequest(request)
        do {
            let (data, response) = try await session.data(for: request)
            NetworkExchangeLog.recordResponse(id: exchangeID, response: response, data: data)
            guard let http = response as? HTTPURLResponse else { throw GoogleCalendarError.invalidResponse }
            return (data, http)
        } catch {
            NetworkExchangeLog.recordFailure(id: exchangeID, error: error)
            throw error
        }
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

private struct OAuthTokenErrorResponse: Decodable {
    let error: String?
    let errorDescription: String?
    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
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
        guard endDate.timeIntervalSince(startDate) <= 3 * 60 * 60 else { return nil }
        let urls = (conferenceData?.entryPoints ?? []).compactMap { URL(string: $0.uri) }
            + Self.urls(in: description ?? "")
            + Self.urls(in: location ?? "")
        let eventTitle = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let eventLocation = location?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let selfAttendee = attendees?.first(where: { $0.isSelf == true }) else { return nil }
        let selfResponse = selfAttendee.responseStatus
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
