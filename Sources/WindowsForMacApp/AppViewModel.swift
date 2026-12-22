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
    @Published public var alertMessage: String?
    @Published public var showingCreateWizard = false
    @Published public var showingSettings = false
    @Published public var showingEnvironmentSheet = false

    public let store: VMStore
    private var runners: [UUID: QEMURunner] = [:]
    private let maxLogEntriesPerVM = 2000

    public init(store: VMStore = VMStore()) {
        self.store = store
        self.environment = EnvironmentChecker.inspect()
        loadVMs()
    }

    // MARK: - Computed Helpers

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
                    mountSharedFolder: !updatedConfig.sharedFolders.isEmpty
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
                    self?.statuses[vmID] = newStatus
                    if newStatus == .stopped {
                        self?.refreshSnapshots(for: vmID)
                    }
                }
            }
            runner.onLog = { [weak self] entry in
                Task { @MainActor [weak self] in
                    self?.appendLog(entry, for: vmID)
                }
            }

            runners[vmID] = runner
            try runner.start(config: config, paths: paths, env: environment)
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
