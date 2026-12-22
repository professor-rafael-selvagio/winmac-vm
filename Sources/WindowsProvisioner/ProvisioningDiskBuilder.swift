import Foundation

public enum ProvisioningError: Error, LocalizedError, Sendable {
    case hdiutilNotFound(String)
    case imageCreationFailed(exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .hdiutilNotFound(let path):
            return "Ferramenta hdiutil não encontrada em \(path)."
        case .imageCreationFailed(let exitCode, let stderr):
            return "Falha ao gerar imagem ISO de provisionamento (código \(exitCode)): \(stderr)"
        }
    }
}

public struct ProvisioningDiskBuilder: Sendable {
    public let hdiutilPath: String

    public init(hdiutilPath: String = "/usr/bin/hdiutil") {
        self.hdiutilPath = hdiutilPath
    }

    public func buildProvisioningImage(at outputURL: URL, options: UnattendOptions) throws {
        let fileManager = FileManager.default

        guard fileManager.isExecutableFile(atPath: hdiutilPath) else {
            throw ProvisioningError.hdiutilNotFound(hdiutilPath)
        }

        let stagingDir = fileManager.temporaryDirectory
            .appendingPathComponent("wfm-provision-\(UUID().uuidString)", isDirectory: true)

        try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer {
            try? fileManager.removeItem(at: stagingDir)
        }

        let xmlContent = UnattendGenerator.generateXML(options: options)
        let psScriptContent = UnattendGenerator.generatePostInstallScript(
            mountSharedFolder: options.mountSharedFolder,
            webDAVPort: options.webDAVPort
        )
        let readmeContent = Self.generateReadme(options: options)

        try xmlContent.write(
            to: stagingDir.appendingPathComponent("autounattend.xml"),
            atomically: true,
            encoding: .utf8
        )
        try psScriptContent.write(
            to: stagingDir.appendingPathComponent("setup-windows.ps1"),
            atomically: true,
            encoding: .utf8
        )
        try readmeContent.write(
            to: stagingDir.appendingPathComponent("LEIA-ME.txt"),
            atomically: true,
            encoding: .utf8
        )

        let parentDir = outputURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parentDir.path) {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: hdiutilPath)
        process.arguments = [
            "makehybrid",
            "-o", outputURL.path,
            stagingDir.path,
            "-iso",
            "-joliet",
            "-default-volume-name", "WFM_PROVISION",
            "-ov",
        ]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw ProvisioningError.imageCreationFailed(
                exitCode: process.terminationStatus,
                stderr: errText
            )
        }
    }

    private static func generateReadme(options: UnattendOptions) -> String {
        """
        WindowsForMac — Disco de Provisionamento (Windows 11 ARM64)
        ===========================================================

        Computador: \(options.computerName)
        Usuario local: \(options.username)
        Idioma: \(options.locale)

        O que este disco faz automaticamente:
        1. Configura a instalacao do Windows 11 ARM64 sem exigir conta Microsoft (BypassNRO).
        2. Aplica configuracoes de compatibilidade de hardware (LabConfig) como seguranca adicional.
        3. No primeiro login, executa setup-windows.ps1 para:
           - Instalar automaticamente drivers VirtIO ARM64 (NetKVM e viogpudo) via pnputil.
           - Mapear a pasta compartilhada do Mac via WebDAV (http://10.0.2.2:\(options.webDAVPort)) ou fallback SMB (\\\\10.0.2.4\\qemu) como unidade Z:.
           - Criar um atalho "Arquivos do Mac (Z)" na Area de Trabalho.

        Log de provisionamento:
        C:\\WindowsForMac-Setup.log

        Se precisar executar o script manualmente, abra o PowerShell como Administrador e rode:
        powershell -ExecutionPolicy Bypass -File D:\\setup-windows.ps1
        """
    }
}
