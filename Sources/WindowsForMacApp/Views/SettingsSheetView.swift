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
        @Published var displayResolution: VMDisplayResolution = .wxga1440x900
        @Published var gpuDevice: VMGPUDevice = .ramfb
        @Published var enableAudio: Bool = true
        @Published var enableTPM: Bool = true
        @Published var enableRetinaScaling: Bool = true
        @Published var bootFromISOFirst: Bool = false
        @Published var enableWebDAVSharing: Bool = true
        @Published var webDAVPort: Int = 9843
        @Published var enableRDPForwarding: Bool = true
        @Published var rdpPort: Int = 3389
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

                    Picker("Placa de Vídeo (GPU)", selection: $form.gpuDevice) {
                        ForEach(VMGPUDevice.allCases) { gpu in
                            Text(gpu.displayName).tag(gpu)
                        }
                    }

                    Picker("Resolução (VirtIO GPU)", selection: $form.displayResolution) {
                        ForEach(VMDisplayResolution.allCases) { resolution in
                            Text(resolution.displayName).tag(resolution)
                        }
                    }

                    Toggle("Habilitar Áudio (CoreAudio)", isOn: $form.enableAudio)
                    Toggle("Habilitar TPM 2.0 (swtpm)", isOn: $form.enableTPM)
                    Toggle("Escala Retina (HiDPI)", isOn: $form.enableRetinaScaling)
                }

                Section("Boot e Compartilhamento") {
                    Toggle("Dar boot pela ISO primeiro", isOn: $form.bootFromISOFirst)
                    Toggle("Servidor WebDAV Embutido", isOn: $form.enableWebDAVSharing)
                    if form.enableWebDAVSharing {
                        HStack {
                            Text("Porta WebDAV")
                            Spacer()
                            TextField(
                                "9843",
                                value: $form.webDAVPort,
                                format: .number.grouping(.never)
                            )
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                            .multilineTextAlignment(.trailing)
                            Stepper("", value: $form.webDAVPort, in: 1024...65535)
                                .labelsHidden()
                        }
                    }

                    Toggle("Área de Trabalho Remota (RDP → 3389)", isOn: $form.enableRDPForwarding)
                    if form.enableRDPForwarding {
                        HStack {
                            Text("Porta RDP no Mac")
                            Spacer()
                            TextField(
                                "3389",
                                value: $form.rdpPort,
                                format: .number.grouping(.never)
                            )
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                            .multilineTextAlignment(.trailing)
                            Stepper("", value: $form.rdpPort, in: 1024...65535)
                                .labelsHidden()
                        }
                    }
                }

                Section("Imagens ISO") {
                    HStack {
                        TextField("ISO do \(vm.guestOS.displayName)", text: $form.windowsISOPath)
                        Button("Escolher...") {
                            if let path = AppViewModel.pickISOFile(title: "Selecionar ISO do \(vm.guestOS.displayName)") {
                                form.windowsISOPath = path
                            }
                        }
                    }

                    if vm.guestOS.isWindows {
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
        .frame(width: 540, height: 600)
        .onAppear {
            form.name = vm.name
            form.cpuCores = vm.cpuCores
            form.memoryGB = vm.memoryGB
            form.displayMode = vm.displayMode
            form.displayResolution = vm.displayResolution
            form.gpuDevice = vm.gpuDevice
            form.enableAudio = vm.enableAudio
            form.enableTPM = vm.enableTPM
            form.enableRetinaScaling = vm.enableRetinaScaling
            form.bootFromISOFirst = vm.bootFromISOFirst
            form.enableWebDAVSharing = vm.enableWebDAVSharing
            form.webDAVPort = vm.webDAVPort
            form.enableRDPForwarding = vm.enableRDPForwarding
            form.rdpPort = vm.rdpPort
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
        updated.displayResolution = form.displayResolution
        updated.gpuDevice = form.gpuDevice
        updated.enableAudio = form.enableAudio
        updated.enableTPM = form.enableTPM
        updated.enableRetinaScaling = form.enableRetinaScaling
        updated.bootFromISOFirst = form.bootFromISOFirst
        updated.enableWebDAVSharing = form.enableWebDAVSharing
        updated.webDAVPort = max(1, min(65535, form.webDAVPort))
        updated.enableRDPForwarding = form.enableRDPForwarding
        updated.rdpPort = max(1024, min(65535, form.rdpPort))

        let trimmedWinISO = form.windowsISOPath.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.windowsISOPath = trimmedWinISO.isEmpty ? nil : trimmedWinISO

        let trimmedVirtIO = form.virtioISOPath.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.virtioISOPath = trimmedVirtIO.isEmpty ? nil : trimmedVirtIO

        viewModel.updateVM(updated)
        dismiss()
    }
}
