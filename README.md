<p align="center">
  <img src="docs/assets/logo.png" alt="WinMac VM Logo" width="128" style="border-radius: 26px;" />
</p>

# WinMac VM — Windows 11 no Mac Apple Silicon

**Autor:** Professor Rafael Selvagio  
**Repositório:** [professor-rafael-selvagio/winmac-vm](https://github.com/professor-rafael-selvagio/winmac-vm)  
**Página do Projeto:** https://professor-rafael-selvagio.github.io/winmac-vm/  
**Instalador macOS (Apple Silicon):** [Baixar WinMacVM-1.0.0-arm64.dmg](https://github.com/professor-rafael-selvagio/winmac-vm/releases/download/v1.0.0/WinMacVM-1.0.0-arm64.dmg)

O **WinMac VM** é um aplicativo nativo para macOS (Apple Silicon) desenvolvido em **Swift e SwiftUI** para criar, gerenciar e executar máquinas virtuais **Windows 11 ARM64** com aceleração por hardware nativa da Apple (**Hypervisor Framework / HVF**) via **QEMU**, oferecendo disco NVMe, gráficos VirtIO-GPU redimensionáveis, provisionamento automático, snapshots QCOW2 e compartilhamento de pastas entre macOS e Windows.

---

## Recursos e Arquitetura

O projeto foi estruturado de forma modular em SwiftPM com quatro módulos principais:

- **`VMCore`**: modelos de configuração (`VMConfig`, `VMState`), persistência JSON em *Application Support* e detecção automática de ambiente (`EnvironmentChecker`).
- **`HypervisorBridge`**: integração completa com o motor de virtualização:
  - **QEMU (`qemu-system-aarch64`) + Apple Silicon HVF (`-accel hvf`)** para execução nativa de CPU ARM64 sem emulação lenta.
  - **Firmware UEFI EDK2** com armazenamento de variáveis NVRAM.
  - **Disco NVMe** sobre imagem virtual **QCOW2** com suporte nativo a **Snapshots QCOW2** (criar, restaurar e remover pontos de restauração).
  - **Rede VirtIO (`virtio-net`) + Rede USB** para conectividade imediata durante e após a instalação do Windows.
  - **Vídeo VirtIO-GPU** com janela Cocoa redimensionável (`zoom-to-fit=on`) para adaptação fluida à tela do Mac.
  - **Pastas Compartilhadas** (macOS ↔ Windows) e controle de ciclo de vida via **QMP (QEMU Machine Protocol)**.
- **`WindowsProvisioner`**: presets inteligentes de alocação de recursos (`WindowsPreset`), geração de **`autounattend.xml`** para provisionamento automático do Windows 11 ARM64 e criação de disco auxiliar via `hdiutil`.
- **`WindowsForMacApp`**: interface nativa em **SwiftUI** com barra lateral de VMs, assistente de criação passo a passo, controles de energia (Iniciar, Pausar, Desligar, Parar), gerenciamento de snapshots, logs em tempo real e diagnóstico do ambiente.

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
4. **ISO oficial do Windows 11 ARM64**:
   - Baixe a imagem oficial de instalação do Windows 11 para arquitetura ARM64 no site da Microsoft.
5. **ISO de drivers VirtIO (`virtio-win.iso`) — recomendada**:
   - Necessária para instalar os drivers ARM64 de placa de rede VirtIO e placa de vídeo VirtIO-GPU dentro do Windows 11.

---

## Instalação Rápida (Recomendado)

### Opção 1 — Via Homebrew Cask (sem aviso do Gatekeeper + instala QEMU automaticamente)

```bash
brew install --cask --no-quarantine professor-rafael-selvagio/winmac-vm/winmac-vm
```

### Opção 2 — Instalador `.dmg` direto

1. Baixe [WinMacVM-1.0.0-arm64.dmg](https://github.com/professor-rafael-selvagio/winmac-vm/releases/download/v1.0.0/WinMacVM-1.0.0-arm64.dmg) e arraste `WindowsForMac.app` para a pasta **Aplicativos**.
2. Como este é um projeto open-source sem notarização paga Apple Developer, na primeira abertura o macOS pode exibir o alerta do Gatekeeper. Para liberar uma única vez:
   - Vá em **Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim**, **ou**
   - Execute no Terminal:
     ```bash
     xattr -cr /Applications/WindowsForMac.app
     ```

---

## Como compilar a partir do código-fonte

A partir da raiz do repositório, execute o script de build para compilar e empacotar o aplicativo macOS:

```bash
./Scripts/build-app.sh
```

O script executa automaticamente:
1. Compilação em modo release (`swift build -c release`).
2. Montagem do bundle `dist/WindowsForMac.app` com `Info.plist`.
3. Assinatura local (`ad-hoc`) com o entitlement `com.apple.security.hypervisor` habilitado.
4. Validação da assinatura e dos entitlements aplicados.

Para abrir o aplicativo:

```bash
open dist/WindowsForMac.app
```

---

## Passo a passo: Criando e configurando sua VM Windows 11

### 1. Criar a máquina virtual no Assistente
1. Abra o **WinMac VM** (`open dist/WindowsForMac.app`).
2. Clique em **Nova VM** para abrir o assistente de criação.
3. Escolha o preset de recursos (`WindowsPreset`) adequado ao seu Mac (CPU, RAM e tamanho do disco NVMe QCOW2).
4. Selecione a **ISO oficial do Windows 11 ARM64**.
5. *(Recomendado)* Anexe a **ISO de drivers VirtIO (`virtio-win.iso`)**.
6. *(Opcional)* Selecione uma pasta do seu Mac para compartilhar com o Windows e habilite o provisionamento automático (`autounattend.xml`).
7. Conclua o assistente e clique em **Iniciar**.

### 2. Instalar o Windows 11 ARM64
1. Na tela de boot UEFI, pressione qualquer tecla quando aparecer `Press any key to boot from CD or DVD...`.
2. Como o disco principal utiliza o controlador **NVMe**, o instalador do Windows 11 reconhece o disco virtual diretamente sem exigir drivers de armazenamento extras.
3. Conclua a instalação e aguarde o primeiro carregamento da área de trabalho.

### 3. Instalar os drivers VirtIO ARM64 com `pnputil`
Para habilitar aceleração de vídeo **VirtIO-GPU** (resolução dinâmica e janela redimensionável com `zoom-to-fit=on`) e **Rede VirtIO**, instale os drivers ARM64 da ISO `virtio-win.iso` anexada:

1. No Windows 11, abra o **Prompt de Comando** ou **PowerShell** como **Administrador**.
2. Identifique a letra da unidade da ISO VirtIO (geralmente `D:` ou `E:`) e execute o `pnputil` para instalar os drivers ARM64:
   ```cmd
   pnputil /add-driver E:\NetKVM\w11\ARM64\*.inf /install
   pnputil /add-driver E:\viogpudo\w11\ARM64\*.inf /install
   ```
   Ou, para varrer e instalar todos os drivers compatíveis da ISO de uma só vez:
   ```cmd
   pnputil /add-driver E:\*.inf /subdirs /install
   ```
3. Reinicie o Windows 11. Após reiniciar, o sistema usará a placa de rede VirtIO e o driver gráfico VirtIO-GPU com ajuste automático de janela.

### 4. Acessar pastas compartilhadas do Mac
Para acessar a pasta do macOS compartilhada com a VM dentro do Windows:

- Abra o **Explorador de Arquivos** e digite na barra de endereços:
  ```text
  \\10.0.2.4\qemu
  ```
- Para mapear permanentemente como unidade **`Z:`** via Prompt de Comando ou PowerShell:
  ```cmd
  net use Z: \\10.0.2.4\qemu /persistent:yes
  ```

---

## Snapshots QCOW2

O **WinMac VM** permite criar snapshots diretamente pela interface antes de realizar atualizações do Windows ou instalar softwares pesados:

- **Criar Snapshot:** salva o estado atual do disco `.qcow2`.
- **Restaurar Snapshot:** reverte a VM para o ponto salvo em segundos.
- **Remover Snapshot:** libera espaço removendo estados antigos.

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
