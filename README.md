<p align="center">
  <img src="docs/assets/logo.png" alt="WinMac VM Logo" width="128" style="border-radius: 26px;" />
</p>

# WinMac VM — Windows 11 e Linux ARM64 no Mac Apple Silicon

[![CI & Release](https://github.com/professor-rafael-selvagio/winmac-vm/actions/workflows/ci-release.yml/badge.svg)](https://github.com/professor-rafael-selvagio/winmac-vm/actions/workflows/ci-release.yml)

**Autor:** Professor Rafael Selvagio  
**Repositório:** [professor-rafael-selvagio/winmac-vm](https://github.com/professor-rafael-selvagio/winmac-vm)  
**Página do Projeto:** https://professor-rafael-selvagio.github.io/winmac-vm/  
**Instalador macOS (Apple Silicon):** [Baixar WinMacVM-1.2.0-arm64.dmg](https://github.com/professor-rafael-selvagio/winmac-vm/releases/download/v1.2.0/WinMacVM-1.2.0-arm64.dmg)

O **WinMac VM** é um aplicativo nativo para macOS (Apple Silicon) desenvolvido em **Swift e SwiftUI** para criar, gerenciar e executar máquinas virtuais **Windows 11 ARM64** e **Linux ARM64** (Ubuntu, Debian, Fedora) com aceleração por hardware nativa da Apple (**Hypervisor Framework / HVF**) via **QEMU**, oferecendo disco NVMe, gráficos VirtIO-GPU redimensionáveis, provisionamento automático, servidor WebDAV embutido para pastas compartilhadas, snapshots e compactação de disco QCOW2.

---

## Novidades da v1.2.0

- **Servidor WebDAV em `127.0.0.1` com streaming e suporte completo a `MOVE`/`COPY`/`LOCK`**: transferência de arquivos grandes sem estourar memória e compatibilidade completa com o Explorador de Arquivos do Windows.
- **`PortAllocator` multi-VM**: alocação dinâmica de portas para executar múltiplas VMs simultaneamente sem conflitos de WebDAV ou QMP.
- **Métricas nativas via `proc_pidinfo`**: leitura direta de CPU e memória pelo kernel do macOS, sem depender de processos externos.
- **Logs persistentes, expandir disco na UI e mostrar no Finder**: acompanhe logs salvos em disco, redimensione discos QCOW2 pela interface e abra a pasta da VM no Finder com um clique.
- **Validação SHA-256 no atualizador e licença MIT**: verificação automática de integridade nas atualizações e código licenciado sob MIT.

## Novidades da v1.1

- **Download automático dos drivers VirtIO + instalação automática via `pnputil`**: baixe a ISO `virtio-win.iso` diretamente pelo app e automatize a instalação dos drivers ARM64 no Windows 11.
- **Servidor WebDAV embutido em Swift para pastas compartilhadas**: compartilhe pastas entre o macOS e a VM sem precisar configurar Samba!
- **Atalhos rápidos de teclado QMP**: envie combinações como `Shift+F10`, `Ctrl+Alt+Del` e `Win+R` com um clique diretamente pela interface.
- **Monitoramento de CPU/RAM em tempo real + Compactação de disco QCOW2**: acompanhe o consumo de recursos da VM ao vivo e recupere espaço em disco compactando imagens `.qcow2`.
- **Presets para Windows 11 ARM64 e Linux ARM64**: perfis prontos otimizados para **Windows 11 ARM64**, **Ubuntu**, **Debian** e **Fedora**.
- **Bundle unificado `WinMac VM.app` + CI/CD automático no GitHub Actions (`macos-15`)**: empacotamento padronizado em `WinMac VM.app` com testes automatizados e publicação de releases DMG + SHA-256.

---

## Recursos e Arquitetura

O projeto foi estruturado de forma modular em SwiftPM com quatro módulos principais:

- **`VMCore`**: modelos de configuração (`VMConfig`, `VMState`), persistência JSON em *Application Support* e detecção automática de ambiente (`EnvironmentChecker`).
- **`HypervisorBridge`**: integração completa com o motor de virtualização:
  - **QEMU (`qemu-system-aarch64`) + Apple Silicon HVF (`-accel hvf`)** para execução nativa de CPU ARM64 sem emulação lenta.
  - **Firmware UEFI EDK2** com armazenamento de variáveis NVRAM.
  - **Disco NVMe** sobre imagem virtual **QCOW2** com suporte nativo a **Snapshots QCOW2** (criar, restaurar e remover pontos de restauração) e **compactação de disco**.
  - **Rede VirtIO (`virtio-net`) + Rede USB** para conectividade imediata durante e após a instalação do sistema operacional.
  - **Vídeo VirtIO-GPU** com janela Cocoa redimensionável (`zoom-to-fit=on`) para adaptação fluida à tela do Mac.
  - **Servidor WebDAV embutido em Swift** para compartilhamento de pastas (macOS ↔ VM) sem necessidade de Samba.
  - **Controle de ciclo de vida e atalhos de teclado via QMP (QEMU Machine Protocol)** (`Shift+F10`, `Ctrl+Alt+Del`, `Win+R`).
- **`WindowsProvisioner`**: presets inteligentes de alocação de recursos para **Windows 11 ARM64** e **Linux ARM64** (Ubuntu, Debian, Fedora), download automático de drivers VirtIO, geração de **`autounattend.xml`** (com instalação automática via `pnputil`) e criação de disco auxiliar via `hdiutil`.
- **`WindowsForMacApp`**: interface nativa em **SwiftUI** (`WinMac VM.app`) com barra lateral de VMs, assistente de criação passo a passo, controles de energia (Iniciar, Pausar, Desligar, Parar), atalhos rápidos QMP, monitoramento de CPU/RAM em tempo real, gerenciamento de snapshots/compactação, logs em tempo real e diagnóstico do ambiente.

---

## Pré-requisitos

1. **Mac com Apple Silicon** (M1, M2, M3, M4 ou superior) rodando **macOS 14.0 (Sonoma)** ou mais recente.
2. **Xcode Command Line Tools** (para compilar com Swift):
   ```bash
   xcode-select --install
   ```
3. **Homebrew** com **QEMU**:
   ```bash
   brew install qemu
   ```
   *(Opcional)* Caso deseje emulação de TPM 2.0 via `swtpm`:
   ```bash
   brew install swtpm
   ```
4. **ISO do sistema operacional ARM64**:
   - **Windows 11 ARM64**: imagem oficial de instalação no site da Microsoft.
   - **Linux ARM64**: imagens oficiais ARM64 de **Ubuntu**, **Debian** ou **Fedora**.
5. **ISO de drivers VirtIO (`virtio-win.iso`) — para Windows 11**:
   - Pode ser baixada automaticamente pelo próprio **WinMac VM** e instalada automaticamente via `pnputil`.

---

## Instalação Rápida (Recomendado)

### Opção 1 — Via Homebrew Cask (sem aviso do Gatekeeper + instala QEMU automaticamente)

```bash
brew install --cask --force professor-rafael-selvagio/winmac-vm/winmac-vm
```

### Opção 2 — Instalador `.dmg` direto

1. Baixe [WinMacVM-1.2.0-arm64.dmg](https://github.com/professor-rafael-selvagio/winmac-vm/releases/download/v1.2.0/WinMacVM-1.2.0-arm64.dmg) e arraste `WinMac VM.app` para a pasta **Aplicativos**.
2. Como este é um projeto open-source sem notarização paga Apple Developer, na primeira abertura o macOS pode exibir o alerta do Gatekeeper. Para liberar uma única vez:
   - Vá em **Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim**, **ou**
   - Execute no Terminal:
     ```bash
     xattr -cr "/Applications/WinMac VM.app"
     ```

---

## Como compilar a partir do código-fonte

A partir da raiz do repositório, execute o script de build para compilar e empacotar o aplicativo macOS:

```bash
./Scripts/build-app.sh
```

O script executa automaticamente:
1. Compilação em modo release (`swift build -c release`).
2. Montagem do bundle unificado `dist/WinMac VM.app` com `Info.plist` e ícone `AppIcon.icns`.
3. Assinatura local (`ad-hoc`) com o entitlement `com.apple.security.hypervisor` habilitado.
4. Validação da assinatura e dos entitlements aplicados.

Para abrir o aplicativo:

```bash
open "dist/WinMac VM.app"
```

Para gerar o instalador `.dmg` e o checksum `.sha256`:

```bash
./Scripts/build-dmg.sh
```

---

## Passo a passo: Criando e configurando sua VM

### 1. Criar a máquina virtual no Assistente
1. Abra o **WinMac VM** (`open "dist/WinMac VM.app"`).
2. Clique em **Nova VM** para abrir o assistente de criação.
3. Escolha o preset de sistema operacional (**Windows 11 ARM64** ou **Linux ARM64** — Ubuntu, Debian, Fedora) e ajuste CPU, RAM e tamanho do disco NVMe QCOW2.
4. Selecione a **ISO ARM64** do sistema desejado.
5. *(Para Windows 11)* Utilize o **download automático da ISO VirtIO (`virtio-win.iso`)** e habilite o provisionamento automático (`autounattend.xml` com instalação via `pnputil`).
6. *(Opcional)* Selecione uma pasta do seu Mac para compartilhar via **servidor WebDAV embutido em Swift**.
7. Conclua o assistente e clique em **Iniciar**.

### 2. Instalar o sistema operacional
1. Na tela de boot UEFI, pressione qualquer tecla quando aparecer `Press any key to boot from CD or DVD...`.
2. Como o disco principal utiliza o controlador **NVMe**, o instalador reconhece o disco virtual diretamente sem exigir drivers de armazenamento extras.
3. Se precisar abrir o Prompt de Comando durante a instalação do Windows, use o botão de atalho rápido QMP **`Shift+F10`** na barra da VM (além de **`Ctrl+Alt+Del`** e **`Win+R`**).

### 3. Drivers VirtIO ARM64 (`pnputil`)
Com o provisionamento automático ativado, os drivers VirtIO ARM64 são instalados automaticamente via `pnputil`. Caso prefira instalar manualmente no Windows 11:

1. Abra o **Prompt de Comando** ou **PowerShell** como **Administrador**.
2. Identifique a letra da unidade da ISO VirtIO (geralmente `D:` ou `E:`) e execute:
   ```cmd
   pnputil /add-driver E:\*.inf /subdirs /install
   ```
3. Reinicie o Windows 11 para ativar a placa de rede VirtIO e o driver gráfico **VirtIO-GPU** com janela redimensionável (`zoom-to-fit=on`).

### 4. Acessar pastas compartilhadas do Mac (WebDAV embutido)
O **WinMac VM** inclui um **servidor WebDAV nativo em Swift** — sem precisar instalar ou configurar Samba:

- Ative o compartilhamento de pasta nas configurações da VM e conecte a unidade de rede pelo endereço WebDAV exibido no app (ou acesse via Explorador de Arquivos / `net use` no Windows, ou gerenciador de arquivos no Linux).

---

## Snapshots, Monitoramento e Compactação QCOW2

- **Monitoramento em tempo real:** acompanhe o uso de **CPU e RAM** da VM diretamente na interface do WinMac VM.
- **Snapshots QCOW2:** crie, restaure e remova pontos de restauração antes de atualizar o sistema ou testar novos softwares.
- **Compactação de disco QCOW2:** recupere espaço livre no SSD do Mac compactando imagens `.qcow2` diretamente pela interface quando a VM estiver desligada.

---

## CI/CD no GitHub Actions

O repositório conta com pipeline automatizado em [`.github/workflows/ci-release.yml`](.github/workflows/ci-release.yml) executando em runners **`macos-15`**:

- **CI (`test`)**: compila (`swift build`) e executa todos os testes (`swift test`) em pushes para `main` / `feat/**` e em pull requests.
- **Release (`release`)**: ao publicar uma tag `v*`, gera o bundle `WinMac VM.app`, empacota o `.dmg` + `.sha256` e publica automaticamente o GitHub Release com notas geradas.

---

## Recomendações de Performance

### Macs com 8 GB de RAM
- **RAM da VM:** Aloque **4 GB** (`4096 MB`) para evitar swap excessivo no macOS.
- **CPUs:** Aloque **4 núcleos**.
- **Dica:** Feche aplicativos pesados no macOS enquanto utiliza a VM e mantenha efeitos visuais reduzidos no Windows.

### Macs com 16 GB+ de RAM
- **RAM da VM:** Aloque **8 GB** (`8192 MB`) em Macs de 16 GB, ou **12–16 GB** em Macs de 24 GB / 32 GB+.
- **CPUs:** Aloque **6 a 8 núcleos** (ou metade a dois terços dos núcleos totais do Apple Silicon).
- **Armazenamento:** Mantenha os discos `.qcow2` no SSD interno do Mac para máximo desempenho de leitura e escrita NVMe.

---

## Autor

Desenvolvido por **Professor Rafael Selvagio** — projeto open-source **`winmac-vm`**.
