import Foundation

public final class VMLogFileWriter: @unchecked Sendable {
    public let baseDirectory: URL
    public let maxFileSizeBytes: UInt64

    private let fileManager: FileManager
    private let lock = NSLock()
    private let dateFormatter: DateFormatter

    public static var defaultBaseDirectory: URL {
        let libraryDir = FileManager.default.urls(
            for: .libraryDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)

        return libraryDir
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("WinMacVM", isDirectory: true)
    }

    public init(
        baseDirectory: URL = VMLogFileWriter.defaultBaseDirectory,
        maxFileSizeBytes: UInt64 = 2 * 1024 * 1024,
        fileManager: FileManager = .default
    ) {
        self.baseDirectory = baseDirectory
        self.maxFileSizeBytes = maxFileSizeBytes
        self.fileManager = fileManager

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        self.dateFormatter = formatter
    }

    public func logFileURL(for vmID: UUID) -> URL {
        baseDirectory.appendingPathComponent("\(vmID.uuidString).log", isDirectory: false)
    }

    public func rotatedLogFileURL(for vmID: UUID) -> URL {
        baseDirectory.appendingPathComponent("\(vmID.uuidString).log.1", isDirectory: false)
    }

    public func append(_ entry: VMLogEntry, for vmID: UUID) {
        lock.lock()
        defer { lock.unlock() }

        do {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)

            let timestamp = dateFormatter.string(from: entry.timestamp)
            let line = "[\(timestamp)] [\(entry.level.rawValue)] \(entry.message)\n"
            guard let data = line.data(using: .utf8) else { return }

            let logURL = logFileURL(for: vmID)
            let rotatedURL = rotatedLogFileURL(for: vmID)

            if fileManager.fileExists(atPath: logURL.path) {
                let currentSize = fileSize(at: logURL)
                if currentSize > 0 && (currentSize + UInt64(data.count)) > maxFileSizeBytes {
                    if fileManager.fileExists(atPath: rotatedURL.path) {
                        try fileManager.removeItem(at: rotatedURL)
                    }
                    try fileManager.moveItem(at: logURL, to: rotatedURL)
                }
            }

            if fileManager.fileExists(atPath: logURL.path) {
                let handle = try FileHandle(forWritingTo: logURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: logURL, options: [.atomic])
            }
        } catch {
            // Log persistence failures must never crash VM lifecycle operations.
        }
    }

    private func fileSize(at url: URL) -> UInt64 {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return 0
        }
        return size.uint64Value
    }
}
