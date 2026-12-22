import SwiftUI
import VMCore
import WindowsProvisioner

struct CreateVMWizardView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @MainActor
    private final class FormState: ObservableObject {
        @Published var name: String = "Windows 11 ARM64"
        @Published var cpuCores: Int = 4
        @Published var memoryGB: Int = 4
        @Published var diskSizeGB: Int = 64
        @Published var windowsISOPath: String = ""
        @Published var virtioISOPath: String = ""
        @Published var sharedFolderPath: String = ""
        @Published var generateProvisioningISO: Bool = true
        @Published var enableTPM: Bool = true
        @Published var warnings: [String] = []
    }

    @StateObject private var form = FormState()

    private var maxCPUCores: Int {
        max(2, viewModel.environment.hostCPUCores)
    }

    private var maxMemoryGB: Int {
        max(4, max(viewModel.environment.hostMemoryGB - 2, 4))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nova Máquina Virtual — Preset Windows 11 ARM64 (Recomendado)")
                        .font(.title3)
                        .fontWeight(.bold)
                    Text("Configuração otimizada automaticamente para este Mac (\(viewModel.environment.hostCPUCores) núcleos, \(viewModel.environment.hostMemoryGB) GB RAM).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Host-aware warnings from WindowsPreset
                    if !form.warnings.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(form.warnings, id: \.self) { warning in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.orange)
                                        .padding(.top, 2)
                                    Text(warning)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    }

                    // Identity
                    GroupBox("Identificação") {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Nome da VM", text: $form.name)
                                .textFieldStyle(.roundedBorder)
                        }
                        .padding(8)
                    }

                    // Hardware
                    GroupBox("Hardware Recomendado") {
                        VStack(spacing: 14) {
                            HStack {
                                Text("Núcleos de CPU (vCPUs)")
                                Spacer()
                                Stepper("\(form.cpuCores) núcleos", value: $form.cpuCores, in: 2...maxCPUCores)
                                    .frame(width: 150, alignment: .trailing)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Memória RAM")
                                    Spacer()
                                    Text("\(form.memoryGB) GB")
                                        .fontWeight(.semibold)
                                        .monospacedDigit()
                                }
                                Slider(
                                    value: Binding(
                                        get: { Double(form.memoryGB) },
                                        set: { form.memoryGB = Int($0.rounded()) }
                                    ),
                                    in: 4...Double(maxMemoryGB),
                                    step: 1
                                )
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Tamanho do Disco Virtual (QCOW2)")
                                    Spacer()
                                    Text("\(form.diskSizeGB) GB")
                                        .fontWeight(.semibold)
                                        .monospacedDigit()
                                }
                                Slider(
                                    value: Binding(
                                        get: { Double(form.diskSizeGB) },
                                        set: { form.diskSizeGB = Int($0.rounded()) }
                                    ),
                                    in: 40...256,
                                    step: 8
                                )
                            }

                            Toggle("Habilitar TPM 2.0 (swtpm — exigido pelo Windows 11)", isOn: $form.enableTPM)
                        }
                        .padding(8)
                    }

                    // Media & Folders
                    GroupBox("Mídias e Pasta Compartilhada") {
                        VStack(spacing: 12) {
                            pickerRow(
                                label: "ISO do Windows 11 ARM64",
                                path: $form.windowsISOPath,
                                placeholder: "Selecione o arquivo .iso do Windows 11 ARM64",
                                buttonTitle: "Escolher ISO..."
                            ) {
                                if let path = AppViewModel.pickISOFile(title: "Selecionar ISO do Windows 11 ARM64") {
                                    form.windowsISOPath = path
                                }
                            }

                            pickerRow(
                                label: "ISO VirtIO (Opcional)",
                                path: $form.virtioISOPath,
                                placeholder: "Opcional — drivers de rede/armazenamento VirtIO",
                                buttonTitle: "Escolher ISO..."
                            ) {
                                if let path = AppViewModel.pickISOFile(title: "Selecionar ISO VirtIO") {
                                    form.virtioISOPath = path
                                }
                            }

                            pickerRow(
                                label: "Pasta Compartilhada do Mac (Opcional)",
                                path: $form.sharedFolderPath,
                                placeholder: "Ex.: ~/Documents (para acessar arquivos compartilhados do macOS no Windows)",
                                buttonTitle: "Escolher Pasta..."
                            ) {
                                if let path = AppViewModel.pickFolder(title: "Selecionar pasta do macOS") {
                                    form.sharedFolderPath = path
                                }
                            }
                        }
                        .padding(8)
                    }

                    // Provisioning
                    GroupBox("Provisionamento Automático") {
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(
                                "Gerar disco de provisionamento automático (Bypass conta Microsoft + mapear pasta compartilhada)",
                                isOn: $form.generateProvisioningISO
                            )
                            Text("Cria uma imagem ISO com autounattend.xml (pt-BR, conta local sem conta Microsoft) e script PowerShell para configurar o ambiente e mapear a unidade Z:.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(8)
                    }
                }
                .padding(20)
            }

            Divider()

            // Footer buttons
            HStack {
                Button("Restaurar Preset Recomendado") {
                    applyWindowsPreset()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Cancelar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Criar VM") {
                    createAndDismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(form.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 620, height: 640)
        .onAppear {
            applyWindowsPreset()
        }
    }

    private func pickerRow(
        label: String,
        path: Binding<String>,
        placeholder: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .fontWeight(.medium)
            HStack(spacing: 8) {
                TextField(placeholder, text: path)
                    .textFieldStyle(.roundedBorder)
                Button(buttonTitle, action: action)
                    .buttonStyle(.bordered)
            }
        }
    }

    private func applyWindowsPreset() {
        let recommendation = WindowsPreset.recommend(for: viewModel.environment)
        form.cpuCores = recommendation.cpuCores
        form.memoryGB = recommendation.memoryGB
        form.diskSizeGB = recommendation.diskSizeGB
        form.warnings = recommendation.warnings
        form.enableTPM = true
        form.generateProvisioningISO = true

        if form.sharedFolderPath.isEmpty {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            form.sharedFolderPath = docs?.path ?? ""
        }
    }

    private func createAndDismiss() {
        let trimmedName = form.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWinISO = form.windowsISOPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVirtIO = form.virtioISOPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedShared = form.sharedFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)

        var config = WindowsPreset.makeConfig(
            name: trimmedName.isEmpty ? "Windows 11 ARM64" : trimmedName,
            env: viewModel.environment,
            windowsISOPath: trimmedWinISO.isEmpty ? nil : trimmedWinISO,
            virtioISOPath: trimmedVirtIO.isEmpty ? nil : trimmedVirtIO,
            sharedFolderPath: trimmedShared.isEmpty ? nil : trimmedShared
        )
        config.cpuCores = form.cpuCores
        config.memoryGB = form.memoryGB
        config.diskSizeGB = form.diskSizeGB
        config.enableTPM = form.enableTPM
        config.enableAutoProvisioning = form.generateProvisioningISO

        viewModel.createVM(config, generateProvisioningISO: form.generateProvisioningISO)
        dismiss()
    }
}
