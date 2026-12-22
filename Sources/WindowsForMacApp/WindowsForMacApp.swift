import AppKit
import SwiftUI
import VMCore

@main
struct WindowsForMacApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            NavigationSplitView {
                SidebarView(viewModel: viewModel)
                    .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
            } detail: {
                if let selectedVM = viewModel.selectedVM {
                    VMDetailView(viewModel: viewModel, vm: selectedVM)
                } else {
                    emptyDetailView
                }
            }
            .frame(minWidth: 880, minHeight: 580)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        viewModel.showingUpdateSheet = true
                        viewModel.checkForUpdates(silent: false)
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 14))
                                .padding(2)
                            if viewModel.availableUpdate != nil {
                                Circle()
                                    .fill(Color.blue)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 2, y: -1)
                            }
                        }
                    }
                    .help(
                        viewModel.availableUpdate != nil
                            ? "Nova atualização disponível (\(viewModel.availableUpdate!.tagName)) — clique para atualizar"
                            : "Verificar atualizações do WinMac VM no GitHub"
                    )

                    Button {
                        viewModel.refreshEnvironment()
                        viewModel.showingEnvironmentSheet = true
                    } label: {
                        Label("Ambiente", systemImage: viewModel.environment.isReadyToRun ? "checkmark.seal" : "exclamationmark.triangle")
                    }
                    .help("Verificar dependências do ambiente (QEMU, swtpm, UEFI)")

                    Button {
                        viewModel.showingCreateWizard = true
                    } label: {
                        Label("Nova VM", systemImage: "plus")
                    }
                    .help("Criar nova máquina virtual")
                }
            }
            .sheet(isPresented: $viewModel.showingCreateWizard) {
                CreateVMWizardView(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.showingEnvironmentSheet) {
                EnvironmentSetupView(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.showingUpdateSheet) {
                UpdateSheetView(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.showingSettings) {
                if let selectedVM = viewModel.selectedVM {
                    SettingsSheetView(viewModel: viewModel, vm: selectedVM)
                }
            }
            .onAppear {
                viewModel.checkForUpdates(silent: true)
            }
            .alert(
                "WindowsForMac",
                isPresented: Binding(
                    get: { viewModel.alertMessage != nil },
                    set: { if !$0 { viewModel.alertMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {
                    viewModel.alertMessage = nil
                }
            } message: {
                Text(viewModel.alertMessage ?? "")
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                viewModel.stopAllRunningVMs()
            }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nova VM...") {
                    viewModel.showingCreateWizard = true
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandMenu("Ambiente") {
                Button("Verificar Ambiente...") {
                    viewModel.refreshEnvironment()
                    viewModel.showingEnvironmentSheet = true
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Divider()

                Button("Verificar Atualizações...") {
                    viewModel.showingUpdateSheet = true
                    viewModel.checkForUpdates(silent: false)
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
            }
        }
    }

    private var emptyDetailView: some View {
        VStack(spacing: 16) {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)

            Text("Bem-vindo ao WindowsForMac")
                .font(.title2)
                .fontWeight(.bold)

            Text("Execute o Windows 11 ARM64 no seu Mac com Apple Silicon usando QEMU + HVF nativo.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            HStack(spacing: 12) {
                Button {
                    viewModel.showingCreateWizard = true
                } label: {
                    Label("Nova VM (Windows 11)", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    viewModel.refreshEnvironment()
                    viewModel.showingEnvironmentSheet = true
                } label: {
                    Label("Verificar Ambiente", systemImage: "wrench.and.screwdriver")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}
