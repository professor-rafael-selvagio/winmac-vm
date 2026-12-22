import AppKit
import Foundation
import HypervisorBridge
import SwiftUI
import UniformTypeIdentifiers
import VMCore
import WindowsProvisioner

@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var vms: [VMConfig] = []
    @Published public var selectedVMID: UUID?
    @Published public var statuses: [UUID: VMStatus] = [:]
    @Published public var logs: [UUID: [VMLogEntry]] = [:]
    @Published public var snapshots: [UUID: [VMSnapshot]] = [:]
    @Published public var environment: EnvironmentStatus
    @Published public var runtimeMetrics: [UUID: VMRuntimeMetrics] = [:]
    @Published public var diskUsages: [UUID: VMDiskUsage] = [:]
    @Published public var isCompactingDisk: [UUID: Bool] = [:]
    @Published public var isResizingDisk: [UUID: Bool] = [:]
    @Published public var activeWebDAVPorts: [UUID: UInt16] = [:]
    @Published public var isDownloadingVirtIO: Bool = false
    @Published public var virtIODownloadProgress: Double = 0
    @Published public var virtIODownloadStatusText: String = ""
    @Published public var isInstallingQEMU: Bool = false
    @Published public var brewInstallLogs: String = ""
    @Published public var availableUpdate: AppReleaseInfo?
    @Published public var isCheckingUpdates: Bool = false
    @Published public var updateStatusMessage: String?
    @Published public var showingUpdateSheet: Bool = false
    @Published public var isUpdatingViaBrew: Bool = false
    @Published public var updateBrewLogs: String = ""
    @Published public var showRelaunchPrompt: Bool = false
    @Published public var alertMessage: String?
    @Published public var showingCreateWizard = false
    @Published public var showingSettings = false
    @Published public var showingEnvironmentSheet = false

    public let store: VMStore
    private var runners: [UUID: QEMURunner] = [:]
    private var metricsTimer: Timer?
    private let maxLogEntriesPerVM = 2000

    public init(store: VMStore = VMStore()) {
        self.store = store
        self.environment = EnvironmentChecker.inspect()
        loadVMs()
        Task { @MainActor [weak self] in
            self?.checkForUpdates(silent: true)
        }
    }

    // MARK: - Computed Helpers

    public var currentAppVersion: String {
        UpdateChecker.currentAppVersion()
    }

    public func checkForUpdates(silent: Bool = false) {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        if !silent {
            updateStatusMessage = nil
        }

        let current = currentAppVersion
        Task {
            do {
                let result = try await UpdateChecker().checkForUpdates(currentVersion: current)
                await MainActor.run {
                    self.isCheckingUpdates = false
                    switch result {
                    case .upToDate(let version):
                        self.availableUpdate = nil
                        self.updateStatusMessage = "Você já está na versão mais recente (v\(version))."
                    case .updateAvailable(_, let latest):
                        self.availableUpdate = latest
                        self.updateStatusMessage = "Nova versão \(latest.tagName) disponível!"
                    }
                }
            } catch {
                await MainActor.run {
                    self.isCheckingUpdates = false
                    if !silent {
                        self.updateStatusMessage = "Erro ao verificar atualizações: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    public func updateAppViaHomebrew() {
        guard !isUpdatingViaBrew else { return }
        let brewPath = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let brewPath else {
            updateBrewLogs = "Homebrew não encontrado. Baixe o novo .dmg diretamente pelo botão 'Baixar .dmg'."
            return
        }

        isUpdatingViaBrew = true
        updateBrewLogs = "==> Executando: \(brewPath) update && \(brewPath) install --cask --force professor-rafael-selvagio/winmac-vm/winmac-vm\n"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = [
                "-lc",
                "\(brewPath) update && \(brewPath) install --cask --force professor-rafael-selvagio/winmac-vm/winmac-vm",
            ]
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            process.environment = env

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                Task { @MainActor [weak self] in
                    self?.updateBrewLogs.append(chunk)
                }
            }

            do {
                try process.run()
                process.waitUntilExit()
                pipe.fileHandleForReading.readabilityHandler = nil
                let exitCode = process.terminationStatus
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isUpdatingViaBrew = false
                    if exitCode == 0 {
                        self.updateBrewLogs.append("\n==> Atualização concluída! Pronto para reabrir o WinMac VM.\n")
                        self.availableUpdate = nil
                        self.updateStatusMessage = "Atualização instalada com sucesso!"
                        self.showRelaunchPrompt = true
                    } else {
                        self.updateBrewLogs.append("\n==> Falha na atualização (código \(exitCode)). Tente baixar o .dmg manualmente.\n")
                    }
                }
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                Task { @MainActor [weak self] in
                    self?.isUpdatingViaBrew = false
                    self?.updateBrewLogs.append("\nErro ao executar Homebrew: \(error.localizedDescription)\n")
                }
            }
        }
    }

    public func relaunchApp() {
        stopAllRunningVMs()

        let installedAppPath = "/Applications/WinMac VM.app"
        let targetAppPath = FileManager.default.fileExists(atPath: installedAppPath)
            ? installedAppPath
            : Bundle.main.bundlePath

        let relauncher = Process()
        relauncher.executableURL = URL(fileURLWithPath: "/bin/sh")
        relauncher.arguments = ["-c", "sleep 0.6; open -n \"\(targetAppPath)\""]
        try? relauncher.run()

        NSApplication.shared.terminate(nil)
    }

    public var selectedVM: VMConfig? {
        guard let selectedVMID else { return nil }
        return vms.first { $0.id == selectedVMID }
    }

    public func status(for id: UUID) -> VMStatus {
        statuses[id] ?? .stopped
    }

    public func logs(for id: UUID) -> [VMLogEntry] {
        logs[id] ?? []
    }

    public func snapshots(for id: UUID) -> [VMSnapshot] {
        snapshots[id] ?? []
    }

    public func isActive(_ id: UUID) -> Bool {
        switch status(for: id) {
        case .starting, .running, .paused, .stopping:
            return true
        case .stopped, .error:
            return false
        }
    }

    public func diskExists(for id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: store.diskImageURL(for: id).path)
    }

    // MARK: - Environment & Store

    public func refreshEnvironment() {
        environment = EnvironmentChecker.inspect()
    }

    public func loadVMs() {
        do {
            let loaded = try store.loadAll()
            vms = loaded

            for vm in loaded {
                if statuses[vm.id] == nil {
                    statuses[vm.id] = runners[vm.id]?.currentStatus ?? .stopped
                }
            }

            if let selectedVMID, !loaded.contains(where: { $0.id == selectedVMID }) {
                self.selectedVMID = loaded.first?.id
            } else if selectedVMID == nil {
                selectedVMID = loaded.first?.id
            }

            if let currentID = selectedVMID {
                refreshSnapshots(for: currentID)
                refreshDiskUsage(for: currentID)
            }
        } catch {
            alertMessage = "Não foi possível carregar as máquinas virtuais: \(error.localizedDescription)"
        }
    }

    // MARK: - CRUD

    public func createVM(_ config: VMConfig, generateProvisioningISO: Bool) {
        var updatedConfig = config
        let vmID = updatedConfig.id

        do {
            try store.save(updatedConfig)

            if let qemuImgPath = environment.qemuImgPath {
                let diskManager = DiskManager(qemuImgPath: qemuImgPath)
                let diskURL = store.diskImageURL(for: vmID)
                if !FileManager.default.fileExists(atPath: diskURL.path) {
                    try diskManager.createDisk(at: diskURL, sizeGB: updatedConfig.diskSizeGB)
                    appendLog(
                        VMLogEntry(level: .info, message: "Disco virtual criado (\(updatedConfig.diskSizeGB) GB) em \(diskURL.path)."),
                        for: vmID
                    )
                }

                let efiVarsURL = store.efiVarsURL(for: vmID)
                try diskManager.prepareEFIVars(at: efiVarsURL)
                appendLog(
                    VMLogEntry(level: .info, message: "NVRAM UEFI preparada em \(efiVarsURL.path)."),
                    for: vmID
                )
            } else {
                appendLog(
                    VMLogEntry(level: .warning, message: "qemu-img não encontrado. O disco será criado automaticamente ao iniciar a VM quando o QEMU estiver instalado."),
                    for: vmID
                )
            }

            if generateProvisioningISO {
                let hdiutilPath = environment.hdiutilPath ?? "/usr/bin/hdiutil"
                let builder = ProvisioningDiskBuilder(hdiutilPath: hdiutilPath)
                let isoURL = store.provisioningImageURL(for: vmID)
                    .deletingPathExtension()
                    .appendingPathExtension("iso")

                let computerName = sanitizeComputerName(updatedConfig.name)
                let options = UnattendOptions(
                    computerName: computerName,
                    username: "Usuario",
                    locale: "pt-BR",
                    keyboardLayout: "0416:00000416",
                    runPostInstallScript: updatedConfig.enableAutoProvisioning,
                    mountSharedFolder: !updatedConfig.sharedFolders.isEmpty,
                    webDAVPort: updatedConfig.webDAVPort
                )

                try builder.buildProvisioningImage(at: isoURL, options: options)
                updatedConfig.provisioningImagePath = isoURL.path
                try store.save(updatedConfig)

                appendLog(
                    VMLogEntry(level: .info, message: "Imagem de provisionamento gerada em \(isoURL.path)."),
                    for: vmID
                )
            }

            if let index = vms.firstIndex(where: { $0.id == vmID }) {
                vms[index] = updatedConfig
            } else {
                vms.append(updatedConfig)
            }
            statuses[vmID] = .stopped
            selectedVMID = vmID
            refreshSnapshots(for: vmID)
            refreshDiskUsage(for: vmID)
        } catch {
            alertMessage = "Erro ao criar a VM '\(config.name)': \(error.localizedDescription)"
        }
    }

    public func updateVM(_ config: VMConfig) {
        do {
            try store.save(config)
            if let index = vms.firstIndex(where: { $0.id == config.id }) {
                vms[index] = config
            }
        } catch {
            alertMessage = "Não foi possível salvar as alterações da VM: \(error.localizedDescription)"
        }
    }

    public func deleteVM(_ id: UUID) {
        if isActive(id) {
            forceStopVM(id)
        }
        runners.removeValue(forKey: id)

        do {
            try store.delete(id: id)
            vms.removeAll { $0.id == id }
            statuses.removeValue(forKey: id)
            logs.removeValue(forKey: id)
            snapshots.removeValue(forKey: id)
            runtimeMetrics.removeValue(forKey: id)
            diskUsages.removeValue(forKey: id)
            isCompactingDisk.removeValue(forKey: id)
            isResizingDisk.removeValue(forKey: id)
            activeWebDAVPorts.removeValue(forKey: id)
            updateMetricsTimerState()

            if selectedVMID == id {
                selectedVMID = vms.first?.id
            }
        } catch {
            alertMessage = "Não foi possível excluir a VM: \(error.localizedDescription)"
        }
    }

    // MARK: - VM Lifecycle

    public func startVM(_ config: VMConfig) {
        refreshEnvironment()

        guard environment.isReadyToRun else {
            alertMessage = "O ambiente QEMU/UEFI ainda não está pronto. Instale as dependências necessárias para iniciar a VM."
            showingEnvironmentSheet = true
            return
        }

        guard let efiCodePath = environment.uefiFirmwarePath else {
            alertMessage = "Firmware UEFI (edk2-aarch64-code.fd) não encontrado."
            showingEnvironmentSheet = true
            return
        }

        let vmID = config.id
        let diskURL = store.diskImageURL(for: vmID)
        let efiVarsURL = store.efiVarsURL(for: vmID)

        do {
            let diskManager = try DiskManager(environment: environment)
            if !FileManager.default.fileExists(atPath: diskURL.path) {
                try diskManager.createDisk(at: diskURL, sizeGB: config.diskSizeGB)
                appendLog(
                    VMLogEntry(level: .info, message: "Disco virtual criado (\(config.diskSizeGB) GB)."),
                    for: vmID
                )
            }
            try diskManager.prepareEFIVars(at: efiVarsURL)

            let provisioningURL: URL?
            if let path = config.provisioningImagePath,
               !path.isEmpty,
               FileManager.default.fileExists(atPath: path) {
                provisioningURL = URL(fileURLWithPath: path)
            } else {
                provisioningURL = nil
            }

            let paths = QEMURunPaths(
                diskURL: diskURL,
                efiCodePath: efiCodePath,
                efiVarsURL: efiVarsURL,
                tpmSocketURL: store.tpmSocketURL(for: vmID),
                qmpSocketURL: store.qmpSocketURL(for: vmID),
                provisioningImageURL: provisioningURL
            )

            let runner = runners[vmID] ?? QEMURunner()
            runner.onStatusChange = { [weak self] newStatus in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.statuses[vmID] = newStatus
                    if newStatus == .stopped || newStatus == .error {
                        self.runtimeMetrics.removeValue(forKey: vmID)
                        self.activeWebDAVPorts.removeValue(forKey: vmID)
                    }
                    if newStatus == .stopped {
                        self.refreshSnapshots(for: vmID)
                        self.refreshDiskUsage(for: vmID)
                    }
                    self.updateMetricsTimerState()
                }
            }
            runner.onLog = { [weak self] entry in
                Task { @MainActor [weak self] in
                    self?.appendLog(entry, for: vmID)
                }
            }

            runners[vmID] = runner
            try runner.start(config: config, paths: paths, env: environment)
            if let activePort = runner.activeWebDAVPort {
                activeWebDAVPorts[vmID] = activePort
            } else {
                activeWebDAVPorts.removeValue(forKey: vmID)
            }
            updateMetricsTimerState()
        } catch {
            statuses[vmID] = .error
            appendLog(VMLogEntry(level: .error, message: error.localizedDescription), for: vmID)
            alertMessage = "Erro ao iniciar '\(config.name)': \(error.localizedDescription)"
        }
    }

    public func pauseVM(_ id: UUID) {
        guard let runner = runners[id] else { return }
        do {
            try runner.pause()
        } catch {
            alertMessage = "Não foi possível pausar a VM: \(error.localizedDescription)"
        }
    }

    public func resumeVM(_ id: UUID) {
        guard let runner = runners[id] else { return }
        do {
            try runner.resume()
        } catch {
            alertMessage = "Não foi possível retomar a VM: \(error.localizedDescription)"
        }
    }

    public func gracefulShutdownVM(_ id: UUID) {
        guard let runner = runners[id] else { return }
        do {
            try runner.gracefulShutdown()
        } catch {
            alertMessage = "Não foi possível enviar o sinal de desligamento: \(error.localizedDescription)"
        }
    }

    public func forceStopVM(_ id: UUID) {
        guard let runner = runners[id] else {
            statuses[id] = .stopped
            return
        }
        runner.forceStop()
    }

    public func stopAllRunningVMs() {
        for (id, runner) in runners {
            if isActive(id) {
                runner.forceStop()
            }
        }
        metricsTimer?.invalidate()
        metricsTimer = nil
        runtimeMetrics.removeAll()
        activeWebDAVPorts.removeAll()
    }

    // MARK: - v1.1 Controls (QMP Shortcuts, Disk, Boot, WebDAV, VirtIO, Homebrew)

    public func sendKeyShortcut(_ keys: [String], label: String, to id: UUID) {
        guard let runner = runners[id] else {
            alertMessage = "A VM precisa estar em execução para enviar atalhos de teclado."
            return
        }
        do {
            try runner.sendKeyCombination(keys)
            appendLog(VMLogEntry(level: .info, message: "Atalho de teclado enviado: \(label)"), for: id)
        } catch {
            alertMessage = "Não foi possível enviar o atalho \(label): \(error.localizedDescription)"
        }
    }

    public func pasteMacClipboard(to id: UUID) {
        guard let runner = runners[id] else {
            alertMessage = "A VM precisa estar em execução para colar texto do Mac."
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            alertMessage = "A área de transferência do Mac está vazia."
            return
        }
        appendLog(VMLogEntry(level: .info, message: "Enviando \(text.count) caracteres da área de transferência do Mac para a VM..."), for: id)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try runner.typeText(text)
            } catch {
                Task { @MainActor [weak self] in
                    self?.alertMessage = "Falha ao digitar texto na VM: \(error.localizedDescription)"
                }
            }
        }
    }

    public func refreshDiskUsage(for id: UUID) {
        let diskURL = store.diskImageURL(for: id)
        guard FileManager.default.fileExists(atPath: diskURL.path),
              let qemuImgPath = environment.qemuImgPath else {
            diskUsages[id] = nil
            return
        }

        Task.detached(priority: .utility) { [weak self] in
            let diskManager = DiskManager(qemuImgPath: qemuImgPath)
            let usage = try? diskManager.diskUsage(at: diskURL)
            await MainActor.run { [weak self] in
                self?.diskUsages[id] = usage
            }
        }
    }

    public func compactDisk(for id: UUID) {
        guard !isActive(id) else {
            alertMessage = "Desligue a VM antes de compactar o disco virtual."
            return
        }
        guard !(isCompactingDisk[id] ?? false) else { return }

        let diskURL = store.diskImageURL(for: id)
        guard FileManager.default.fileExists(atPath: diskURL.path) else {
            alertMessage = "O disco virtual desta VM ainda não foi criado."
            return
        }
        guard let qemuImgPath = environment.qemuImgPath else {
            alertMessage = "Executável qemu-img não encontrado."
            return
        }

        isCompactingDisk[id] = true
        appendLog(VMLogEntry(level: .info, message: "Iniciando compactação do disco virtual QCOW2..."), for: id)

        Task.detached(priority: .userInitiated) { [weak self] in
            let diskManager = DiskManager(qemuImgPath: qemuImgPath)
            do {
                try diskManager.compactDisk(at: diskURL)
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isCompactingDisk[id] = false
                    self.appendLog(VMLogEntry(level: .info, message: "Disco virtual compactado com sucesso."), for: id)
                    self.refreshDiskUsage(for: id)
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isCompactingDisk[id] = false
                    self.appendLog(VMLogEntry(level: .error, message: "Falha ao compactar disco: \(error.localizedDescription)"), for: id)
                    self.alertMessage = "Erro ao compactar o disco virtual: \(error.localizedDescription)"
                }
            }
        }
    }

    public func revealVMFolderInFinder(for id: UUID) {
        NSWorkspace.shared.activateFileViewerSelecting([store.vmDirectory(for: id)])
    }

    public func resizeDisk(for id: UUID, newSizeGB: Int) {
        guard !isActive(id) else {
            alertMessage = "Desligue a VM antes de expandir o disco virtual."
            return
        }
        guard !(isResizingDisk[id] ?? false) else { return }
        guard let idx = vms.firstIndex(where: { $0.id == id }) else { return }
        guard newSizeGB > vms[idx].diskSizeGB else { return }
        guard let qemuImgPath = environment.qemuImgPath else {
            alertMessage = "Executável qemu-img não encontrado."
            return
        }

        let diskURL = store.diskImageURL(for: id)
        isResizingDisk[id] = true
        appendLog(VMLogEntry(level: .info, message: "Expandindo disco virtual QCOW2 para \(newSizeGB) GB..."), for: id)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let diskManager = DiskManager(qemuImgPath: qemuImgPath)
            do {
                try diskManager.resizeDisk(at: diskURL, newSizeGB: newSizeGB)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isResizingDisk[id] = false
                    if let currentIdx = self.vms.firstIndex(where: { $0.id == id }) {
                        self.vms[currentIdx].diskSizeGB = newSizeGB
                        try? self.store.save(self.vms[currentIdx])
                    }
                    self.refreshDiskUsage(for: id)
                    self.appendLog(
                        VMLogEntry(
                            level: .info,
                            message: "Disco expandido para \(newSizeGB) GB. No Windows, estenda a partição pelo Gerenciamento de Disco."
                        ),
                        for: id
                    )
                }
            } catch {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isResizingDisk[id] = false
                    self.appendLog(VMLogEntry(level: .error, message: "Falha ao expandir disco: \(error.localizedDescription)"), for: id)
                    self.alertMessage = "Erro ao expandir o disco virtual: \(error.localizedDescription)"
                }
            }
        }
    }

    public func ejectWindowsISO(for id: UUID) {
        guard var config = vms.first(where: { $0.id == id }) else { return }
        config.windowsISOPath = nil
        config.bootFromISOFirst = false
        updateVM(config)
        appendLog(VMLogEntry(level: .info, message: "ISO ejetada e boot ajustado para o disco virtual."), for: id)
    }

    public func setBootFromISOFirst(_ value: Bool, for id: UUID) {
        guard var config = vms.first(where: { $0.id == id }) else { return }
        config.bootFromISOFirst = value
        updateVM(config)
    }

    public func setWebDAVEnabled(_ value: Bool, for id: UUID) {
        guard var config = vms.first(where: { $0.id == id }) else { return }
        config.enableWebDAVSharing = value
        updateVM(config)
    }

    public func downloadVirtIOISO(
        attachTo vmID: UUID? = nil,
        completion: (@MainActor (String) -> Void)? = nil
    ) {
        guard !isDownloadingVirtIO else { return }

        isDownloadingVirtIO = true
        virtIODownloadProgress = 0
        virtIODownloadStatusText = "Conectando ao servidor VirtIO..."

        Task { [weak self] in
            guard let self else { return }
            let downloader = VirtIODownloader()
            do {
                let savedURL = try await downloader.download { [weak self] fraction, written, expected in
                    let writtenMB = Double(written) / 1_048_576.0
                    let statusText: String
                    if expected > 0 {
                        let expectedMB = Double(expected) / 1_048_576.0
                        let pct = Int((fraction * 100.0).rounded())
                        statusText = String(format: "Baixando VirtIO ISO: %.1f / %.1f MB (%d%%)", writtenMB, expectedMB, pct)
                    } else {
                        statusText = String(format: "Baixando VirtIO ISO: %.1f MB...", writtenMB)
                    }
                    Task { @MainActor [weak self] in
                        self?.virtIODownloadProgress = fraction
                        self?.virtIODownloadStatusText = statusText
                    }
                }

                self.isDownloadingVirtIO = false
                self.virtIODownloadProgress = 1.0
                self.virtIODownloadStatusText = "VirtIO ISO baixada com sucesso."

                if let vmID, var config = self.vms.first(where: { $0.id == vmID }) {
                    config.virtioISOPath = savedURL.path
                    self.updateVM(config)
                    self.appendLog(
                        VMLogEntry(level: .info, message: "VirtIO ISO baixada e anexada em \(savedURL.path)."),
                        for: vmID
                    )
                }

                completion?(savedURL.path)
            } catch {
                self.isDownloadingVirtIO = false
                self.virtIODownloadStatusText = "Falha ao baixar VirtIO ISO."
                self.alertMessage = "Não foi possível baixar a VirtIO ISO: \(error.localizedDescription)"
            }
        }
    }

    public func installQEMUViaBrew() {
        guard !isInstallingQEMU else { return }

        let candidatePaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        guard let brewPath = candidatePaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            brewInstallLogs = "Homebrew não encontrado em /opt/homebrew/bin/brew nem /usr/local/bin/brew.\nInstale o Homebrew primeiro em https://brew.sh\n"
            alertMessage = "Homebrew não encontrado no sistema. Instale-o primeiro em https://brew.sh."
            return
        }

        isInstallingQEMU = true
        brewInstallLogs = "$ \(brewPath) install qemu\n"

        let appendChunk: @Sendable (Data) -> Void = { [weak self] data in
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                self?.brewInstallLogs.append(text)
            }
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: brewPath)
            process.arguments = ["install", "qemu"]

            var env = ProcessInfo.processInfo.environment
            let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
            process.environment = env

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                appendChunk(handle.availableData)
            }
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                appendChunk(handle.availableData)
            }

            do {
                try process.run()
                process.waitUntilExit()

                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil

                let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                appendChunk(remainingOut)
                appendChunk(remainingErr)

                let exitCode = process.terminationStatus
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    if exitCode == 0 {
                        self.brewInstallLogs.append("\nQEMU instalado com sucesso!\n")
                    } else {
                        self.brewInstallLogs.append("\nInstalação encerrada com código \(exitCode).\n")
                    }
                    self.isInstallingQEMU = false
                    self.refreshEnvironment()
                }
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.brewInstallLogs.append("\nErro ao executar Homebrew: \(error.localizedDescription)\n")
                    self.isInstallingQEMU = false
                    self.refreshEnvironment()
                }
            }
        }
    }

    private func updateMetricsTimerState() {
        let hasRunningVM = statuses.values.contains { $0 == .running || $0 == .paused }
        if hasRunningVM {
            if metricsTimer == nil {
                pollRuntimeMetrics()
                metricsTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.pollRuntimeMetrics()
                    }
                }
            }
        } else {
            metricsTimer?.invalidate()
            metricsTimer = nil
            runtimeMetrics.removeAll()
        }
    }

    private func pollRuntimeMetrics() {
        let activeTargets: [(UUID, QEMURunner)] = runners.compactMap { id, runner in
            let current = statuses[id] ?? .stopped
            guard current == .running || current == .paused else { return nil }
            return (id, runner)
        }

        guard !activeTargets.isEmpty else {
            updateMetricsTimerState()
            return
        }

        Task.detached(priority: .utility) { [weak self] in
            var collected: [UUID: VMRuntimeMetrics] = [:]
            for (id, runner) in activeTargets {
                if let metrics = runner.runtimeMetrics() {
                    collected[id] = metrics
                }
            }
            let snapshot = collected
            await MainActor.run { [weak self] in
                guard let self else { return }
                for (id, metrics) in snapshot {
                    if self.statuses[id] == .running || self.statuses[id] == .paused {
                        self.runtimeMetrics[id] = metrics
                    }
                }
            }
        }
    }

    // MARK: - Snapshots

    public func refreshSnapshots(for id: UUID) {
        let diskURL = store.diskImageURL(for: id)
        guard FileManager.default.fileExists(atPath: diskURL.path),
              let qemuImgPath = environment.qemuImgPath else {
            snapshots[id] = []
            return
        }

        do {
            let diskManager = DiskManager(qemuImgPath: qemuImgPath)
            snapshots[id] = try diskManager.listSnapshots(diskURL: diskURL)
        } catch {
            snapshots[id] = []
            appendLog(VMLogEntry(level: .warning, message: "Não foi possível listar snapshots: \(error.localizedDescription)"), for: id)
        }
    }

    public func createSnapshot(name: String, for id: UUID) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            alertMessage = "Informe um nome válido para o snapshot."
            return
        }
        guard !isActive(id) else {
            alertMessage = "Desligue a VM antes de criar um snapshot."
            return
        }

        let diskURL = store.diskImageURL(for: id)
        guard FileManager.default.fileExists(atPath: diskURL.path) else {
            alertMessage = "O disco virtual desta VM ainda não foi criado."
            return
        }

        do {
            let diskManager = try DiskManager(environment: environment)
            try diskManager.createSnapshot(name: trimmed, diskURL: diskURL)
            appendLog(VMLogEntry(level: .info, message: "Snapshot '\(trimmed)' criado com sucesso."), for: id)
            refreshSnapshots(for: id)
        } catch {
            alertMessage = "Erro ao criar snapshot '\(trimmed)': \(error.localizedDescription)"
        }
    }

    public func applySnapshot(name: String, for id: UUID) {
        guard !isActive(id) else {
            alertMessage = "Desligue a VM antes de restaurar um snapshot."
            return
        }

        let diskURL = store.diskImageURL(for: id)
        do {
            let diskManager = try DiskManager(environment: environment)
            try diskManager.applySnapshot(name: name, diskURL: diskURL)
            appendLog(VMLogEntry(level: .info, message: "Snapshot '\(name)' restaurado com sucesso."), for: id)
            refreshSnapshots(for: id)
        } catch {
            alertMessage = "Erro ao restaurar snapshot '\(name)': \(error.localizedDescription)"
        }
    }

    public func deleteSnapshot(name: String, for id: UUID) {
        guard !isActive(id) else {
            alertMessage = "Desligue a VM antes de excluir um snapshot."
            return
        }

        let diskURL = store.diskImageURL(for: id)
        do {
            let diskManager = try DiskManager(environment: environment)
            try diskManager.deleteSnapshot(name: name, diskURL: diskURL)
            appendLog(VMLogEntry(level: .info, message: "Snapshot '\(name)' excluído."), for: id)
            refreshSnapshots(for: id)
        } catch {
            alertMessage = "Erro ao excluir snapshot '\(name)': \(error.localizedDescription)"
        }
    }

    // MARK: - Logs & Clipboard

    public func clearLogs(for id: UUID) {
        logs[id] = []
    }

    public func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    // MARK: - File Pickers

    public static func pickISOFile(title: String = "Selecionar imagem ISO") -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = []
        if let isoType = UTType(filenameExtension: "iso") { types.append(isoType) }
        if let imgType = UTType(filenameExtension: "img") { types.append(imgType) }
        if let dmgType = UTType(filenameExtension: "dmg") { types.append(dmgType) }
        if !types.isEmpty {
            panel.allowedContentTypes = types
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    public static func pickFolder(title: String = "Selecionar pasta do macOS") -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    // MARK: - Private Helpers

    private func appendLog(_ entry: VMLogEntry, for id: UUID) {
        var list = logs[id] ?? []
        list.append(entry)
        if list.count > maxLogEntriesPerVM {
            list.removeFirst(list.count - maxLogEntriesPerVM)
        }
        logs[id] = list
    }

    private func sanitizeComputerName(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        let cleaned = name.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "-" }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let prefix = String(cleaned.prefix(15)).uppercased()
        return prefix.isEmpty ? "WIN11-MAC" : prefix
    }
}
