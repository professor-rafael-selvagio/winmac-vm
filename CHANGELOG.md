# Changelog

Todas as mudanças notáveis do **WinMac VM** serão documentadas neste arquivo.

O formato segue o padrão [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e o projeto adota [Versionamento Semântico](https://semver.org/lang/pt-BR/).

## [1.2.0] - 2026-12-22

### Adicionado
- **PortAllocator dinâmico** para execução simultânea de múltiplas máquinas virtuais sem conflito de portas.
- **Métricas nativas de desempenho** coletadas via `proc_pidinfo` (uso de CPU e memória em tempo real da VM).
- **Logs persistentes** gravados automaticamente em `~/Library/Logs/WinMacVM/`.
- **Redimensionamento de disco na interface** gráfica (expansão segura da imagem de disco virtual).
- **Ação "Mostrar no Finder"** na interface para abrir diretamente a pasta da VM selecionada.
- **Validação SHA-256 no atualizador** para garantir a integridade dos binários baixados antes da instalação.
- **Pipeline de CI/CD automático para Homebrew Tap** na publicação de novas releases.
- **Governança open-source**: adição de `LICENSE` (MIT), `CHANGELOG.md`, `SECURITY.md`, `CONTRIBUTING.md` e templates de issues em `.github/ISSUE_TEMPLATE/`.

### Alterado
- **Servidor WebDAV aprimorado**: suporte a streaming de arquivos grandes e operações `MOVE`, `COPY` e `LOCK`.

### Segurança
- **Servidor WebDAV restrito a `127.0.0.1`** (isolamento exclusivo em loopback local).
- **Proteção anti-symlink** no WebDAV para impedir travessia de diretórios fora da pasta compartilhada.

## [1.1.3] - 2026-12-10

### Corrigido
- Ajustes de estabilidade no ciclo de inicialização e encerramento das VMs.
- Melhorias no tratamento de erros ao verificar dependências do QEMU.

## [1.1.2] - 2026-11-28

### Corrigido
- Correção de problemas de rede e redirecionamento de portas em reinicializações rápidas.
- Pequenos ajustes de interface e feedback visual durante a criação de VMs.

## [1.1.1] - 2026-11-15

### Corrigido
- Correção na detecção do ambiente Apple Silicon e caminhos padrão do Homebrew.
- Ajustes na persistência das configurações das máquinas virtuais.

## [1.1.0] - 2026-11-01

### Adicionado
- Compartilhamento de arquivos integrado via WebDAV entre macOS e a VM Windows.
- Verificação automática de atualizações do aplicativo.
- Melhorias no assistente de configuração inicial e gerenciamento de snapshots.

## [1.0.0] - 2026-10-15

### Adicionado
- Lançamento inicial do **WinMac VM** para Apple Silicon.
- Interface nativa em SwiftUI para criar, iniciar, pausar e encerrar máquinas virtuais Windows 11 ARM64.
- Aceleração por hardware via Apple Hypervisor Framework (`hvf`) com QEMU.
- Scripts de empacotamento para `.app` e `.dmg`.
