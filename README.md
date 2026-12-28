<p align="center">
  <img alt="Logo do GrandoJ TUI" src="assets/grandoj-logo.png" width="220" />
</p>

<h1 align="center">GrandoJ TUI</h1>

<p align="center"><strong>Your terminal. Your IDE.</strong></p>

<p align="center">Uma IDE de terminal leve, com os atalhos de quem vem do IntelliJ e a eficiência de quem vive no Neovim.</p>

<p align="center">
  <img alt="Base Neovim v0.13.0" src="https://img.shields.io/badge/base-Neovim_v0.13.0-14532D?style=flat-square" />
  <img alt="C" src="https://img.shields.io/badge/n%C3%BAcleo-C-14532D?style=flat-square" />
  <img alt="Lua" src="https://img.shields.io/badge/extens%C3%B5es-Lua-14532D?style=flat-square" />
  <img alt="Linux primeiro" src="https://img.shields.io/badge/Linux-primeiro-14532D?style=flat-square" />
</p>

## Sobre

Quem programa em Java ou Angular costuma morar numa IDE pesada: ela conhece o projeto inteiro, refatora com segurança, roda o teste certo com um atalho — e cobra isso em memória, tempo de abertura e uma janela que só funciona no desktop. Quem vai pro terminal ganha leveza e perde quase tudo isso: os atalhos mudam, a navegação vira caça ao arquivo e montar uma configuração decente vira um projeto paralelo.

O GrandoJ TUI existe para fechar essa conta. É uma IDE que roda inteiramente no terminal — inclusive por SSH e dentro do tmux — construída como fork real do código-fonte do [Neovim](https://github.com/neovim/neovim), não como configuração, wrapper ou coleção de plugins. O perfil de atalhos padrão é o familiar ao IntelliJ IDEA (`Ctrl+Shift+N` para abrir arquivo, `Alt+Enter` para correções rápidas, `Shift+F6` para renomear), sem desativar a edição modal: `Esc`, `:w`, `dd`, macros e comandos Ex continuam funcionando, e quem prefere pode trocar para o perfil Vim ou híbrido.

A prioridade de linguagens é Java/Spring Boot e Angular/TypeScript, depois Kotlin e as demais — sempre por servidores LSP e ferramentas do próprio projeto, acionados sob demanda. Abrir um arquivo de texto não sobe JDK, Node nem servidor nenhum. Sem conta, sem telemetria obrigatória, sem Electron, sem navegador embarcado: o editor é um binário nativo com runtime próprio, feito para máquina modesta e para quem trabalha longe da própria mesa.

O GrandoJ TUI é criado e mantido por **João Vitor Prestes Grando**, engenheiro de software.

## Estado atual

O projeto é construído em fases numeradas (GJ01–GJ18), uma por vez, cada uma com testes executados e registro neste README. Hoje:

- **GJ01 concluída** — o baseline do Neovim v0.13.0 foi importado, compilado e verificado; os números estão logo abaixo e o registro completo, na seção da GJ01. Falta só o pipeline Jenkins dessa fase.
- **GJ02 concluída** — o binário `grandoj` (versão `0.1.0-dev`) instala com runtime próprio em `share/grandoj/runtime` e usa diretórios próprios (`~/.config/grandoj`, dados, cache e estado separados), sem ler nem tocar a configuração do Neovim. Os dois convivem na mesma máquina.
- **GJ03 concluída** — núcleo de módulos em Lua com configuração validada e fallback por campo (config errada vira diagnóstico no `:GrandoJHealth`, não editor quebrado), registro de ações com ID estável, modos padrão e Lite, e confiança de workspace com default deny: projeto desconhecido não executa código nenhum sem aprovação explícita e revogável.
- **GJ04 concluída** — layout TUI com sidebar de projeto, painel inferior (terminal, problemas e tarefas), tabline de buffers, statusline própria, paleta flutuante de ações, temas escuro e claro originais com o verde da logo e tela de abertura `GJ_` ao abrir sem arquivo.
- **GJ05 concluída** — perfis de atalhos IntelliJ (padrão), Vim e híbrido sobre o registro de ações, com `:GrandoJKeymap` para trocar sem reiniciar e ajuda de atalhos/conflitos. Edição familiar funciona hoje (salvar, desfazer, copiar/colar, duplicar, comentar, buscar); ações que dependem de LSP, tarefas e debug estão registradas como indisponíveis com a fase dona, sem fingir a feature.
- **GJ06 concluída** — explorador de projeto com root por marcadores, gitignore, status Git, clique do mouse para expandir pastas e abrir arquivos, CRUD com confirmação, refresh automático por watcher, sessões e recentes como dados. Tema claro corrigido de verdade e paleta encolhendo ao filtrar.
- **GJ07 concluída** — pesquisa universal numa entrada só (arquivos fuzzy, conteúdo no projeto com ripgrep ou fallback interno, ações, buffers e recentes agrupados, com preview), substituir no projeto com confirmação por arquivo e histórico de buscas. Símbolos entram com o LSP da GJ08, sem fingir inteligência que ainda não existe.
- **GJ08 concluída** — LSP genérico sobre o cliente upstream com registro extensível de servidores conhecidos por filetype (Java, TypeScript/Angular, Kotlin, Go, Python, Rust, C/C++, C#, PHP, Ruby, Scala, YAML, JSON, Docker, Terraform, Bash, HTML/CSS, XML, Groovy/Jenkinsfile), descoberta no PATH sem download automático, diagnóstico honesto quando o servidor falta, servidor do projeto só em workspace confiável, declaração/referências/renomear com preview/code action/hover/símbolos na pesquisa universal e diagnósticos no painel de problemas. Tree-sitter sob demanda com fallback de sintaxe clássica declarado, pares automáticos, snippets do usuário e detecção ampla de formatos (`.properties`, `.env`, YAML de CI/compose, Dockerfile, Jenkinsfile, TOML, INI, JSON/JSONC, XML, Gradle, Terraform, shell, Makefile/CMake, SQL, GraphQL, Proto, HTTP, Markdown/AsciiDoc, CSV), com comentário correto por formato e máscara opcional de valores do `.env`.
- **GJ09 concluída** — terminal integrado com múltiplas sessões nomeadas (Alt+F12, cwd no root, shell do usuário, fechar com processo rodando pede confirmação) e tarefas descobertas automaticamente por tipo de projeto (Maven/Gradle, scripts npm/pnpm/yarn, Make, Cargo, Go, pytest/Django, Docker/Compose, stages do Jenkinsfile em somente leitura), executadas com argumentos em lista, só em workspace confiável, com painel de saída ao vivo, status com código, cancelamento, erros clicáveis para arquivo:linha e teste do arquivo atual. Shift+F10 roda a tarefa principal.
- **GJ10 concluída** — Java e Spring Boot em profundidade: detecção Maven (wrapper, módulos) e Gradle Groovy/Kotlin DSL (multi-projeto), Spring Boot por dependências/plugins com versão, JDK por `jdk_home`/`JAVA_HOME`/PATH com versão lida do arquivo `release` sem executar código do projeto, jdtls com configuração completa (workspace por projeto no state, settings Java) só em workspace confiável e sem download automático, painel Java com endpoints e beans reconhecidos nas anotações e navegáveis, classe↔teste (`Ctrl+Shift+T`), criar classe/interface/record/enum/teste com pacote correto, organizar imports básico sem LSP, `application*.properties/yml` com perfis, chaves conhecidas e completar, tarefas compile/test/classe/método/`spring-boot:run`/`bootRun` com perfil Spring no env mascarado e erros Maven/javac clicáveis. Módulo lazy: projeto não-Java não paga nada.
- **GJ11 é a próxima** — Angular, TypeScript, Kotlin e demais linguagens.
- **A camada IDE está nascendo, sem fingir o que falta.** Layout, tema, atalhos, explorador, busca universal, LSP genérico, terminal, tarefas e Java/Spring profundo existem e são usáveis hoje; Angular/Kotlin profundos, Git integrado e depuração são as fases seguintes do roadmap — contratos planejados neste documento, não funcionalidades disponíveis. Nada aqui promete o que ainda não foi entregue.

## Como funciona

O núcleo continua sendo o do Neovim em C, com a TUI, a API `vim.*`, buffers, macros, undo/redo e RPC preservados — compatibilidade com o ecossistema existente é requisito, não enfeite. A camada IDE entra em Lua, em módulos pequenos com responsabilidade clara: registro de ações independente da tecla, perfis de keymap, workspace e sessões, explorador, busca, LSP, tarefas, Git e depuração. Menus, paleta de comandos, atalhos e testes chamam as mesmas ações pelo mesmo identificador.

Dois princípios atravessam o desenho inteiro. O primeiro é **baixo consumo medido**: cada fase compara startup, memória e CPU com o baseline registrado, e recurso pesado só carrega quando é usado. O segundo é **segurança desde a fundação**: abrir um repositório não executa código dele — workspace nasce não confiável, e script de projeto, tarefa, plugin local ou servidor LSP configurado pelo projeto só roda depois de confirmação explícita, revogável. Um editor executa código por design; o GrandoJ trata isso como decisão do usuário, não como surpresa.

O detalhamento — objetivos e limites, arquitetura, interface, keymaps, linguagens, matriz de segurança, qualidade e desempenho — está nas seções seguintes deste documento, junto com o roadmap completo.

## Como compilar e rodar hoje

Pré-requisitos de build conforme o [`BUILD.md`](BUILD.md) da base importada (compilador C, CMake e Make ou Ninja; em Linux, as dependências são compiladas pelo próprio build). Comandos executados e verificados na GJ01, em Ubuntu 24.04 x86_64 com GCC 13.3 e CMake 3.28:

```bash
git clone https://github.com/jvpgjava/GrandoJ-TUI.git grandoj-tui
cd grandoj-tui
make -j2 CMAKE_BUILD_TYPE=RelWithDebInfo
./build/bin/grandoj --version
./build/bin/grandoj arquivo.java
cmake --install build --prefix ~/.local
~/.local/bin/grandoj .
```

O `--version` mostra as duas versões: `GrandoJ TUI 0.1.0-dev` e a base `NVIM v0.13.0`. A instalação coloca binário, runtime (`share/grandoj/runtime`), página de manual `grandoj.1` e entrada de desktop próprios — nada por cima do Neovim que você já usa. A configuração fica em `~/.config/grandoj/init.lua`; `NVIM_APPNAME` continua valendo como override deliberado de diretórios.

## Números da GJ01

Medidos sobre a árvore exatamente como importada, build `RelWithDebInfo`, cache quente, na máquina de verificação do baseline:

| Medição | Resultado |
|---|---|
| Inicialização headless limpa | mediana de 14,5 ms (p95 de 17,2 ms, 30 repetições) |
| Memória ociosa | ~11 MiB de RSS |
| Sessão com 100 buffers pequenos | ~20 MiB de RSS |
| Testes unitários upstream | 816 passando, 6 falhas de ambiente, 7 ignorados |
| Testes funcionais (subconjuntos) | idênticos ao baseline da tag |

As 6 falhas unitárias e a de startup são do ambiente de verificação, que roda como root — o Neovim muda comportamento para root de propósito — e se repetem iguais na tag original. A única diferença conhecida da importação é um spec de versão que depende de fixtures binárias não importadas, registrado na GJ01 sem teste desabilitado para escondê-la. São esses números que as próximas fases precisam respeitar: a camada IDE tem orçamento de memória e de startup para caber, não carta branca para gastar.

> **Origem do código:** o GrandoJ TUI parte de um snapshot do código-fonte do
> [Neovim](https://github.com/neovim/neovim) na versão estável **v0.13.0**
> (commit upstream `16d7f0183c8213197910de9c444f7e918d30cf30`, 2026-12-09),
> importado sem o histórico de commits do projeto original. O código dessa
> base é de autoria do projeto Neovim e de seus contribuidores, sob as
> licenças em `LICENSE.txt`, preservadas integralmente; o fato de os commits
> de importação estarem no nome do mantenedor deste repositório não transfere
> essa autoria. O repositório upstream permanece como referência para
> consulta, comparação e sincronização futura. Arquivos que a importação não
> pôde carregar (binários, encodings legados, bit executável) estão listados
> na GJ01, sem exclusão silenciosa.

---

## 1. Objetivos e limites

- Executar inteiramente em um terminal: TUI nativa, inclusive em SSH e tmux.
- Fork verdadeiro do código-fonte do Neovim (base importada por snapshot da tag estável, sem o histórico upstream; ver GJ01), com binário e runtime próprios; não ser apenas uma configuração, wrapper, plugin, distribuição de dotfiles ou frontend gráfico.
- Manter o nome `GrandoJ TUI`, repositório `grandoj-tui`, executável principal `grandoj`; o alias `gj` é opcional e nunca deve sobrescrever comandos existentes.
- Ter identidade visual própria, com organização de uma IDE (projeto, editor, abas, busca, terminal, problemas, Git e depuração), sem copiar a interface, ícones ou recursos proprietários do IntelliJ.
- Suportar keymaps IntelliJ, Vim/Neovim e híbrido; o perfil IntelliJ será o padrão para novos usuários, mas os modos nativos de edição continuarão disponíveis.
- Preservar compatibilidade com APIs `vim.*`, comandos Ex, plugins, buffers, macros, registros, undo/redo, TUI, RPC e comportamento upstream sempre que possível.
- Instalação autocontida em relação ao Neovim: o usuário não precisa instalá-lo separadamente. Compiladores, SDKs, Git, servidores LSP, adaptadores DAP e ferramentas de projeto são dependências opcionais ou específicas de linguagem, instaladas com consentimento.
- Operar localmente, sem backend obrigatório, conta, telemetria obrigatória, Electron, navegador embarcado, servidor web, framework GUI ou JVM para a interface.
- Suportar Linux primeiro, depois macOS e Windows nativo (Windows Terminal/ConPTY). WSL é compatibilidade adicional, não substituto obrigatório do Windows nativo.
- Não tentar implementar todos os recursos do IntelliJ nem igualar seu analisador semântico proprietário. Recursos semânticos dependem dos servidores e ferramentas disponíveis.
- Priorizar Java/Spring Boot e Angular/TypeScript; depois Kotlin e demais linguagens. Não impor dependências dessas linguagens a quem edita texto simples.
- Manter os documentos e manuais upstream exigidos por licença e manutenção. Para o planejamento próprio, usar este README; não adicionar AGENTS.md, CLAUDE.md, prompts ou arquivos Markdown de contexto de IA.

## 2. Arquitetura

### 2.1 Stack

| Tecnologia | Aplicação |
|---|---|
| C (dialeto e estilo adotados pelo upstream) | Núcleo, TUI, integração com sistema e API |
| Lua / LuaJIT | Recursos IDE, política de inicialização, ações, keymaps, personalização |
| CMake + Ninja/Make | Build e instalação nativos |
| libuv e dependências upstream | I/O, processos/event loop, temporizadores |
| Tree-sitter | Parsing incremental e destaque sintático |
| Language Server Protocol | Autocomplete, diagnósticos, navegação, símbolos, refatoração e formatação |
| Debug Adapter Protocol | Depuração por adaptadores específicos de cada linguagem |
| Git e ripgrep | Integração com versionamento e busca; invocação de processos com argumentos explícitos |
| Ferramentas de testes upstream, GCC/Clang/MSVC conforme suporte | Testes unitários, funcionais, compilação e análise estática |
| Jenkins | CI/CD sugerido, agentes Linux/macOS/Windows; sem Docker no início |

Fixar uma versão **estável** do Neovim e o SHA exato que a originou. Não partir de uma nightly experimental por conveniência. Validar a documentação, o sistema de build, o compilador, as versões de Lua e os plugins contra esse SHA; não presumir que instruções do branch master se aplicam a todos os releases.

Não trocar C por Rust, CMake por outro build ou LuaJIT por outra VM nesta fase. Não adicionar banco de dados, framework assíncrono separado ou nova linguagem sem evidência de necessidade. Usar mecanismos existentes de persistência do editor, arquivos estruturados pequenos e APIs upstream; SQLite é uma opção futura, condicionada a benchmarks.

### 2.2 Visão interna

```mermaid
flowchart TD
  T[Terminal local ou SSH / tmux] --> U[TUI GrandoJ]
  U --> A[Acoes e keymaps]
  A --> M[Modulos IDE em Lua]
  M --> N[API e nucleo Neovim em C]
  N --> T
  M --> P[Gerenciador de projetos e sessoes]
  M --> L[Cliente LSP e Tree-sitter]
  M --> D[Cliente DAP e tarefas]
  M --> G[Git e busca]
  M --> F[Configuracao e confianca]
  L --> S[Language servers opcionais]
  D --> R[Adaptadores e processos externos]
  G --> E[Executaveis Git e ripgrep]
```

Separação modular pragmática: módulos de produto em Lua acessam o núcleo pelas APIs estáveis; operações externas passam por adapters explícitos para filesystem, subprocessos, LSP, DAP e storage. A TUI apresenta estado e dispara ações, sem implementar lógica de negócio de busca, execução ou Git. Evitar uma camada de abstração para cada função. Alterações em C devem ser pequenas, justificadas e cobertas por testes.

O núcleo do Neovim não será reestruturado para encaixar uma arquitetura artificial. Não renomear em massa `nvim_`, `vim.*`, `NVIM_*`, `src/nvim` ou símbolos RPC: isso quebra compatibilidade e torna o fork difícil de atualizar. O nome comercial, binário e defaults serão distintos, mas a API upstream permanecerá estável.

### 2.3 Estrutura proposta no fork

```text
grandoj-tui/
├── README.md                      # este documento e progresso
├── LICENSE.txt                    # preservar licenças e notices upstream
├── CMakeLists.txt
├── cmake/                         # infraestrutura upstream
├── src/nvim/                      # fonte original Neovim + patches mínimos
│   └── tui/
├── runtime/
│   ├── lua/
│   │   └── grandoj/
│   │       ├── init.lua
│   │       ├── core/              # lifecycle, estado, registro de ações
│   │       ├── config/            # schema, preferências e defaults
│   │       ├── ui/                # painéis, statusline, tabline, popups
│   │       ├── keymaps/           # IntelliJ, Vim, híbrido
│   │       ├── workspace/         # projeto, confiança, sessões
│   │       ├── explorer/
│   │       ├── search/
│   │       ├── editor/
│   │       ├── lsp/
│   │       ├── tasks/
│   │       ├── git/
│   │       ├── debug/
│   │       ├── plugins/
│   │       ├── languages/
│   │       └── health/
│   ├── plugin/                    # bootstrap mínimo (sem I/O pesado)
│   ├── colors/                    # temas GrandoJ
│   └── doc/                       # ajuda técnica :help em .txt, quando necessária
├── test/                          # infraestrutura upstream
│   ├── functional/grandoj/        # suíte nova conforme layout da tag
│   └── unit/                      # testes C quando alterações atingirem o núcleo
├── scripts/grandoj/               # scripts técnicos de build/packaging/benchmark
└── Jenkinsfile
```

Estrutura indicativa, não criar pastas vazias para fases futuras. Preservar os caminhos existentes na tag escolhida. Cada módulo deve ter um responsável claro, API pública pequena, configuração validada e testes. Não criar arquivos MD extras de planejamento.

### 2.4 Independência de instalação

Usar `grandoj` como binário real instalado pelo build, com runtime distribuído junto e caminhos adequados ao sistema. Implementar o app name padrão `grandoj` na inicialização do fork antes de carregar arquivos do usuário, preservando o contrato de `NVIM_APPNAME` como override deliberado. Confirmar tecnicamente como o upstream resolve runtime, app name e paths; não alterar todos os nomes internos.

- Configuração, cache, dados, logs, sockets RPC, ShaDa, swap e histórico do GrandoJ separados dos do Neovim padrão.
- Respeitar XDG no Unix e diretórios locais do Windows, via `stdpath()`. Usuário pode instalar os dois editores e usar ambos.
- Não ler, escrever, migrar ou apagar automaticamente a configuração do Neovim existente. Importação opcional com prévia e backup, nunca por cópia implícita de código não confiável.
- Preservar comportamento dos argumentos upstream, inclusive `--headless`, `--embed`, `--clean`, `-u NONE`, comandos Ex e stdin quando suportados na tag.
- O modo limpo não carrega recursos do GrandoJ nem plugins adicionais; o modo padrão inicializa a IDE; modo leve pode desativar recursos opcionais sem desativar proteções.
- `grandoj .`, `grandoj Main.java`, `grandoj --version`, `grandoj --help` e `grandoj --headless` são contratos desejados; testes da fase GJ02 devem verificá-los.

## 3. Interface e comportamento

```text
┌ GrandoJ ─ File  Edit  Navigate  Code  Run  Git ── projeto ┐
│ PROJECT            │ Main.java          Course.java    │
│ ▾ src              │  1 package br.org.example;        │
│   ▾ main           │  2                                │
│     ▾ java         │  3 public class Main {            │
│       Main.java    │  4     // ...                     │
│ ▾ test             │  5 }                              │
│ pom.xml            │                                   │
├────────────────────┴───────────────────────────────────┤
│ TERMINAL       PROBLEMS       TESTS       DEBUG        │
│ $ ./mvnw clean verify                                 │
│ BUILD SUCCESS                                         │
├────────────────────────────────────────────────────────┤
│ INSERT | main | Java | UTF-8 | 4:18 | LSP              │
└────────────────────────────────────────────────────────┘
```

Ilustração original, não uma interface já implementada. Usar buffers/janelas nativos, extmarks, floating windows e recursos do editor; reconstruir partes da TUI em C somente se APIs existentes não atenderem. Uma única árvore de projeto inicial, abas de **buffers** (não confundir com tabpages), splits reais e painéis sob demanda. Painel inferior alterna terminal, problemas, tarefas, testes e debugger. Layout adaptativo, sem truncar dados importantes, suporta 80x24 e modo compacto; teclado é o meio principal, mouse opcional. UTF-8, caracteres largos, emojis, IME quando o terminal suportar, cores TrueColor com fallback ANSI/ASCII e fonte padrão do terminal; Nerd Font é opcional. Não depender de anúncios, animações, ícones externos, imagens ou fontes proprietárias.

Nomes das ações estáveis, mensagens claras em português e inglês ao longo do roteiro. Erros devem indicar como resolver; informações sensíveis saem dos logs. Operações longas assíncronas com cancelamento e indicador discreto; não bloquear o event loop. Acessibilidade por texto, contraste, navegação por teclado e alternativas ASCII.

## 4. Keymaps: ações independentes da tecla

Separar `ActionRegistry` (ID, descrição, contexto, callback, capability, habilitado) de `KeymapRegistry` (perfil, sequência, prioridade, alternativa). Os mesmos IDs são usados por menus, paleta de comandos, usuário e testes. Expor comandos como `:GrandoJSearch`, `:GrandoJActions`, `:GrandoJKeymap` e `:GrandoJHealth` progressivamente. Usuário pode remover/redefinir bindings sem editar arquivos internos.

| Ação | IntelliJ familiar (Windows/Linux) | Alternativa TUI | Estado atual |
|---|---|---|---|
| Pesquisa universal | Shift duas vezes (somente se detectável) | F4 ou , s | funciona (GJ07) |
| Paleta de ações | Ctrl+Shift+A | , a | funciona |
| Abrir arquivo por nome | Ctrl+Shift+N | , f | pesquisa universal, escopo arquivos (GJ07) |
| Pesquisar texto no projeto | Ctrl+Shift+F | , g | pesquisa universal, escopo conteúdo (GJ07) |
| Substituir no projeto | Ctrl+Shift+H | , h | funciona, com confirmação por arquivo (GJ07) |
| Arquivos recentes | Ctrl+E | , r | pesquisa universal, escopo recentes (GJ07) |
| Salvar | Ctrl+S | :w | funciona |
| Ir para declaração | Ctrl+B | gd | LSP se houver cliente, senão `gd` nativo |
| Encontrar referências | Alt+F7 | gr | funciona com servidor LSP (GJ08) |
| Renomear símbolo | Shift+F6 | , n | funciona com preview, com servidor LSP (GJ08) |
| Formatar | Ctrl+Alt+L | , l | LSP se houver cliente, senão indentação nativa |
| Correções rápidas | Alt+Enter | , c | code action LSP ou diagnóstico |
| Duplicar linha | Ctrl+D | , d | funciona |
| Excluir linha | Ctrl+Y | , x | funciona |
| Comentar linha | Ctrl+/ | , / | funciona |
| Alternar terminal | Alt+F12 | , t | funciona |
| Executar projeto/testes | Shift+F10 | , R | funciona: tarefa principal descoberta (GJ09) |
| Teste do arquivo atual | Ctrl+Shift+F10 | , T | funciona com filtro conhecido da ferramenta (GJ09; Java por classe/método na GJ10) |
| Alternar classe e teste | Ctrl+Shift+T | , j | funciona em Java, oferece criar a contrapartida (GJ10) |
| Painel Java/Spring | Ctrl+Alt+E | , e | endpoints e beans navegáveis (GJ10) |
| Organizar imports Java | Ctrl+Alt+O | , u | básico sem LSP, limite declarado (GJ10) |
| Iniciar debug | Shift+F9 | , D | aguarda GJ13 (debug) |
| Breakpoint | Ctrl+F8 | , b | aguarda GJ13 (debug) |
| Step over / into / out | F8 / F7 / Shift+F8 | , o / , i / , O | aguarda GJ13 (debug) |

As sequências com vírgula valem só em modo normal, para não interceptar digitação. Além da tabela, o perfil IntelliJ aplica edição familiar completa: desfazer `Ctrl+Z`, refazer `Ctrl+Shift+Z`, recortar/copiar/colar `Ctrl+X/C/V` (colar no Visual só no IntelliJ; no híbrido o bloco Visual nativo fica), selecionar tudo `Ctrl+A`, mover linha `Alt+Shift+↑/↓`, buscar `Ctrl+F`, substituir `Ctrl+R`, ir para linha `Ctrl+G`, fechar buffer `Ctrl+F4` e navegar buffers com `Ctrl+Tab`/`Alt+←/→`. `Ctrl+C` só copia no Visual — em Insert, Normal e no terminal integrado não é interceptado. Troca de perfil sem reiniciar com `:GrandoJKeymap intellij|vim|hybrid`, ajuda e conflitos com `:GrandoJKeymap help`, e remapeamento sem editar internos pela opção `keybindings` da configuração (tecla nova ou `false` para remover). Mapeamento do usuário nunca é sobrescrito: colisão vira conflito registrado na ajuda. O perfil IntelliJ deve oferecer edição familiar, inclusive seleção, copy/paste, undo e salvar, sem desativar permanentemente a máquina modal do Neovim. `Esc` continua permitindo sair de Insert/seleção; `:w`, `:q`, `dd`, `yy`, macros e demais comandos funcionam nos modos adequados.

**Não prometer que todas as combinações estarão disponíveis em todos os terminais.** Terminais legados não distinguem várias combinações Ctrl/Shift, pressionar Shift sozinho frequentemente não emite sequência, Ctrl+S pode sofrer controle de fluxo, Alt/F-keys podem ser interceptados pelo sistema, clipboard depende do ambiente e tmux/SSH podem alterar sequências. Usar negociação CSI-u/modifyOtherKeys/kitty conforme suporte upstream; oferecer alternativas sempre. Não mudar configurações globais do terminal do usuário. Não interceptar Ctrl+C, Ctrl+V, Ctrl+Z ou teclas do terminal integrado indiscriminadamente; definir semântica explícita por modo/contexto. macOS deve ter perfil e dicas próprios, sem presumir que Command seja entregue ao TUI.

## 5. Suporte a linguagens e tarefas

| Perfil | Dependências acionadas sob demanda |
|---|---|
| Texto, Markdown, JSON, YAML | Recursos nativos; parsers/LSP opcionais |
| Java / Spring Boot | JDK do projeto, Eclipse JDT LS, Maven/Gradle Wrapper, JUnit, adaptador Java de debug quando configurado |
| TypeScript / Angular | Node e dependências do projeto, TypeScript Language Server, Angular Language Service, scripts do package.json, Vitest conforme projeto, debug adapter compatível |
| Kotlin / KMP | JDK e Gradle Wrapper, servidor Kotlin compatível e validado, testes por alvo |
| Rust | Cargo e rust-analyzer |
| Python | Interpretador/venv selecionado, servidor LSP e pytest |
| C / C++ | clangd, compile_commands.json, CMake e adaptador DAP escolhido |
| Go | gopls, go test e Delve |

**Matriz de suporte atual (GJ10).** O editor não conhece cada framework ou biblioteca — quem conhece é o servidor da linguagem lendo os arquivos do projeto (pom.xml, package.json, angular.json, Cargo.toml e afins). O GrandoJ garante detecção de filetype, root por marcadores, highlight (Tree-sitter quando há parser, sintaxe clássica como fallback), comentário correto e ativação automática do servidor conhecido quando ele já está no PATH; quando falta, o `:GrandoJHealth` diz o que instalar, sem baixar nada sozinho. Servidor configurado pelo projeto (`.grandoj/lsp.json`) só roda em workspace confiável. Java/Spring profundo chegou na GJ10 (detecção Maven/Gradle multi-módulo, Spring por dependências, endpoints/beans por anotação, classe↔teste, criar tipo, properties com perfis e completar, tarefas com filtro classe/método e perfil no env); Angular/Kotlin profundos são a GJ11, sem promessa antecipada.

| Formato/linguagem | Detecção | Highlight | Servidor conhecido |
|---|---|---|---|
| Java / Spring Boot | sim, com detecção de projeto Maven/Gradle, módulos, Spring e perfis | sintaxe clássica (parser não embarcado) | jdtls com configuração completa, só em workspace confiável |
| Kotlin, Scala | sim | sintaxe clássica (parser não embarcado) | kotlin-language-server, metals |
| TypeScript/JavaScript, Angular | sim | sintaxe clássica | typescript-language-server, ngserver |
| Go, Rust, Python, C/C++, C#, PHP, Ruby, Lua | sim | Tree-sitter p/ Lua/C embarcados; clássica nos demais | gopls, rust-analyzer, pyright, clangd, csharp-ls, intelephense, ruby-lsp, lua-language-server |
| `.properties`, `.env`/`.env.*`, INI/CFG, TOML | sim | sintaxe clássica | — (edição e comentário `#`; máscara opcional no `.env`) |
| YAML, docker-compose, GitHub Actions, GitLab CI | sim, por caminho/nome | sintaxe clássica | yaml-language-server |
| Dockerfile/Containerfile, Jenkinsfile | sim | sintaxe clássica | docker-langserver, groovy-language-server |
| JSON/JSONC, XML/pom.xml, Gradle/Kotlin DSL | sim | sintaxe clássica | vscode-json, lemminx |
| Terraform, shell/PowerShell, Makefile/CMake, SQL, GraphQL, Proto, HTTP/REST, Markdown/AsciiDoc, CSV | sim | sintaxe clássica quando upstream tem | terraform-ls, bash-language-server |

Tratar cada linguagem como uma integração independente. Suportar múltiplos projetos e versões de SDK; descobrir ferramentas por configuração/PATH com política de confiança. A versão Java 27 ou Angular 22 de um projeto é escolhida pelo próprio projeto, não imposta globalmente pelo editor. O editor não precisa de Maven, Node ou JDK em execução para abrir um TXT. O Kotlin Language Server não deve ser anunciado como equivalente ao IntelliJ; medir capacidades reais.

LSP inicia apenas em buffers elegíveis de workspace confiável; reaproveitar cliente por root/config/linguagem compatível; impedir duplicação de processos, limitar clientes concorrentes e limpar processos órfãos com encerramento gracioso. Idle shutdown opcional, nunca encerrar compilação/depuração ativa. Diagnósticos, completion, referências, code actions, hover, hints, rename e format respeitam capacidades anunciadas. Não executar `workspace/executeCommand` ou aplicar alterações multifile inesperadas sem análise/consentimento conforme risco.

## 6. Segurança desde a fundação

Um editor executa código local por design. Plugins Lua, scripts de build e servidores LSP podem obter as permissões do usuário: não são sandboxed pelo simples fato de estarem no editor. Nunca afirmar que plugins arbitrários são seguros. O modo de confiança é um controle de execução, não isolamento forte de conteúdo hostil.

| Risco | Controle e verificação obrigatórios |
|---|---|
| Execução automática ao abrir repositório | Workspace não confiável por padrão; abrir/ler/editar permitido; .nvim.lua, exrc, scripts locais, tasks, plugins locais ou LSP configurado pelo projeto só após confirmação explícita; decisão persistida e revogável por root canônico e identidade do conteúdo executável |
| Modelines e arquivos de projeto | Defaults restritivos, não interpretar conteúdo como código; manter proteções upstream; validar opções; evitar confiar só em extensão |
| Injeção de comandos | Usar processos por vetor de argumentos e cwd conhecido (ex.: `vim.system({ ... })` na tag compatível), sem concatenar entrada em shell/Ex; escapar corretamente paths, regex e argumentos; `--` quando suportado; impedir option injection e shell implícito; terminal manual é escolha consciente do usuário |
| Path traversal / symlinks / TOCTOU | Normalização, realpath e política de destino; não seguir links para exclusão/rename fora do workspace sem confirmação; preservar intenção de editar paths externos explicitamente; tratar erros e corridas, operações destrutivas com prévia |
| Terminal escape injection | Sanitizar texto não confiável exibido nos painéis/logs, incluindo títulos, filenames e sequências OSC/CSI; preservar tratamento seguro do terminal nativo; limitar conteúdo e resolver caracteres de controle |
| RPC e IPC | Preferir canal local privado, socket com permissões e directórios seguros; não publicar em interfaces de rede por padrão; não aceitar comandos arbitrários de site/arquivo; RPC Neovim tem poder de executar código e não deve ser usado como fronteira de confiança |
| Segredos | Não registrar tokens, credenciais, env completo, chaves SSH, conteúdo fonte ou código sensível sem opt-in; usar credenciais do SO/SSH Agent/Git credential helper; variáveis/config do ambiente protegidas; não inventar armazenamento criptográfico |
| Rede, plugins e atualizações | Nada de download ou instalação automática de dependência ao abrir um arquivo; confirmação e pin de versão/hash; TLS válido, preferir artefatos assinados quando disponíveis, política de origem, pacote e licença; nunca executar curl pipe shell como update automático |
| Supply chain | Preservar SBOM/notices, scanner de dependências e secrets, lock de plugins/SDKs quando aplicável, revisão de updates e assinaturas de releases |
| DoS e consumo | Limites de leitura/preview, paginação de resultados, filas/tarefas limitadas, regex custosa controlada, timeout/cancelamento de subprocesso, LSP e busca, debounce de eventos, modo large-file, proteção contra saída infinita |
| Perda de dados | Preservar undo, swap e recovery upstream, escrita atômica quando aplicável, detectar modificação externa, proteger buffer sujo, confirmar exclusão, migração e descarte; nunca apagar config do Neovim |
| Git e tasks não confiáveis | Não executar scripts, hooks ou ferramentas externas automaticamente em workspace não confiável; não ativar cred helpers do projeto ou shell hooks inesperados; operações destrutivas com confirmação, especialmente reset/clean/force push |
| IA facultativa | Não embutir API key, não enviar código ou secrets sem consentimento, nunca executar comandos/refatorações automaticamente; considerar prompt injection de documentação/código; visualizar diff; plugin desligado por padrão |

Confiar em workspace é uma decisão do usuário, revogável; mudanças relevantes nos arquivos executáveis de configuração devem invalidar ou reavaliar a confiança. Abrir arquivo simples nunca dispara ações externas sem consentimento devido à inicialização. Garantir que o caminho real e aliases simbólicos não contornem a confiança. Workspace trust deve cobrir modo headless, sessões e reabertura; testes negativos com fixture maliciosa inofensiva e marcador de execução. Não usar configurações do projeto como origem autônoma de binários, comandos, endpoints ou segredos.

Correções de memória em C: sanitizers, análise estática, bounds checks, ownership explícito, limpeza em caminhos de erro, evitar globals mutáveis sem necessidade, fuzz de parsers/entrada TUI quando aplicável. Em Lua, validar handles de buffers/janelas, cancelar timers/autocmds no teardown, usar vim.schedule nas fronteiras corretas, não capturar referências indefinidamente. Usar APIs existentes para clipboard e histórico; não copiar passwords para logs ou cache.

## 7. Qualidade e desempenho

### 7.1 Testes e gates

- Preservar e executar testes upstream. Não alterar ou desabilitar testes para mascarar regressões; divergência intencional necessita teste específico, justificativa e compatibilidade documentadas.
- Testes unitários de ações, estado/config, confiança, keymaps, filtros, serialização, parsing e lógica; testes funcionais headless por APIs e integração com subprocessos; testes TUI por harness upstream/PTY, tamanho de tela, redraw e sequência de teclas; smoke do pacote instalado.
- Nos módulos C alterados: testes unitários/funcionais conforme infraestrutura upstream, ASan/UBSan onde suportado, verificações de concorrência/ciclos de vida e regressões.
- Cobertura proposta: 85% de linhas de código novo e 80% de branches nos módulos Lua/C próprios quando a ferramenta da plataforma medí-los corretamente; 90% de linhas para políticas de confiança, keymaps e lifecycle; todos os fluxos críticos de segurança, dados e falhas com casos positivos e negativos. Medir cobertura por código próprio alterado, sem exigir 85% de todo o fork. Não excluir regras críticas, inventar números ou misturar cobertura Lua com C sem metodologia. Validar luacov/LLVM/GCC ou alternativas antes de estabelecer gate automático. Se uma métrica não for suportada, registrar lacuna e evidência de testes; não declarar cobertura atingida.
- Matriz inicial Linux x64, e Linux ARM64 quando houver agente; ampliar macOS e Windows conforme fases. Validar terminal tradicional e terminal com CSI-u, tmux/SSH, UTF-8, cores reduzidas, caminhos Unicode e espaços, permissões, symlinks, resize e arquivos grandes.
- Formatação e lint: regras clang-format/stylua/luacheck ou checks efetivos da tag selecionada. Sem reformatar todo o upstream. Tarefas/scripts testados com paths especiais e erros de ferramenta.
- Usar fixture local para LSP/DAP e Git em testes determinísticos; complementar com smoke real dos perfis de linguagem em CI. Ferramentas externas não podem substituir testes reais em release.
- Testar operações abandonadas: buffer removido, janela fechada, projeto trocado, processo morto, timeout, cancelamento, saída grande, rede indisponível, falta de ferramenta e fallback.

### 7.2 Metas experimentais de engenharia

Comparar com **a mesma versão upstream do Neovim** e builds equivalentes, em hardware identificado. IntelliJ e VS Code podem ser controles adicionais, não comparação de workloads diferentes. Medir memória do editor e **de toda a árvore de processos** (LSP, DAP, Git, terminal e tarefas), registrar separadamente cada grupo; evitar somar RSS compartilhado como memória exclusiva. Em Linux usar PSS quando disponível, no Windows private working set/commit conforme método, em macOS footprint; declarar métrica e unidade (MiB).

| Cenário em build Release, sem depurador | Meta inicial, a validar |
|---|---|
| Editor aberto, ocioso, sem plugins externos/LSP | Até 60 MiB da aplicação e seus filhos próprios |
| Arquivo de texto pequeno e explorer | Até 100 MiB, sem LSP |
| Sessão com 100 buffers pequenos, sem LSP | Medir contra upstream e reduzir memória ociosa; meta inicial até 150 MiB |
| Inicialização local com cache quente, sem LSP | p95 até 250 ms em máquina de referência documentada |
| Digitação/scroll em arquivo típico | Sem travamentos perceptíveis; medir latência p95 e comparar baseline |
| CPU ociosa | Próxima de zero, meta média < 1% de um núcleo após estabilização |
| Java/Angular/LSP/debug | Consumo variável; quotas configuráveis, evitar servidores duplicados; sem limite falso de 60 MiB |

Definir máquina de teste (ex.: CPU x64 antiga, 2–4 núcleos, 4 GiB RAM, disco e SO anotados), dataset reproduzível de arquivos, número de repetições, mediana/p95, cache frio/quente, tempo de estabilização e pico. Incluir máquina real modesta e, quando possível, condições de RAM restrita; não expor dados privados. Metas não são benchmarks já obtidos. Não anunciar suporte a CPUs/OS obsoletos sem patches de segurança e toolchain compatível.

Reduzir startup, parse e redraw desnecessários; carga preguiçosa por feature/filetype, cache com limite, buscas incrementais, virtualização/paginação do explorer e resultados, watchers limitados/debounced, ignorar .git/node_modules/target/build por padrão em buscas pertinentes, configurável. Não carregar todos os buffers de uma sessão na RAM ao restaurá-la: manter caminhos e estado leve até abrir, sem perder alterações não salvas. Não desativar segurança, recovery ou TLS para atingir números. Não utilizar coleta manual/forçada ou limitação cega de heap para maquiar benchmark. Planejar modo `Lite` com recursos desligáveis, sem travar se o orçamento for excedido.

## 8. Git e commits

- `origin`: `https://github.com/jvpgjava/GrandoJ-TUI.git` (repositório oficial); `upstream`: `https://github.com/neovim/neovim.git` (Neovim oficial). Base importada por snapshot da tag estável **v0.13.0** (SHA upstream `16d7f0183c8213197910de9c444f7e918d30cf30` registrado aqui e na GJ01), **sem o histórico de commits upstream**, por decisão registrada em 2026-12-27. `upstream` permanece como remote de referência para comparação e sincronização; sincronizações futuras são feitas por diff contra a tag/SHA registrados, não por merge de histórico comum. Não fazer push, publicar releases ou criar repositório remoto sem autorização.
- `main`: estável, protegida, revisão e CI; branches curtas `feat/gj03-acao-registry`, `fix/gj08-lsp-shutdown`, `perf/gj14-startup` etc. Um commit = alteração coerente e verificável. Não misturar limpeza massiva, refatorações e features em um único commit.
- Adotar Conventional Commits com mensagem em português, prefixos minúsculos e descrição objetiva. O formato padrão é `tipo: descrição`; escopo opcional `feat(keymaps): ...`. Sem ponto final no título; não inventar alterações. Referenciar fase no corpo quando útil; registrar breaking changes com `!` e rodapé `BREAKING CHANGE:`.
- Preferir termos no particípio conforme solicitação (adicionado, corrigido, ajustado), com concordância adequada. Exemplo realista:

```text
chore: definido baseline estável do Neovim
build: configurado binário independente grandoj
feat: adicionado registro de ações do editor
feat: adicionados atalhos do perfil IntelliJ
feat: implementado explorador de arquivos
fix: corrigido vazamento de processos do servidor LSP
fix: ajustada restauração de sessão com buffers modificados
refactor: separado gerenciamento de estado dos painéis
perf: reduzido carregamento de módulos durante a inicialização
test: adicionados testes de confiança de workspace
docs: atualizada fase GJ05 no README
ci: configurado pipeline de testes no Jenkins
revert: revertida alteração de atalhos incompatível com tmux
```

| Prefixo | Quando usar |
|---|---|
| feat | Funcionalidade do produto |
| fix | Correção de bug ou vulnerabilidade |
| perf | Melhoria medida de desempenho |
| refactor | Mudança estrutural sem alterar comportamento externo |
| test | Novos testes ou melhorias de testes |
| docs | Documentação |
| build | Build, compilação e dependências |
| ci | Pipelines e automação de CI |
| chore | Manutenção técnica |
| style | Formatação sem alteração de comportamento |
| revert | Reversão explícita de alteração |

Antes de commit: `git status --short`, revisar diff staged e não staged, rodar checks aplicáveis, conferir secrets/arquivos temporários. Não usar `git add -A` indiscriminadamente em workspace sujo; incluir somente arquivos intencionais; não sobrescrever contribuições do usuário. Não fazer `git reset --hard`, force push, rebase destrutivo ou limpar arquivos automaticamente. Se fase não passou, não marcá-la concluída. Não criar commits vazios nem commits que afirmem que testes passaram sem evidência.

Manutenção upstream: comparar changelogs/CVEs contra o upstream e testar toda a matriz; como não há histórico comum, atualizações entram por importação de diff da nova tag sobre a base registrada, com revisão arquivo a arquivo do que o GrandoJ alterou. Usar SemVer do GrandoJ independente da versão do Neovim e informar ambas em `--version`. Preservar notices e cumprir as licenças Apache 2.0, Vim e de dependências conforme os arquivos originais; não estender a licença própria sobre arquivos upstream sem direito.

## 9. Roadmap de implementação

Cada fase tem escopo, requisitos, verificação e sugestão de commit. Implementar uma por vez, em ordem das dependências; a sequência GJ01–GJ18 é o caminho recomendado. Não iniciar recursos de fases futuras apenas para preencher a estrutura. Checkboxes abaixo representam entregas comprovadas, não estimativas. O commit sugerido descreve o resultado esperado e deve ser adaptado ao diff real.

### GJ01 — Baseline upstream e ambiente de desenvolvimento [Fundação]

- [x] Importar snapshot da tag estável v0.13.0 do Neovim (SHA registrado), sem histórico upstream, preservando licenças, build e suíte; listar arquivos não importados e o bit executável perdido, sem exclusão silenciosa.
- [x] Registrar a tag, SHA, data, toolchain, SO e dependências selecionados neste README, a decisão de importação sem histórico e a autoria upstream do código-base; configurar remotes sem publicar alterações.
- [x] Compilar localmente sem Docker, executar o binário Neovim original e testes upstream aplicáveis; arquivar logs dos testes.
- [x] Medir baseline de release: tempo de inicialização, memória ociosa, edição de arquivo, CPU, sessão e buffers. Registrar metodologia e resultados.
- [ ] Definir pipeline inicial Jenkins Linux com checkout, compilação, testes e logs; adaptar às APIs da tag.

**Aceite:** baseline original reproduzível, dependências fixadas, licenças preservadas, versão e SHA confirmados, nenhum teste executado omitido no relatório. Se upstream falhar, identificar se é ambiente ou bug antes de alterar o núcleo.

**Registro da GJ01 (2026-12-27):**

- **Base:** snapshot do Neovim **v0.13.0**, commit upstream
  `16d7f0183c8213197910de9c444f7e918d30cf30` (2026-12-09), importado sem o
  histórico de commits do projeto original, em commits por área (infra/build,
  núcleo `src/`, runtime, testes). Código-base de autoria do projeto Neovim e
  de seus contribuidores, licenças em `LICENSE.txt` preservadas integralmente.
- **Importado:** 3.834 arquivos do upstream (3.820 na importação inicial e 14
  traduções `.po` resgatadas, abaixo), mais este README.
- **Não importado, sem exclusão silenciosa:** 77 arquivos binários ou em
  encoding legado que o meio de importação não carrega — 16 fixtures
  `.mpack` de metadados de API, 18 POCs de crash, 9 samples binários, 8 testes
  antigos em latin1, 15 keymaps de runtime em encoding legado, 5 fixtures
  funcionais legadas, 4 ícones do upstream, o dicionário spell compilado
  `en.utf-8.spl` e `runtime/syntax/hollywood.vim`; a CI `.github/` do upstream
  (41 arquivos; a CI deste projeto é Jenkins); `AGENTS.md`, `.mailmap` e
  `.git-blame-ignore-revs`; e o README upstream, substituído por este.
- **Correções da importação:** as 14 traduções `.po` em encoding legado
  (incluindo `pt_BR.po`) foram transcodificadas para UTF-8 a partir do
  charset declarado de cada arquivo, com o cabeçalho atualizado e o conteúdo
  conferido caractere a caractere. Os 25 arquivos executáveis da tag perderam
  o bit `+x` na importação; onde isso afetava teste, o setup dos specs
  `executable`/`exepath` restaura a permissão das fixtures `bin/{true,false,null}`.
  Scripts manuais devem ser chamados pelo interpretador até a fase de
  distribuição tratar o assunto.
- **Ambiente de verificação:** Ubuntu 24.04 x86_64, GCC 13.3, CMake 3.28,
  sem Docker e sem sudo; `ninja` e `gettext` ausentes e não necessários
  (Makefile usa Unix Makefiles; traduções são opcionais no build).
  Dependências bundled fixadas pela tag em `cmake.deps/deps.txt`.
- **Build do estado importado:** `make -j2 CMAKE_BUILD_TYPE=RelWithDebInfo`
  concluído com sucesso; `./build/bin/nvim --version` confirma
  `NVIM v0.13.0`, RelWithDebInfo, LuaJIT 2.1.1795877850. Smoke headless de
  edição e gravação de arquivo executado.
- **Testes no estado importado** (subconjunto; a suíte completa não foi
  executada nesta fase): unitários 816 passaram, 6 falharam e 7 foram
  skipped; funcionais `api/buffer` 189/189, `vimscript/executable` 8
  passaram e 3 skipped, `vimscript/exepath` 3 passaram e 1 skipped,
  `core/startup` 85 passaram e 1 falhou; oldtest de sintaxe com 33 testes
  executados, 2 skipped. As 7 falhas são do ambiente de verificação, que roda
  como root: permissão de arquivo e usuário "root" nos unitários, e modeline
  desligada por padrão para root no funcional de startup. São as mesmas
  falhas do baseline antes da importação.
- **Falha conhecida da importação:** `api/version` teve 5 testes aprovados e
  1 erro de setup, `missing metadata fixture for stable level 0`, porque as
  fixtures `.mpack` não foram importadas. Antes da importação esse spec
  passava 13/13. Correção futura registrada: gerar a fixture em runtime no
  setup do teste. Também conhecidos: `make install` referencia
  `runtime/nvim.png` ausente (ícone próprio entra nas fases de identidade e
  distribuição) e o spell em inglês está sem dicionário compilado.
- **Baseline medido** na máquina de verificação, cache quente, headless,
  RelWithDebInfo: startup mediano de 14,5 ms (`--clean`, 30 repetições, p95
  17,2 ms) e 17,7 ms (default); memória ociosa de aproximadamente 11 MiB de
  RSS; 100 buffers pequenos com aproximadamente 20 MiB de RSS; CPU ociosa de
  0,20% de um núcleo em 5 s. É baseline comparável nesta máquina, não promessa
  das metas da seção 7.2.
- **Pendente da GJ01:** pipeline inicial Jenkins Linux. Próxima fase: GJ02.

**Commit sugerido:** `chore: estabelecido baseline do fork do Neovim`.

### GJ02 — Binário e instalação independente [Fundação]

Depende de GJ01.

- [x] Integrar nome do produto, versão GrandoJ, binário `grandoj`, instalação e runtime próprio com alterações mínimas no build.
- [x] Isolar config/data/cache/state/logs/swap/ShaDa/sockets e resolução de runtime; manter compatibilidade com variáveis de ambiente e override voluntário.
- [x] Implementar bootstrap mínimo em Lua, sem downloads, sem interferir em `--clean`, `-u NONE`, headless/RPC.
- [x] Preservar comandos Vim, API, help e edição de arquivos. Confirmar coexistência com Neovim. Testar execução e argumentos CLI.

**Aceite:** binário instalado abre arquivo e diretório sem precisar de Neovim separado, mostra suas versões, carrega runtime correto, não modifica perfil Neovim; testes headless e upstream passam no âmbito executado. Não usar wrapper como implementação final.

**Commit sugerido:** `build: adicionado executável independente do GrandoJ TUI`.

**Registro da GJ02 (2026-12-27):** binário real `grandoj` pelo build (sem wrapper), versão própria `0.1.0-dev` registrada ao lado da base Neovim v0.13.0 em `--version`; app name padrão `grandoj` em `get_appname()` antes de qualquer arquivo do usuário, com `NVIM_APPNAME` preservado como override; runtime instalado em `share/grandoj/runtime` e resolvido relativo ao executável; manual `grandoj.1` e desktop `org.grandoj.grandoj` próprios; bootstrap Lua mínimo (`runtime/lua/grandoj/init.lua` + `runtime/plugin/grandoj.lua`, sem I/O, fora do `--clean` e do `-u NONE`). Verificação executada: build `RelWithDebInfo` limpo, `cmake --install` em prefix privado, smoke do instalado (`--version`, `--help`, arquivo, diretório, `--headless`, `--clean`, `-u NONE`, override `NVIM_APPNAME`) e isolamento provado com HOME/XDG temporários — config/data/cache/state/logs/swap/ShaDa sob `grandoj`, perfil `nvim` existente intocado. Testes: spec nova `test/functional/grandoj/gj02_spec.lua` 3/3; upstream idêntico ao baseline da GJ01 (unitários 816 passando, 6 falhas de ambiente root, 7 ignorados; api/buffer 189/189; core/startup 85/86 com a mesma falha de modeline/root; executable 8/8; exepath 3/3), com expectativas de caminho/nome dos specs atualizadas para a divergência intencional. Limitações registradas: ícone PNG próprio ainda não versionado nesta fase (a logo oficial transparente está em `assets/grandoj-logo.png` e o ícone em `runtime/grandoj.png`), socket RPC segue o mecanismo upstream sob o app name novo, e Windows/macOS não foram validados nesta fase (Linux primeiro).

### GJ03 — Núcleo de módulos, configuração e ações [Fundação]

Depende de GJ02.

- [x] Criar módulos `grandoj.core`, config, registro de ações e eventos de lifecycle. Config por Lua do usuário na pasta própria, com defaults tipados/validados e erros recuperáveis.
- [x] Registrar ID, descrição, callback, contexto, disponibilidade e atalhos de ações. Evitar duplicação por menu.
- [x] Implementar modos padrão e Lite, comando de saúde e diagnóstico de ferramentas; sem iniciar todos os serviços no startup.
- [x] Implementar baseline de confiança por workspace: default deny para código do projeto, aprovação explícita, revogação e modo somente leitura/edição sem execução automática. Preservar mecanismos upstream de trust.

**Aceite:** abrir projeto não confiável não executa fixture local; configuração inválida usa diagnóstico/fallback; acionamento repetido e lifecycle não duplica autocmds/timers; modo limpo continua isolado.

**Commit sugerido:** `feat: adicionado núcleo de ações, configuração e confiança`.

**Registro da GJ03 (2026-12-27):** módulos `runtime/lua/grandoj/` — `config.lua` com schema tipado (modo padrão/Lite, perfil de keymap, prompt de confiança, recursos opcionais), validação com fallback por campo e erros registrados, carregando `<stdpath config>/grandoj.lua` com erro recuperável; `core/actions.lua` com registro de ações por ID estável validado, descrição, callback, contexto, capability e disponibilidade, duplicado recusado; `workspace/trust.lua` com default deny, root canônico via `fs_realpath` (symlink não contorna a confiança), decisão persistida e revogável pelo mecanismo upstream `vim.secure.trust`; `core/init.lua` com lifecycle idempotente, modos padrão e Lite (Lite desliga recursos opcionais sem tocar nas proteções) e comandos `:GrandoJHealth`, `:GrandoJActions` e `:GrandoJTrust`; `health.lua` somente-leitura, sem executar ferramenta nenhuma. Verificação executada: build `RelWithDebInfo` limpo; spec nova `test/functional/grandoj/gj03_spec.lua` 6/6 (config padrão/Lite, config inválida com fallback e diagnóstico, registro/duplicado/ID inválido/execução de ação, lifecycle repetido sem duplicar autocmds nem ações, comandos, confiança completa); confiança provada com fixture `.nvim.lua` inofensiva com marcador — workspace desconhecido não executou, nem pelo symlink, executou após aprovação explícita e voltou a negar após revogação; smoke externo com HOME/XDG temporários e config inválida subindo em modo padrão com o erro diagnosticado; `--clean` e `-u NONE` sem a camada GrandoJ. Regressão idêntica ao baseline: spec da GJ02 3/3, api/buffer 189/189, core/startup 85/86 (mesma falha de modeline/root), unitários 816 passando, 6 falhas de ambiente root, 7 ignorados. Limitações registradas: o prompt de confiança usa `vim.fn.confirm` (interface rica é da GJ04 em diante), a configuração de keymap é só armazenada até a GJ05 aplicar os perfis, e o diagnóstico de saúde confere presença de ferramentas no PATH sem executá-las. O pipeline Jenkins da GJ01 segue pendente.

### GJ04 — Layout TUI e tema original [MVP]

Depende de GJ03.

- [x] Construir layout com sidebar de projeto, editor central, tabline, statusline, painéis inferiores sob demanda e paleta flutuante.
- [x] Tema escuro/claro próprios, contraste, cores limitadas e fallback sem Nerd Fonts; ícones opcionais.
- [x] Alternar painéis e focos, splits e buffers, resize e modo compacto, layout persistido sem executar scripts de sessão.
- [x] Implementar notificações discretas, menus de ações e estados de carregamento/erro/ausência.

**Aceite:** snapshots/asserções TUI para 80x24, 120x40, 200x60, resize, caracteres largos e cores limitadas; janelas respeitam foco; fechamento de buffer modificado exige decisão, sem travar o editor.

**Commit sugerido:** `feat: implementada interface TUI e temas do GrandoJ`.

**Registro da GJ04 (2026-12-27):** interface em `runtime/lua/grandoj/ui/` sobre buffers e janelas nativos — `theme.lua` com temas `grandoj` (escuro) e `grandoj-light` (claro) em `runtime/colors/`, verde da logo como acento, contraste de texto medido acima de 4,5:1 nos pares principais (Normal escuro 16,5:1, claro 16,3:1, secundário 9,9:1 e 7,6:1) e aproximação cterm para terminais de cores limitadas, sem depender de Nerd Font (ícones `unicode` ou `ascii` por configuração); `layout.lua` com sidebar de projeto em árvore simples do diretório atual (explorador completo é a GJ06), painel inferior alternável entre terminal real, problemas (diagnósticos reais ou estado vazio honesto) e tarefas (estado vazio declarado até a GJ09), tabline de buffers, statusline com modo, arquivo, branch Git lida do `.git/HEAD` sem shell, tipo, encoding, estado LSP sem fingir servidor e posição, foco entre editor/sidebar/painel, layout persistido só como dados JSON no diretório de estado e fechamento de buffer modificado pedindo decisão (salvar, descartar ou cancelar); `palette.lua` com paleta flutuante sobre o registro de ações da GJ03, filtro por texto e execução por teclado; `splash.lua` com a tela de abertura `GJ_` em arte de terminal verde, nome, slogan, versão, ações principais e recentes reais do histórico, somente ao abrir sem arquivo e fora do `--clean`/`-u NONE`. Ações de layout registradas no mesmo registro (`grandoj.layout.*`, `grandoj.palette.open`, `grandoj.theme.toggle`, `grandoj.splash.show`, `grandoj.buffer.close`), comandos `:GrandoJLayout`, `:GrandoJSidebar`, `:GrandoJBottom`, `:GrandoJPalette`, `:GrandoJTheme` e `:GrandoJSplash`, e atalhos provisórios declarados (`<leader>e`, `<leader>t`, `<leader>p`, sem sobrescrever mapeamento do usuário) até os perfis da GJ05. Configuração ganhou `theme`, `splash`, `icons`, `sidebar_width`, `bottom_height` e `layout_restore`, validados com fallback. Verificação executada: build `RelWithDebInfo` limpo; spec nova `test/functional/grandoj/gj04_spec.lua` 8/8 (temas e contraste calculado, layout abre/fecha com foco, tabline/statusline, paleta, splash sem arquivo e some ao editar, compacto 80x24, buffer modificado pede decisão e cancelar mantém, ações sem duplicar); capturas TUI reais em terminal 80x24, 120x40 e 200x60 conferidas visualmente — as capturas pegaram e corrigiram logo do splash sem verde, título da sidebar engolido pela statusline global e statusline cortando o modo em 80 colunas; regressão idêntica ao baseline: specs GJ03 6/6 e GJ02 3/3, api/buffer 189/189, unitários 816 passando, 6 falhas de ambiente root, 7 ignorados. Limitações registradas: sidebar é árvore simples sem gitignore/status (GJ06), painel de tarefas é estado vazio até a GJ09, problemas só mostra diagnósticos já existentes até o LSP da GJ08, e o pipeline Jenkins da GJ01 segue pendente.

**Registro da GJ05 (2026-12-27):** perfis de atalhos em `runtime/lua/grandoj/keymaps/` — `registry.lua` com o KeymapRegistry separado do registro de ações (perfil, sequência, modo/contexto, prioridade e alternativa com vírgula só em modo normal, com `nowait`; remapeamento do usuário por `keybindings` na configuração, tecla nova ou `false` removendo, sem editar internos; troca de perfil sem reiniciar removendo só os mappings do GrandoJ e restaurando o default upstream de signature help no perfil Vim; duplicado no perfil e colisão com mapping do usuário viram conflito registrado, preservando o mapping do usuário), `actions.lua` com as ações de edição e navegação (salvar sem sair do Insert, desfazer/refazer, recortar/copiar/colar com registro do sistema quando houver, selecionar tudo, duplicar/excluir/mover linha, comentar pelo mecanismo nativo, buscar/substituir/ir para linha, fechar e navegar buffers, recentes reais, declaração e formatação com LSP quando houver cliente e equivalente nativo declarado quando não houver, abrir arquivo e pesquisar projeto pelos nativos `:find`/`:grep` até a busca universal da GJ07, e referências/renomear/executar/debug/steps registrados como indisponíveis com a fase dona GJ08/GJ09/GJ13), `profiles.lua` com IntelliJ como padrão (133 mappings), híbrido (135, com `<leader>e/t/p` e bloco Visual nativo preservado) e Vim sem bindings IntelliJ, e `help.lua` com `:GrandoJKeymap [intellij|vim|hybrid|help]`, ajuda flutuante de atalhos, alternativas, conflitos, semântica de `Ctrl+C` (só copia no Visual), `Ctrl+V`, `Ctrl+Z` e `Ctrl+S` com controle de fluxo, Shift duas vezes não detectável e não prometido, detecção honesta de terminal (indícios de CSI-u/modifyOtherKeys, tmux e SSH, sem garantia) e dicas de macOS sem presumir Command no TUI (não validado em Mac). A máquina modal segue intacta nos três perfis (`Esc`, `:w`, `:q`, `dd`, `yy`, macros e registros), e o terminal integrado não é interceptado além de `Alt+F12`. Na mesma entrega, dois defeitos de uso real foram corrigidos: o tema claro agora cobre janela inativa, sidebar, terminal e indentação (`NormalNC`, `Terminal`, `WinBar`, `Whitespace` e `winhighlight` nos painéis — antes o texto da sidebar e do terminal ficava quase branco sobre o fundo claro), e os textos da interface foram acentuados. Verificação executada: build `RelWithDebInfo` com `-j2` limpo; spec nova `test/functional/grandoj/gj05_spec.lua` 10/10 (perfil padrão e alternativas, salvar/desfazer/refazer/seleção/copiar-colar, duplicar/excluir/comentar/mover, modal e troca de perfil sem duplicar com restauração do default upstream, conflito com mapping do usuário, duplicado e remapeamento, terminal não interceptado e ajuda com fallbacks, feature futura indisponível honesta e declaração via `gd`, tema claro em janela inativa e textos acentuados, buscar/ir para linha/navegar buffers) e sessão real em tmux conferindo `Ctrl+/`, alternativa `,/`, macro gravada e executada e a ajuda aberta; capturas TUI 120x40 da ajuda de atalhos, do editor em perfil IntelliJ e do tema claro com sidebar e terminal legíveis; regressão idêntica ao baseline: specs GrandoJ GJ02–GJ05 27/27, api/buffer 189/189, unitários 816 passando, 6 falhas de ambiente root, 7 ignorados. Limitações e defeitos conhecidos registrados: busca universal é a GJ07, referências/renomear dependem do LSP da GJ08, executar é a GJ09 e debug é a GJ13; CSI-u foi validado só pela negociação upstream e pela ajuda honesta, sem terminal CSI-u dedicado nesta máquina, e macOS não foi validado; a sidebar ainda não atualiza sozinha quando um arquivo novo é criado/salvo na sessão (explorador da GJ06, com clique para expandir e abrir) e a paleta mantém a altura cheia mesmo filtrada para um item (polimento pendente); o pipeline Jenkins da GJ01 segue pendente.

### GJ05 — Keymaps IntelliJ, Neovim e híbrido [MVP]

Depende de GJ03 e GJ04.

- [x] Implementar perfis e bindings por modo/contexto, com IntelliJ como default; comportamento de edição convencional, seleção, copiar/colar, salvar, undo/redo e navegação.
- [x] Preservar edição modal e comandos Ex; alternar perfil sem reiniciar, sem perder mappings do usuário e sem duplicá-los.
- [x] Detectar capacidades reais de terminal; mapear alternativas; adicionar paleta de ações e tela de atalhos/conflitos, ajuda de remapeamento.
- [x] Testar keyboard sequences reais em terminal tradicional e tmux; simular atalhos impossíveis sem prometer que serão recebidos. (CSI-u validado só pela negociação upstream e pela ajuda honesta — sem terminal CSI-u dedicado nesta máquina.)

**Aceite:** salvar, desfazer, seleção e navegação funcionam; atalhos não interceptam digitação de texto ou jobs do terminal indevidamente; quando Shift duas vezes ou Ctrl+Shift não é detectável, fallback aparece na ajuda; comandos Vim continuam válidos.

**Commit sugerido:** `feat: adicionados perfis de atalhos IntelliJ, Neovim e híbrido`.

### GJ06 — Explorer, projetos e sessões [MVP]

Depende de GJ04 e GJ05.

- [x] Detectar root explícito ou por marcadores (.git, pom.xml, settings.gradle, angular.json, Cargo.toml etc.) com estratégia configurável para monorepos.
- [x] Navegar arquivos/diretórios, criar, renomear, mover e excluir com confirmação, filtros, gitignored/hidden e status. Não seguir symlinks destrutivamente por padrão.
- [x] Sessões/workspaces: abrir/fechar projeto, recentes, layout, arquivos e posição do cursor; restaurar caminhos preguiçosamente; conservar buffers não salvos por mecanismos seguros, jamais fingir recuperação completa.
- [x] Watchers limitados/debounced, detecção de mudança externa, paginação de árvores grandes e atualização incremental; confiar separadamente por workspace.

**Aceite:** projeto com milhares de entradas não bloqueia a TUI, paths com espaços/Unicode/symlinks são tratados, rename/delete requerem confirmação e não atingem destino externo inadvertidamente, sessões não executam código arbitrário.

**Commit sugerido:** `feat: implementado explorador de projetos e sessões`.

**Registro da GJ06 (2026-12-27):** explorador em `runtime/lua/grandoj/ui/explorer.lua` e projeto em `runtime/lua/grandoj/workspace/project.lua` — root detectado subindo por marcadores (`.git`, `pom.xml`, `build.gradle*`, `settings.gradle*`, `package.json`, `angular.json`, `Cargo.toml`, `go.mod`, `pyproject.toml`, o mais próximo vence em monorepo) com fallback honesto para o diretório atual e troca manual por `:GrandoJRoot [caminho]`; árvore com pastas primeiro, gitignore respeitado por parser próprio (nome, `dir/`, `*.ext`, padrão ancorado, negação `!`, comentários, sem ferramenta externa obrigatória), ocultos alternáveis (`.` na sidebar, `explorer_show_hidden` na configuração), status Git por arquivo via `git status --porcelain` com argumentos em lista, nunca shell concatenado, e ícones `unicode`/`ascii` sem Nerd Font. Mouse de verdade: clicar numa pasta expande/recolhe e clicar num arquivo abre, inclusive no primeiro clique com foco no editor; abas da tabline e itens da paleta também são clicáveis, e o teclado segue completo. CRUD com confirmação (criar, renomear, mover, excluir), caminho fora do root negado, root não excluível pelo explorador, symlink não movido sem confirmação explícita e buffers abertos acompanhando renomeação. Refresh automático por watcher libuv com debounce de 150 ms nas pastas expandidas — arquivo criado na sessão aparece na árvore sem reiniciar, fechando o defeito da demo da GJ04 — com watcher encerrado no teardown. Sessões por projeto (`:GrandoJSession save|restore`) salvam root, buffers, cursor, pastas expandidas e layout como JSON de dados no diretório de estado, nunca script; restaurar só abre arquivos e respeita a confiança da GJ03, e recentes reais alimentam a tela de abertura. Na mesma entrega, o tema claro foi corrigido de verdade: a causa das faixas claras sobre fundo preto era a TUI deixar células vazias na cor padrão do terminal, então o tema agora define as cores padrão do terminal (OSC 10/11) ao aplicar e as restaura ao sair (OSC 110/111); a paleta encolhe ao filtrar e a sidebar não quebra linha com caminho longo. Verificação executada: build `RelWithDebInfo` com `-j2` limpo; spec nova `test/functional/grandoj/gj06_spec.lua` 7/7 (root por marcador e fallback, gitignore com negação, ocultos e pastas primeiro, clique expande pasta e abre arquivo, CRUD com confirmação negada, traversal negado e buffer atualizado no rename, refresh por watcher, sessão salvar/restaurar, tema claro e paleta encolhendo); sessão real em tmux com cliques SGR expandindo `src/`, `main/` e abrindo `Main.java`, e capturas conferidas visualmente do explorador e do tema claro com editor, sidebar e terminal claros e legíveis; regressão idêntica ao baseline: specs GJ02–GJ05 27/27, api/buffer 189/189 e unitários no mesmo patamar da GJ01. Limitações registradas: gitignore aninhado por subpasta ainda não é lido (só o da raiz e `.git/info/exclude`), árvore grande é limitada a 2.000 linhas renderizadas sem paginação incremental, e o pipeline Jenkins da GJ01 segue pendente.

### GJ07 — Pesquisa universal e navegação [MVP]

Depende de GJ05 e GJ06.

- [x] Pesquisa de arquivos, buffers recentes e ações em lista única com filtro de escopo; símbolos entram após LSP.
- [x] Busca textual de projeto com ripgrep (ou fallback claramente limitado), literal por padrão, regex opcional; respeitar ignores e opção explícita de incluir arquivos ocultos.
- [x] Preview seguro, navegação item/linha, ranking por relevância e histórico local; busca assíncrona com debounce, cancelamento, timeout e limite de resultados.
- [x] Múltiplos cursores somente como melhoria opcional posterior comprovada; preservar seleção Visual upstream e atalhos nativos.

**Aceite:** busca em projeto grande é responsiva e cancelável, entrada não vira shell, opção começando por hífen não altera comando, resultado antigo não sobrescreve consulta nova, ausência de ripgrep é diagnosticada.

**Commit sugerido:** `feat: adicionada pesquisa universal de arquivos, texto e ações`.

**Registro da GJ07 (2026-12-27):** motor em `runtime/lua/grandoj/search.lua` e interface em `runtime/lua/grandoj/ui/search.lua` — uma entrada só (`F4`/`,s`, `:GrandoJSearch [everywhere|files|content|actions|recents] [consulta]`, `F2` alterna o escopo dentro da busca) com resultados agrupados de arquivos fuzzy (bônus de segmento e camelCase, limiar contra subsequência fraca), conteúdo, ações, buffers abertos e recentes, navegáveis por teclado e clique, com preview do arquivo ao lado em terminal largo e abertura no editor na linha/coluna do resultado. `Ctrl+Shift+N`/`,f`, `Ctrl+Shift+F`/`,g` e `Ctrl+E`/`,r` agora abrem a pesquisa real nos escopos arquivos, conteúdo e recentes, substituindo os fallbacks `:find`/`:grep` da GJ05; `Ctrl+Shift+A`/`,a` segue a paleta de ações e `Ctrl+Shift+H`/`,h` substitui no projeto. Conteúdo usa ripgrep quando presente, com argumentos em lista e consulta após `--` (entrada nunca vira shell nem opção, inclusive começando por hífen), literal por padrão e regex opcional (`Ctrl+R` dentro da busca), respeitando gitignore do root inclusive fora de repositório Git e sem aplicar ignore de diretórios pais do projeto; sem ripgrep, fallback interno em Lua claramente rotulado, varrendo em fatias assíncronas com debounce de 120 ms, cancelamento, timeout e limite configuráveis (`search_limit`, `search_timeout_ms`, `search_show_hidden`), resultado antigo nunca sobrescrevendo consulta nova, binários ignorados e contados, symlink para fora do root não seguido e reportado, e ausência de ripgrep diagnosticada no `:GrandoJHealth`. Substituir no projeto mostra preview e pede confirmação por arquivo (sim/não/cancelar), nunca em massa silencioso — sem confirmação nada muda — e buffer modificado cujo conteúdo casa é pulado e reportado, nunca sobrescrito. Histórico de buscas recentes fica como dados JSON no diretório de estado. Símbolos não são fingidos: entram com o LSP da GJ08. Verificação executada: build `RelWithDebInfo` com `-j2` limpo; spec nova `test/functional/grandoj/gj07_spec.lua` 6/6 (arquivos fuzzy com gitignore e ocultos, conteúdo com ripgrep e com fallback simulado, consulta com hífen, regex, limite, cancelamento, symlink externo, agrupamento com abertura na linha certa e histórico, ações/recentes e atalhos, substituir com confirmação, cancelamento, silêncio sem confirmação e buffer modificado pulado); sessão real em tmux 140x42 buscando arquivo e conteúdo num projeto Java de demonstração, com capturas conferidas visualmente da busca agrupada com preview e do resultado aberto no editor — a sessão pegou e corrigiu preview com altura desencontrada dos resultados; regressão idêntica ao baseline: specs GJ02–GJ07 40/40, api/buffer 189/189, unitários 816 passando, 6 falhas de ambiente root, 7 ignorados. Limitações registradas: busca de símbolos aguarda o LSP da GJ08, múltiplos cursores seguem melhoria opcional posterior (seleção Visual upstream preservada), regex do fallback usa a sintaxe very magic do Vim, e o pipeline Jenkins da GJ01 segue pendente.

### GJ08 — LSP, Tree-sitter e edição inteligente [MVP]

Depende de GJ03, GJ06 e GJ07.

- [x] Configurar parsing e highlight Tree-sitter sob demanda, syntax fallback, indentação, folds e matching; parsers distribuídos/licenciados ou instalados com aprovação, sem autoexec no início.
- [x] Implementar gerenciador de clientes LSP por linguagem/root, capabilities, lifecycle e status/health; clientes compartilhados apenas quando compatíveis.
- [x] Autocomplete, snippets, documentação hover, signature help, go-to-definition, referências, símbolos, diagnósticos, format, code actions e rename; detectar capacidades ausentes, revisão/controle de alterações multifile.
- [x] Integrar painel Problems, atalhos, jump list, busca de símbolos e formatação mediante ação ou opção explícita.

**Aceite:** fixture LSP realista cobre requests/responses, cancelamento, server crash, timeout e capability ausente; projeto não confiável nunca inicia server automaticamente; fechar projetos limpa processo/lifecycle; formatação não perde texto modificado.

**Commit sugerido:** `feat: integrada inteligência de código com LSP e Tree-sitter`.

**Registro da GJ08 (2026-12-27):** cliente LSP genérico em `runtime/lua/grandoj/lsp.lua` sobre o `vim.lsp` upstream — registro extensível de servidores conhecidos por filetype (Java/jdtls, TypeScript e Angular, Kotlin, Go, Python, Rust, C/C++/clangd, C#, PHP, Ruby, Scala/Metals, YAML de CI/compose, JSON, Docker, Terraform, Bash, HTML/CSS, XML, Groovy/Jenkinsfile), descoberta no PATH com ativação automática só quando o binário já existe, ausência virando diagnóstico com instrução de instalação no `:GrandoJHealth` e aviso único, nunca download automático; servidor ausente não bloqueia outro servidor disponível para o mesmo filetype. Servidor configurado pelo projeto em `.grandoj/lsp.json` só inicia em workspace confiável (GJ03), bloqueado e diagnosticado fora dele. Configuração do usuário em `lsp_servers` adiciona, troca ou desliga servidores sem editar internos. Ações ligadas aos atalhos existentes: declaração `Ctrl+B`, referências `Alt+F7` na quickfix, renomear `Shift+F6` com preview da edição multifile e confirmação antes de aplicar, formatar `Ctrl+Alt+L`, correções rápidas `Alt+Enter` com escolha, hover, assinatura, completar só por ação explícita sem roubar o Enter, símbolos do documento e do workspace como escopo da pesquisa universal, diagnósticos no painel Problemas com Enter pulando para o problema e navegação próximo/anterior, `:GrandoJLsp status|start|restart` e estados honestos (iniciando/rodando/ausente/bloqueado/falhou) na statusline e no health. Tree-sitter e edição em `runtime/lua/grandoj/editing.lua`: parser sob demanda quando embarcado/disponível (Lua, C, Vim, Markdown), folds e indentação quando há query, sintaxe clássica como fallback declarado sem arquivo morto, pares automáticos de brackets/aspas, seleção estrutural e snippets do usuário como dados. Detecção ampla em `runtime/lua/grandoj/filetypes.lua`: `.properties`, `.env`/`.env.*`, YAML com docker-compose/GitHub Actions/GitLab CI por caminho e nome, Dockerfile/Containerfile, Jenkinsfile, TOML, INI/CFG, JSON/JSONC, XML/pom.xml, Gradle e Kotlin DSL, Terraform, shell/PowerShell, Makefile/CMake, SQL, GraphQL, Proto, HTTP/REST, Markdown/AsciiDoc e CSV — filetype upstream quando existe, regra própria onde falta, comentário correto por formato (`#` em env/yaml/docker, `//` em Jenkinsfile). `.env` é editável normalmente, valor nunca vai para log/health e a máscara opcional (`env_mask`) esconde o valor inteiro sem travar a edição — a captura da sessão pegou a primeira máscara vazando o fim do valor e ela foi corrigida com conceal da faixa completa. Root markers ampliados (composer.json, Gemfile, build.sbt, go.work, deno.json, nx.json). Verificação executada: build `RelWithDebInfo` com `-j2` limpo; spec nova `test/functional/grandoj/gj08_spec.lua` 7/7 com servidor LSP falso de fixture (`fake_lsp.py`, JSON-RPC real sobre stdio) cobrindo attach, declaração, referências, diagnósticos no painel, símbolos, rename com preview sem aplicar antes da confirmação, code action, servidor do projeto bloqueado sem confiança e liberado após `allow`, servidor ausente diagnosticado com instrução, detecção de 32 formatos e comentário correto, `.env` mascarado sem vazar no health, Tree-sitter ativo com parser Lua e fallback declarado em Java, pares automáticos e snippet; sessão real em tmux 140x42 com Jenkinsfile, Dockerfile, `.env` mascarado, YAML de CI e painel de problemas com diagnóstico do servidor falso, capturas conferidas visualmente; regressão idêntica ao baseline: specs GJ02–GJ08 47/47 (expectativas da GJ05 atualizadas para referências/rename reais), api/buffer 189/189, unitários 816 passando, 6 falhas de ambiente root, 7 ignorados. Limitações registradas: parsers Tree-sitter além dos embarcados não são baixados sem consentimento (Java/TS seguem em sintaxe clássica até lá), suporte profundo a Java/Spring é a GJ10 e a Angular/Kotlin/demais a GJ11, servidor real de cada linguagem não foi exercitado nesta máquina (sem JDK/servidores instalados — a prova de protocolo é a fixture), e o pipeline Jenkins da GJ01 segue pendente.

### GJ09 — Terminal integrado, tarefas, build e testes [MVP]

Depende de GJ05, GJ06 e GJ08.

- [x] Integrar terminal nativo do Neovim, múltiplos terminais nomeados, cwd explícito, alternância de foco segura e tratamento de saída.
- [x] Registro de tasks por projeto/linguagem: run, build, test, clean; configuração de argumentos, env permitido, timeout e cancelamento.
- [x] Interface inferior de saída e resultados limitada/estruturada; links para erros de compilador e casos de teste quando formato conhecido.
- [x] Interpretar resultados reais, código de saída, sucesso/falha; não executar scripts de projeto automaticamente, mesmo após abrir workspace. Exigir confirmação para tarefas destrutivas.

**Aceite:** task com erro devolve estado correto, cancelamento não deixa processo órfão (considerar grupos de processos/Job Objects), falhas de ferramenta são tratadas, saída grande não congela a interface; scripts em fixture não confiável não executam.

**Commit sugerido:** `feat: adicionado terminal integrado e execução de tarefas e testes`.

**Registro da GJ09 (2026-12-27):** terminal em `runtime/lua/grandoj/ui/terminal.lua` — múltiplas sessões nomeadas sobre o terminal nativo (`:GrandoJTerminal new [nome]|next|prev|close|rename|list`, `Alt+F12` alterna), cwd no root do projeto, shell detectado do usuário (`terminal_shell` na configuração, senão `$SHELL`, senão `sh`), scrollback configurável, foco que já digita no shell sem interceptar teclas dele (só `Alt+F12` sai), sessões na winbar e na statusline, e fechar sessão com processo rodando pede confirmação. Tarefas em `runtime/lua/grandoj/tasks.lua` com painel em `runtime/lua/grandoj/ui/tasks.lua` — descoberta automática por arquivo do projeto: Maven (`pom.xml`, wrapper preferido, `spring-boot:run` quando o pom declara Spring Boot), Gradle (`build.gradle*`, `bootRun`/`run` conforme plugin), scripts do `package.json` com o gerenciador do lockfile (npm/pnpm/yarn, sem instalar nada), alvos do `Makefile`, Cargo, Go, pytest/Django, Docker/Compose (`config`/`build`/`up`/`down`) e stages do `Jenkinsfile` listados em somente leitura, nunca executados localmente. Tarefas do usuário em `.grandoj/tasks.json` ou na opção `tasks` da configuração, sempre com `cmd` em lista de argumentos — comando como string é recusado —, variáveis `${workspaceFolder}`, `${file}`, `${env:NOME}` substituídas dentro de cada argumento sem virar shell, env exibido mascarado (só os nomes das chaves) e configuração de execução/recentes salvos como dados sem segredo. Nada executa ao abrir o projeto: tarefa só roda por ação explícita e em workspace confiável (GJ03), com prompt de confiança quando aplicável; tarefa destrutiva (`clean`, `compose down`) pede confirmação própria. Execução por `jobstart` com argumentos em lista, saída ao vivo limitada a 5.000 linhas no painel Tarefas (saída primeiro, lista depois), status rodando/sucesso/falha/cancelada/tempo esgotado com código e duração, cancelamento pelo grupo de processos do job, timeout configurável, repetir a última, `Shift+F10` rodando a tarefa principal (configuração salva, senão run > build > test) e `Ctrl+Shift+F10` o teste do arquivo atual com filtro conhecido (pytest arquivo, `go test` do pacote, `-Dtest=`/`--tests`, npm test com arquivo, `cargo test` por nome). Resumo de testes honesto a partir da saída real (Maven, Cargo, Jest/Vitest, Gradle, pytest, Go) e erros de javac/tsc/gcc/go/pytest/rust parseados para arquivo:linha clicável no painel, sem inventar parse de formato desconhecido. `:GrandoJTasks [panel|run [nome]|build|test|test-file|cancel|repeat]` e `:GrandoJHealth` declarando ferramentas presentes/ausentes com instrução (mvn, gradle, npm/pnpm/yarn, make, cargo, go, python3, pytest como módulo checado isolado e cacheado, docker) e quantas tarefas foram descobertas. **Leveza medida** (mesma máquina, build `RelWithDebInfo`, mediana de 30 aberturas headless, RSS ocioso): `--clean` 13,3 ms e 10,5 MiB — no patamar do baseline GJ01 (14,5 ms / ~11,2 MiB); padrão com a camada IDE 32,2 ms e 14,7 MiB, contra 17,7 ms do default da GJ01 — o custo acumulado das GJ02–GJ09 é cerca de +14 ms e +3,5 MiB, declarado, sem regressão silenciosa; com layout aberto (sidebar + terminal) 38,0 ms e os mesmos 14,7 MiB no editor (o shell da sessão é processo separado do usuário); modo Lite 30,5 ms e 14,1 MiB. A GJ09 em repouso não custa processo nenhum: nenhuma sessão de terminal nem tarefa nasce na abertura, descoberta só acontece ao abrir o painel/health/rodar, e desligar é não abrir — `terminal_scrollback` limita a memória de cada sessão. Verificação executada: build `RelWithDebInfo` com `-j2` limpo; spec nova `test/functional/grandoj/gj09_spec.lua` 6/6 (descoberta por fixture de cada tipo incluindo Gradle/Cargo/Go e Jenkins somente leitura, `cmd` string recusado, env mascarado, workspace não confiável não executa e confiável executa com registro, argumento com `$(touch ...)` não injeta e variável substitui, cancelamento encerra, falha devolve código e resumo, destrutiva sem confirmação não roda, parse de erro dos formatos conhecidos e painel navegável, múltiplas sessões nomeadas com troca no painel e fechamento com confirmação); sessão real em tmux 140x42 num projeto Make+Python (sem JDK nesta máquina, declarado — Maven/Gradle provados por descoberta, não por execução) rodando `make test` de verdade com saída e sucesso no painel, tarefa com erro mostrando falha com código 2, e terminal nomeado executando comando no cwd do projeto — as capturas pegaram e corrigiram saída abaixo da dobra do painel, winbar/statusline desatualizadas, buffer de sessão trocado e foco que não entrava em modo terminal; regressão idêntica ao baseline: specs GJ02–GJ09 53/53 (expectativas da GJ04/GJ05 atualizadas para tarefas reais), api/buffer 189/189, unitários 816 passando, 6 falhas de ambiente root, 7 ignorados. Limitações registradas: uma tarefa por vez (cancelar para iniciar outra), resumo de testes só dos formatos conhecidos, pipeline do Jenkins nunca executa localmente, e o pipeline Jenkins da GJ01 segue pendente.


### GJ10 — Java e Spring Boot [IDE-ready]

Depende de GJ08 e GJ09.

- [x] Perfil Java com JDT LS, escolha de JDK por projeto e compatibilidade de versão; resolver Maven/Gradle por arquivos do projeto, preferir wrappers confiáveis e versionados.
- [x] Navegação pacote/classe/método, diagnostics, JavaDoc, imports, code actions e refatoração conforme capacidade do servidor.
- [x] Ações para build/teste JUnit, class/method test quando suportado, executar main e Spring Boot via tarefas explícitas do Maven/Gradle. Exibir profiles, argumentos e status sem mostrar secrets.
- [x] Projetos multi-módulo, reinício do LSP, erros de dependências e logs limitados. Recursos avançados Spring via servidores/plugins opcionais validados, não copiar inspeções proprietárias.

**Aceite:** projeto Java exemplo com classe e teste reais compila, navegação, rename, format e diagnóstico funcionam quando suportados, teste falho aponta erro, ausência de JDK mostra orientação; nenhuma propriedade sensível de Spring é registrada.

**Commit sugerido:** `feat: adicionado perfil de desenvolvimento Java e Spring Boot`.

**Registro da GJ10 (2026-12-27):** módulo Java/Spring em `runtime/lua/grandoj/java.lua`, carregado sob demanda — abrir texto ou projeto não-Java não carrega o módulo nem varre nada (provado em spec) — com painel em `runtime/lua/grandoj/ui/java.lua` como quarta aba do painel inferior. Detecção lendo arquivos do projeto, sem executar código dele: Maven por `pom.xml` com wrapper `mvnw` preferido e módulos `<module>`, Gradle Groovy ou Kotlin DSL com `gradlew` e multi-projeto por `include` do `settings.gradle*`, Spring Boot por `spring-boot-starter-parent`/`spring-boot-maven-plugin`/starter no pom e plugin `org.springframework.boot`/starter no Gradle (inclusive só num módulo), com versão quando declarada, Java declarado (`java.version`, `maven.compiler.release`, toolchain/`sourceCompatibility`) e perfis de `application-<perfil>.properties/yml` em `src/main/resources` do root e dos módulos. JDK escolhido por opção `jdk_home`, depois `JAVA_HOME`, depois o `java` do PATH, com versão lida do arquivo `release` da instalação — nenhum processo executado para diagnosticar — e aviso quando o JDK é mais antigo que o Java declarado. jdtls sobre o registro da GJ08 com configuração conhecida completa: comando com `-data` em workspace próprio por projeto no diretório de estado, settings Java (import Maven/Gradle, completion com membros estáticos favoritos e ordem de imports, signature help, format, runtime do JDK detectado, code lens desligado por leveza), `init_options` e `JAVA_HOME` no ambiente do servidor; como o jdtls importa e constrói o projeto, ele só ativa em workspace confiável e presente no PATH, ausência vira instrução precisa no `:GrandoJHealth`/`:GrandoJJava info` e nada é baixado automaticamente; servidor bloqueado ou ausente não impede outro servidor do mesmo filetype. Navegação sem LSP: classe↔teste correspondente `src/main/java`↔`src/test/java` com sufixo `Test`/`Tests` (`Ctrl+Shift+T` ou alternativa `,j`, oferecendo criar a contrapartida com confirmação), pacote derivado do caminho, criar classe/interface/record/enum/teste JUnit 5 com nome validado (simples ou qualificado `pacote.Nome`), esqueleto com pacote correto e recusa de sobrescrever existente, e organizar imports básico honesto (`Ctrl+Alt+O`/`,u`): ordena, remove duplicados e imports simples não usados óbvios, mantém wildcard/static e declara o limite — com jdtls, a code action dele é a completa. Spring por reconhecimento textual honesto das anotações (constantes e meta-anotações quem resolve é o jdtls, declarado no painel): `@SpringBootApplication`, `@RestController`/`@Controller`/`@Service`/`@Repository`/`@Entity`/`@Component`/`@Configuration` como beans e endpoints de `@GetMapping`/`@PostMapping`/`@PutMapping`/`@DeleteMapping`/`@PatchMapping`/`@RequestMapping` combinando o caminho da classe com o do método, listáveis e navegáveis com Enter/clique no painel Java (`Ctrl+Alt+E`/`,e` ou `:GrandoJJava`), varredura limitada a 2.000 arquivos de `src/main/java` ignorando `target`/`build`. `application*.properties/yml`: chaves presentes listáveis sem valores (segredo não vaza para painel/health), cerca de 40 chaves conhecidas do Spring com descrição e completar por prefixo com `Ctrl+X Ctrl+O` só nesses arquivos. Build/teste/execução pela infra da GJ09: tarefas Maven `compile`/`package`/`test`/`verify`/`clean`/`spring-boot:run` e Gradle `compileJava`/`build`/`test`/`check`/`clean`/`bootRun`, inclusive por módulo (`-pl modulo -am`, `:modulo:test`), teste de classe e de método com o filtro da ferramenta (Maven `-Dtest=Classe#metodo`, Gradle `--tests pacote.Classe.metodo`, método sob o cursor reconhecido textualmente, de classe de produção mirando o teste correspondente), executar main via `bootRun`/`run` do plugin application ou `exec:java` quando o pom declara o exec plugin — sem plugin conhecido, diz isso em vez de inventar comando —, perfil Spring da configuração de execução (`:GrandoJJava profile dev|none`, salvo como dado sem segredo, padrão pela opção `java_profiles`) entrando como `SPRING_PROFILES_ACTIVE` no env da tarefa de execução e exibido mascarado, e erros Maven `[ERROR] arquivo:[linha,coluna]` e javac `arquivo:linha: error:` clicáveis no painel de tarefas. `:GrandoJJava [panel|info|goto-test|create <tipo> <Nome>|imports|profile [nome|none]|test-class|test-method|run-main|properties]` e ações `grandoj.java.*` na paleta; opções novas `jdk_home` e `java_profiles` validadas com fallback. **Leveza medida** (mesma máquina, build `RelWithDebInfo`, mediana de 30 aberturas headless em duas rodadas, RSS ocioso): `--clean` 13,2–13,8 ms e 10,5–10,6 MiB, no patamar do baseline GJ01 (14,5 ms / ~11,2 MiB); padrão 33,8–34,3 ms e 14,4–14,6 MiB, contra 32,2 ms e 14,7 MiB da GJ09 — o módulo Java em repouso não custa processo nem varredura, só comando/autocmd/ações registrados. Verificação executada: build `RelWithDebInfo` com `-j2` limpo e `--version` conferido; spec nova `test/functional/grandoj/gj10_spec.lua` 8/8 com fixtures Maven multi-módulo e Gradle Kotlin DSL+Spring criadas em tmp (módulo lazy em texto/projeto não-Java, detecção de build tool/wrapper/módulos/Spring com versão/perfis, endpoints e beans com painel navegável, classe↔teste e criar tipo com pacote sem sobrescrever, properties sem vazar valor e completar conhecido, tarefas Java e filtros classe/método Maven e Gradle, parse de erro Maven/javac, organizar imports, workspace não confiável não executando tarefa nem jdtls e confiável liberando tarefa do wrapper da fixture e servidor falso no lugar do jdtls com declaração e diagnósticos); sessão real em tmux 140x42 num projeto Spring Boot de demonstração (sem JDK nesta máquina, declarado — detecção, painel de endpoints/beans, tarefas com perfil mascarado e ferramenta ausente marcada, alternância classe→teste e diagnóstico Java conferidos nas capturas, sem execução Java; as capturas pegaram e corrigiram handler de endpoint lido da linha da anotação, segundo arquivo de configuração cortado no painel e diagnóstico via echo quebrando palavra, que virou janela flutuante); regressão idêntica ao baseline: specs GJ02–GJ10 61/61 (expectativa de autocmds do núcleo da GJ03 atualizada para os novos), api/buffer 189/189, unitários 816 passando, 6 falhas de ambiente root, 7 ignorados. Limitações registradas: sem JDK, Maven/Gradle reais e jdtls real nesta máquina, compilar/testar/rodar Spring de verdade e o aceite completo ficam para uma máquina com JDK — aqui a execução provada é a tarefa do wrapper da fixture e o protocolo LSP é a fixture da GJ08; reconhecimento de endpoints/beans é textual, sem resolver constantes/meta-anotações; organizar imports sem LSP é o básico declarado; depuração continua GJ13 (aqui só configuração de execução) e o pipeline Jenkins da GJ01 segue pendente.

### GJ11 — Angular, TypeScript, Kotlin e demais linguagens [IDE-ready]

Depende de GJ08 e GJ09.

- [ ] Primeiro Angular/TypeScript: language servers compatíveis com versão local do Angular, completion em .ts e templates quando suportado, tasks npm e testes Vitest do projeto; não rodar npm install automaticamente.
- [ ] Kotlin/KMP: Gradle, escolha de JDK, servidor Kotlin viável e suas limitações, tasks por alvo; não prometer compilação iOS sem macOS/Xcode.
- [ ] Adicionar Rust, Python, Go, C/C++, JSON/YAML/Markdown em incrementos separados; cada perfil lazy-loaded, documentação de dependências e testes próprios.
- [ ] Integração de formatter quando disponível, configuração por projeto e detecção de conflitos entre LSP e formatter; sem downloads silenciosos.

**Aceite:** pelo menos Angular/TypeScript com fixture/projeto real e testes executados; cada perfil adicional só é marcado disponível após smoke real e documentação de capabilities; abrir TXT não inicializa JDK/Node/LSP. Dividir esta fase em subentregas por linguagem (GJ11a, b, c).

**Commits sugeridos:** `feat: adicionado perfil Angular e TypeScript`; `feat: adicionado perfil Kotlin Multiplatform`; `feat: adicionado perfil Rust`.

### GJ12 — Git integrado [IDE-ready]

Depende de GJ06 e GJ07.

- [ ] Detectar repo e worktrees Git; status por arquivo, branch, diff e histórico textual, atualização assíncrona; integração com explorer e statusline.
- [ ] Stage/unstage (arquivo/hunk quando implementado com validação), commit com review do diff, branch e checkout com proteção de alterações locais.
- [ ] Fetch/pull/push apenas por ação explícita em workspace autorizado; usar SSH agent/credential helper confiável, sem guardar tokens; suporte a conflitos, comparação de versões e resolução manual.
- [ ] Respeitar política de configurações/hooks e drivers externos do repo; em workspace não confiável, limitar comandos de leitura a ambiente e flags seguros comprovados ou não executar Git. Nunca apagar trabalho por reset/clean/force push implícito.

**Aceite:** repo temporário testa paths especiais, staged/unstaged, merge conflict e falha remota simulada; nenhuma ação destrutiva sem confirmação; Git ausente não impede editar; secrets e env não aparecem no log.

**Commit sugerido:** `feat: integrado Git ao explorador e aos painéis de revisão`.

### GJ13 — Debugger (DAP) e painel de testes [IDE-ready]

Depende de GJ09, GJ10 e GJ11a.

- [ ] Avaliar reuso de cliente DAP licenciado, como nvim-dap, compatível com a tag; integrá-lo como dependência opcional versionada. Não confundir cliente com adaptador de linguagem.
- [ ] Breakpoints persistidos com segurança, launch/attach explícito, continue/pause, step over/into/out, stack frames/threads, scopes/variables, watches e console.
- [ ] Integrar adaptador Java primeiro; depois TypeScript/JavaScript ou outros conforme testes. Config de launch validada, preview de binário/args/cwd; impedir debug attach não autorizado e evitar exposição de portas.
- [ ] Painel de testes com hierarquia suite/case, execução de teste individual quando suportado, falhas e duração baseadas em output/relatório.

**Aceite:** aplicação de teste real permite breakpoint, inspeção e step; encerramento cancela sessão e não deixa adaptador órfão; variáveis sensíveis não persistidas em logs; projeto não confiável não inicia debug/task.

**Commit sugerido:** `feat: adicionado debugger DAP e painel de testes`.

### GJ14 — Plugins, temas e extensibilidade [Personalização]

Depende de GJ03, GJ04 e GJ08.

- [ ] Preservar mecanismos de package/runtimepath do Neovim e Lua API. Definir extensão GrandoJ para registrar ações, atalhos e painéis com contrato estável.
- [ ] Gerenciador de plugins local: listar, ativar, desativar, instalar por origem aprovada, update, versão/hash, rollback. Instalações com confirmação, licença e verificação de integridade; não executar hook de instalação silenciosamente.
- [ ] Permitir tema claro/escuro e variantes próprias; editar preferências e importar exportação de configuração segura (apenas dados por padrão, não executar Lua importado automaticamente).
- [ ] Validar compatibilidade em catálogo pequeno: plugins baseados em APIs públicas, LSP e Tree-sitter; registrar os não compatíveis. Plugins podem executar código com acesso local; deixar risco explícito.

**Aceite:** plugin fixture configura ação sem alterar núcleo; desativar/rollback recupera startup; modo limpo pula plugins; hash inválido/origem não autorizada bloqueada; tema troca sem crash.

**Commit sugerido:** `feat: adicionado gerenciamento de plugins e personalização`.

### GJ15 — Performance e modo Lite [Produto]

Depende das fases GJ01–GJ14.

- [ ] Perfilar startup, redraw, buffers, explorer, busca, plugins, LSP, jobs e uso total de memória; executar cenários e registrar métricas com baseline da tag.
- [ ] Lazy-loading por demanda/filetype, watchers e timers limitados, cache bounded, cleanup rigoroso, virtualização/paginação, large-file mode e recuperação de sessão sob demanda.
- [ ] Modo Lite desativa integrações opcionais configuradas, mantém edição, busca e proteção de dados. Gerenciador de recursos mostra clientes/filhos e opção de parar serviço ocioso com aviso.
- [ ] Estabelecer budget regressivo no CI para startup/memória quando a variabilidade permitir; não prometer memória fixa para LSP pesados.

**Aceite:** relatório comparável com baseline, picos e árvore de processos; metas atingidas ou gaps documentados e tratados; testes de soak, 100 buffers, arquivos grandes e LSP churn; nenhuma regressão silenciosa de segurança/edição.

**Commit sugerido:** `perf: otimizado carregamento e gerenciamento de recursos`.

### GJ16 — Revisão de segurança, compatibilidade e robustez [Gate de release]

Depende das funcionalidades anteriores; seus controles devem ser implementados desde cada fase, não somente aqui.

- [ ] Revisar matriz da seção 6, confiança de workspace, root/symlink, injeção shell/Ex/ANSI, RPC, instalação de plugins e atualizações.
- [ ] Rodar SAST, sanitizers suportados, scanner de dependências/secrets, SBOM, testes negativos e regressão upstream. Resolver problemas críticos antes do release; não validar exploit em terceiros.
- [ ] Testes de integração e cobertura por módulo; validar erros de disco/permite somente leitura, crash recovery, terminal reset, entrada Unicode e processos cancelados.
- [ ] Confirmar licenças, notices, versionamento e configuração de privacidade. Auditar origem de todos os binários externos distribuídos; não prometer segurança absoluta.

**Aceite:** evidência de testes e riscos residuais; nenhuma falha crítica conhecida sem tratamento antes do lançamento; cobertura medida e gates comprovados, parecer sobre o que falta; restore/recovery ensaiado.

**Commit sugerido:** `fix: reforçada segurança e recuperação do editor`.

### GJ17 — Distribuição multiplataforma e Jenkins [Release]

Depende de GJ16.

- [ ] Gerar pacote instalável Linux e tarball/binário com runtime completo, checksum e notices. Instalação não deve alterar config Neovim existente.
- [ ] Adicionar agentes macOS e Windows nativo, validar toolchain, caminhos, terminal, clipboard, sinal/encerramento e permissões. Produzir artefatos adequados por OS/arquitetura, assinar quando aplicável.
- [ ] Montar pipelines Jenkins por PR/branch/tag: checkout SHA, dependências fixadas, lint, testes, cobertura, análise estática, SBOM, build Release, smoke em instalação limpa e publicação de artefatos.
- [ ] Provisionar credenciais de assinatura/publicação exclusivamente no CI autorizado, sem segredos em PRs não confiáveis. Atualização de GrandoJ com manifesto autenticado, validação de assinatura/checksum, confirmação e rollback; nenhum plugin aceita auto-update silencioso. Inicialmente atualização manual por pacote oficial é suficiente.
- [ ] Definir tags SemVer, changelog no README/releases, notas de compatibilidade e procedimento de rollback. Lançar versão pública somente com autorização do responsável.

**Aceite:** em cada OS anunciado, instalação limpa abre `grandoj .` e arquivo sem Neovim pré-instalado, runtime correto, CLI/teclas e desinstalação/rollback testados. Se não houver agente Windows/macOS, marcar plataforma como não validada; não declarar suporte só porque compila em Linux.

**Commit sugerido:** `ci: configurados builds e testes de distribuição multiplataforma`.

### GJ18 — Assistente de código com IA (opcional, pós-MVP)

Depende da aprovação do responsável e de GJ17. Não é requisito para uso básico.

- [ ] Definir provedor opcional, porta de integração, configuração sem chave embutida e modo offline plenamente funcional.
- [ ] Chat contextual por seleção/arquivo autorizado, explicação de código, sugestões e geração de testes, com preview/diff de mudanças e consentimento para envio de contexto externo.
- [ ] Limites de tokens, requisições, concorrência, timeouts, cancelamento e redaction. Tratar código, instruções externas e respostas como dados não confiáveis; nunca executar comando de modelo automaticamente.
- [ ] Registrar métricas sem conteúdo sensível; evitar inicializar cliente quando desligado; testes com fixtures e integração autorizada.

**Aceite:** nenhuma requisição de rede ou overhead permanente quando desabilitado; chave não aparece em Git/log/pacote; comando de modelo não executa sem ação do usuário; diff pode ser recusado/revertido.

**Commit sugerido:** `feat: adicionado assistente de código opcional com IA`.

## 10. Marcos e critérios de lançamento

| Versão proposta | Fases | Resultado mínimo |
|---|---|---|---|
| 0.1-alpha | GJ01–GJ03 | Fork compilável, configuração própria e segurança inicial |
| 0.2-alpha | GJ04–GJ07 | TUI, atalhos, projetos, sessões e busca |
| 0.3-alpha | GJ08–GJ09 | Edição inteligente, terminal, build e testes |
| 0.5-beta | GJ10–GJ13 | Perfis de linguagem, Git, depuração e testes |
| 0.9-rc | GJ14–GJ16 | Personalização, performance e gate de segurança |
| 1.0 | GJ17 | Release instalável com compatibilidade medida |
| 1.x | GJ18 | IA facultativa e melhorias incrementais |

MVP de uso pessoal ao final de GJ10, após controles de segurança aplicáveis e teste local. Não publicar versão estável antes de GJ16 e GJ17. Os nomes de versões e metas são propostas; não são datas nem promessas de entrega.

## 11. Build, testes e CI

### 11.1 Estado inicial

Na GJ01, o snapshot do Neovim v0.13.0 (commit upstream `16d7f0183c8213197910de9c444f7e918d30cf30`) é importado em commits por área (infra/build, núcleo `src/`, runtime, testes); o README deste projeto substitui o README upstream e a CI `.github/` do upstream não é importada, porque a CI deste projeto é Jenkins. Os arquivos não importados e o bit executável perdido estão listados na GJ01. GJ02 deve atualizar o comando/path resultante do binário `grandoj`. Comandos realmente executados na verificação do baseline, em Ubuntu 24.04 x86_64 com GCC 13.3 e CMake 3.28:

```bash
git clone https://github.com/jvpgjava/GrandoJ-TUI.git grandoj-tui
cd grandoj-tui
git remote add upstream https://github.com/neovim/neovim.git
make -j2 CMAKE_BUILD_TYPE=RelWithDebInfo
./build/bin/nvim --version
```

O caminho acima é o binário upstream em GJ01. Não executar git clone em diretório que já contém o projeto; se já existir fork, partir do checkout existente e verificar remotes. Linux/macOS podem usar Makefile de conveniência; confirmar toolchain Windows e opções CMake na documentação da tag. Não usar sudo para build, nem instalar por cima do Neovim do usuário. Para testes de instalação, prefix de staging privado. Gerar release otimizada apenas após testes; preservar símbolos para diagnóstico conforme política de distribuição.

Testes upstream unit/functional/PTY e targets CMake/Make devem ser identificados na revisão selecionada. Registrar comandos exatos nesta seção ao executar GJ01, sem criar scripts imaginários ou desabilitar testes. Adicionar automaticamente relatórios na CI conforme suporte. Nada exige Docker.

### 11.2 Pipeline Jenkins

1. Checkout imutável do commit e identificação da tag upstream; runner sem credenciais de produção para PR não confiável.
2. Validar dependências/checksums, lint/format do código alterado, secret scanning/SCA e build.
3. Executar unitários, testes upstream e funcionais novos, coverage (C/Lua separadamente), sanitizers e testes de TUI conforme agente.
4. Executar smoke em runtime/pacote limpo, perfis e workspaces temporários; testes de integração escolhidos por fase.
5. Publicar relatórios inclusive em falhas; bloquear release se testes críticos ou gates não passam.
6. Gerar artefatos imutáveis por plataforma, checksums, SBOM e assinaturas, aprovar explicitamente publicação e tag.
7. Release e rollback documentados. Jenkins não deve executar código de qualquer projeto aberto pelo editor nem scripts de PR com credenciais sensíveis.

## 12. Contrato de entrega de cada fase

Ao final de cada fase, registrar neste mesmo README:

- status: planejada, em andamento, bloqueada ou concluída;
- versão/SHA base e commits próprios (somente quando existirem);
- funcionalidades efetivamente implementadas, decisões e alterações relevantes;
- arquivos modificados, novos contratos e compatibilidade;
- comandos de build e testes realmente executados, resultados, falhas e testes não executados;
- cobertura medida (ou motivo de não ser possível), benchmarks e hardware quando aplicável;
- evidências de segurança e casos negativos;
- instruções de execução e limitações conhecidas;
- próximos passos e critérios ainda não atendidos.

Atualizar a caixa de aceite correspondente somente depois que critérios forem atendidos. Não gerar relatório Markdown adicional para IA. Preservar notas upstream, arquivos de licença e documentação técnica existente.

### Como solicitar as fases a uma ferramenta de desenvolvimento

Selecione uma fase e envie a seguinte solicitação fora do repositório:

> Leia o README do GrandoJ TUI e analise o código e as instruções existentes. Implemente exclusivamente a fase GJ01. Preserve as licenças e os notices do Neovim e o registro da base importada (v0.13.0, SHA na GJ01); o histórico upstream não faz parte deste repositório, não modifique escopos de fases futuras e não crie AGENTS.md ou documentos Markdown de instruções para IA. Garanta código limpo, módulos pequenos, segurança, compatibilidade e baixo consumo. Execute o build e os testes aplicáveis e informe resultados reais. Atualize o README com evidências e os itens comprovadamente concluídos. Use commits pequenos no padrão Conventional Commits em português, como `chore: estabelecido baseline do fork do Neovim`. Antes de qualquer commit, revise o diff e não inclua alterações alheias. Se um requisito estiver bloqueado, registre a causa; não substitua tecnologias, apague testes ou declare sucesso indevidamente. Não envie alterações a remotes sem autorização.

Substitua GJ01 pela fase desejada e ajuste a mensagem de commit ao que foi feito. Não peça para a ferramenta implementar todas as fases de uma vez.

## 13. Referências técnicas

- [GrandoJ TUI](https://github.com/jvpgjava/GrandoJ-TUI) — repositório oficial do projeto.
- [Neovim upstream](https://github.com/neovim/neovim) — fonte do fork.
- [Build upstream](https://github.com/neovim/neovim/blob/master/BUILD.md) — validar na tag selecionada.
- [Licenças upstream](https://github.com/neovim/neovim/blob/master/LICENSE.txt) — preservar integralmente e revisar exigências de distribuição.
- [Neovim TUI e protocolos de teclado](https://neovim.io/doc/user/tui/).
- [Neovim paths e NVIM_APPNAME](https://neovim.io/doc/user/starting/).
- [Neovim opções e confiança de configuração](https://neovim.io/doc/user/options/).
- [Neovim LSP](https://neovim.io/doc/user/lsp/).
- [nvim-dap](https://github.com/mfussenegger/nvim-dap) — integração candidata, não obrigação de implementar do zero.
- [Atalhos IntelliJ IDEA](https://www.jetbrains.com/help/idea/mastering-keyboard-shortcuts.html?keymap=secondary_intellij_idea_classic) — referência funcional, não visual ou código proprietário.
- [Conventional Commits](https://www.conventionalcommits.org/pt-br/v1.0.0/).
- [Jenkins](https://www.jenkins.io/doc/).

## 14. Decisões pendentes

Licença das contribuições próprias compatível com upstream, disponibilidade da marca/comandos, matriz oficial de sistemas/CPUs, seleção de servidores LSP e DAP por versão, dependências de plugins, cobertura de C/Lua por plataforma, recursos dos agentes Jenkins, metas reais de desempenho e provedor IA (se habilitado). Registrar decisões aqui quando comprovadas. Decidido em 2026-12-27: baseline Neovim v0.13.0 (commit upstream `16d7f0183c8213197910de9c444f7e918d30cf30`) importado por snapshot, sem o histórico de commits upstream.

Documento inicial elaborado em 27/12/2026. A GJ01 registra a importação do baseline, a compilação e os benchmarks executados sobre ele.
