# Changelog

Todas as mudanças relevantes do GrandoJ TUI, em ordem inversa. O formato
segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e as
versões seguem [SemVer](https://semver.org/lang/pt-BR/), independentes da
versão da base Neovim (informada ao lado no `--version`).

## [Não lançado]

### Alterado

- Design system do chat lateral de IA: hierarquia limpa no verde
  do GrandoJ, mensagem do usuário em superfície sutil com barra,
  resposta em fluxo de documento, chips de anexo/contexto legíveis
  com remoção, compositor com borda arredondada e placeholder,
  streaming com indicador e cursor, estados de
  login/desligada/Lite/vazio/erro próprios e contraste WCAG AA
  medido nos temas claro, escuro e transparente.

### Adicionado

- Pacotes Linux instaláveis: tarball com `install.sh`/`uninstall.sh`
  idempotentes para qualquer prefixo e pacote `.deb`, ambos com runtime
  completo, página de manual, entrada de desktop, ícone e checksums
  SHA-256 (`scripts/grandoj/package.sh`).
- Pipeline Jenkins do próprio projeto (`Jenkinsfile`): build, testes,
  empacotamento, checksum e smoke de instalação limpa, sem Docker e sem
  segredo embutido.
- Arquivo `VERSION` como fonte única da versão: o binário, a camada Lua,
  os pacotes e este changelog leem ou conferem o mesmo valor.

## [0.1.0-dev]

Primeira versão de desenvolvimento sobre a base Neovim v0.13.0.

### Adicionado

- Binário `grandoj` com runtime, configuração, dados, cache e estado
  próprios, coexistindo com o Neovim instalado.
- Perfis de atalhos IntelliJ (padrão), Vim e híbrido sobre um registro de
  ações, com paleta de ações e pesquisa universal.
- Layout de IDE no terminal: explorador de projeto com clique, abas de
  buffers, temas claro e escuro, painel inferior e tela de abertura.
- LSP e Tree-sitter sob demanda, sem download automático; perfis Java e
  Spring Boot, Angular e TypeScript, Kotlin e KMP e demais linguagens.
- Terminal integrado, tarefas descobertas por tipo de projeto, Git
  integrado, depuração DAP e painel de testes.
- Plugins locais com origem aprovada, SHA-256 conferido e rollback;
  temas e configuração exportável como dados.
- Modo Lite e orçamento de leveza medido para máquina modesta.
- Workspace não confiável por padrão: abrir um repositório não executa
  código dele; confiança explícita e revogável por projeto.
