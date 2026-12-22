import SwiftUI
import VMCore

struct EnvironmentSetupView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @MainActor
    private final class LocalState: ObservableObject {
        @Published var copiedCommand = false
    }

    @StateObject private var localState = LocalState()

    private var env: EnvironmentStatus {
        viewModel.environment
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: env.isReadyToRun ? "checkmark.seal.fill" : "wrench.and.screwdriver.fill")
                    .font(.title)
                    .foregroundStyle(env.isReadyToRun ? .green : .orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Diagnóstico do Ambiente")
                        .font(.title3)
                        .fontWeight(.bold)
                    Text(env.isReadyToRun
                         ? "Todas as dependências essenciais estão instaladas e prontas."
                         : "Instale as dependências abaixo para executar VMs Windows 11 ARM64.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GroupBox("Hardware do Mac") {
                        VStack(spacing: 10) {
                            checkRow(
                                title: "Arquitetura Apple Silicon (ARM64)",
                                ok: env.isAppleSilicon,
                                detail: env.isAppleSilicon ? "Apple Silicon detectado (aceleração HVF disponível)" : "Mac Intel detectado (ARM64 requer Apple Silicon)"
                            )
                            Divider()
                            HStack {
                                Label("Processador e Memória do Host", systemImage: "cpu")
                                    .font(.subheadline)
                                Spacer()
                                Text("\(env.hostCPUCores) núcleos • \(env.hostMemoryGB) GB RAM")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                    }

                    GroupBox("Dependências de Virtualização") {
                        VStack(spacing: 10) {
                            checkRow(
                                title: "qemu-system-aarch64",
                                ok: env.qemuSystemPath != nil,
                                detail: env.qemuSystemPath ?? "Não encontrado (obrigatório)"
                            )
                            Divider()
                            checkRow(
                                title: "qemu-img",
                                ok: env.qemuImgPath != nil,
                                detail: env.qemuImgPath ?? "Não encontrado (obrigatório)"
                            )
                            Divider()
                            checkRow(
                                title: "swtpm (Emulador TPM 2.0)",
                                ok: env.swtpmPath != nil,
                                detail: env.swtpmPath ?? "Não encontrado (recomendado para Windows 11)"
                            )
                            Divider()
                            checkRow(
                                title: "edk2-aarch64-code.fd (Firmware UEFI)",
                                ok: env.uefiFirmwarePath != nil,
                                detail: env.uefiFirmwarePath ?? "Não encontrado (instalado junto com o QEMU)"
                            )
                            Divider()
                            checkRow(
                                title: "hdiutil (Provisionamento ISO)",
                                ok: env.hdiutilPath != nil,
                                detail: env.hdiutilPath ?? "Não encontrado"
                            )
                        }
                        .padding(8)
                    }

                    GroupBox("Instalação via Homebrew") {
                        VStack(alignment: .leading, spacing: 10) {
                            if env.qemuSystemPath == nil || env.qemuImgPath == nil {
                                HStack(spacing: 12) {
                                    Button {
                                        viewModel.installQEMUViaBrew()
                                    } label: {
                                        Label(
                                            viewModel.isInstallingQEMU ? "Instalando QEMU..." : "Instalar QEMU via Homebrew",
                                            systemImage: "arrow.down.app"
                                        )
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(viewModel.isInstallingQEMU)

                                    if viewModel.isInstallingQEMU {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                }
                            }

                            if !viewModel.brewInstallLogs.isEmpty {
                                ScrollView {
                                    Text(viewModel.brewInstallLogs)
                                        .font(.system(.caption, design: .monospaced))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(8)
                                }
                                .frame(height: 140)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(Color.primary.opacity(0.08))
                                )
                            }

                            Text("Ou execute o comando abaixo no Terminal para instalar o QEMU e o emulador TPM 2.0:")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack {
                                Text(env.recommendedBrewCommand)
                                    .font(.system(.body, design: .monospaced))
                                    .textSelection(.enabled)
                                Spacer()
                                Button {
                                    viewModel.copyToClipboard(env.recommendedBrewCommand)
                                    localState.copiedCommand = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                        localState.copiedCommand = false
                                    }
                                } label: {
                                    Label(localState.copiedCommand ? "Copiado!" : "Copiar", systemImage: localState.copiedCommand ? "checkmark" : "doc.on.doc")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(10)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.primary.opacity(0.08))
                            )
                        }
                        .padding(8)
                    }
                }
                .padding(20)
            }

            Divider()

            HStack {
                Button {
                    viewModel.refreshEnvironment()
                } label: {
                    Label("Reverificar Ambiente", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Fechar") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: 560)
    }

    private func checkRow(title: String, ok: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? .green : .red)
                .font(.body)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            Spacer()
        }
    }
}
