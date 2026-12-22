# Plano de Execução — WinMac VM

**Autor:** Professor Rafael Selvagio

## 1. Resumo do Plano

### Objetivo e Arquitetura Escolhida
Desenvolver um aplicativo macOS nativo em **Swift + SwiftUI** para Macs Apple Silicon (`arm64`) capaz de virtualizar o **Windows 11 ARM64** com alto desempenho, aceleração nativa de CPU e configuração simplificada.

- **Motor de Virtualização:** **QEMU (`qemu-system-aarch64`)** com aceleração de hardware nativa da Apple (`-accel hvf` / `Hypervisor.framework`), firmware **UEFI (EDK2)**, disco **NVMe (QCOW2)**, **VirtIO-GPU** (`zoom-to-fit=on`), **Rede VirtIO + Rede USB** e suporte opcional a **`swtpm`** (TPM 2.0 virtual).
- **Por que QEMU + HVF em vez de `Virtualization.framework` puro?** O `Virtualization.framework` da Apple ainda impõe barreiras para Windows 11 ARM64 (controle avançado de dispositivos VirtIO, snapshots QCOW2, drivers gráficos e integração flexível de pastas). QEMU + HVF entrega virtualização nativa de CPU com compatibilidade completa para Windows 11 ARM64.
- **Stack:** Swift 6 / SwiftPM + SwiftUI + AppKit (`NSViewRepresentable` / Cocoa display) + QMP (QEMU Machine Protocol via Unix socket) + `hdiutil` para imagem de provisionamento (`autounattend.xml` + scripts pós-instalação).

### Visão Geral de Prazos e Tokens

| Fase | Entrega Principal | Prazo (com IA) | Tokens Estimados (Input + Output) |
| :--- | :--- | :--- | :--- |
| **Fase 0** | Setup do projeto SwiftPM, verificação de QEMU e entitlements | 0,5 dia (2–3h) | 40k – 80k |
| **Fase 1** | Core Engine (`VMCore` + `HypervisorBridge`): discos QCOW2/NVMe, boot UEFI, QMP | 1–2 dias | 150k – 250k |
| **Fase 2** | App SwiftUI: painel de VMs, assistente de criação, console e controles | 2–3 dias | 250k – 450k |
| **Fase 3** | Integração macOS ↔ Windows: pastas compartilhadas, clipboard, áudio e VirtIO-GPU | 2–3 dias | 250k – 400k |
| **Fase 4** | Assistente `WindowsPreset`: ISO Windows 11 ARM64 + VirtIO + `autounattend.xml` | 1–2 dias | 120k – 200k |
| **Fase 5** | Empacotamento `.app`, assinatura com hypervisor entitlement, snapshots e testes | 1–2 dias | 120k – 220k |
| **Total (MVP Funcional)** | **App rodando Windows 11 ARM64 (Fases 0, 1, 2 e 4)** | **4–7 dias** | **~560k – 980k tokens** |
| **Total (Versão Completa)** | **App polido, integrável e empacotado (Fases 0 a 5)** | **8–12 dias** | **~930k – 1,6M tokens** |

---

## 2. Plano Completo de Execução

### Arquitetura Modular (Multiagentes em Paralelo + Fila)

```text
winmac-vm/
├── Package.swift
├── PLANO_EXECUCAO.md
├── TAREFAS.md
├── README.md
├── docs/
│   ├── .nojekyll
│   └── index.html
├── Resources/
│   ├── Info.plist
│   └── WindowsForMac.entitlements
├── Scripts/
│   └── build-app.sh
├── Sources/
│   ├── VMCore/                  # Modelos, persistência JSON, detecção de ambiente
│   ├── HypervisorBridge/        # QEMURunner, QMPClient, DiskManager (QCOW2 + Snapshots), TPMManager
│   ├── WindowsProvisioner/      # WindowsPreset, autounattend.xml, scripts PowerShell, disco FAT32
│   └── WindowsForMacApp/        # Interface SwiftUI completa
└── Tests/
    ├── VMCoreTests/
    ├── HypervisorBridgeTests/
    └── WindowsProvisionerTests/
```

### Estratégia de Execução Multiagentes
- **Fase 0 (Coordenador):** Setup do `Package.swift`, contratos compartilhados (`VMConfig`, `VMState`), verificação de dependências do host.
- **Onda 1 (Paralela — 3 Agentes Simultâneos):**
  - *Agente VMCore:* Persistência (`VMStore`), `EnvironmentChecker` e testes unitários.
  - *Agente HypervisorBridge:* `DiskManager` (QCOW2 + Snapshots), `TPMManager` (`swtpm`), `QEMUArgumentBuilder`, `QMPClient`, `QEMURunner` e testes unitários.
  - *Agente WindowsProvisioner:* `WindowsPreset`, `UnattendGenerator`, `ProvisioningDiskBuilder` e testes unitários.
- **Onda 2 (Em Fila após Onda 1 — 2 Agentes Simultâneos):**
  - *Agente SwiftUI:* App macOS completo (`AppViewModel`, Sidebar, Detalhes/Controles/Logs/Snapshots, Assistente de Criação Windows 11 ARM64, Configurações, Diagnóstico de Ambiente).
  - *Agente Packaging & Docs:* `Info.plist`, `WindowsForMac.entitlements`, `Scripts/build-app.sh` e `README.md`.
- **Fase Final (Coordenador):** `swift build`, `swift test`, geração e assinatura do `dist/WindowsForMac.app`, validação de entitlements com `codesign` e atualização final de `TAREFAS.md`.

### Riscos Técnicos e Mitigações
1. **Performance gráfica no Windows ARM:** Utilizar `virtio-gpu-pci` com janela redimensionável (`zoom-to-fit=on`) + drivers VirtIO ARM64 instalados via `pnputil` garante fluidez e adaptação dinâmica de resolução.
2. **Entitlements macOS:** Assinar com `com.apple.security.hypervisor` para garantir aceleração `-accel hvf` sem cair para emulação lenta.
3. **Dependências externas (QEMU/swtpm):** O app detecta automaticamente os binários via Homebrew (`/opt/homebrew/bin`) e orienta com comando pronto caso faltem.
