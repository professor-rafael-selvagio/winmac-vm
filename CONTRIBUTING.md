# Guia de Contribuição

Obrigado pelo interesse em contribuir com o **WinMac VM**! Todo tipo de contribuição — correções de bugs, melhorias de desempenho, documentação ou novas funcionalidades — é bem-vindo.

## Pré-requisitos

Para compilar e testar o projeto localmente, você precisa de:

- **Mac com Apple Silicon** (M1, M2, M3 ou M4).
- **macOS 14 (Sonoma)** ou superior.
- **Swift / Xcode Command Line Tools** (`xcode-select --install`).
- **QEMU** instalado (por exemplo, via Homebrew: `brew install qemu`).

## Comandos Principais

```bash
# Compilar o projeto
swift build

# Executar a suíte de testes
swift test

# Gerar o aplicativo (.app)
./Scripts/build-app.sh

# Gerar o instalador (.dmg)
./Scripts/build-dmg.sh
```

## Fluxo para Pull Requests

1. Faça um **fork** do repositório e crie uma branch a partir da `main`:
   ```bash
   git checkout -b feat/minha-melhoria
   ```
   Prefixos recomendados: `feat/`, `fix/`, `docs/`, `chore/`, `refactor/`.
2. Faça alterações focadas e mantenha o código seguindo o estilo já adotado no repositório.
3. Adicione ou atualize testes sempre que alterar comportamento existente ou introduzir nova lógica.
4. Garanta que a compilação e os testes passem localmente:
   ```bash
   swift build && swift test
   ```
5. Atualize a documentação (como `CHANGELOG.md` ou `README.md`) se a mudança impactar usuários ou contribuidores.
6. Abra o **Pull Request** descrevendo claramente:
   - O problema resolvido ou a funcionalidade adicionada.
   - Como testar a mudança.
   - Capturas de tela, caso haja alteração visual na interface.

## Diretrizes de Segurança e Privacidade

- Nunca inclua credenciais, tokens, chaves privadas ou caminhos pessoais nos commits.
- Não relaxe o isolamento de rede (`127.0.0.1`) nem proteções de caminho do servidor WebDAV sem justificativa técnica revisada.
- Para reportar vulnerabilidades, siga as instruções em [SECURITY.md](SECURITY.md).

## Licença

Ao contribuir com este projeto, você concorda que suas contribuições serão licenciadas sob os termos da [Licença MIT](LICENSE).
