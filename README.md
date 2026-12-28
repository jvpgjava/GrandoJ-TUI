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

O GrandoJ TUI existe para fechar essa conta. É uma IDE que roda **inteiramente no terminal** — inclusive por SSH e dentro do tmux — construída como fork real do código-fonte do [Neovim](https://github.com/neovim/neovim), não como configuração, wrapper ou coleção de plugins. O perfil de atalhos padrão é o familiar ao IntelliJ IDEA (`Ctrl+Shift+N` para abrir arquivo, `Alt+Enter` para correções rápidas, `Shift+F6` para renomear), sem desativar a edição modal: `Esc`, `:w`, `dd`, macros e comandos Ex continuam funcionando, e quem prefere pode trocar para o perfil Vim ou híbrido.

A prioridade é Java/Spring Boot e Angular/TypeScript, depois Kotlin e as demais linguagens — sempre pelos servidores LSP e pelas ferramentas do próprio projeto, acionados sob demanda. Abrir um arquivo de texto não sobe JDK, Node nem servidor nenhum. Sem conta, sem telemetria obrigatória, sem Electron, sem navegador embarcado: o editor é um binário nativo com runtime próprio, feito para máquina modesta e para quem trabalha longe da própria mesa.

O GrandoJ TUI é criado e mantido por **João Vitor Prestes Grando**, engenheiro de software.

> **Estado do projeto:** em desenvolvimento ativo, versão `0.1.0-dev`. O que está descrito abaixo como funcional existe e é testado; o que ainda não existe está declarado nas limitações, sem promessa antecipada.

## O que ele faz hoje

- **Atalhos do IntelliJ, Vim e híbrido** — três perfis sobre um registro de ações independente da tecla: salvar, desfazer, copiar/colar, duplicar e excluir linha, comentar, buscar, paleta de ações, pesquisa universal, declaração, referências, renomear com preview e correções rápidas. Troca de perfil sem reiniciar (`:GrandoJKeymap`), ajuda de atalhos e conflitos, remapeamento sem editar internos e mapeamento do usuário nunca sobrescrito.
- **Layout de IDE no terminal** — explorador de projeto, abas de buffers, statusline própria, painel inferior com terminal, problemas, tarefas, painel Java e painel Git, paleta flutuante de ações, temas escuro e claro originais com o verde da logo, tela de abertura `GJ_` e layout que se adapta de 80×24 a telas largas.
- **Explorador com clique** — root do projeto por marcadores, gitignore respeitado, status Git por arquivo, clicar expande pastas e abre arquivos (teclado completo também), criar/renomear/mover/excluir com confirmação, atualização automática quando arquivos mudam, sessões e recentes salvos como dados.
- **Pesquisa universal** — uma entrada só para arquivos por nome, conteúdo no projeto, ações, buffers abertos e recentes, agrupados e com preview; motor ripgrep quando presente e fallback interno quando não, substituir no projeto só com preview e confirmação por arquivo.
- **LSP e Tree-sitter** — cliente sobre o `vim.lsp` upstream com registro extensível de servidores conhecidos por linguagem, ativação automática só quando o binário já existe na máquina, diagnóstico honesto com instrução de instalação quando falta e nenhum download automático. Declaração, referências, renomear multifile com preview, formatar, code actions, hover, assinatura, símbolos na pesquisa universal e diagnósticos no painel de problemas. Tree-sitter sob demanda quando há parser, sintaxe clássica como fallback declarado, pares automáticos e snippets do usuário.
- **Terminal e tarefas** — terminal integrado com várias sessões nomeadas (`Alt+F12`), cwd no root do projeto e shell do usuário. Tarefas descobertas automaticamente por tipo de projeto — Maven/Gradle, scripts npm/pnpm/yarn, Make, Cargo, Go, pytest/Django, Docker/Compose e stages do Jenkinsfile em somente leitura — executadas com argumentos em lista, saída ao vivo, cancelamento, erros clicáveis para arquivo:linha e teste do arquivo atual. `Shift+F10` roda a tarefa principal.
- **Java e Spring Boot em profundidade** — detecção Maven (wrapper e módulos) e Gradle Groovy/Kotlin DSL multi-projeto, Spring Boot por dependências e plugins com versão, escolha de JDK, Eclipse JDT LS com configuração completa, painel de endpoints e beans reconhecidos nas anotações e navegáveis, classe↔teste, criar classe/interface/record/enum/teste com pacote correto, organizar imports, `application.properties/yml` com perfis e completar de chaves conhecidas, tarefas compile/test/classe/método e execução Spring com perfil no ambiente mascarado.
- **Angular e TypeScript** — detecção de workspace e projetos por `angular.json`, componentes com template, estilo e teste associados e navegação entre eles (`Ctrl+Alt+T`), rotas e módulos/standalone reconhecidos, `tsconfig paths`, TypeScript Language Server e Angular Language Service configurados, tarefas `ng serve/build/test/lint` pelo gerenciador do lockfile e criação de componente/serviço com confirmação.
- **Kotlin e KMP** — Gradle Kotlin DSL, source sets `commonMain`/`androidMain`/`iosMain`/`jvmMain` e testes correspondentes, classe↔teste, servidor Kotlin conhecido e tarefas Gradle por alvo.
- **Demais linguagens** — Go, Python, Rust, C/C++, C#, PHP, Ruby e Scala com detecção de projeto, servidor conhecido, tarefas de build/teste e diagnóstico de ferramentas; HTML/CSS/SCSS/JSON/YAML com servidores conhecidos, formatação via prettier quando presente e validação de JSON/YAML com linha do erro.
- **Todo tipo de arquivo de projeto** — `.properties`, `.env`, YAML de CI e docker-compose, `Dockerfile`, `Jenkinsfile`, TOML, INI, JSON/JSONC, XML, Gradle, Terraform, shell, Makefile/CMake, SQL, GraphQL, Proto, HTTP, Markdown/AsciiDoc e CSV são detectados com destaque e comentário no formato certo. Valores de `.env` nunca vão para log ou diagnóstico, e há máscara opcional para escondê-los na tela.
- **Git integrado** — painel de versão (`Alt+9`) com status por branch (ahead/behind), staged/modificados/não rastreados/conflitos, diff por arquivo e por hunk com stage/unstage do hunk, descartar só com confirmação forte, commit com mensagem editável no editor e amend confirmado, log gráfico textual, branches locais e remotas com checkout honesto em árvore suja, stash com confirmação, blame e histórico do arquivo. Fetch/pull/push só por ação explícita — nunca ao abrir o projeto — com a credencial do seu Git (o GrandoJ não pede nem guarda senha) e force push somente com `--force-with-lease` confirmado. Hooks do projeto só rodam em workspace confiável.
- **Depuração e testes** — cliente DAP próprio com breakpoints persistidos, launch/attach explícito (attach só em localhost), continue/pause, step over/into/out, stack, variáveis, watches e console; adaptadores conhecidos por linguagem (debugpy, js-debug, Delve, codelldb, Java/Kotlin) descobertos no PATH e nunca baixados. Painel de testes com hierarquia suite/caso descoberta no projeto e execução de caso individual pela ferramenta real, com resultado e duração da execução.
- **Segurança por padrão** — workspace nasce não confiável: abrir um repositório não executa código dele. Tarefa, script, plugin local ou servidor configurado pelo projeto só roda depois de aprovação explícita e revogável (`:GrandoJTrust`). Configuração inválida vira diagnóstico com fallback por campo, não editor quebrado.
- **Leve para PC fraco** — módulos de linguagem carregam sob demanda: projeto sem aquela linguagem não carrega nem varre nada. Os números medidos estão em [Leveza medida](#leveza-medida).

## Leveza medida

Medições na máquina de desenvolvimento do projeto, build `RelWithDebInfo`, cache quente, mediana de aberturas headless:

| Medição | Resultado |
|---|---|
| Inicialização limpa (`--clean`) | ~14 ms, ~11 MiB de RSS |
| Inicialização padrão (camada IDE) | ~40 ms, ~15 MiB de RSS |
| Sessão com 100 buffers pequenos | ~20 MiB de RSS |
| CPU ociosa | ~0,2% de um núcleo |

Leveza é requisito medido, não slogan: recurso pesado só carrega quando é usado, servidor de linguagem só sobe para a linguagem do projeto aberto e nada é baixado ou instalado sem consentimento.

## Como compilar e rodar

Pré-requisitos de build conforme o [`BUILD.md`](BUILD.md) (compilador C, CMake e Make ou Ninja; em Linux, as dependências são compiladas pelo próprio build). Verificado em Ubuntu 24.04 x86_64 com GCC 13.3 e CMake 3.28:

```bash
git clone https://github.com/jvpgjava/GrandoJ-TUI.git grandoj-tui
cd grandoj-tui
make -j2 CMAKE_BUILD_TYPE=RelWithDebInfo
./build/bin/grandoj --version
./build/bin/grandoj arquivo.java
cmake --install build --prefix ~/.local
~/.local/bin/grandoj .
```

O `--version` mostra as duas versões: `GrandoJ TUI 0.1.0-dev` e a base `NVIM v0.13.0`. A instalação coloca binário, runtime (`share/grandoj/runtime`), página de manual `grandoj.1`, entrada de desktop e ícone próprios — nada por cima do Neovim que você já usa. Configuração, dados, cache e estado ficam em diretórios próprios (`~/.config/grandoj` e equivalentes XDG), separados dos do Neovim; `NVIM_APPNAME` continua valendo como override deliberado. `--clean` e `-u NONE` abrem sem a camada IDE, como no upstream.

## Atalhos principais

Perfil IntelliJ (padrão). As sequências com vírgula são alternativas de terminal e valem só em modo normal, para não interceptar digitação.

| Ação | Atalho | Alternativa |
|---|---|---|
| Pesquisa universal | `F4` | `,s` |
| Paleta de ações | `Ctrl+Shift+A` | `,a` |
| Abrir arquivo por nome | `Ctrl+Shift+N` | `,f` |
| Pesquisar texto no projeto | `Ctrl+Shift+F` | `,g` |
| Substituir no projeto | `Ctrl+Shift+H` | `,h` |
| Arquivos recentes | `Ctrl+E` | `,r` |
| Salvar | `Ctrl+S` | `:w` |
| Ir para declaração | `Ctrl+B` | `gd` |
| Encontrar referências | `Alt+F7` | `gr` |
| Renomear símbolo | `Shift+F6` | `,n` |
| Formatar | `Ctrl+Alt+L` | `,l` |
| Correções rápidas | `Alt+Enter` | `,c` |
| Duplicar / excluir linha | `Ctrl+D` / `Ctrl+Y` | `,d` / `,x` |
| Comentar linha | `Ctrl+/` | `,/` |
| Alternar terminal | `Alt+F12` | `,t` |
| Executar projeto/testes | `Shift+F10` | `,R` |
| Teste do arquivo atual | `Ctrl+Shift+F10` | `,T` |
| Alternar classe e teste (Java) | `Ctrl+Shift+T` | `,j` |
| Painel Java/Spring | `Ctrl+Alt+E` | `,e` |
| Organizar imports (Java) | `Ctrl+Alt+O` | `,u` |
| Componente/template/estilo (Angular) | `Ctrl+Alt+T` | `,m` |
| Painel Git | `Alt+9` | `,G` |
| Commit (Git) | `Ctrl+K` | `,v` |
| Push / pull (Git) | `Ctrl+Shift+K` / `Ctrl+T` | `,V` / `,p` |
| Painel Angular | `Ctrl+Alt+A` | `,A` |
| Alternar classe e teste (Kotlin) | `Ctrl+Alt+K` | `,k` |

Além da tabela: desfazer `Ctrl+Z`, refazer `Ctrl+Shift+Z`, recortar/copiar/colar `Ctrl+X/C/V`, selecionar tudo `Ctrl+A`, mover linha `Alt+Shift+↑/↓`, buscar `Ctrl+F`, substituir `Ctrl+R`, ir para linha `Ctrl+G`, fechar buffer `Ctrl+F4`, navegar buffers `Ctrl+Tab`/`Alt+←/→`. `Ctrl+C` só copia no Visual; no terminal integrado as teclas do shell não são interceptadas.

Nem toda combinação chega a todo terminal: terminais legados não distinguem várias combinações Ctrl/Shift, `Ctrl+S` pode sofrer controle de fluxo e tmux/SSH podem alterar sequências. Por isso toda ação importante tem alternativa, e a ajuda (`:GrandoJKeymap help`) mostra o que o seu terminal entrega. Depuração: `Shift+F9` inicia/continua, `Ctrl+F8` alterna breakpoint, `F8`/`F7`/`Shift+F8` fazem step over/into/out quando o adaptador da linguagem está instalado.

## Comandos

| Comando | O que faz |
|---|---|
| `:GrandoJHealth` | Diagnóstico completo: configuração, confiança, ferramentas e servidores presentes/ausentes com instrução |
| `:GrandoJKeymap [intellij\|vim\|hybrid\|help]` | Trocar perfil sem reiniciar; ajuda de atalhos e conflitos |
| `:GrandoJTrust [status\|allow\|deny\|revoke]` | Confiança do workspace |
| `:GrandoJSearch` | Pesquisa universal |
| `:GrandoJExplorer`, `:GrandoJRoot` | Explorador e root do projeto |
| `:GrandoJLsp [status\|start\|restart]` | Servidores de linguagem |
| `:GrandoJJava [panel\|info\|goto-test\|create\|imports\|profile\|test-class\|test-method\|run-main\|properties]` | Java e Spring Boot |
| `:GrandoJAngular [info\|routes\|related\|generate]` | Angular e TypeScript |
| `:GrandoJKotlin [info\|goto-test]` | Kotlin e KMP |
| `:GrandoJLang [info\|validate\|format]` | Demais linguagens; validar JSON/YAML; formatar com prettier |
| `:GrandoJGit [panel\|commit\|amend\|fetch\|pull\|push [force]\|log\|blame\|history\|branch [nome]]` | Git integrado: painel, commit, remoto explícito, log, blame e histórico |
| `:GrandoJDebug [panel\|start\|stop\|breakpoint\|watch\|eval]` | Depuração DAP |
| `:GrandoJTests` | Painel de testes suite/caso |
| `:GrandoJActions` | Todas as ações registradas |

## Configuração

A configuração fica em `~/.config/grandoj/grandoj.lua` e retorna uma tabela. Campo inválido volta ao padrão e o problema aparece no `:GrandoJHealth` — configuração errada nunca derruba o editor.

```lua
return {
  keymap = 'intellij',        -- intellij | vim | hybrid
  theme = 'grandoj',          -- grandoj | grandoj-light | none
  mode = 'default',           -- default | lite (desliga opcionais, mantém proteções)
  icons = 'unicode',          -- unicode | ascii (sem depender de Nerd Font)
  env_mask = true,            -- esconder valores do .env na tela
  jdk_home = '',              -- vazio: JAVA_HOME, depois PATH
  java_profiles = 'dev',      -- perfis Spring padrão da execução
  keybindings = {             -- remapear por ID de ação; false remove
    ['grandoj.editor.save'] = '<C-s>',
  },
  lsp_servers = {             -- adicionar/trocar/desligar servidor conhecido
    -- python = false,
  },
  tasks = {                   -- tarefas suas, argumentos em lista
    { name = 'Meu build', cmd = { 'make', 'all' } },
  },
}
```

Tarefas e servidores definidos **pelo projeto** (`.grandoj/tasks.json`, `.grandoj/lsp.json`) só executam em workspace confiável.

## Linguagens e formatos

O editor não conhece cada framework ou biblioteca — quem conhece é o servidor da linguagem lendo os arquivos do projeto (`pom.xml`, `package.json`, `angular.json`, `Cargo.toml` e afins). O GrandoJ garante detecção, root por marcadores, destaque, comentário correto, tarefas e ativação automática do servidor conhecido quando ele já está instalado; quando falta, o `:GrandoJHealth` diz o que instalar, sem baixar nada sozinho.

| Linguagem | Suporte hoje |
|---|---|
| Java / Spring Boot | Profundo: Maven/Gradle multi-módulo, JDT LS configurado, endpoints/beans, classe↔teste, criar tipo, properties com perfis, tarefas com filtro classe/método |
| Angular / TypeScript | Workspace e projetos, componente↔template/estilo/teste, rotas, tsconfig paths, TS + Angular Language Service, tarefas `ng`, gerar componente/serviço |
| Kotlin / KMP | Gradle Kotlin DSL, source sets por alvo, classe↔teste, servidor Kotlin, tarefas Gradle |
| Go | `go.mod`, gopls, build/test/vet/run |
| Python | pyright ou pylsp, venv detectado (sem ativar em silêncio), pytest/Django |
| Rust | Cargo, rust-analyzer, build/test/run |
| C / C++ | clangd, CMake, `compile_commands.json` |
| C# | `.sln`/`.csproj`, csharp-ls ou OmniSharp, tarefas dotnet |
| PHP | Composer, intelephense, PHPUnit |
| Ruby | Gemfile, ruby-lsp, RSpec/Rake |
| Scala | sbt, Metals, compile/test/run |
| HTML/CSS/SCSS/JSON/YAML | Servidores conhecidos, formatar com prettier, validar JSON/YAML |
| Configs e infra | `.properties`, `.env`, YAML de CI/compose, Dockerfile, Jenkinsfile, TOML, INI, XML, Terraform, shell, Makefile/CMake, SQL, GraphQL, Proto, HTTP, Markdown/AsciiDoc, CSV |

## Arquitetura

O núcleo é o do Neovim em C, com TUI, API `vim.*`, buffers, macros, undo/redo e RPC preservados — compatibilidade com o ecossistema existente é requisito. A camada IDE vive em Lua, em módulos pequenos e carregados sob demanda: núcleo e registro de ações, keymaps, workspace e confiança, explorador, pesquisa, LSP, tarefas, terminal e um módulo por linguagem com profundidade própria. Menus, paleta, atalhos e testes chamam as mesmas ações pelo mesmo identificador.

Dois princípios atravessam o desenho. **Baixo consumo medido:** recurso pesado só carrega quando é usado, e os números de startup e memória são acompanhados como orçamento, não como curiosidade. **Segurança desde a fundação:** abrir um repositório não executa código dele; um editor executa código por design, e aqui isso é decisão explícita do usuário, revogável a qualquer momento.

Sem backend obrigatório, conta, telemetria, Electron, navegador embarcado, servidor web ou JVM para a interface. Linux primeiro; macOS e Windows nativo são caminho planejado, ainda não validados.

## Limitações e próximos passos

O que ainda não existe, declarado sem maquiagem:

- **Plugins e temas de terceiros** com manifesto e permissões.
- **Distribuição multiplataforma**: pacotes e instaladores, macOS e Windows validados, pipeline de CI do projeto.
- Servidores de linguagem e parsers Tree-sitter além dos embarcados dependem do que você instalar — o editor diagnostica e instrui, nunca baixa sozinho. Alvos iOS de KMP compilam só em macOS com Xcode.
- Reconhecimentos textuais (endpoints Spring, rotas Angular) têm limite declarado: constantes e montagens em runtime quem resolve é o servidor da linguagem.

## Qualidade

A suíte própria do GrandoJ cobre bootstrap e isolamento de diretórios, configuração e confiança de workspace, layout e temas, perfis de atalhos, explorador e clique, pesquisa universal, LSP com servidor de teste falando o protocolo de verdade, terminal e tarefas, Java/Spring, Angular/Kotlin e demais linguagens, Git integrado com repositório e remoto locais de teste, depuração DAP com adaptador de teste falando o protocolo — dezenas de testes funcionais rodando sobre a infraestrutura de testes upstream, ao lado dos testes unitários e funcionais herdados da base. Defeito encontrado em sessão real de uso vira correção com captura de prova, não nota de rodapé.

## Origem do código

O GrandoJ TUI parte de um snapshot do código-fonte do [Neovim](https://github.com/neovim/neovim) na versão estável **v0.13.0** (commit upstream `16d7f0183c8213197910de9c444f7e918d30cf30`), importado sem o histórico de commits do projeto original. O código dessa base é de autoria do projeto Neovim e de seus contribuidores, sob as licenças em [`LICENSE.txt`](LICENSE.txt), preservadas integralmente; os commits de importação estarem no nome do mantenedor deste repositório não transfere essa autoria. Arquivos que a importação não pôde carregar (binários e encodings legados) são conhecidos e declarados, sem exclusão silenciosa.

## Licenças

As licenças e notices da base Neovim estão em [`LICENSE.txt`](LICENSE.txt) e valem para o código herdado. O código próprio do GrandoJ segue o mesmo regime de licenciamento do repositório.

## Como contribuir

Issues e pull requests são bem-vindos. Para contribuir com código:

1. Compile e rode os testes da área que você tocar (a suíte do GrandoJ fica em `test/functional/grandoj/`).
2. Commits pequenos, no padrão Conventional Commits em português.
3. Feature nova precisa de teste e de estado honesto: o que não funciona fica declarado, não escondido.
4. Leveza e segurança são requisitos: nada de download automático, nada executando código de projeto sem confiança, módulo pesado carregando sob demanda.

---

<p align="center">Feito por <strong>João Vitor Prestes Grando</strong> — para quem quer uma IDE de verdade sem sair do terminal.</p>
