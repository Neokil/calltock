import Darwin
import Foundation

/// Stores raw OAuth and Google Calendar exchanges locally for debugging.
enum NetworkExchangeLog {
    private static let queue = DispatchQueue(label: "com.neokil.calltock.network-log")

    private static var directoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/CallTock", isDirectory: true)
    }

    static var fileURL: URL {
        directoryURL.appendingPathComponent("network.log", isDirectory: false)
    }

    static var hasFile: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    @discardableResult
    static func prepareFile() -> URL {
        queue.sync {
            try? ensureFile()
            return fileURL
        }
    }

    static func recordAuthorizationRequest(_ url: URL) {
        append("OAUTH BROWSER AUTHORIZATION REQUEST\nGET \(url.absoluteString)\n")
    }

    static func recordRequest(_ request: URLRequest) -> String {
        let id = UUID().uuidString
        let headers = (request.allHTTPHeaderFields ?? [:])
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: "\n")
        let body = request.httpBody.map(formatRequestBody) ?? (request.httpBodyStream == nil ? "<empty>" : "<stream body not captured>")
        append("""
        REQUEST [\(id)]
        \(request.httpMethod ?? "GET") \(request.url?.absoluteString ?? "<missing URL>")
        Headers:
        \(headers.isEmpty ? "<none>" : headers)
        Body (\(request.httpBody?.count ?? 0) bytes):
        \(body)
        """)
        return id
    }

    static func recordResponse(id: String, response: URLResponse, data: Data) {
        let responseDescription: String
        if let http = response as? HTTPURLResponse {
            let headers = http.allHeaderFields
                .map { (String(describing: $0.key), String(describing: $0.value)) }
                .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
                .map { "\($0.0): \($0.1)" }
                .joined(separator: "\n")
            responseDescription = "HTTP \(http.statusCode)\nURL: \(http.url?.absoluteString ?? "<missing URL>")\nHeaders:\n\(headers.isEmpty ? "<none>" : headers)"
        } else {
            responseDescription = String(describing: response)
        }
        append("""
        RESPONSE [\(id)]
        \(responseDescription)
        Body (\(data.count) bytes):
        \(formatData(data))
        """)
    }

    static func recordLocalCallbackRequest(_ data: Data) {
        append("LOCAL OAUTH CALLBACK REQUEST (\(data.count) bytes)\n\(formatData(data))")
    }

    static func recordFailure(id: String, error: Error) {
        append("TRANSPORT ERROR [\(id)]\n\(String(reflecting: error))")
    }

    static func recordLocalCallbackResponse(_ response: String) {
        append("LOCAL OAUTH CALLBACK RESPONSE\n\(response)")
    }

    static func clear() {
        queue.sync {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private static func append(_ message: String) {
        guard UserDefaults.standard.object(forKey: "debugLoggingEnabled") as? Bool ?? true else { return }
        queue.sync {
            do {
                try ensureFile()
                let line = "\(timestamp())\n\(message)\n\n"
                let handle = try FileHandle(forWritingTo: fileURL)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(line.utf8))
                try handle.close()
                _ = chmod(fileURL.path, mode_t(0o600))
            } catch {
                // Logging must never interrupt calendar access or sign-in.
            }
        }
    }

    private static func ensureFile() throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )
        _ = chmod(directoryURL.path, mode_t(0o700))
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(
                atPath: fileURL.path,
                contents: nil,
                attributes: [.posixPermissions: NSNumber(value: 0o600)]
            )
        }
        _ = chmod(fileURL.path, mode_t(0o600))
    }

    private static func formatData(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? "base64:\(data.base64EncodedString())"
    }

    private static func formatRequestBody(_ data: Data) -> String {
        let body = formatData(data)
        return body.replacingOccurrences(
            of: "(?i)(client_secret=)[^&\\r\\n]*",
            with: "$1[REDACTED]",
            options: .regularExpression
        )
    }

    private static func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: .now)
    }
}
