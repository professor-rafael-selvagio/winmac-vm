import Foundation
import VMCore

public enum DiskManagerError: Error, LocalizedError, Sendable, Equatable {
    case executableNotFound
    case invalidDiskSize(Int)
    case commandFailed(exitCode: Int32, stderr: String)
    case ioError(String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound:
            return "Executável qemu-img não encontrado no sistema."
        case .invalidDiskSize(let size):
            return "Tamanho de disco inválido: \(size) GB."
        case .commandFailed(let exitCode, let stderr):
            let details = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if details.isEmpty {
                return "qemu-img falhou com código de saída \(exitCode)."
            }
            return "qemu-img falhou (\(exitCode)): \(details)"
        case .ioError(let message):
            return "Erro de E/S ao manipular arquivos de disco: \(message)"
        }
    }
}

public struct DiskManager: Sendable {
    public static let defaultEFIVarsSizeBytes: UInt64 = 64 * 1024 * 1024

    public let qemuImgPath: String

    public init(qemuImgPath: String) {
        self.qemuImgPath = qemuImgPath
    }

    public init(environment: EnvironmentStatus) throws {
        guard let path = environment.qemuImgPath, !path.isEmpty else {
            throw DiskManagerError.executableNotFound
        }
        self.qemuImgPath = path
    }

    public func createDisk(at url: URL, sizeGB: Int) throws {
        guard sizeGB > 0 else {
            throw DiskManagerError.invalidDiskSize(sizeGB)
        }
        try ensureParentDirectory(for: url)
        _ = try runQemuImg(arguments: ["create", "-f", "qcow2", url.path, "\(sizeGB)G"])
    }

    public func resizeDisk(at url: URL, newSizeGB: Int) throws {
        guard newSizeGB > 0 else {
            throw DiskManagerError.invalidDiskSize(newSizeGB)
        }
        _ = try runQemuImg(arguments: ["resize", url.path, "\(newSizeGB)G"])
    }

    public func createSnapshot(name: String, diskURL: URL) throws {
        _ = try runQemuImg(arguments: ["snapshot", "-c", name, diskURL.path])
    }

    public func applySnapshot(name: String, diskURL: URL) throws {
        _ = try runQemuImg(arguments: ["snapshot", "-a", name, diskURL.path])
    }

    public func deleteSnapshot(name: String, diskURL: URL) throws {
        _ = try runQemuImg(arguments: ["snapshot", "-d", name, diskURL.path])
    }

    public func listSnapshots(diskURL: URL) throws -> [VMSnapshot] {
        let output = try runQemuImg(arguments: ["snapshot", "-l", diskURL.path])
        return Self.parseSnapshotList(output)
    }

    public static func parseDiskInfoJSON(_ output: String) throws -> VMDiskUsage {
        guard let data = output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DiskManagerError.ioError("Saída JSON inválida de qemu-img info.")
        }

        guard let actualNumber = json["actual-size"] as? NSNumber,
              let virtualNumber = json["virtual-size"] as? NSNumber else {
            throw DiskManagerError.ioError("Campos 'actual-size' ou 'virtual-size' ausentes no JSON de qemu-img info.")
        }

        return VMDiskUsage(
            actualBytes: actualNumber.int64Value,
            virtualBytes: virtualNumber.int64Value
        )
    }

    public func diskUsage(at url: URL) throws -> VMDiskUsage {
        let output = try runQemuImg(arguments: ["info", "--output=json", url.path])
        return try Self.parseDiskInfoJSON(output)
    }

    public func compactDisk(at url: URL) throws {
        let fm = FileManager.default
        let tmpURL = url
            .deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).compact-\(UUID().uuidString).tmp")

        do {
            _ = try runQemuImg(arguments: ["convert", "-O", "qcow2", url.path, tmpURL.path])
            _ = try fm.replaceItemAt(url, withItemAt: tmpURL)
        } catch {
            if fm.fileExists(atPath: tmpURL.path) {
                try? fm.removeItem(at: tmpURL)
            }
            if error is DiskManagerError {
                throw error
            }
            throw DiskManagerError.ioError(error.localizedDescription)
        }
    }

    public func prepareEFIVars(at url: URL, templatePath: String? = nil) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            return
        }

        try ensureParentDirectory(for: url)

        if let templatePath, !templatePath.isEmpty, fm.fileExists(atPath: templatePath) {
            do {
                try fm.copyItem(atPath: templatePath, toPath: url.path)
                return
            } catch {
                throw DiskManagerError.ioError(error.localizedDescription)
            }
        }

        guard fm.createFile(atPath: url.path, contents: nil) else {
            throw DiskManagerError.ioError("Não foi possível criar arquivo UEFI NVRAM em \(url.path)")
        }

        do {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.truncate(atOffset: Self.defaultEFIVarsSizeBytes)
        } catch {
            throw DiskManagerError.ioError(error.localizedDescription)
        }
    }

    public static func parseSnapshotList(_ output: String) -> [VMSnapshot] {
        let pattern = #"^\s*\d+\s+(.+?)\s+([0-9]+(?:\.[0-9]+)?(?:\s*(?:B|KiB|MiB|GiB|TiB|K|M|G|T))?)\s+(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2})\s+\S+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return []
        }

        var snapshots: [VMSnapshot] = []
        let lines = output.components(separatedBy: .newlines)

        for line in lines {
            let nsLine = line as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            guard let match = regex.firstMatch(in: line, options: [], range: range),
                  match.numberOfRanges >= 4 else {
                continue
            }

            let name = nsLine.substring(with: match.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let size = nsLine.substring(with: match.range(at: 2))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let date = nsLine.substring(with: match.range(at: 3))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            guard !name.isEmpty else { continue }
            snapshots.append(VMSnapshot(name: name, sizeDescription: size, dateDescription: date))
        }

        return snapshots
    }

    private func ensureParentDirectory(for url: URL) throws {
        let parent = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        } catch {
            throw DiskManagerError.ioError(error.localizedDescription)
        }
    }

    @discardableResult
    private func runQemuImg(arguments: [String]) throws -> String {
        guard FileManager.default.isExecutableFile(atPath: qemuImgPath) else {
            throw DiskManagerError.executableNotFound
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: qemuImgPath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw DiskManagerError.ioError(error.localizedDescription)
        }

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let stdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderr = String(data: stderrData, encoding: .utf8) ?? ""

        if process.terminationStatus != 0 {
            throw DiskManagerError.commandFailed(exitCode: process.terminationStatus, stderr: stderr)
        }

        return stdout
    }
}
