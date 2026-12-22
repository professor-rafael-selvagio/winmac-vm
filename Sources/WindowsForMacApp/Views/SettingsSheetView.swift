import SwiftUI
import VMCore

struct SettingsSheetView: View {
    @ObservedObject var viewModel: AppViewModel
    let vm: VMConfig
    @Environment(\.dismiss) private var dismiss

    @MainActor
    private final class FormState: ObservableObject {
        @Published var name: String = ""
        @Published var cpuCores: Int = 4
        @Published var memoryGB: Int = 4
        @Published var displayMode: VMDisplayMode = .cocoa
        @Published var enableAudio: Bool = true
        @Published var enableTPM: Bool = true
        @Published var enableRetinaScaling: Bool = true
        @Published var windowsISOPath: String = ""
        @Published var virtioISOPath: String = ""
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
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Configurações da VM")
                        .font(.title3)
                        .fontWeight(.bold)
                    Text(vm.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)

            Divider()

            Form {
                Section("Geral") {
                    TextField("Nome da VM", text: $form.name)
                }

                Section("CPU e Memória") {
                    Stepper("vCPUs: \(form.cpuCores) núcleos", value: $form.cpuCores, in: 1...maxCPUCores)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Memória RAM")
                            Spacer()
                            Text("\(form.memoryGB) GB")
                                .monospacedDigit()
                                .fontWeight(.semibold)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(form.memoryGB) },
                                set: { form.memoryGB = Int($0.rounded()) }
                            ),
                            in: 2...Double(maxMemoryGB),
                            step: 1
                        )
                    }
                }

                Section("Display, Áudio e Segurança") {
                    Picker("Modo de Display", selection: $form.displayMode) {
                        ForEach(VMDisplayMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    Toggle("Habilitar Áudio (CoreAudio)", isOn: $form.enableAudio)
                    Toggle("Habilitar TPM 2.0 (swtpm)", isOn: $form.enableTPM)
                    Toggle("Escala Retina (HiDPI)", isOn: $form.enableRetinaScaling)
                }

                Section("Imagens ISO") {
                    HStack {
                        TextField("ISO do Windows 11 ARM64", text: $form.windowsISOPath)
                        Button("Escolher...") {
                            if let path = AppViewModel.pickISOFile(title: "Selecionar ISO do Windows 11 ARM64") {
                                form.windowsISOPath = path
                            }
                        }
                    }

                    HStack {
                        TextField("ISO de Drivers VirtIO (Opcional)", text: $form.virtioISOPath)
                        Button("Escolher...") {
                            if let path = AppViewModel.pickISOFile(title: "Selecionar ISO VirtIO") {
                                form.virtioISOPath = path
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Cancelar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Salvar Alterações") {
                    saveChanges()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(form.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 540, height: 540)
        .onAppear {
            form.name = vm.name
            form.cpuCores = vm.cpuCores
            form.memoryGB = vm.memoryGB
            form.displayMode = vm.displayMode
            form.enableAudio = vm.enableAudio
            form.enableTPM = vm.enableTPM
            form.enableRetinaScaling = vm.enableRetinaScaling
            form.windowsISOPath = vm.windowsISOPath ?? ""
            form.virtioISOPath = vm.virtioISOPath ?? ""
        }
    }

    private func saveChanges() {
        var updated = vm
        updated.name = form.name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.cpuCores = form.cpuCores
        updated.memoryGB = form.memoryGB
        updated.displayMode = form.displayMode
        updated.enableAudio = form.enableAudio
        updated.enableTPM = form.enableTPM
        updated.enableRetinaScaling = form.enableRetinaScaling

        let trimmedWinISO = form.windowsISOPath.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.windowsISOPath = trimmedWinISO.isEmpty ? nil : trimmedWinISO

        let trimmedVirtIO = form.virtioISOPath.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.virtioISOPath = trimmedVirtIO.isEmpty ? nil : trimmedVirtIO

        viewModel.updateVM(updated)
        dismiss()
    }
}
