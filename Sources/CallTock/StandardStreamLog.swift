import Darwin
import Foundation

/// Redirects process stdout and stderr into an owner-only local log file.
enum StandardStreamLog {
    private static let queue = DispatchQueue(label: "com.neokil.calltock.standard-stream-log")
    private static var originalStdout: Int32?
    private static var originalStderr: Int32?
    private static var logDescriptor: Int32?

    private static var directoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/CallTock", isDirectory: true)
    }

    static var fileURL: URL {
        directoryURL.appendingPathComponent("app.log", isDirectory: false)
    }

    static var hasFile: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    static func prepareFile() -> URL {
        queue.sync {
            try? ensureFile()
            return fileURL
        }
    }

    static func setEnabled(_ enabled: Bool) {
        queue.sync {
            if enabled {
                enable()
            } else {
                disable()
            }
        }
    }

    /// Writes a timestamped, privacy-conscious app lifecycle message to app.log.
    static func record(_ message: String) {
        queue.sync {
            guard logDescriptor != nil else { return }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            write("\(formatter.string(from: .now)) [CallTock] \(message)\n")
        }
    }

    static func clear() {
        queue.sync {
            if let logDescriptor {
                _ = ftruncate(logDescriptor, 0)
                _ = lseek(logDescriptor, 0, SEEK_SET)
                write("=== CallTock stdout/stderr log cleared ===\n")
            } else {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
    }

    private static func enable() {
        guard logDescriptor == nil else { return }
        do {
            try ensureFile()
            let descriptor = Darwin.open(fileURL.path, O_WRONLY | O_APPEND | O_CREAT, mode_t(0o600))
            guard descriptor >= 0 else { throw fileError("open") }
            let savedStdout = dup(STDOUT_FILENO)
            let savedStderr = dup(STDERR_FILENO)
            guard savedStdout >= 0, savedStderr >= 0 else {
                if savedStdout >= 0 { _ = close(savedStdout) }
                if savedStderr >= 0 { _ = close(savedStderr) }
                _ = close(descriptor)
                throw fileError("dup")
            }

            _ = fflush(stdout)
            _ = fflush(stderr)
            guard dup2(descriptor, STDOUT_FILENO) >= 0,
                  dup2(descriptor, STDERR_FILENO) >= 0 else {
                _ = dup2(savedStdout, STDOUT_FILENO)
                _ = dup2(savedStderr, STDERR_FILENO)
                _ = close(savedStdout)
                _ = close(savedStderr)
                _ = close(descriptor)
                throw fileError("dup2")
            }

            originalStdout = savedStdout
            originalStderr = savedStderr
            logDescriptor = descriptor
            write("\n=== CallTock stdout/stderr logging started ===\n")
            _ = chmod(fileURL.path, mode_t(0o600))
        } catch {
            fputs("CallTock could not enable stdout/stderr logging: \(error.localizedDescription)\n", stderr)
        }
    }

    private static func disable() {
        guard let logDescriptor else { return }
        _ = fflush(stdout)
        _ = fflush(stderr)
        write("=== CallTock stdout/stderr logging stopped ===\n")
        if let originalStdout {
            _ = dup2(originalStdout, STDOUT_FILENO)
            _ = close(originalStdout)
            self.originalStdout = nil
        }
        if let originalStderr {
            _ = dup2(originalStderr, STDERR_FILENO)
            _ = close(originalStderr)
            self.originalStderr = nil
        }
        _ = close(logDescriptor)
        self.logDescriptor = nil
    }

    private static func ensureFile() throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )
        _ = chmod(directoryURL.path, mode_t(0o700))
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            guard FileManager.default.createFile(
                atPath: fileURL.path,
                contents: nil,
                attributes: [.posixPermissions: NSNumber(value: 0o600)]
            ) else { throw fileError("create") }
        }
        _ = chmod(fileURL.path, mode_t(0o600))
    }

    private static func write(_ value: String) {
        guard let logDescriptor else { return }
        let data = Data(value.utf8)
        data.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else { return }
            _ = Darwin.write(logDescriptor, baseAddress, bytes.count)
        }
    }

    private static func fileError(_ operation: String) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "Could not \(operation) the log file: \(String(cString: strerror(errno)))"])
    }
}
