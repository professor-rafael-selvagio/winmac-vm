import SwiftUI
import VMCore

struct VMDetailView: View {
    @ObservedObject var viewModel: AppViewModel
    let vm: VMConfig

    enum DetailTab: String, CaseIterable, Identifiable {
        case overview = "Visão Geral"
        case sharedFolders = "Pastas Compartilhadas"
        case snapshots = "Snapshots"
        case logs = "Logs QEMU"

        var id: String { rawValue }
    }

    @MainActor
    private final class LocalState: ObservableObject {
        @Published var selectedTab: DetailTab = .overview
        @Published var newSnapshotName: String = ""
    }

    @StateObject private var localState = LocalState()

    private var status: VMStatus {
        viewModel.status(for: vm.id)
    }

    private var isVMRunningOrActive: Bool {
        viewModel.isActive(vm.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection

            if status == .running || status == .paused {
                Divider()
                liveMetricsAndShortcutsBar
            }

            if !viewModel.environment.isReadyToRun {
                environmentWarningBanner
            }

            Divider()

            Picker("Seção", selection: $localState.selectedTab) {
                ForEach(DetailTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            Group {
                switch localState.selectedTab {
                case .overview:
                    overviewTab
                case .sharedFolders:
                    sharedFoldersTab
                case .snapshots:
                    snapshotsTab
                case .logs:
                    logsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            viewModel.refreshSnapshots(for: vm.id)
            viewModel.refreshDiskUsage(for: vm.id)
        }
        .onChange(of: vm.id) { _, newID in
            viewModel.refreshSnapshots(for: newID)
            viewModel.refreshDiskUsage(for: newID)
        }
    }

    // MARK: - Header & Banner

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(vm.name)
                        .font(.title2)
                        .fontWeight(.bold)

                    statusBadge
                }

                Text("\(vm.guestOS.displayName) • \(vm.cpuCores) vCPUs • \(vm.memoryGB) GB RAM • Disco \(vm.diskSizeGB) GB")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            actionToolbar
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var liveMetricsAndShortcutsBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 12) {
                if let metrics = viewModel.runtimeMetrics[vm.id] {
                    Label(String(format: "CPU: %.1f%%", metrics.cpuPercent), systemImage: "cpu")
                        .font(.caption)
                        .fontWeight(.medium)
                        .monospacedDigit()
                    Label(String(format: "RAM: %.0f MB", metrics.memoryMB), systemImage: "memorychip")
                        .font(.caption)
                        .fontWeight(.medium)
                        .monospacedDigit()
                } else {
                    Label("Coletando métricas em tempo real...", systemImage: "waveform.path.ecg")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            HStack(spacing: 6) {
                Text("Atalhos QMP:")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Shift+F10") {
                    viewModel.sendKeyShortcut(["shift", "f10"], label: "Shift+F10", to: vm.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Abrir Prompt de Comando durante o setup do Windows (Shift+F10)")

                Button("Ctrl+Alt+Del") {
                    viewModel.sendKeyShortcut(["ctrl", "alt", "delete"], label: "Ctrl+Alt+Del", to: vm.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Enviar Ctrl+Alt+Del para a VM")

                Button("Win+R") {
                    viewModel.sendKeyShortcut(["meta_l", "r"], label: "Win+R", to: vm.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Abrir caixa Executar (Win+R)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.06))
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(status.label)
                .font(.caption)
                .fontWeight(.semibold)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(statusColor.opacity(0.14), in: Capsule())
        .foregroundStyle(statusColor)
    }

    private var actionToolbar: some View {
        HStack(spacing: 8) {
            if status == .stopped || status == .error {
                Button {
                    viewModel.startVM(vm)
                } label: {
                    Label("Iniciar", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }

            if status == .running {
                Button {
                    viewModel.pauseVM(vm.id)
                } label: {
                    Label("Pausar", systemImage: "pause.fill")
                }
                .buttonStyle(.bordered)
            }

            if status == .paused {
                Button {
                    viewModel.resumeVM(vm.id)
                } label: {
                    Label("Retomar", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
            }

            if status == .running || status == .paused {
                Button {
                    viewModel.gracefulShutdownVM(vm.id)
                } label: {
                    Label("Desligar", systemImage: "power")
                }
                .buttonStyle(.bordered)
            }

            if isVMRunningOrActive {
                Button(role: .destructive) {
                    viewModel.forceStopVM(vm.id)
                } label: {
                    Label("Forçar Parada", systemImage: "stop.fill")
                }
                .buttonStyle(.bordered)
            }

            Button {
                viewModel.showingSettings = true
            } label: {
                Label("Configurações", systemImage: "gearshape")
            }
            .buttonStyle(.bordered)
            .disabled(isVMRunningOrActive)
            .help(isVMRunningOrActive ? "Desligue a VM para editar configurações." : "Editar configurações da VM")
        }
    }

    private var environmentWarningBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                Text("Dependências do ambiente QEMU/UEFI pendentes")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("Instale o QEMU e o swtpm via Homebrew para executar esta máquina virtual.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Configurar Ambiente") {
                viewModel.refreshEnvironment()
                viewModel.showingEnvironmentSheet = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - Tab 1: Visão Geral

    private var overviewTab: some View {
        let diskUsage = viewModel.diskUsages[vm.id]
        let isCompacting = viewModel.isCompactingDisk[vm.id] ?? false
        let hasDisk = viewModel.diskExists(for: vm.id)

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Recursos de Hardware")
                        .font(.headline)

                    Spacer()

                    HStack(spacing: 6) {
                        Image(systemName: vm.guestOS.isWindows ? "window.ceiling" : "terminal")
                            .font(.caption)
                        Text(vm.guestOS.displayName)
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.12), in: Capsule())
                    .foregroundStyle(.blue)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    hardwareCard(
                        icon: "cpu",
                        title: "Processador",
                        value: "\(vm.cpuCores) vCPUs",
                        detail: "Apple Silicon HVF (nativo)"
                    )
                    hardwareCard(
                        icon: "memorychip",
                        title: "Memória RAM",
                        value: "\(vm.memoryGB) GB",
                        detail: "Host: \(viewModel.environment.hostMemoryGB) GB"
                    )
                    hardwareCard(
                        icon: "internaldrive",
                        title: "Disco Virtual",
                        value: "\(vm.diskSizeGB) GB",
                        detail: diskUsage?.formattedSummary ?? (hasDisk ? "QCOW2 pronto" : "Será criado ao iniciar")
                    )
                    hardwareCard(
                        icon: "display",
                        title: "Display / GPU",
                        value: vm.gpuDevice.shortName,
                        detail: vm.gpuDevice == .ramfb ? "Cocoa + zoom-to-fit" : "\(vm.displayResolution.width)×\(vm.displayResolution.height)"
                    )
                    if vm.guestOS.isWindows && vm.enableRDPForwarding {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "desktopcomputer")
                                    .foregroundStyle(.blue)
                                Text("RDP (Windows App)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    viewModel.copyToClipboard("127.0.0.1:\(vm.rdpPort)")
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderless)
                                .help("Copiar endereço RDP")
                            }
                            Text("127.0.0.1:\(vm.rdpPort)")
                                .font(.title3)
                                .fontWeight(.semibold)
                                .monospaced()
                            Text("Resolução Retina & Clipboard via RDP")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if vm.guestOS.isWindows {
                        hardwareCard(
                            icon: "lock.shield",
                            title: "TPM 2.0",
                            value: vm.enableTPM ? "Ativado" : "Desativado",
                            detail: vm.enableTPM ? "Emulado via swtpm" : "BypassTPMCheck ativo"
                        )
                        hardwareCard(
                            icon: "gearshape.2",
                            title: "Provisionamento",
                            value: vm.enableAutoProvisioning ? "Ativado" : "Manual",
                            detail: vm.provisioningImagePath != nil ? "ISO de provisionamento anexada" : "Sem ISO automática"
                        )
                    }
                }

                // Disk Usage & Compaction Card
                HStack(spacing: 12) {
                    Image(systemName: "internaldrive.fill")
                        .font(.title3)
                        .foregroundStyle(.blue)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Uso Real do Disco Virtual (QCOW2)")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text(diskUsage?.formattedSummary ?? (hasDisk ? "Clique em atualizar para calcular o tamanho real" : "Disco ainda não criado"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if isCompacting {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Compactando...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Button {
                            viewModel.refreshDiskUsage(for: vm.id)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!hasDisk)
                        .help("Atualizar uso real do disco")

                        Button {
                            viewModel.compactDisk(for: vm.id)
                        } label: {
                            Label("Compactar Disco", systemImage: "arrow.down.right.and.arrow.up.left")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isVMRunningOrActive || !hasDisk)
                        .help(isVMRunningOrActive ? "Desligue a VM para compactar o disco." : "Recuperar espaço livre da imagem QCOW2")
                    }
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.primary.opacity(0.06))
                )

                Divider()

                Text("Mídias, Imagens ISO e Ordem de Boot")
                    .font(.headline)

                VStack(spacing: 12) {
                    // Boot order toggle
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.up.arrow.down.circle")
                            .font(.title3)
                            .foregroundStyle(.tint)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ordem de Boot")
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text(vm.bootFromISOFirst
                                 ? "A VM tentará iniciar pela ISO anexada antes do disco virtual."
                                 : "A VM iniciará diretamente pelo disco virtual instalado.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Toggle(
                            "Dar boot pela ISO primeiro",
                            isOn: Binding(
                                get: { vm.bootFromISOFirst },
                                set: { viewModel.setBootFromISOFirst($0, for: vm.id) }
                            )
                        )
                        .toggleStyle(.switch)
                        .disabled(isVMRunningOrActive)
                    }
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.primary.opacity(0.06))
                    )

                    isoRow(
                        title: vm.guestOS.isWindows ? "ISO do Windows 11 ARM64" : "ISO do \(vm.guestOS.displayName)",
                        path: vm.windowsISOPath,
                        placeholder: "Nenhuma ISO selecionada (necessária na primeira instalação)",
                        clearLabel: "Ejetar ISO",
                        onPick: {
                            if let path = AppViewModel.pickISOFile(title: "Selecionar ISO do \(vm.guestOS.displayName)") {
                                var updated = vm
                                updated.windowsISOPath = path
                                viewModel.updateVM(updated)
                            }
                        },
                        onClear: {
                            viewModel.ejectWindowsISO(for: vm.id)
                        }
                    )

                    if vm.guestOS.isWindows {
                        VStack(spacing: 8) {
                            HStack(spacing: 12) {
                                Image(systemName: "opticaldisc")
                                    .font(.title3)
                                    .foregroundStyle(vm.virtioISOPath != nil ? .blue : .secondary)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("ISO de Drivers VirtIO (Opcional)")
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text(vm.virtioISOPath ?? "Nenhuma ISO VirtIO anexada")
                                        .font(.caption)
                                        .foregroundStyle(vm.virtioISOPath != nil ? .primary : .secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer()

                                Button {
                                    viewModel.downloadVirtIOISO(attachTo: vm.id)
                                } label: {
                                    Label("Baixar VirtIO ISO", systemImage: "arrow.down.circle")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(isVMRunningOrActive || viewModel.isDownloadingVirtIO)

                                if vm.virtioISOPath != nil {
                                    Button("Remover") {
                                        var updated = vm
                                        updated.virtioISOPath = nil
                                        viewModel.updateVM(updated)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(isVMRunningOrActive)
                                }

                                Button(vm.virtioISOPath == nil ? "Selecionar..." : "Alterar...") {
                                    if let path = AppViewModel.pickISOFile(title: "Selecionar ISO VirtIO") {
                                        var updated = vm
                                        updated.virtioISOPath = path
                                        viewModel.updateVM(updated)
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(isVMRunningOrActive)
                            }

                            if viewModel.isDownloadingVirtIO {
                                VStack(alignment: .leading, spacing: 4) {
                                    ProgressView(value: viewModel.virtIODownloadProgress)
                                    Text(viewModel.virtIODownloadStatusText)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(Color.primary.opacity(0.06))
                        )
                    }

                    if let provPath = vm.provisioningImagePath, !provPath.isEmpty {
                        HStack(spacing: 12) {
                            Image(systemName: "externaldrive.badge.checkmark")
                                .foregroundStyle(.blue)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Disco de Provisionamento Automático")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text(provPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(20)
        }
    }

    private func hardwareCard(icon: String, title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(.tint)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3)
                .fontWeight(.semibold)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }

    private func isoRow(
        title: String,
        path: String?,
        placeholder: String,
        clearLabel: String = "Remover",
        onPick: @escaping () -> Void,
        onClear: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "opticaldisc")
                .font(.title3)
                .foregroundStyle(path != nil ? .blue : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text(path ?? placeholder)
                    .font(.caption)
                    .foregroundStyle(path != nil ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if path != nil {
                Button(clearLabel) {
                    onClear()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isVMRunningOrActive)
            }

            Button(path == nil ? "Selecionar..." : "Alterar...") {
                onPick()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isVMRunningOrActive)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }

    // MARK: - Tab 2: Pastas Compartilhadas

    private var sharedFoldersTab: some View {
        let webDAVURL = "http://10.0.2.2:\(vm.webDAVPort)"

        return VStack(alignment: .leading, spacing: 16) {
            // Built-in WebDAV server card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "network")
                        .font(.title2)
                        .foregroundStyle(.green)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Servidor WebDAV Embutido (Sem Samba)")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text("Compartilha a primeira pasta diretamente no Windows Explorer ou via: net use Z: \(webDAVURL)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Toggle(
                        "Ativar WebDAV",
                        isOn: Binding(
                            get: { vm.enableWebDAVSharing },
                            set: { viewModel.setWebDAVEnabled($0, for: vm.id) }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .disabled(isVMRunningOrActive)
                }

                if vm.enableWebDAVSharing {
                    HStack {
                        Text(webDAVURL)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            viewModel.copyToClipboard(webDAVURL)
                        } label: {
                            Label("Copiar URL WebDAV", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(8)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(14)
            .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 12) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.title2)
                    .foregroundStyle(.blue)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Acesso via SMB (Opcional)")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Text("Caso o Samba (smbd) esteja instalado no Mac, a primeira pasta também fica acessível em \\\\10.0.2.4\\qemu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    viewModel.copyToClipboard(#"\\10.0.2.4\qemu"#)
                } label: {
                    Label("Copiar SMB", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(14)
            .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Text("Pastas do macOS Compartilhadas")
                    .font(.headline)
                Spacer()
                Button {
                    if let folderPath = AppViewModel.pickFolder(title: "Selecionar pasta do macOS para compartilhar") {
                        var updated = vm
                        let folderName = URL(fileURLWithPath: folderPath).lastPathComponent
                        let shared = SharedFolder(
                            name: folderName.isEmpty ? "MacFiles" : folderName,
                            hostPath: folderPath,
                            readOnly: false
                        )
                        updated.sharedFolders.append(shared)
                        viewModel.updateVM(updated)
                    }
                } label: {
                    Label("Adicionar Pasta", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isVMRunningOrActive)
            }

            if vm.sharedFolders.isEmpty {
                ContentUnavailableView(
                    "Nenhuma pasta compartilhada",
                    systemImage: "folder",
                    description: Text("Adicione uma pasta do Mac (como Documentos) para acessar e salvar arquivos compartilhados do macOS diretamente no Windows.")
                )
            } else {
                List {
                    ForEach(vm.sharedFolders) { folder in
                        HStack(spacing: 12) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(folder.name)
                                    .fontWeight(.medium)
                                Text(folder.hostPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            if folder.readOnly {
                                Text("Somente Leitura")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.15), in: Capsule())
                            }
                            Button(role: .destructive) {
                                var updated = vm
                                updated.sharedFolders.removeAll { $0.id == folder.id }
                                viewModel.updateVM(updated)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(isVMRunningOrActive)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(20)
    }

    // MARK: - Tab 3: Snapshots

    private var snapshotsTab: some View {
        let vmSnapshots = viewModel.snapshots(for: vm.id)

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                TextField("Nome do snapshot (ex.: pos-instalacao-windows)", text: $localState.newSnapshotName)
                    .textFieldStyle(.roundedBorder)
                    .disabled(isVMRunningOrActive)

                Button {
                    viewModel.createSnapshot(name: localState.newSnapshotName, for: vm.id)
                    localState.newSnapshotName = ""
                } label: {
                    Label("Criar Snapshot", systemImage: "camera.aperture")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isVMRunningOrActive || localState.newSnapshotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    viewModel.refreshSnapshots(for: vm.id)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .help("Atualizar lista de snapshots")
            }

            if isVMRunningOrActive {
                Label("Desligue a VM para criar, restaurar ou excluir snapshots do disco QCOW2.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if vmSnapshots.isEmpty {
                ContentUnavailableView(
                    "Nenhum snapshot encontrado",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Crie snapshots para salvar estados limpos do Windows 11 após a instalação e configuração.")
                )
            } else {
                List {
                    ForEach(vmSnapshots) { snapshot in
                        HStack(spacing: 12) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snapshot.name)
                                    .fontWeight(.medium)
                                Text("\(snapshot.dateDescription) • \(snapshot.sizeDescription)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Restaurar") {
                                viewModel.applySnapshot(name: snapshot.name, for: vm.id)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isVMRunningOrActive)

                            Button(role: .destructive) {
                                viewModel.deleteSnapshot(name: snapshot.name, for: vm.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(isVMRunningOrActive)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(20)
    }

    // MARK: - Tab 4: Logs QEMU

    private var logsTab: some View {
        let entries = viewModel.logs(for: vm.id)

        return VStack(spacing: 12) {
            HStack {
                Text("Saída do Console QEMU (\(entries.count) entradas)")
                    .font(.headline)
                Spacer()
                Button {
                    let formatted = entries.map { formatLogLine($0) }.joined(separator: "\n")
                    viewModel.copyToClipboard(formatted)
                } label: {
                    Label("Copiar", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(entries.isEmpty)

                Button {
                    viewModel.clearLogs(for: vm.id)
                } label: {
                    Label("Limpar", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(entries.isEmpty)
            }

            if entries.isEmpty {
                ContentUnavailableView(
                    "Nenhum log registrado",
                    systemImage: "terminal",
                    description: Text("Os logs de inicialização, QEMU, swtpm e QMP aparecerão aqui.")
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(entries) { entry in
                                Text(formatLogLine(entry))
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(logColor(for: entry.level))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(entry.id)
                            }
                        }
                        .padding(12)
                    }
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Color.primary.opacity(0.08))
                    )
                    .onChange(of: entries.count) { _, _ in
                        if let lastID = entries.last?.id {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .padding(20)
    }

    // MARK: - Helpers

    private var statusColor: Color {
        switch status {
        case .running: return .green
        case .starting, .paused, .stopping: return .orange
        case .error: return .red
        case .stopped: return .gray
        }
    }

    private func logColor(for level: VMLogEntry.Level) -> Color {
        switch level {
        case .info: return .primary
        case .warning: return .orange
        case .error: return .red
        case .qemu: return .secondary
        }
    }

    private func formatLogLine(_ entry: VMLogEntry) -> String {
        let time = Self.timeFormatter.string(from: entry.timestamp)
        return "[\(time)] [\(entry.level.rawValue)] \(entry.message)"
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}
