import Foundation

public struct EnvironmentChecker: Sendable {
    private static let standardBinaryDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
    ]

    private static let standardFirmwarePaths = [
        "/opt/homebrew/share/qemu/edk2-aarch64-code.fd",
        "/usr/local/share/qemu/edk2-aarch64-code.fd",
    ]

    public static func inspect() -> EnvironmentStatus {
        let fileManager = FileManager.default
        let searchDirectories = binarySearchDirectories()

        let qemuSystemPath = findExecutable(
            named: "qemu-system-aarch64",
            in: searchDirectories,
            fileManager: fileManager
        )
        let qemuImgPath = findExecutable(
            named: "qemu-img",
            in: searchDirectories,
            fileManager: fileManager
        )
        let swtpmPath = findExecutable(
            named: "swtpm",
            in: searchDirectories,
            fileManager: fileManager
        )
        let hdiutilPath = findExecutable(
            named: "hdiutil",
            in: searchDirectories,
            fileManager: fileManager
        )
        let uefiFirmwarePath = findUEFIFirmware(
            qemuSystemPath: qemuSystemPath,
            fileManager: fileManager
        )

        #if arch(arm64)
        let isAppleSilicon = true
        #else
        let isAppleSilicon = false
        #endif

        let hostCPUCores = ProcessInfo.processInfo.processorCount
        let hostMemoryGB = Int(ProcessInfo.processInfo.physicalMemory / (1024 * 1024 * 1024))

        return EnvironmentStatus(
            isAppleSilicon: isAppleSilicon,
            hostCPUCores: hostCPUCores,
            hostMemoryGB: hostMemoryGB,
            qemuSystemPath: qemuSystemPath,
            qemuImgPath: qemuImgPath,
            swtpmPath: swtpmPath,
            uefiFirmwarePath: uefiFirmwarePath,
            hdiutilPath: hdiutilPath
        )
    }

    private static func binarySearchDirectories() -> [String] {
        var directories: [String] = []
        var seen: Set<String> = []

        func appendIfNew(_ path: String) {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { return }
            directories.append(trimmed)
        }

        for dir in standardBinaryDirectories {
            appendIfNew(dir)
        }

        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for component in envPath.split(separator: ":") {
                appendIfNew(String(component))
            }
        }

        return directories
    }

    private static func findExecutable(
        named name: String,
        in directories: [String],
        fileManager: FileManager
    ) -> String? {
        for directory in directories {
            let candidate = URL(fileURLWithPath: directory, isDirectory: true)
                .appendingPathComponent(name, isDirectory: false)
                .path
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private static func findUEFIFirmware(
        qemuSystemPath: String?,
        fileManager: FileManager
    ) -> String? {
        for path in standardFirmwarePaths {
            if fileManager.fileExists(atPath: path) {
                return path
            }
        }

        if let qemuSystemPath {
            let binURL = URL(fileURLWithPath: qemuSystemPath).deletingLastPathComponent()
            let prefixURL = binURL.deletingLastPathComponent()
            let fallbackPath = prefixURL
                .appendingPathComponent("share/qemu/edk2-aarch64-code.fd", isDirectory: false)
                .path
            if fileManager.fileExists(atPath: fallbackPath) {
                return fallbackPath
            }
        }

        return nil
    }
}
