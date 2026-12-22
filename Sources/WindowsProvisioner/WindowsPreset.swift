import Foundation
import VMCore

public struct WindowsRecommendation: Sendable, Equatable {
    public let cpuCores: Int
    public let memoryGB: Int
    public let diskSizeGB: Int
    public let warnings: [String]

    public init(cpuCores: Int, memoryGB: Int, diskSizeGB: Int, warnings: [String]) {
        self.cpuCores = cpuCores
        self.memoryGB = memoryGB
        self.diskSizeGB = diskSizeGB
        self.warnings = warnings
    }
}

public struct WindowsPreset: Sendable {
    public static let defaultDiskSizeGB: Int = 64

    public init() {}

    public static func recommend(for env: EnvironmentStatus) -> WindowsRecommendation {
        let cpuCores = max(2, min(6, env.hostCPUCores / 2))
        var warnings: [String] = []

        if !env.isAppleSilicon {
            warnings.append(
                "Este Mac não usa Apple Silicon (ARM64). O desempenho de virtualização do Windows 11 ARM64 pode ser limitado."
            )
        }

        let memoryGB: Int
        if env.hostMemoryGB <= 8 {
            memoryGB = 4
            warnings.append(
                "Seu Mac possui \(env.hostMemoryGB) GB de RAM. A VM será configurada com 4 GB de RAM — suficiente para Windows 11 em uso geral e produtividade. Recomenda-se fechar aplicativos pesados no macOS durante o uso."
            )
        } else if env.hostMemoryGB < 24 {
            memoryGB = 8
        } else {
            memoryGB = 12
        }

        return WindowsRecommendation(
            cpuCores: cpuCores,
            memoryGB: memoryGB,
            diskSizeGB: defaultDiskSizeGB,
            warnings: warnings
        )
    }

    public static func makeConfig(
        name: String = "Windows 11 ARM64",
        env: EnvironmentStatus,
        windowsISOPath: String? = nil,
        virtioISOPath: String? = nil,
        sharedFolderPath: String? = nil
    ) -> VMConfig {
        let recommendation = recommend(for: env)

        var sharedFolders: [SharedFolder] = []
        if let path = sharedFolderPath, !path.isEmpty {
            let folderName = URL(fileURLWithPath: path).lastPathComponent
            sharedFolders.append(
                SharedFolder(
                    name: folderName.isEmpty ? "MacFiles" : folderName,
                    hostPath: path,
                    readOnly: false
                )
            )
        }

        return VMConfig(
            name: name,
            cpuCores: recommendation.cpuCores,
            memoryGB: recommendation.memoryGB,
            diskSizeGB: recommendation.diskSizeGB,
            windowsISOPath: windowsISOPath,
            virtioISOPath: virtioISOPath,
            provisioningImagePath: nil,
            sharedFolders: sharedFolders,
            displayMode: .cocoa,
            enableAudio: true,
            enableTPM: false,
            enableAutoProvisioning: true,
            enableRetinaScaling: true
        )
    }
}
