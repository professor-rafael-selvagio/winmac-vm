import Foundation
import VMCore

public enum QEMURunnerError: Error, LocalizedError, Sendable {
    case alreadyRunning
    case notRunning
    case qemuNotFound
    case startFailed(String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "A máquina virtual já está em execução."
        case .notRunning:
            return "A máquina virtual não está em execução."
        case .qemuNotFound:
            return "Executável qemu-system-aarch64 não encontrado."
        case .startFailed(let message):
            return "Falha ao iniciar o QEMU: \(message)"
        }
    }
}

public final class QEMURunner: @unchecked Sendable {
    public var onStatusChange: (@Sendable (VMStatus) -> Void)?
    public var onLog: (@Sendable (VMLogEntry) -> Void)?
    public var allowHVFTPM: Bool = false

    private let lock = NSLock()
    private var process: Process?
    private var tpmManager = TPMManager()
    private var qmpClient: QMPClient?
    private var activeQMPSocketURL: URL?
    private var status: VMStatus = .stopped
    private var isStoppingIntentionally = false

    public init() {}

    deinit {
        forceStop()
    }

    public var currentStatus: VMStatus {
        lock.lock()
        defer { lock.unlock() }
        return status
    }

    public func start(config: VMConfig, paths: QEMURunPaths, env: EnvironmentStatus) throws {
        lock.lock()
        if let proc = process, proc.isRunning {
            lock.unlock()
            throw QEMURunnerError.alreadyRunning
        }
        isStoppingIntentionally = false
        lock.unlock()

        guard let qemuPath = env.qemuSystemPath,
              FileManager.default.isExecutableFile(atPath: qemuPath) else {
            updateStatus(.error)
            throw QEMURunnerError.qemuNotFound
        }

        updateStatus(.starting)
        emitLog(level: .info, message: "Preparando inicialização da VM '\(config.name)'...")

        // Apple Silicon HVF enforces 16 KB MMIO alignment, which QEMU's tpm-tis-device (20 KB) violates with HV_BAD_ARGUMENT.
        // Windows 11 installation still works cleanly via autounattend.xml BypassTPMCheck.
        if config.enableTPM {
            if allowHVFTPM, let swtpmPath = env.swtpmPath {
                let stateDir = paths.diskURL
                    .deletingLastPathComponent()
                    .appendingPathComponent("tpm", isDirectory: true)
                do {
                    try tpmManager.start(
                        swtpmPath: swtpmPath,
                        stateDir: stateDir,
                        socketURL: paths.tpmSocketURL
                    )
                    emitLog(level: .info, message: "Emulador TPM 2.0 iniciado em \(paths.tpmSocketURL.path)")
                } catch {
                    updateStatus(.error)
                    emitLog(level: .error, message: error.localizedDescription)
                    throw error
                }
            } else {
                emitLog(
                    level: .info,
                    message: "TPM virtual (tpm-tis-device) ignorado no HVF Apple Silicon (incompatibilidade de alinhamento 16 KB do QEMU); usando BypassTPMCheck do provisionamento."
                )
            }
        }

        // Ensure QMP socket directory exists and remove stale QMP socket
        try? FileManager.default.createDirectory(
            at: paths.qmpSocketURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: paths.qmpSocketURL.path) {
            try? FileManager.default.removeItem(at: paths.qmpSocketURL)
        }

        let smbPath = QEMUArgumentBuilder.detectSMBServerPath()
        if !config.sharedFolders.isEmpty && smbPath == nil {
            emitLog(
                level: .info,
                message: "Samba (smbd) não instalado — iniciando sem SMB embutido. Para ativar \\\\10.0.2.4\\qemu, execute: brew install samba"
            )
        }

        let arguments = QEMUArgumentBuilder.buildArguments(
            config: config,
            paths: paths,
            smbServerPath: smbPath,
            allowHVFTPM: allowHVFTPM
        )
        emitLog(level: .info, message: "Executando: \(qemuPath) \(arguments.joined(separator: " "))")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: qemuPath)
        proc.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            self?.emitOutputLines(text, level: .qemu)
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            self?.emitOutputLines(text, level: .qemu)
        }

        proc.terminationHandler = { [weak self] terminatedProcess in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            self?.handleTermination(exitCode: terminatedProcess.terminationStatus)
        }

        do {
            try proc.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            tpmManager.stop()
            updateStatus(.error)
            emitLog(level: .error, message: "Falha ao lançar QEMU: \(error.localizedDescription)")
            throw QEMURunnerError.startFailed(error.localizedDescription)
        }

        lock.lock()
        self.process = proc
        self.qmpClient = QMPClient(socketURL: paths.qmpSocketURL)
        self.activeQMPSocketURL = paths.qmpSocketURL
        lock.unlock()

        updateStatus(.running)
        emitLog(level: .info, message: "VM '\(config.name)' em execução (PID \(proc.processIdentifier)).")
    }

    public func pause() throws {
        let client = try activeQMPClient()
        try client.pause()
        updateStatus(.paused)
        emitLog(level: .info, message: "VM pausada via QMP.")
    }

    public func resume() throws {
        let client = try activeQMPClient()
        try client.resume()
        updateStatus(.running)
        emitLog(level: .info, message: "VM retomada via QMP.")
    }

    public func gracefulShutdown() throws {
        let client = try activeQMPClient()
        lock.lock()
        isStoppingIntentionally = true
        lock.unlock()
        updateStatus(.stopping)
        emitLog(level: .info, message: "Enviando sinal ACPI de desligamento (system_powerdown)...")
        try client.systemPowerdown()
    }

    public func forceStop() {
        lock.lock()
        isStoppingIntentionally = true
        let proc = process
        let client = qmpClient
        lock.unlock()

        if let proc, proc.isRunning {
            updateStatus(.stopping)
            emitLog(level: .warning, message: "Encerrando VM forçadamente...")
            if let client {
                try? client.quit()
            }
            if proc.isRunning {
                proc.terminate()
            }
        } else {
            client?.disconnect()
            tpmManager.stop()
            updateStatus(.stopped)
        }
    }

    // MARK: - Private Helpers

    private func activeQMPClient() throws -> QMPClient {
        lock.lock()
        defer { lock.unlock() }
        guard let proc = process, proc.isRunning, let client = qmpClient else {
            throw QEMURunnerError.notRunning
        }
        return client
    }

    private func handleTermination(exitCode: Int32) {
        lock.lock()
        let wasIntentional = isStoppingIntentionally
        let client = qmpClient
        let socketURL = activeQMPSocketURL
        process = nil
        qmpClient = nil
        activeQMPSocketURL = nil
        isStoppingIntentionally = false
        lock.unlock()

        client?.disconnect()
        tpmManager.stop()

        if let socketURL, FileManager.default.fileExists(atPath: socketURL.path) {
            try? FileManager.default.removeItem(at: socketURL)
        }

        if exitCode == 0 || wasIntentional {
            emitLog(level: .info, message: "VM encerrada (código \(exitCode)).")
            updateStatus(.stopped)
        } else {
            emitLog(level: .error, message: "QEMU encerrou inesperadamente com código \(exitCode).")
            updateStatus(.error)
        }
    }

    private func updateStatus(_ newStatus: VMStatus) {
        lock.lock()
        status = newStatus
        let callback = onStatusChange
        lock.unlock()
        callback?(newStatus)
    }

    private func emitOutputLines(_ text: String, level: VMLogEntry.Level) {
        let lines = text.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                emitLog(level: level, message: trimmed)
            }
        }
    }

    private func emitLog(level: VMLogEntry.Level, message: String) {
        lock.lock()
        let callback = onLog
        lock.unlock()
        callback?(VMLogEntry(level: level, message: message))
    }
}
