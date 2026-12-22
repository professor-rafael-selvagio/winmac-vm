# Lista de Tarefas — WinMac VM

> Atualizado automaticamente conforme o progresso dos agentes.
> Legenda: `[ ]` Pendente | `[~]` Em andamento | `[x]` Concluída

## Fase 0 — Setup e Contratos Compartilhados (Coordenador)
- [x] Criar `PLANO_EXECUCAO.md` com resumo e plano completo
- [x] Criar `TAREFAS.md` para acompanhamento em tempo real
- [x] Verificar ambiente do Mac (Apple Silicon `arm64`, 8 cores, 8 GB RAM, Swift 6.4.2, Homebrew, `hdiutil`, `codesign`; QEMU/swtpm pendentes de instalação via `brew`)
- [x] Estruturar `Package.swift` e contratos compartilhados (`VMConfig`, `VMState`)

## Onda 1 — Módulos Core em Paralelo (3 Agentes Simultâneos)
### Agente 1: `VMCore`
- [x] Implementar `VMStore` (persistência JSON em Application Support)
- [x] Implementar `EnvironmentChecker` (detecção de QEMU, swtpm, EDK2, CPU/RAM)
- [x] Criar testes unitários em `Tests/VMCoreTests/`

### Agente 2: `HypervisorBridge`
- [x] Implementar `DiskManager` (criação/resize QCOW2 + Snapshots)
- [x] Implementar `TPMManager` (gerenciamento do processo `swtpm` e socket)
- [x] Implementar `QEMUArgumentBuilder` (HVF, UEFI, NVMe, VirtIO-GPU, Rede VirtIO + USB, áudio, pastas compartilhadas, QMP)
- [x] Implementar `QMPClient` (Unix socket JSON-RPC para shutdown/pause/status)
- [x] Implementar `QEMURunner` (ciclo de vida da VM e streaming de logs)
- [x] Criar testes unitários em `Tests/HypervisorBridgeTests/`

### Agente 3: `WindowsProvisioner`
- [x] Implementar `WindowsPreset` (cálculo inteligente de recursos para virtualização Windows 11 ARM64)
- [x] Implementar `UnattendGenerator` (`autounattend.xml` Windows 11 ARM64 + bypass MSA + VirtIO)
- [x] Implementar `ProvisioningDiskBuilder` (geração de disco FAT32/ISO via `hdiutil` com scripts pós-instalação)
- [x] Criar testes unitários em `Tests/WindowsProvisionerTests/`

## Onda 2 — Interface SwiftUI e Empacotamento em Paralelo (2 Agentes Simultâneos)
### Agente 4: `WindowsForMacApp` (SwiftUI)
- [x] Implementar `AppViewModel` integrando `VMCore`, `HypervisorBridge` e `WindowsProvisioner`
- [x] Implementar `SidebarView` e `VMDetailView` (Start/Pause/Shutdown/Stop, recursos, pastas, snapshots e logs)
- [x] Implementar `CreateVMWizardView` (fluxo guiado com `WindowsPreset` para Windows 11 ARM64)
- [x] Implementar `EnvironmentSetupView` e `SettingsSheetView`
- [x] Implementar `WindowsForMacApp` (`@main`, comandos de menu e encerramento seguro)

### Agente 5: Empacotamento e Documentação
- [x] Criar `Resources/Info.plist` e `Resources/WindowsForMac.entitlements` (`com.apple.security.hypervisor`)
- [x] Criar `Scripts/build-app.sh` para gerar e assinar `dist/WindowsForMac.app`
- [x] Criar `README.md` com guia passo a passo de instalação do Windows 11 ARM64

## Fase Final — Integração, Build e Verificação (Coordenador)
- [x] Executar `swift build` e corrigir eventuais erros de integração
- [x] Executar `swift test` e validar 100% dos testes passando (24/24 testes nas 3 suítes: `VMCoreTests`, `HypervisorBridgeTests`, `WindowsProvisionerTests`)
- [x] Executar `Scripts/build-app.sh` e verificar `dist/WindowsForMac.app` + assinatura/entitlements (`com.apple.security.hypervisor = true`)
- [x] Revisão final e atualização de `TAREFAS.md`
