# Política de Segurança

A segurança do **WinMac VM** e dos dados dos usuários é uma prioridade. Este documento descreve quais versões recebem suporte de segurança, como reportar vulnerabilidades e os principais mecanismos de proteção da arquitetura.

## Versões Suportadas

| Versão | Suporte de Segurança |
| :--- | :--- |
| `1.2.x` | :white_check_mark: Suportada |
| `< 1.2.0` | :x: Não suportada |

Recomendamos manter o aplicativo sempre atualizado para a versão `1.2.x` mais recente.

## Como Reportar uma Vulnerabilidade

**Não abra uma issue pública** para reportar falhas de segurança.

Caso identifique uma vulnerabilidade, por favor reporte de forma responsável:

1. Utilize o recurso **Private Vulnerability Reporting** na aba **Security** do repositório no GitHub (quando disponível), ou entre em contato diretamente com o mantenedor (**Professor Rafael Selvagio**).
2. Inclua na descrição:
   - Tipo de vulnerabilidade e possível impacto.
   - Passos detalhados para reproduzir o problema (ou prova de conceito).
   - Versão do WinMac VM, versão do macOS, chip Apple Silicon e versão do QEMU.
   - Logs relevantes (se aplicável), sem incluir dados pessoais ou segredos.

### Prazo de Resposta
- Confirmação inicial do recebimento: até **48 horas**.
- Avaliação técnica e plano de correção: até **7 dias úteis**.
- Avisos públicos somente após a disponibilização da correção.

## Arquitetura de Segurança

O **WinMac VM** adota medidas defensivas por padrão:

- **Isolamento do WebDAV em Loopback (`127.0.0.1`)**: o servidor WebDAV integrado escuta exclusivamente na interface local `127.0.0.1`, impedindo o acesso a partir da rede local ou externa.
- **Proteção anti-symlink**: requisições WebDAV validam os caminhos resolvidos para bloquear links simbólicos que apontem para fora do diretório compartilhado.
- **Aceleração via Hypervisor Framework (`com.apple.security.hypervisor`)**: a virtualização utiliza o entitlement oficial da Apple para isolamento seguro da VM em nível de hipervisor.
- **Integridade de atualizações (SHA-256)**: o atualizador valida o hash SHA-256 dos arquivos baixados antes de prosseguir com a instalação.
- **Alocação dinâmica de portas (`PortAllocator`)**: reduz riscos de conflito e exposição acidental entre múltiplas VMs.
- **Logs locais**: registros de execução são armazenados localmente em `~/Library/Logs/WinMacVM/` e não são enviados para servidores externos.
