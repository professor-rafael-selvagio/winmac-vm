import Foundation

public enum TPMManagerError: Error, LocalizedError, Sendable {
    case executableNotFound(String)
    case failedToStart(String)
    case socketTimeout(URL)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Executável swtpm não encontrado em: \(path)"
        case .failedToStart(let reason):
            return "Falha ao iniciar o emulador TPM 2.0 (swtpm): \(reason)"
        case .socketTimeout(let url):
            return "Tempo esgotado aguardando o socket TPM em: \(url.path)"
        }
    }
}

public final class TPMManager: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var activeSocketURL: URL?

    public init() {}

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return process?.isRunning ?? false
    }

    public func start(swtpmPath: String, stateDir: URL, socketURL: URL) throws {
        stop()

        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: swtpmPath) else {
            throw TPMManagerError.executableNotFound(swtpmPath)
        }

        do {
            try fm.createDirectory(at: stateDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: socketURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            throw TPMManagerError.failedToStart(error.localizedDescription)
        }

        if fm.fileExists(atPath: socketURL.path) {
            try? fm.removeItem(at: socketURL)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: swtpmPath)
        proc.arguments = [
            "socket",
            "--tpmstate", "dir=\(stateDir.path)",
            "--ctrl", "type=unixio,path=\(socketURL.path)",
            "--tpm2",
        ]

        let stderrPipe = Pipe()
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = stderrPipe

        do {
            try proc.run()
        } catch {
            throw TPMManagerError.failedToStart(error.localizedDescription)
        }

        lock.lock()
        self.process = proc
        self.activeSocketURL = socketURL
        lock.unlock()

        let deadline = Date().addingTimeInterval(2.0)
        while Date() < deadline {
            if fm.fileExists(atPath: socketURL.path) {
                return
            }
            if !proc.isRunning {
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let errText = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                stop()
                let reason = errText.isEmpty ? "processo encerrou com código \(proc.terminationStatus)" : errText
                throw TPMManagerError.failedToStart(reason)
            }
            Thread.sleep(forTimeInterval: 0.05)
        }

        if fm.fileExists(atPath: socketURL.path) {
            return
        }

        stop()
        throw TPMManagerError.socketTimeout(socketURL)
    }

    public func stop() {
        lock.lock()
        let proc = process
        let socketURL = activeSocketURL
        process = nil
        activeSocketURL = nil
        lock.unlock()

        if let proc, proc.isRunning {
            proc.terminate()
            proc.waitUntilExit()
        }

        if let socketURL, FileManager.default.fileExists(atPath: socketURL.path) {
            try? FileManager.default.removeItem(at: socketURL)
        }
    }
}
