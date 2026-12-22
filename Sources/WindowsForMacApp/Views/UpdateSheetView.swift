import AppKit
import SwiftUI
import VMCore

struct UpdateSheetView: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: viewModel.availableUpdate != nil ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(viewModel.availableUpdate != nil ? .blue : .green)

                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.availableUpdate != nil ? "Atualização Disponível" : "Atualizações do WinMac VM")
                        .font(.title3)
                        .fontWeight(.bold)
                    Text("Versão instalada: v\(viewModel.currentAppVersion)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if viewModel.isCheckingUpdates {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Consultando GitHub Releases...")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    } else if let latest = viewModel.availableUpdate {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(latest.title)
                                    .font(.headline)
                                Spacer()
                                Text(latest.tagName)
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.blue.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.blue)
                            }

                            if !latest.releaseNotes.isEmpty {
                                Text(latest.releaseNotes)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Como atualizar")
                                .font(.subheadline)
                                .fontWeight(.semibold)

                            HStack(spacing: 10) {
                                Button {
                                    viewModel.updateAppViaHomebrew()
                                } label: {
                                    if viewModel.isUpdatingViaBrew {
                                        HStack(spacing: 6) {
                                            ProgressView().controlSize(.small)
                                            Text("Atualizando via Homebrew...")
                                        }
                                    } else {
                                        Label("Atualizar via Homebrew", systemImage: "shippingbox.fill")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(viewModel.isUpdatingViaBrew)

                                Button {
                                    let target = latest.dmgDownloadURL ?? latest.releasePageURL
                                    NSWorkspace.shared.open(target)
                                } label: {
                                    Label("Baixar .dmg", systemImage: "arrow.down.doc")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    } else {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(viewModel.updateStatusMessage ?? "Você já está usando a versão mais recente do WinMac VM (v\(viewModel.currentAppVersion)).")
                                .font(.callout)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if !viewModel.updateBrewLogs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Saída do Homebrew")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundStyle(.secondary)

                            ScrollView {
                                Text(viewModel.updateBrewLogs)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(10)
                            }
                            .frame(height: 140)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding(20)
            }

            Divider()

            HStack {
                Button {
                    viewModel.checkForUpdates(silent: false)
                } label: {
                    Label("Verificar Novamente", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isCheckingUpdates || viewModel.isUpdatingViaBrew)

                Spacer()

                Button("Fechar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 540, height: 440)
        .alert("Atualização Concluída", isPresented: $viewModel.showRelaunchPrompt) {
            Button("Reabrir Agora") {
                viewModel.relaunchApp()
            }
            Button("Depois", role: .cancel) {
                viewModel.showRelaunchPrompt = false
            }
        } message: {
            Text("A nova versão do WinMac VM foi instalada com sucesso. Deseja fechar e reabrir o aplicativo agora?")
        }
    }
}
