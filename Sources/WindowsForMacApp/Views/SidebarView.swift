import SwiftUI
import VMCore

struct SidebarView: View {
    @ObservedObject var viewModel: AppViewModel

    @MainActor
    private final class LocalState: ObservableObject {
        @Published var vmToDelete: VMConfig?
    }

    @StateObject private var localState = LocalState()

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.vms.isEmpty {
                emptyListView
            } else {
                List(selection: $viewModel.selectedVMID) {
                    Section("Máquinas Virtuais") {
                        ForEach(viewModel.vms) { vm in
                            vmRow(for: vm)
                                .tag(vm.id)
                                .contextMenu {
                                    contextMenuItems(for: vm)
                                }
                        }
                    }
                }
                .listStyle(.sidebar)
            }

            Divider()

            bottomBar
        }
        .navigationTitle("WindowsForMac")
        .confirmationDialog(
            "Excluir máquina virtual?",
            isPresented: Binding(
                get: { localState.vmToDelete != nil },
                set: { if !$0 { localState.vmToDelete = nil } }
            ),
            presenting: localState.vmToDelete
        ) { vm in
            Button("Excluir '\(vm.name)'", role: .destructive) {
                viewModel.deleteVM(vm.id)
                localState.vmToDelete = nil
            }
            Button("Cancelar", role: .cancel) {
                localState.vmToDelete = nil
            }
        } message: { vm in
            Text("Todos os arquivos da VM '\(vm.name)', incluindo disco virtual e snapshots, serão removidos permanentemente.")
        }
    }

    private var emptyListView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "desktopcomputer")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("Nenhuma VM configurada")
                .font(.headline)
            Text("Crie uma VM do Windows 11 ARM64 otimizada para o seu Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            Button {
                viewModel.showingCreateWizard = true
            } label: {
                Label("Criar Primeira VM", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func vmRow(for vm: VMConfig) -> some View {
        let status = viewModel.status(for: vm.id)

        return HStack(spacing: 10) {
            Circle()
                .fill(statusColor(for: status))
                .frame(width: 9, height: 9)
                .help(status.label)

            VStack(alignment: .leading, spacing: 2) {
                Text(vm.name)
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)

                Text("\(vm.cpuCores) vCPUs • \(vm.memoryGB) GB RAM • \(vm.diskSizeGB) GB")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if status == .running {
                Text("Ativa")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.15), in: Capsule())
                    .foregroundStyle(.green)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func contextMenuItems(for vm: VMConfig) -> some View {
        let status = viewModel.status(for: vm.id)

        if status == .stopped || status == .error {
            Button {
                viewModel.selectedVMID = vm.id
                viewModel.startVM(vm)
            } label: {
                Label("Iniciar", systemImage: "play.fill")
            }
        } else if status == .paused {
            Button {
                viewModel.resumeVM(vm.id)
            } label: {
                Label("Retomar", systemImage: "play.fill")
            }
        } else {
            Button {
                viewModel.gracefulShutdownVM(vm.id)
            } label: {
                Label("Desligar", systemImage: "power")
            }
        }

        Button {
            viewModel.selectedVMID = vm.id
            viewModel.showingSettings = true
        } label: {
            Label("Configurações", systemImage: "gearshape")
        }

        Divider()

        Button(role: .destructive) {
            localState.vmToDelete = vm
        } label: {
            Label("Excluir", systemImage: "trash")
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Button {
                viewModel.refreshEnvironment()
                viewModel.showingEnvironmentSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.environment.isReadyToRun ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(viewModel.environment.isReadyToRun ? .green : .orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(viewModel.environment.isReadyToRun ? "Ambiente Pronto" : "Configurar Ambiente")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                        Text(environmentSubtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(viewModel.environment.isReadyToRun ? Color.green.opacity(0.08) : Color.orange.opacity(0.12))
                )
            }
            .buttonStyle(.plain)

            if let update = viewModel.availableUpdate {
                Button {
                    viewModel.showingUpdateSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(.blue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Atualização \(update.tagName)")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                            Text("Clique para atualizar o WinMac VM")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.blue.opacity(0.12))
                    )
                }
                .buttonStyle(.plain)
            }

            Button {
                viewModel.showingCreateWizard = true
            } label: {
                Label("Nova VM", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(12)
    }

    private var environmentSubtitle: String {
        if viewModel.environment.isReadyToRun {
            return "Apple Silicon • \(viewModel.environment.hostMemoryGB) GB RAM"
        }
        let missing = viewModel.environment.missingDependencies
        if missing.isEmpty {
            return "Verifique compatibilidade do Mac"
        }
        return "Faltam: \(missing.joined(separator: ", "))"
    }

    private func statusColor(for status: VMStatus) -> Color {
        switch status {
        case .running: return .green
        case .starting, .paused, .stopping: return .orange
        case .error: return .red
        case .stopped: return .gray
        }
    }
}
