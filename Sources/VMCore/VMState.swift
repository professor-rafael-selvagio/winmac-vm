import Foundation

public enum VMStatus: String, Codable, Sendable, Equatable {
    case stopped
    case starting
    case running
    case paused
    case stopping
    case error

    public var label: String {
        switch self {
        case .stopped: return "Desligada"
        case .starting: return "Iniciando..."
        case .running: return "Em Execução"
        case .paused: return "Pausada"
        case .stopping: return "Desligando..."
        case .error: return "Erro"
        }
    }
}

public struct VMLogEntry: Identifiable, Sendable, Equatable {
    public enum Level: String, Sendable {
        case info = "INFO"
        case warning = "WARN"
        case error = "ERR"
        case qemu = "QEMU"
    }

    public let id: UUID
    public let timestamp: Date
    public let level: Level
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), level: Level, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}

public struct VMSnapshot: Identifiable, Codable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let sizeDescription: String
    public let dateDescription: String

    public init(name: String, sizeDescription: String, dateDescription: String) {
        self.name = name
        self.sizeDescription = sizeDescription
        self.dateDescription = dateDescription
    }
}

public struct VMDiskUsage: Sendable, Equatable {
    public let actualBytes: Int64
    public let virtualBytes: Int64

    public init(actualBytes: Int64, virtualBytes: Int64) {
        self.actualBytes = actualBytes
        self.virtualBytes = virtualBytes
    }

    public var actualGB: Double {
        Double(actualBytes) / 1_073_741_824.0
    }

    public var virtualGB: Double {
        Double(virtualBytes) / 1_073_741_824.0
    }

    public var formattedSummary: String {
        String(format: "%.2f GB usados de %.0f GB", actualGB, virtualGB)
    }
}

public struct VMRuntimeMetrics: Sendable, Equatable {
    public let pid: Int32
    public let cpuPercent: Double
    public let memoryMB: Double

    public init(pid: Int32, cpuPercent: Double, memoryMB: Double) {
        self.pid = pid
        self.cpuPercent = cpuPercent
        self.memoryMB = memoryMB
    }
}

public struct EnvironmentStatus: Sendable, Equatable {
    public let isAppleSilicon: Bool
    public let hostCPUCores: Int
    public let hostMemoryGB: Int
    public let qemuSystemPath: String?
    public let qemuImgPath: String?
    public let swtpmPath: String?
    public let uefiFirmwarePath: String?
    public let hdiutilPath: String?

    public init(
        isAppleSilicon: Bool,
        hostCPUCores: Int,
        hostMemoryGB: Int,
        qemuSystemPath: String?,
        qemuImgPath: String?,
        swtpmPath: String?,
        uefiFirmwarePath: String?,
        hdiutilPath: String?
    ) {
        self.isAppleSilicon = isAppleSilicon
        self.hostCPUCores = hostCPUCores
        self.hostMemoryGB = hostMemoryGB
        self.qemuSystemPath = qemuSystemPath
        self.qemuImgPath = qemuImgPath
        self.swtpmPath = swtpmPath
        self.uefiFirmwarePath = uefiFirmwarePath
        self.hdiutilPath = hdiutilPath
    }

    public var isReadyToRun: Bool {
        isAppleSilicon && qemuSystemPath != nil && qemuImgPath != nil && uefiFirmwarePath != nil
    }

    public var missingDependencies: [String] {
        var missing: [String] = []
        if qemuSystemPath == nil || qemuImgPath == nil { missing.append("qemu") }
        if swtpmPath == nil { missing.append("swtpm") }
        if uefiFirmwarePath == nil && qemuSystemPath != nil { missing.append("edk2-aarch64-code.fd") }
        return missing
    }

    public var recommendedBrewCommand: String {
        "brew install qemu swtpm"
    }
}
