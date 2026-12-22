import Foundation

public final class VMStore: @unchecked Sendable {
    public let baseDirectory: URL

    private let fileManager: FileManager
    private let lock = NSLock()

    public static var defaultBaseDirectory: URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)

        return appSupport.appendingPathComponent("WindowsForMac", isDirectory: true)
    }

    public init(
        baseDirectory: URL = VMStore.defaultBaseDirectory,
        fileManager: FileManager = .default
    ) {
        self.baseDirectory = baseDirectory
        self.fileManager = fileManager
    }

    public var vmsDirectory: URL {
        baseDirectory.appendingPathComponent("vms", isDirectory: true)
    }

    public func vmDirectory(for id: UUID) -> URL {
        vmsDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func configURL(for id: UUID) -> URL {
        vmDirectory(for: id).appendingPathComponent("config.json", isDirectory: false)
    }

    public func diskImageURL(for id: UUID) -> URL {
        vmDirectory(for: id).appendingPathComponent("disk.qcow2", isDirectory: false)
    }

    public func efiVarsURL(for id: UUID) -> URL {
        vmDirectory(for: id).appendingPathComponent("efivars.fd", isDirectory: false)
    }

    public func tpmDirectory(for id: UUID) -> URL {
        vmDirectory(for: id).appendingPathComponent("tpm", isDirectory: true)
    }

    public static var runtimeSocketsDirectory: URL {
        URL(fileURLWithPath: "/tmp/wfm", isDirectory: true)
    }

    public func tpmSocketURL(for id: UUID) -> URL {
        let shortID = String(id.uuidString.prefix(8)).lowercased()
        return Self.runtimeSocketsDirectory.appendingPathComponent("\(shortID)-tpm.sock", isDirectory: false)
    }

    public func qmpSocketURL(for id: UUID) -> URL {
        let shortID = String(id.uuidString.prefix(8)).lowercased()
        return Self.runtimeSocketsDirectory.appendingPathComponent("\(shortID)-qmp.sock", isDirectory: false)
    }

    public func provisioningImageURL(for id: UUID) -> URL {
        vmDirectory(for: id).appendingPathComponent("provision.dmg", isDirectory: false)
    }

    public func loadAll() throws -> [VMConfig] {
        lock.lock()
        defer { lock.unlock() }

        guard fileManager.fileExists(atPath: vmsDirectory.path) else {
            return []
        }

        let entries = try fileManager.contentsOfDirectory(
            at: vmsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        let decoder = makeDecoder()
        var configs: [VMConfig] = []

        for entry in entries {
            let resourceValues = try? entry.resourceValues(forKeys: [.isDirectoryKey])
            guard resourceValues?.isDirectory == true else { continue }

            let configFile = entry.appendingPathComponent("config.json", isDirectory: false)
            guard fileManager.fileExists(atPath: configFile.path) else { continue }

            let data = try Data(contentsOf: configFile)
            let config = try decoder.decode(VMConfig.self, from: data)
            configs.append(config)
        }

        return configs.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public func save(_ config: VMConfig) throws {
        lock.lock()
        defer { lock.unlock() }

        let dir = vmDirectory(for: config.id)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = makeEncoder()
        let data = try encoder.encode(config)
        let targetURL = configURL(for: config.id)
        try data.write(to: targetURL, options: [.atomic])
    }

    public func delete(id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }

        let dir = vmDirectory(for: id)
        guard fileManager.fileExists(atPath: dir.path) else {
            return
        }
        try fileManager.removeItem(at: dir)
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
