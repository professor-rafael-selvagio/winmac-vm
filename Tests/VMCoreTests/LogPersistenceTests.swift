import Foundation
import Testing
@testable import VMCore

@Suite("LogPersistence Tests")
struct LogPersistenceTests {
    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("LogPersistenceTests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test("append creates log directory and file with formatted entries")
    func appendCreatesFileWithFormattedEntries() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let writer = VMLogFileWriter(baseDirectory: dir)
        let vmID = UUID()

        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 22
        components.hour = 14
        components.minute = 30
        components.second = 45
        let timestamp = try #require(Calendar.current.date(from: components))

        let infoEntry = VMLogEntry(timestamp: timestamp, level: .info, message: "VM started")
        let warnEntry = VMLogEntry(timestamp: timestamp, level: .warning, message: "WebDAV fallback")
        let errEntry = VMLogEntry(timestamp: timestamp, level: .error, message: "Unexpected exit")

        writer.append(infoEntry, for: vmID)
        writer.append(warnEntry, for: vmID)
        writer.append(errEntry, for: vmID)

        let logURL = writer.logFileURL(for: vmID)
        #expect(logURL.lastPathComponent == "\(vmID.uuidString).log")
        #expect(FileManager.default.fileExists(atPath: logURL.path))

        let content = try String(contentsOf: logURL, encoding: .utf8)
        let expected = """
        [2026-12-22 14:30:45] [INFO] VM started
        [2026-12-22 14:30:45] [WARN] WebDAV fallback
        [2026-12-22 14:30:45] [ERR] Unexpected exit

        """
        #expect(content == expected)
    }

    @Test("append rotates .log to .log.1 when exceeding maxFileSizeBytes and overwrites previous .log.1")
    func appendRotatesLogFileWhenExceedingMaxSize() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Each formatted line like "[2026-12-22 14:30:45] [INFO] entry-1-padding\n" is ~45 bytes.
        let writer = VMLogFileWriter(baseDirectory: dir, maxFileSizeBytes: 100)
        let vmID = UUID()
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

        let logURL = writer.logFileURL(for: vmID)
        let rotatedURL = dir.appendingPathComponent("\(vmID.uuidString).log.1", isDirectory: false)

        // First two entries fit within 100 bytes (~90 bytes total)
        writer.append(VMLogEntry(timestamp: fixedDate, level: .info, message: "first-entry-0001"), for: vmID)
        writer.append(VMLogEntry(timestamp: fixedDate, level: .info, message: "second-entry-002"), for: vmID)

        #expect(FileManager.default.fileExists(atPath: logURL.path))
        #expect(!FileManager.default.fileExists(atPath: rotatedURL.path))

        // Third entry pushes size over 100 bytes -> rotates .log to .log.1 and writes third entry to new .log
        writer.append(VMLogEntry(timestamp: fixedDate, level: .qemu, message: "third-entry-0003"), for: vmID)

        #expect(FileManager.default.fileExists(atPath: logURL.path))
        #expect(FileManager.default.fileExists(atPath: rotatedURL.path))

        let firstRotatedContent = try String(contentsOf: rotatedURL, encoding: .utf8)
        let currentAfterFirstRotation = try String(contentsOf: logURL, encoding: .utf8)

        #expect(firstRotatedContent.contains("first-entry-0001"))
        #expect(firstRotatedContent.contains("second-entry-002"))
        #expect(!firstRotatedContent.contains("third-entry-0003"))

        #expect(currentAfterFirstRotation.contains("[QEMU] third-entry-0003"))
        #expect(!currentAfterFirstRotation.contains("first-entry-0001"))

        // Trigger a second rotation to verify .log.1 is overwritten cleanly
        writer.append(VMLogEntry(timestamp: fixedDate, level: .info, message: "fourth-entry-004"), for: vmID)
        writer.append(VMLogEntry(timestamp: fixedDate, level: .info, message: "fifth-entry-0005"), for: vmID)

        let secondRotatedContent = try String(contentsOf: rotatedURL, encoding: .utf8)
        let currentAfterSecondRotation = try String(contentsOf: logURL, encoding: .utf8)

        #expect(secondRotatedContent.contains("third-entry-0003"))
        #expect(secondRotatedContent.contains("fourth-entry-004"))
        #expect(!secondRotatedContent.contains("first-entry-0001"))

        #expect(currentAfterSecondRotation.contains("fifth-entry-0005"))
        #expect(!currentAfterSecondRotation.contains("third-entry-0003"))
    }
}
