import Foundation

public enum VMDisplayMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case cocoa = "cocoa"
    case spice = "spice"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cocoa: return "Janela Nativa macOS (Cocoa)"
        case .spice: return "SPICE (Clipboard & Display Avançado)"
        }
    }
}

public struct SharedFolder: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var hostPath: String
    public var readOnly: Bool

    public init(id: UUID = UUID(), name: String, hostPath: String, readOnly: Bool = false) {
        self.id = id
        self.name = name
        self.hostPath = hostPath
        self.readOnly = readOnly
    }
}

public struct VMConfig: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var cpuCores: Int
    public var memoryGB: Int
    public var diskSizeGB: Int
    public var windowsISOPath: String?
    public var virtioISOPath: String?
    public var provisioningImagePath: String?
    public var sharedFolders: [SharedFolder]
    public var displayMode: VMDisplayMode
    public var enableAudio: Bool
    public var enableTPM: Bool
    public var enableAutoProvisioning: Bool
    public var enableRetinaScaling: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        cpuCores: Int = 4,
        memoryGB: Int = 4,
        diskSizeGB: Int = 64,
        windowsISOPath: String? = nil,
        virtioISOPath: String? = nil,
        provisioningImagePath: String? = nil,
        sharedFolders: [SharedFolder] = [],
        displayMode: VMDisplayMode = .cocoa,
        enableAudio: Bool = true,
        enableTPM: Bool = false,
        enableAutoProvisioning: Bool = true,
        enableRetinaScaling: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.cpuCores = cpuCores
        self.memoryGB = memoryGB
        self.diskSizeGB = diskSizeGB
        self.windowsISOPath = windowsISOPath
        self.virtioISOPath = virtioISOPath
        self.provisioningImagePath = provisioningImagePath
        self.sharedFolders = sharedFolders
        self.displayMode = displayMode
        self.enableAudio = enableAudio
        self.enableTPM = enableTPM
        self.enableAutoProvisioning = enableAutoProvisioning
        self.enableRetinaScaling = enableRetinaScaling
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case cpuCores
        case memoryGB
        case diskSizeGB
        case windowsISOPath
        case virtioISOPath
        case provisioningImagePath
        case sharedFolders
        case displayMode
        case enableAudio
        case enableTPM
        case enableAutoProvisioning
        case enableRetinaScaling
        case createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.cpuCores = try container.decodeIfPresent(Int.self, forKey: .cpuCores) ?? 4
        self.memoryGB = try container.decodeIfPresent(Int.self, forKey: .memoryGB) ?? 4
        self.diskSizeGB = try container.decodeIfPresent(Int.self, forKey: .diskSizeGB) ?? 64
        self.windowsISOPath = try container.decodeIfPresent(String.self, forKey: .windowsISOPath)
        self.virtioISOPath = try container.decodeIfPresent(String.self, forKey: .virtioISOPath)
        self.provisioningImagePath = try container.decodeIfPresent(String.self, forKey: .provisioningImagePath)
        self.sharedFolders = try container.decodeIfPresent([SharedFolder].self, forKey: .sharedFolders) ?? []
        self.displayMode = try container.decodeIfPresent(VMDisplayMode.self, forKey: .displayMode) ?? .cocoa
        self.enableAudio = try container.decodeIfPresent(Bool.self, forKey: .enableAudio) ?? true
        self.enableTPM = try container.decodeIfPresent(Bool.self, forKey: .enableTPM) ?? false
        self.enableAutoProvisioning = try container.decodeIfPresent(Bool.self, forKey: .enableAutoProvisioning) ?? true
        self.enableRetinaScaling = try container.decodeIfPresent(Bool.self, forKey: .enableRetinaScaling) ?? true
        self.createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}
