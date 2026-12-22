import Foundation

public enum VMGuestOS: String, Codable, CaseIterable, Sendable, Identifiable {
    case windows11 = "windows11"
    case ubuntu = "ubuntu"
    case debian = "debian"
    case fedora = "fedora"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .windows11: return "Windows 11 ARM64"
        case .ubuntu: return "Ubuntu Linux ARM64"
        case .debian: return "Debian Linux ARM64"
        case .fedora: return "Fedora Linux ARM64"
        }
    }

    public var isWindows: Bool {
        self == .windows11
    }

    public var defaultDiskSizeGB: Int {
        switch self {
        case .windows11: return 64
        case .ubuntu, .debian, .fedora: return 32
        }
    }
}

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

public enum VMDisplayResolution: String, Codable, CaseIterable, Sendable, Identifiable {
    case hd1280x800 = "1280x800"
    case wxga1440x900 = "1440x900"
    case wsxga1680x1050 = "1680x1050"
    case fhd1920x1080 = "1920x1080"
    case wuxga1920x1200 = "1920x1200"

    public var id: String { rawValue }

    public var width: Int {
        switch self {
        case .hd1280x800: return 1280
        case .wxga1440x900: return 1440
        case .wsxga1680x1050: return 1680
        case .fhd1920x1080: return 1920
        case .wuxga1920x1200: return 1920
        }
    }

    public var height: Int {
        switch self {
        case .hd1280x800: return 800
        case .wxga1440x900: return 900
        case .wsxga1680x1050: return 1050
        case .fhd1920x1080: return 1080
        case .wuxga1920x1200: return 1200
        }
    }

    public var displayName: String {
        switch self {
        case .hd1280x800: return "1280 × 800 — Compacto (MacBook 13\")"
        case .wxga1440x900: return "1440 × 900 — Recomendado"
        case .wsxga1680x1050: return "1680 × 1050 — Amplo"
        case .fhd1920x1080: return "1920 × 1080 — Full HD (16:9)"
        case .wuxga1920x1200: return "1920 × 1200 — Full HD+ (16:10)"
        }
    }
}

public enum VMGPUDevice: String, Codable, CaseIterable, Sendable, Identifiable {
    case ramfb = "ramfb"
    case ramfbAndVirtioGPU = "ramfb_virtio_gpu"
    case virtioGPU = "virtio_gpu"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ramfb:
            return "ramfb (Máxima compatibilidade — até 1024×768)"
        case .ramfbAndVirtioGPU:
            return "ramfb + VirtIO GPU (Transição — instalar driver sem tela preta)"
        case .virtioGPU:
            return "VirtIO GPU 256 MB (Alta resolução — 1440×900 / 1920×1080)"
        }
    }

    public var shortName: String {
        switch self {
        case .ramfb: return "ramfb (Nativo)"
        case .ramfbAndVirtioGPU: return "ramfb + VirtIO GPU"
        case .virtioGPU: return "VirtIO GPU (256 MB)"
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
    public var guestOS: VMGuestOS
    public var cpuCores: Int
    public var memoryGB: Int
    public var diskSizeGB: Int
    public var windowsISOPath: String?
    public var virtioISOPath: String?
    public var provisioningImagePath: String?
    public var sharedFolders: [SharedFolder]
    public var displayMode: VMDisplayMode
    public var displayResolution: VMDisplayResolution
    public var gpuDevice: VMGPUDevice
    public var enableAudio: Bool
    public var enableTPM: Bool
    public var enableAutoProvisioning: Bool
    public var enableRetinaScaling: Bool
    public var bootFromISOFirst: Bool
    public var enableWebDAVSharing: Bool
    public var webDAVPort: Int
    public var enableRDPForwarding: Bool
    public var rdpPort: Int
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        guestOS: VMGuestOS = .windows11,
        cpuCores: Int = 4,
        memoryGB: Int = 4,
        diskSizeGB: Int = 64,
        windowsISOPath: String? = nil,
        virtioISOPath: String? = nil,
        provisioningImagePath: String? = nil,
        sharedFolders: [SharedFolder] = [],
        displayMode: VMDisplayMode = .cocoa,
        displayResolution: VMDisplayResolution = .wxga1440x900,
        gpuDevice: VMGPUDevice = .ramfb,
        enableAudio: Bool = true,
        enableTPM: Bool = false,
        enableAutoProvisioning: Bool = true,
        enableRetinaScaling: Bool = true,
        bootFromISOFirst: Bool = false,
        enableWebDAVSharing: Bool = true,
        webDAVPort: Int = 9843,
        enableRDPForwarding: Bool = true,
        rdpPort: Int = 3389,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.guestOS = guestOS
        self.cpuCores = cpuCores
        self.memoryGB = memoryGB
        self.diskSizeGB = diskSizeGB
        self.windowsISOPath = windowsISOPath
        self.virtioISOPath = virtioISOPath
        self.provisioningImagePath = provisioningImagePath
        self.sharedFolders = sharedFolders
        self.displayMode = displayMode
        self.displayResolution = displayResolution
        self.gpuDevice = gpuDevice
        self.enableAudio = enableAudio
        self.enableTPM = enableTPM
        self.enableAutoProvisioning = enableAutoProvisioning
        self.enableRetinaScaling = enableRetinaScaling
        self.bootFromISOFirst = bootFromISOFirst
        self.enableWebDAVSharing = enableWebDAVSharing
        self.webDAVPort = webDAVPort
        self.enableRDPForwarding = enableRDPForwarding
        self.rdpPort = rdpPort
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case guestOS
        case cpuCores
        case memoryGB
        case diskSizeGB
        case windowsISOPath
        case virtioISOPath
        case provisioningImagePath
        case sharedFolders
        case displayMode
        case displayResolution
        case gpuDevice
        case enableAudio
        case enableTPM
        case enableAutoProvisioning
        case enableRetinaScaling
        case bootFromISOFirst
        case enableWebDAVSharing
        case webDAVPort
        case enableRDPForwarding
        case rdpPort
        case createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.guestOS = try container.decodeIfPresent(VMGuestOS.self, forKey: .guestOS) ?? .windows11
        self.cpuCores = try container.decodeIfPresent(Int.self, forKey: .cpuCores) ?? 4
        self.memoryGB = try container.decodeIfPresent(Int.self, forKey: .memoryGB) ?? 4
        self.diskSizeGB = try container.decodeIfPresent(Int.self, forKey: .diskSizeGB) ?? 64
        self.windowsISOPath = try container.decodeIfPresent(String.self, forKey: .windowsISOPath)
        self.virtioISOPath = try container.decodeIfPresent(String.self, forKey: .virtioISOPath)
        self.provisioningImagePath = try container.decodeIfPresent(String.self, forKey: .provisioningImagePath)
        self.sharedFolders = try container.decodeIfPresent([SharedFolder].self, forKey: .sharedFolders) ?? []
        self.displayMode = try container.decodeIfPresent(VMDisplayMode.self, forKey: .displayMode) ?? .cocoa
        self.displayResolution = try container.decodeIfPresent(VMDisplayResolution.self, forKey: .displayResolution) ?? .wxga1440x900
        self.gpuDevice = try container.decodeIfPresent(VMGPUDevice.self, forKey: .gpuDevice) ?? .ramfb
        self.enableAudio = try container.decodeIfPresent(Bool.self, forKey: .enableAudio) ?? true
        self.enableTPM = try container.decodeIfPresent(Bool.self, forKey: .enableTPM) ?? false
        self.enableAutoProvisioning = try container.decodeIfPresent(Bool.self, forKey: .enableAutoProvisioning) ?? true
        self.enableRetinaScaling = try container.decodeIfPresent(Bool.self, forKey: .enableRetinaScaling) ?? true
        self.bootFromISOFirst = try container.decodeIfPresent(Bool.self, forKey: .bootFromISOFirst) ?? false
        self.enableWebDAVSharing = try container.decodeIfPresent(Bool.self, forKey: .enableWebDAVSharing) ?? true
        self.webDAVPort = try container.decodeIfPresent(Int.self, forKey: .webDAVPort) ?? 9843
        self.enableRDPForwarding = try container.decodeIfPresent(Bool.self, forKey: .enableRDPForwarding) ?? true
        self.rdpPort = try container.decodeIfPresent(Int.self, forKey: .rdpPort) ?? 3389
        self.createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}
