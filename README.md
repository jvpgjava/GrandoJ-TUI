<p align="center">
  <img alt="Logo do GrandoJ TUI" src="assets/grandoj-logo.png" width="220" />
</p>

<h1 align="center">GrandoJ TUI</h1>

<p align="center"><strong>Your terminal. Your IDE.</strong></p>

<p align="center"><strong>Uma IDE completa e universal que roda inteiramente no terminal — qualquer linguagem, framework, biblioteca ou tipo de projeto, com os atalhos de quem vem do IntelliJ, a eficiência de quem vive no Neovim e leveza para PC fraco.</strong></p>

<p align="center">
  <a href="https://github.com/jvpgjava/GrandoJ-TUI/releases/latest"><img alt="Release mais recente" src="https://img.shields.io/github/v/release/jvpgjava/GrandoJ-TUI?style=flat-square&color=14532D&label=release" /></a>
  <a href="https://github.com/jvpgjava/GrandoJ-TUI/actions/workflows/release.yml"><img alt="Build e release" src="https://github.com/jvpgjava/GrandoJ-TUI/actions/workflows/release.yml/badge.svg" /></a>
  <img alt="Linux, Windows e macOS" src="https://img.shields.io/badge/Linux%20%7C%20Windows%20%7C%20macOS-14532D?style=flat-square" />
  <img alt="Qualquer linguagem, qualquer projeto" src="https://img.shields.io/badge/qualquer_linguagem-qualquer_projeto-14532D?style=flat-square" />
  <img alt="Base Neovim v0.13.0" src="https://img.shields.io/badge/base-Neovim_v0.13.0-14532D?style=flat-square" />
  <a href="LICENSE"><img alt="Licença Apache-2.0" src="https://img.shields.io/badge/licen%C3%A7a-Apache--2.0-14532D?style=flat-square" /></a>
</p>

<p align="center">
  <a href="#sobre-o-projeto">Sobre</a> ·
  <a href="#como-o-grandoj-ajuda-no-dia-a-dia">No dia a dia</a> ·
  <a href="#leveza-medida">Leveza</a> ·
  <a href="#instalação">Instalação</a> ·
  <a href="#primeiros-passos">Primeiros passos</a> ·
  <a href="#arquitetura-e-detalhes-técnicos">Arquitetura</a> ·
  <a href="#limitações">Limitações</a>
</p>

---

<p align="center">
  <img alt="GrandoJ TUI rodando um projeto Java: toolbar, explorador, editor com breadcrumbs, terminal integrado e status bar" src="assets/grandoj-ide.png" width="100%" />
</p>

<p align="center"><em>A IDE em uso, num projeto de exemplo: toolbar com Abrir/Salvar/Buscar/Rodar/Testes, tool windows à esquerda, abas e breadcrumbs no editor, painéis embaixo e status bar completa — tudo no terminal, com mouse e teclado.</em></p>

| Pesquisa universal | Git integrado |
|---|---|
| ![Pesquisa universal com arquivos, conteúdo, buffers e preview](assets/grandoj-busca.png) | ![Painel Git com branch, modificados e ações](assets/grandoj-git.png) |
| Arquivos, conteúdo e buffers numa busca só, com preview | Branch, staged, modificados e conflitos sem sair da IDE |

| Testes | Debug |
|---|---|
| ![Painel de testes com suite e caso JUnit reconhecidos](assets/grandoj-testes.png) | ![Painel de debug com breakpoint marcado no editor](assets/grandoj-debug.png) |
| Suite e caso reconhecidos, execução pela ferramenta do projeto | Breakpoints no editor e sessão pelo adaptador da linguagem |

| Tema claro | Fundo transparente |
|---|---|
| ![Tema claro do GrandoJ TUI](assets/grandoj-tema-claro.png) | ![Fundo transparente seguindo o terminal](assets/grandoj-transparente.png) |
| Claro de verdade, com contraste medido | O fundo segue o seu terminal, com blur se ele tiver |

---

## Sobre o Projeto

Quem programa — em qualquer linguagem, framework ou stack — costuma morar numa IDE pesada: ela conhece o projeto inteiro, refatora com segurança, roda o teste certo com um atalho — e cobra isso em memória, tempo de abertura e uma janela que só funciona no desktop. Quem vai pro terminal ganha leveza e perde quase tudo isso: os atalhos mudam, a navegação vira caça ao arquivo e montar uma configuração decente vira um projeto paralelo.

O GrandoJ TUI existe para fechar essa conta. É uma IDE que roda **inteiramente no terminal** — inclusive por SSH e dentro do tmux — construída como fork real do código-fonte do [Neovim](https://github.com/neovim/neovim), não como configuração, wrapper ou coleção de plugins. O perfil de atalhos padrão é o familiar ao IntelliJ IDEA (`Ctrl+Shift+N` para abrir arquivo, `Alt+Enter` para correções rápidas, `Shift+F6` para renomear), sem desativar a edição modal: `Esc`, `:w`, `dd`, macros e comandos Ex continuam funcionando, e quem prefere pode trocar para o perfil Vim ou híbrido.

| | IDE de desktop | Editor de terminal cru | GrandoJ TUI |
|---|---|---|---|
| Conhece o projeto (LSP, refatoração, testes) | Sim | Só montando na mão | Sim, pronto |
| Qualquer linguagem e tipo de projeto | Depende da IDE | Sim, mas cru | Sim, com inteligência de código |
| Atalhos do IntelliJ | Sim | Não | Sim, é o padrão |
| Roda por SSH/tmux | Não | Sim | Sim |
| Abertura e memória | Segundos, centenas de MB | Instantâneo, poucos MB | ~33 ms, ~15 MiB medidos |
| PC fraco | Sofre | Roda | Roda, com modo Lite |

Não há linguagem de primeira classe e resto de segunda: o GrandoJ abre **qualquer projeto e qualquer arquivo** automaticamente — código de qualquer linguagem, `.properties`, `.env`, configurações, `Dockerfile`, `Jenkinsfile`, arquivos de CI/CD e o que mais o projeto tiver — e aciona, sob demanda, o servidor LSP genérico da linguagem e as ferramentas do próprio projeto. Java/Spring Boot, Angular/TypeScript e Kotlin têm profundidade extra (painéis e navegações próprias), mas são exemplo dessa profundidade, não o limite do editor. Abrir um arquivo de texto não sobe JDK, Node nem servidor nenhum. Sem conta, sem telemetria obrigatória, sem Electron, sem navegador embarcado: o editor é um binário nativo com runtime próprio, feito para máquina modesta e para quem trabalha longe da própria mesa.

O GrandoJ TUI é criado e mantido por **João Vitor Prestes Grando**, engenheiro de software.

> **Estado do projeto:** em desenvolvimento ativo, versão `0.1.0-dev`. O que está descrito abaixo como funcional existe e é testado; o que ainda não existe está declarado nas [limitações](#limitações), sem promessa antecipada.

---

## Como o GrandoJ ajuda no dia a dia

- **Você não reaprende a editar**: atalhos do IntelliJ por padrão, perfis Vim e híbrido a um comando de distância (`:GrandoJKeymap`), ajuda de atalhos e conflitos, e mapeamento seu nunca sobrescrito.
- **O projeto inteiro a um atalho**: pesquisa universal para arquivos, conteúdo, ações, buffers e recentes numa entrada só, com preview; substituir no projeto só com preview e confirmação por arquivo.
- **Explorador que responde ao mouse**: clicar expande pasta e abre arquivo, com root por marcadores, gitignore respeitado, status Git por arquivo e teclado completo para quem não tira a mão dele.
- **Inteligência de código de verdade, na linguagem do projeto**: LSP genérico por linguagem com declaração, referências, renomear multifile com preview, formatar, correções rápidas, hover, símbolos e diagnósticos no painel de problemas — servidor só sobe se já estiver instalado, sem download silencioso.
- **Qualquer projeto, qualquer arquivo**: código, `.properties`, `.env`, YAML de CI e compose, `Dockerfile`, `Jenkinsfile`, Terraform, TOML, XML, SQL, Markdown e dezenas de outros formatos abrem com destaque e comentário corretos, root e tarefas detectados pelo tipo de projeto. Valor de `.env` nunca vai para log e pode ficar mascarado na tela.
- **Profundidade extra onde ela existe**: Java/Spring (Maven/Gradle multi-módulo, endpoints e beans navegáveis, classe↔teste), Angular (componente↔template/estilo/teste, rotas, `tsconfig paths`) e Kotlin/KMP (source sets por alvo) têm painéis e navegações próprias — e Go, Python, Rust, C/C++, C#, PHP, Ruby, Scala e as demais linguagens funcionam pelo mesmo caminho universal de LSP, tarefas e diagnóstico.
- **Rodar, testar e depurar no mesmo lugar**: terminal integrado, tarefas descobertas automaticamente (Maven, Gradle, npm, Make, Cargo, Go, pytest, Compose), erros clicáveis para arquivo:linha, painel de testes e depuração DAP com breakpoints persistidos.
- **Git sem trocar de janela**: status, diff por hunk com stage/unstage, commit, log, branches, stash, blame e histórico — fetch, pull e push só por ação explícita, com a credencial do seu Git.
- **IA opcional, desligada por padrão**: se você ligar, ela explica seleção ou erro, gera teste, refatora com preview em diff, completa sob demanda e conversa com o contexto que você escolher — nada é enviado ao digitar nem ao abrir projeto, e o modo Lite nem carrega IA. Detalhes em [IA opcional](#ia-opcional-desligada-por-padrão).
- **Abrir repositório de estranho não executa código dele**: workspace nasce não confiável; tarefa, script, binário do projeto e servidor que constrói o projeto só rodam depois da sua aprovação explícita e revogável (`:GrandoJTrust`).

---

## Destaques por área

- **Atalhos do IntelliJ, Vim e híbrido** — três perfis sobre um registro de ações independente da tecla: salvar, desfazer, copiar/colar, duplicar e excluir linha, comentar, buscar, paleta de ações, pesquisa universal, declaração, referências, renomear com preview e correções rápidas. Troca de perfil sem reiniciar (`:GrandoJKeymap`), ajuda de atalhos e conflitos, remapeamento sem editar internos, tela de atalhos configuráveis (`:GrandoJKeybindings`: busca, troca capturando a tecla, conflito avisado sem aplicar, reset por ação e geral, salvo em JSON privado nos dados e valendo sobre o perfil ativo — inclusive ação sem tecla padrão e o perfil Vim) e mapeamento do usuário nunca sobrescrito.
- **Layout de IDE no terminal** — na linguagem visual das IDEs modernas, com identidade verde própria: toolbar superior com projeto, branch e botões Abrir/Salvar/Buscar/Rodar/Testes/Git/Terminal/IA/Ajuda clicáveis, faixa de ferramentas à esquerda (Projeto, Buscar, Git, Rodar, Depurar, Problemas, Terminal, Testes, IA, API, Banco, Docker, GitHub), cada painel e aba com `[×]` visível para fechar no clique, explorador, abas de editor com ícone, indicador de modificado e fechar, breadcrumbs de caminho/classe/método clicáveis, painéis inferiores com abas clicáveis — tudo respondendo no primeiro clique, sem clique só para focar —, status bar com branch, diagnósticos, indentação, fim de linha e posição, paleta flutuante de ações, temas escuro e claro originais e layout que se adapta de 80×24 a telas largas. Cada barra pode ser desligada na configuração.
- **Explorador com clique** — root do projeto por marcadores, gitignore respeitado, status Git por arquivo, clicar expande pastas e abre arquivos (teclado completo também), criar/renomear/mover/excluir com confirmação, atualização automática quando arquivos mudam, sessões e recentes salvos como dados.
- **Pesquisa universal** — uma entrada só para arquivos por nome, conteúdo no projeto, ações, buffers abertos e recentes, agrupados e com preview; motor ripgrep quando presente e fallback interno quando não, substituir no projeto só com preview e confirmação por arquivo.
- **LSP e Tree-sitter** — cliente sobre o `vim.lsp` upstream com registro extensível de servidores conhecidos por linguagem, ativação automática só quando o binário já existe na máquina, diagnóstico honesto com instrução de instalação quando falta e nenhum download automático. Declaração, referências, renomear multifile com preview, formatar, code actions, hover, assinatura, símbolos na pesquisa universal e diagnósticos no painel de problemas. Tree-sitter sob demanda quando há parser, sintaxe clássica como fallback declarado, pares automáticos e snippets do usuário.
- **Terminal e tarefas** — terminal integrado com várias sessões nomeadas (`Alt+F12`), cwd no root do projeto e shell do usuário. Tarefas descobertas automaticamente por tipo de projeto — Maven/Gradle (incluindo `run` de aplicação Kotlin), scripts npm/pnpm/yarn/bun e tarefas Deno, entrada `main` do `package.json`, Make, Cargo, Go (incluindo `cmd/*/main.go`), Python (`main.py`/`app.py`/`__main__.py`, `[project.scripts]`, pytest/Django), CMake/Meson, dotnet, PHP (Laravel `artisan serve`, servidor embutido em `public/`, `composer test` só quando o script existe), Rails (`bin/rails server`), Docker/Compose e stages do Jenkinsfile em somente leitura; o arquivo atual (Python/JS/Ruby/PHP/shell/Lua) também pode ser executado como tarefa — executadas com argumentos em lista, saída ao vivo, cancelamento, erros clicáveis para arquivo:linha e teste do arquivo atual. `Shift+F10` roda a tarefa principal.
- **Universal por construção** — detecção automática de projeto e de arquivo, root por marcadores, registro LSP genérico e extensível por linguagem, tarefas descobertas pelo tipo de projeto e Git, testes e depuração para todos. Nenhuma linguagem é pré-requisito para o editor funcionar bem; onde há módulo de profundidade extra, ele soma ao caminho universal em vez de substituí-lo.
- **Java e Spring Boot em profundidade extra** — detecção Maven (wrapper e módulos) e Gradle Groovy/Kotlin DSL multi-projeto, Spring Boot por dependências e plugins com versão, escolha de JDK, Eclipse JDT LS com configuração completa, painel de endpoints e beans reconhecidos nas anotações e navegáveis, classe↔teste, criar classe/interface/record/enum/teste com pacote correto, organizar imports, `application.properties/yml` com perfis e completar de chaves conhecidas, tarefas compile/test/classe/método e execução Spring com perfil no ambiente mascarado.
- **Angular e TypeScript em profundidade extra** — detecção de workspace e projetos por `angular.json`, componentes com template, estilo e teste associados e navegação entre eles (`Ctrl+Alt+T`), rotas e módulos/standalone reconhecidos, `tsconfig paths`, TypeScript Language Server e Angular Language Service configurados, tarefas `ng serve/build/test/lint` pelo gerenciador do lockfile e criação de componente/serviço com confirmação.
- **Kotlin e KMP em profundidade extra** — Gradle Kotlin DSL, source sets `commonMain`/`androidMain`/`iosMain`/`jvmMain` e testes correspondentes, classe↔teste, servidor Kotlin conhecido e tarefas Gradle por alvo.
- **Todas as outras linguagens, pelo mesmo caminho** — Go, Python, Rust, C/C++, C#, PHP, Ruby e Scala com detecção de projeto, servidor conhecido, tarefas de build/teste e diagnóstico de ferramentas; HTML/CSS/SCSS/JSON/YAML com servidores conhecidos, formatação via prettier quando presente e validação de JSON/YAML com linha do erro.
- **Todo tipo de arquivo de projeto** — `.properties`, `.env`, YAML de CI e docker-compose, `Dockerfile`, `Jenkinsfile`, TOML, INI, JSON/JSONC, XML, Gradle, Terraform, shell, Makefile/CMake, SQL, GraphQL, Proto, HTTP, Markdown/AsciiDoc e CSV são detectados com destaque e comentário no formato certo. Valores de `.env` nunca vão para log ou diagnóstico, e há máscara opcional para escondê-los na tela.
- **Git integrado** — painel de versão (`Alt+9`) com status por branch (ahead/behind), staged/modificados/não rastreados/conflitos, diff por arquivo e por hunk com botão clicável de stage/unstage em cada hunk, descartar só com confirmação forte, commit com mensagem editável no editor e amend confirmado, log gráfico textual, branches locais e remotas com checkout honesto em árvore suja, stash com confirmação, blame e histórico do arquivo. Fetch/pull/push só por ação explícita — nunca ao abrir o projeto — com a credencial do seu Git (o GrandoJ não pede nem guarda senha) e force push somente com `--force-with-lease` confirmado. Hooks, filtros (inclusive LFS) e demais comandos apontados pelo `.git/config` do projeto só rodam em workspace confiável; sem confiança o painel funciona com esses pontos neutralizados e o conteúdo cru.
- **Depuração e testes** — cliente DAP próprio com breakpoints persistidos, launch/attach explícito (attach só em localhost), continue/pause, step over/into/out, stack, variáveis, watches e console; adaptadores conhecidos por linguagem (debugpy, js-debug, Delve, codelldb, netcoredbg para C#, Java/Kotlin) descobertos no PATH e nunca baixados; `.grandoj/launch.json` do projeto vira escolha ao iniciar o debug (só em workspace confiável). PHP (vscode-php-debug/Xdebug), Ruby (rdbg) e Scala (Metals) têm adaptador conhecido e launch derivado; shell não tem — declarado no diagnóstico, sem fingir suporte. Ruby/Scala falam DAP por socket/TCP: detectados e com launch pronto, a sessão completa depende do transporte socket no cliente (declarado no diagnóstico). Painel de testes com hierarquia suite/caso descoberta no projeto e execução de caso individual pela ferramenta real, com resultado e duração da execução.
- **Plugins e temas** — API de extensão para registrar ações, atalhos e temas sem tocar no núcleo; gerenciador local listar/ativar/desativar/instalar por origem aprovada com confirmação, SHA-256 e rollback, sem hook de instalação silencioso. Plugin é código Lua com acesso local: o risco é declarado e modo limpo nunca carrega plugin. Temas claro/escuro e variantes validadas por contraste WCAG AA; configuração exporta/importa só como dados JSON validados, nunca executando Lua importado.
- **Segurança por padrão** — workspace nasce não confiável: abrir um repositório não executa código dele. Tarefa, depuração, script, binário do projeto (wrapper, `node_modules/.bin`, prettier local), servidor configurado pelo projeto e servidor conhecido que importa/constrói o projeto (JDT LS, Angular, TypeScript, rust-analyzer, Metals, entre outros) só rodam depois de aprovação explícita e revogável (`:GrandoJTrust`); symlink ou alias não contorna a decisão. Nem o Git escapa: em repositório não confiável, hooks, fsmonitor, pager, diff externo, filtros, credential helper, `sshCommand` e transporte `ext::` apontados pelo `.git/config` do projeto são neutralizados. Nome de arquivo, branch e saída de processo com sequência ANSI ou caractere de controle são exibidos como dado inofensivo, valor de `.env` é mascarado em busca/preview/comando exibido e o estado do editor (sessão, recentes, histórico) é gravado privado e de forma atômica. Configuração inválida — do usuário ou do projeto — vira diagnóstico com fallback, não editor quebrado nem execução silenciosa.
- **Leve para PC fraco, com modo Lite** — módulos de linguagem, Git, debug, tarefas, terminal e painéis carregam sob demanda: abrir um texto não sobe nada disso. O modo Lite (`mode = 'lite'`) desliga LSP automático, Tree-sitter, plugins, tela de abertura e restauração de layout, mantendo edição, atalhos, busca e explorador sob demanda — e nunca desliga confiança de workspace, swap/undo ou confirmações. Arquivo grande ou minificado degrada destaque/LSP com aviso, sem travar a edição. Os números medidos estão em [Leveza medida](#leveza-medida).

---

## Leveza medida

Medições na máquina de desenvolvimento do projeto, build `RelWithDebInfo`, cache quente, sem LSP, mediana de 30 aberturas headless — reproduzíveis com `python3 scripts/grandoj/benchmark.py`:

| Medição | Resultado | Orçamento declarado |
|---|---|---|
| Inicialização limpa (`--clean`) | ~15 ms, ~11 MiB de RSS | ≤ 25 ms, ≤ 16 MiB |
| Inicialização padrão (camada IDE) | ~33 ms, ~15 MiB de RSS | ≤ 60 ms, ≤ 25 MiB |
| Com layout IDE aberto | ~33 ms, ~15 MiB de RSS | — |
| Modo Lite | ~31 ms, ~14 MiB de RSS | ≤ 50 ms, ≤ 22 MiB |
| Sessão com 100 buffers pequenos | ~16 MiB de RSS | ≤ 40 MiB |
| CPU ociosa | ~0% de um núcleo | < 1% |

O orçamento é regressivo: o script de benchmark sai com erro se algum cenário estourar. Servidor de linguagem pesado (JDT LS, Angular) consome o que consome — o orçamento vale para o editor sem LSP, e o `:GrandoJPerf` mostra limites, módulos carregados e buffers degradados.

Limites que seguram máquina fraca e repositório grande, todos configuráveis: arquivo acima de 2 MiB, 100 mil linhas ou linha acima de 10 mil bytes (minificado) abre sem destaque/Tree-sitter/LSP/pares automáticos, com aviso — edição, busca no buffer, undo e swap normais. Explorador lista até 2.000 entradas e declara o corte; busca de conteúdo para no limite de resultados (padrão 200) com timeout e cancelamento, sem guardar a saída inteira do ripgrep na memória. Nada é baixado ou instalado sem consentimento.

---

## Instalação

### Portátil: baixar, descompactar e usar — sem instalar

O jeito mais simples de espalhar e usar em qualquer máquina, inclusive PC empresarial sem permissão de instalar: baixe o pacote do seu sistema na [release mais recente](https://github.com/jvpgjava/GrandoJ-TUI/releases/latest), descompacte em qualquer pasta ou pendrive e rode direto — `bin/grandoj` no Linux/macOS, `bin\grandoj.exe` no Windows. Nada é instalado, nada vai para o registro e nada escreve na sua home: o arquivo `portable` que vem na pasta faz configuração, estado, cache, plugins e sessões viverem em `data/` dentro da própria pasta. Leve a pasta para outra máquina e sua IDE vai junto; apagar a pasta remove tudo. Quer usar as pastas normais do sistema a partir da pasta extraída? Apague o arquivo `portable`. Também dá para forçar com `GRANDOJ_PORTABLE=1`. Limite honesto: política de empresa pode bloquear executável desconhecido mesmo portátil — nesse caso, rode o GrandoJ num servidor e acesse por SSH, que no PC só fica o terminal.

### Instalado

Cada merge na `main` gera automaticamente uma versão nova: o GitHub Actions compila, testa e empacota em máquinas nativas de Linux, Windows e macOS e publica a [release mais recente](https://github.com/jvpgjava/GrandoJ-TUI/releases/latest) com os instaladores e o `SHA256SUMS`. Se qualquer build ou teste falhar, nada é publicado. Confira sempre o checksum antes de instalar. Os pacotes trazem binário e runtime completo — sem precisar de Neovim instalado e sem tocar na configuração dele.

**Linux x86_64** — [tarball](https://github.com/jvpgjava/GrandoJ-TUI/releases/latest/download/grandoj-linux-x86_64.tar.gz) ou [.deb](https://github.com/jvpgjava/GrandoJ-TUI/releases/latest/download/grandoj-linux-amd64.deb) (Debian/Ubuntu):

```bash
sha256sum -c SHA256SUMS

# Tarball: instala em qualquer prefixo, sem sudo (padrão ~/.local)
tar -xzf grandoj-linux-x86_64.tar.gz
./grandoj-linux-x86_64/install.sh ~/.local
grandoj --version
grandoj .

# Remover (só apaga o que o instalador colocou; sua configuração fica)
~/.local/share/grandoj/uninstall.sh ~/.local

# Debian/Ubuntu: pacote .deb
sudo dpkg -i grandoj-linux-amd64.deb
```

**Windows x86_64** — [zip](https://github.com/jvpgjava/GrandoJ-TUI/releases/latest/download/grandoj-windows-x86_64.zip): descompacte em qualquer pasta e rode `bin\grandoj.exe` no Windows Terminal ou PowerShell. Nada é escrito no registro. O WSL também funciona, com o pacote Linux acima.

**macOS Apple Silicon** — [tarball](https://github.com/jvpgjava/GrandoJ-TUI/releases/latest/download/grandoj-macos-arm64.tar.gz):

```bash
tar -xzf grandoj-macos-arm64.tar.gz
./grandoj-macos-arm64/install.sh ~/.local
grandoj --version
```

Os pacotes ainda não são assinados: no macOS o Gatekeeper pode pedir confirmação em Ajustes do Sistema → Privacidade e Segurança na primeira execução, e no Windows o SmartScreen pode avisar.

Instalar de novo por cima é seguro (idempotente) e serve como atualização manual: baixe o pacote novo, confira o checksum e instale; para voltar, instale o pacote anterior do mesmo jeito. Não há atualização automática silenciosa. Os pacotes Linux são gerados de forma reproduzível por `scripts/grandoj/package.sh`; o pipeline Jenkins do projeto (`Jenkinsfile`) valida build, testes, pacote e smoke de instalação limpa no Linux e arquiva o artefato dele, enquanto a publicação multiplataforma é do GitHub Actions (`.github/workflows/release.yml`). AppImage não é oferecido por enquanto: a ferramenta oficial não vem nas distribuições e o projeto não baixa nada por você.

A versão tem fonte única no arquivo [`VERSION`](VERSION): binário, camada Lua, pacotes e [`CHANGELOG.md`](CHANGELOG.md) leem ou conferem o mesmo valor, e a tag de cada release acrescenta o número sequencial da publicação (ex. `v0.1.0-dev.42`). O `--version` mostra também a base Neovim.

---

## Primeiros passos

```bash
grandoj .                 # abre o projeto da pasta atual
grandoj caminho/do/arquivo  # abre um arquivo qualquer
grandoj --version         # versão do GrandoJ e da base Neovim
```

A tela inicial é guiada: clique em **Abrir pasta**, **Abrir arquivo**, **Novo arquivo**, **Buscar**, **Rodar**, **Testes**, **Git**, **Terminal**, **IA** ou **Ajuda** — ou aperte o número da ação. Painel inferior e IA nunca reabrem sozinhos ocupando a tela. A barra inferior diz onde você está (**EDITANDO**, **NAVEGAR**, Arquivos, Git, Terminal ou IA) e o próximo gesto útil; `Esc` volta ao editor nos painéis e `F1` abre ajuda clicável.

Ao abrir um projeto novo, o workspace nasce **não confiável**: você navega, edita e busca normalmente, mas nada do projeto executa até você aprovar com `:GrandoJTrust`. Para conferir o que a sua máquina tem (JDK, servidores de linguagem, ferramentas) e o que falta, rode `:GrandoJHealth` — ele diz o que instalar, sem baixar nada sozinho.

### Atalhos essenciais

Perfil IntelliJ (padrão). As sequências com vírgula são alternativas de terminal e valem só em modo normal, para não interceptar digitação.

| Ação | Atalho | Alternativa |
|---|---|---|
| Pesquisa universal | `F4` | `,s` |
| Ajuda e atalhos | `F1` | `,?` |
| Abrir pasta do projeto | `Ctrl+O` | clique em Abrir |
| Novo arquivo | `Ctrl+N` | `,N` |
| Paleta de ações | `Ctrl+Shift+P` ou `Ctrl+Shift+A` | `,a` |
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
| Alternar explorador de projeto | `Alt+1` | `,E` |
| Tela inteira do editor (esconde barras e painéis) | `Ctrl+Shift+F12` | `,F` |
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
| Chat de IA lateral (abre/fecha) | `Alt+7` | `,7` |
| IA: explicar seleção ou erro | `Ctrl+Alt+I` | `,I` |
| IA: chatzinho (Enter envia, Ctrl+J quebra linha, `@` anexa arquivo) | `Ctrl+Alt+C` | `,C` |
| IA: completar sob demanda | `Ctrl+Alt+Espaço` | `,S` |
| Alternar classe e teste (Kotlin) | `Ctrl+Alt+K` | `,k` |

Além da tabela: desfazer `Ctrl+Z`, refazer `Ctrl+Shift+Z`, recortar/copiar/colar `Ctrl+X/C/V`, selecionar tudo `Ctrl+A`, mover linha `Alt+Shift+↑/↓`, buscar `Ctrl+F`, substituir `Ctrl+R`, ir para linha `Ctrl+G`, fechar buffer `Ctrl+F4`, navegar buffers `Ctrl+Tab`/`Alt+←/→`. `Ctrl+C` só copia no Visual; no terminal integrado as teclas do shell não são interceptadas.

Nem toda combinação chega a todo terminal: terminais legados não distinguem várias combinações Ctrl/Shift, `Ctrl+S` pode sofrer controle de fluxo e tmux/SSH podem alterar sequências. Por isso toda ação importante tem alternativa, e a ajuda (`F1`) mostra o que o seu terminal entrega. Depuração: `Shift+F9` inicia/continua, `Ctrl+F8` alterna breakpoint, `F8`/`F7`/`Shift+F8` fazem step over/into/out quando o adaptador da linguagem está instalado.

### Comandos

| Comando | O que faz |
|---|---|
| `:GrandoJHealth` | Diagnóstico completo: configuração, confiança, ferramentas e servidores presentes/ausentes com instrução |
| `:GrandoJKeymap [intellij\|vim\|hybrid\|help]` | Trocar perfil sem reiniciar; ajuda de atalhos e conflitos |
| `:GrandoJKeybindings [busca\|reset]` | Atalhos configuráveis do chat e da IDE: buscar digitando, `Enter` troca capturando a tecla, `Ctrl+R` padrão da ação, reset geral; conflito é avisado e nada é aplicado por cima; persiste em JSON privado na pasta de dados, valendo sobre o perfil ativo |
| `:GrandoJTrust [status\|allow\|deny\|revoke]` | Confiança do workspace |
| `:GrandoJSearch [everywhere\|files\|content\|actions\|recents\|symbols]` | Pesquisa universal (arquivos, conteúdo, ações, recentes e símbolos) |
| `:GrandoJOpen [pasta]`, `:GrandoJHelp` | Abrir pasta pelo seletor/caminho; ajuda clicável |
| `:GrandoJPalette` | Paleta de ações em português (digitar filtra, clique executa) |
| `:GrandoJLayout`, `:GrandoJSidebar`, `:GrandoJBottom [terminal\|problemas\|tarefas\|java\|git\|debug\|testes]`, `:GrandoJFullscreen` | Layout IDE, explorador, painel inferior e tela inteira do editor |
| `:GrandoJExplorer`, `:GrandoJRoot` | Explorador e root do projeto |
| `:GrandoJSession [save\|restore]` | Sessão do projeto (somente dados) |
| `:GrandoJSplash` | Tela de abertura |
| `:GrandoJTasks [panel\|run [nome]\|run-file\|build\|test\|test-file\|cancel\|repeat]` | Tarefas descobertas do projeto; `run-file` executa o arquivo atual |
| `:GrandoJTerminal [toggle\|new [nome]\|next\|prev\|close\|rename <nome>\|list]` | Terminal integrado com sessões nomeadas |
| `:GrandoJLsp [status\|start\|restart]` | Servidores de linguagem |
| `:GrandoJJava [panel\|info\|goto-test\|create\|imports\|profile\|test-class\|test-method\|run-main\|properties]` | Java e Spring Boot |
| `:GrandoJAngular [info\|routes\|related\|generate]` | Angular e TypeScript |
| `:GrandoJKotlin [info\|goto-test]` | Kotlin e KMP |
| `:GrandoJLang [info\|validate\|format]` | Linguagens e formatos; validar JSON/YAML; formatar com prettier/formatador nativo |
| `:GrandoJGit [panel\|commit\|amend\|fetch\|pull\|push [force]\|log\|blame\|history\|branch [nome]]` | Git integrado: painel, commit, remoto explícito, log, blame e histórico |
| `:GrandoJDebug [panel\|start\|stop\|breakpoint\|watch\|eval]` | Depuração DAP |
| `:GrandoJTests` | Painel de testes suite/caso |
| `:GrandoJAI [panel\|toggle\|enable\|disable\|status\|explain\|explain-error\|test\|refactor\|complete\|chat\|attach [caminho]\|login\|logout\|cancel\|apply\|discard\|mode [padrao\|edu\|arquiteto]\|usage\|projects\|agent [instrução]\|agent-cancel]` | IA CreatingJ com login; `attach` abre o seletor `@` ou anexa o caminho; `mode`/`usage`/`projects`/`agent` são modo do assistente, cota, projeto associado e plano do agente |
| `:GrandoJPlugins [list\|enable\|disable\|rollback\|install]` | Plugins locais |
| `:GrandoJTheme [dark\|light\|grandoj\|grandoj-light\|variante]` | Temas e variantes (sem argumento lista; nome inválido avisa e mantém o atual) |
| `:GrandoJConfig export\|import <arquivo>` | Configuração como dados |
| `:GrandoJActions` | Todas as ações registradas |
| `:GrandoJPerf [status\|lite\|modules]` | Orçamento, limites, modo Lite e módulos carregados |
| `:GrandoJDB [panel\|add\|connect\|schema\|query\|export]` | Banco de dados PostgreSQL/MySQL/SQLite pelo CLI do sistema |
| `:GrandoJHttp [panel\|send\|history\|import-curl\|export-curl]` | Cliente de API lateral: coleções `.bru`/`.http`, ambientes, enviar e ver resposta |
| `:GrandoJCoverage [import\|auto\|clear\|summary]` | Cobertura de testes na margem (lcov, JaCoCo, Cobertura, coverage.py, Go) |
| `:GrandoJDocker [panel\|logs\|start\|stop\|restart\|rm\|up\|down]` | Docker: containers, imagens, volumes, redes e compose |
| `:GrandoJGitHub [prs\|issues\|checks]` | Pull requests e issues via `gh` já autenticado |
| `:GrandoJPreview` | Preview de imagem (terminal graphics quando houver) e diagrama Mermaid |
| `:GrandoJREPL [linguagem]` | REPL interativo da linguagem detectada |
| `:GrandoJUpdate [check\|status]` | Aviso de release nova (opt-in, sem telemetria) |

---

## Configuração

A configuração fica em `~/.config/grandoj/grandoj.lua` e retorna uma tabela. Campo inválido volta ao padrão e o problema aparece no `:GrandoJHealth` — configuração errada nunca derruba o editor.

```lua
return {
  keymap = 'intellij',        -- intellij | vim | hybrid
  theme = 'grandoj',          -- grandoj | grandoj-light | none
  mode = 'default',           -- default | lite (desliga LSP/Tree-sitter/plugins/splash/layout, mantém proteções)
  large_file_bytes = 2097152, -- acima disso: sem destaque/LSP, edição normal
  explorer_limit = 2000,      -- entradas do explorador antes de declarar corte
  icons = 'unicode',          -- unicode | nerd (Nerd Font) | ascii
  ui_toolbar = true,          -- toolbar superior (Abrir, Salvar, Buscar, Rodar, Testes, Git, Terminal, IA, Ajuda)
  ui_toolwindow_bar = true,   -- faixa de tool windows à esquerda
  ui_breadcrumbs = true,      -- caminho/classe/método acima do editor
  transparent_background = false, -- true: fundo segue o terminal (transparência/blur dele)
  transparent_background = false, -- true: fundo segue o terminal (transparência/blur dele)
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
  ai = {                      -- IA opcional: desligada por padrão
    enabled = false,          -- true só liga depois do consentimento
    base_url = '',            -- provedor OpenAI-compatible (https)
    model = '',               -- modelo do provedor
    api_key_env = 'GRANDOJ_AI_API_KEY', -- variável com a chave
    -- api_key_file = '~/.config/grandoj/ai-key', -- ou arquivo 0600
  },
}
```

Tarefas e servidores definidos **pelo projeto** (`.grandoj/tasks.json`, `.grandoj/lsp.json`) só executam em workspace confiável.

---

## IA com CreatingJ, só com login

O GrandoJ funciona inteiro sem IA, mas o painel de IA já vem ligado apontando para o **CreatingJ** — e só usa quem logar. A conta é criada pelo dono da instância (não há auto-registro na IDE): ao clicar no botão da IA — toolbar, faixa de tool windows, `Alt+7`, `:GrandoJAI` ou paleta — sem sessão válida o login é pedido direto, email e senha em prompt mascarado, e pronto. Cancelar volta sem nenhuma chamada; `L` no chat ou `:GrandoJAI login` tenta de novo, e depois do logout entrar na IA volta a exigir login. Sem login, nenhuma chamada de IA acontece; nada é enviado ao digitar, ao abrir projeto ou ao salvar arquivo. A senha nunca é salva — só a sessão, em arquivo privado `0600`, com expiração honesta e `:GrandoJAI logout` (ou `O` no chat) para revogar e apagar. No primeiro uso, um consentimento mostra exatamente o que sai da máquina; no CreatingJ, a conversa fica salva na sua conta no servidor, com cotas e limites da sua conta. Fora do modo Lite, que não carrega IA.

Toda exibição da IA fica dentro do chatzinho lateral — nunca no painel inferior nem em mensagens soltas. Com login feito, o chat de IA lateral direito (`Alt+7`, `:GrandoJAI`, toolbar, faixa de tool windows ou paleta de ações — o mesmo gesto abre e fecha, a largura é ajustável arrastando a borda ou com `<`/`>` e fica salva, o editor reflui ao lado e em tela estreita, como 80×24, o chat vira sobreposição à direita sem esconder o editor; fechar devolve o foco ao editor e a tela inteira do editor esconde e restaura o chat) oferece:

- **Explicar** a seleção ou o erro/diagnóstico atual (`Ctrl+Alt+I`);
- **Gerar teste** a partir da seleção ou do arquivo — o resultado é preview e, ao aplicar, abre em buffer novo para você salvar onde quiser;
- **Refatorar a seleção** com preview em diff por hunk: aceite ou rejeite cada trecho nos botões do chat (ou tudo de uma vez com `a`/`d`) — nada muda no buffer até você confirmar, e proposta velha não sobrescreve edição nova;
- **Completar sob demanda** no cursor (`Ctrl+Alt+Espaço`), também com preview — sem sugestão automática ao digitar;
- **Chatzinho lateral** (`Alt+7` ou `Ctrl+Alt+C`): timeline limpa no verde do GrandoJ — cabeçalho com conversas anteriores (`[◷]` ou `H`, abrir e continuar qualquer chat da conta), nova conversa (`[+]`, `N` ou `/nova`) e fechar (`[×]`); estado vazio centralizado; sua mensagem em superfície sutil, resposta em fluxo de documento, chamadas de ferramenta recolhíveis e diff inline vermelho/verde. Edição proposta pede aprovação num cartão — `[1 Sim]`, `[2 Sim, e não perguntar nesta sessão]`, `[3 Não]` ou `[Dizer o que fazer…]` (teclas `1`/`2`/`3`, clique, ou hunk a hunk) — e o rodapé do compositor arredondado mostra `[Perguntar antes de editar]`, contexto, anexar, comandos `/` (`/nova`, `/historico`, `/explicar`, `/teste`, `/refatorar`, `/contexto`, `/ajuda`) e `[Enviar]`. `Enter` envia, `Ctrl+J` quebra linha, streaming com `[Cancelar]`, anexos em chips removíveis. Claro, escuro e transparente com contraste AA; 80×24 vira sobreposição.


### Anexos: qualquer arquivo, de qualquer lugar

Digitar `@` no campo do chat abre o seletor fuzzy de arquivos do projeto (respeita `.gitignore`; `↑`/`↓` escolhe, `Enter`/`Tab`/clique anexa, `Esc` fecha — `@` colado em palavra, como num email, não abre nada). Pelo botão `[Anexar]` (ou tecla `A` no chat) abre o **seletor de arquivos do computador**: navega por pastas com setas/`Enter`/voltar ou clique, filtra digitando, mostra ocultos com `.` e começa no projeto (botões `[Home]`/`[Projeto]` trocam a origem). `[Colar imagem]` (ou `P`) cola o print da área de transferência usando só ferramenta já presente no sistema (`wl-paste`/`xclip` no Linux, `pngpaste`/`pbpaste` no macOS, PowerShell no Windows) — sem download; ferramenta ausente ou área sem imagem é recusado dizendo o que falta. Pelo botão `[Anexar por caminho]` ou por `:GrandoJAI attach <caminho>` dá para anexar **qualquer arquivo da máquina**: caminho relativo (ao projeto ou à pasta atual), absoluto, `~/…`, com espaços no nome. Fora do projeto — inclusive symlink de dentro apontando para fora — o GrandoJ pede confirmação explícita mostrando o caminho resolvido antes de ler; `.env`, chave, credencial, arquivo interno do `.git` e conteúdo com cara de segredo pedem **confirmação forte** (dois passos e digitar `ANEXAR`); em workspace não confiável anexar também pede confirmação. Cada anexo vira um chip visível com nome, tamanho e tipo antes de enviar; o `×` do chip (ou `X`) remove. Anexar é leitura local: sem login dá para montar os chips, mas enviar continua exigindo login e consentimento, e o resumo do envio lista os anexos.

| Tipo | Como vai | Limites |
| --- | --- | --- |
| Texto, código, log, JSON, YAML, Markdown | bloco de contexto delimitado e rotulado com a origem, dentro da mensagem | CreatingJ: 12.000 bytes por arquivo, 14.000 no total de texto; OpenAI-compatible: 32 KiB / 64 KiB. Maior entra cortado e o chip diz "cortado de …" |
| PDF | texto extraído **localmente** (`pdftotext` se presente; senão parser próprio de streams, inflando FlateDecode via `python3`/zlib quando disponível), com número de páginas | arquivo até 32 MiB; texto extraído segue o limite de texto acima. PDF protegido por senha ou escaneado (só imagem, sem OCR) é recusado com o motivo |
| DOCX, XLSX, PPTX | texto extraído localmente do zip+XML (via `python3` ou `unzip` detectados; o XML é interpretado na IDE), com páginas/planilhas/slides quando o arquivo declara; macro é declarada e **nunca executada** | arquivo até 32 MiB; sem `python3` nem `unzip` na máquina, o erro diz o que faltou — nada é baixado nem instalado |
| ODT, ODS, ODP | idem, do `content.xml`, com páginas/planilhas/slides | idem |
| RTF, HTML, XML | texto sem marcação, extraído localmente (script/estilo fora) | idem ao texto |
| CSV, TSV | como está, com contagem de linhas | idem ao texto |
| Imagem PNG, JPEG, WebP, GIF (print) | CreatingJ: attachment base64 para o modelo de visão; OpenAI-compatible: `image_url` em data URI. O chip mostra as dimensões quando dá para ler | até 4 imagens por mensagem, 5 MiB cada |
| Imagem BMP | OpenAI-compatible aceita; o backend do CreatingJ **não** aceita nem converte BMP — o chat recusa com esse motivo e sugere converter para PNG | 5 MiB |
| `.doc`/`.xls`/`.ppt` antigo, `.zip` genérico, binário qualquer | recusado com o motivo e o caminho (salvar como `.docx`/`.xlsx`/`.pptx`/PDF, anexar os arquivos de dentro do zip) | — |
| Documento corrompido ou protegido por senha | recusado com erro honesto, sem texto inventado | — |

No total são até **8 anexos por mensagem** (no máximo 4 imagens). Se pergunta + texto anexado passarem do teto de 16.000 caracteres da mensagem do CreatingJ, o envio é recusado mostrando o tamanho — nada é cortado em silêncio.

A resposta chega em streaming na bolha da IA, pode ser cancelada (`x` ou `[Cancelar]`) e tem timeout configurável; erro aparece como ele é (login inválido, sessão expirada, HTTP, rede, tempo esgotado) e o uso de tokens é mostrado quando o servidor informa. Em workspace não confiável, cada pedido pede confirmação explícita mostrando o que será enviado.

### Modos, cota, projeto e agente — o servidor planeja, quem executa é a sua máquina

Logado no CreatingJ, o chat lateral mostra **modo do assistente** clicável — **Padrão**, **Edu** ou **Arquiteto** (tecla `m` alterna, `:GrandoJAI mode edu` também) — enviado como `assistantMode` em cada mensagem e lembrado entre sessões. O botão **[Uso/cota]** (tecla `u`) consulta a cota da sua conta (`GET /usage/me`) e mostra tokens e pedidos usados/restantes e a contagem de registros recentes que o servidor informar; se a consulta falhar, o erro aparece como ele é, sem número inventado. Em **[Projetos]** você lista os projetos da sua conta CreatingJ e associa um a este workspace (ou cria em **[Criar projeto]**); a associação fica só no estado privado local (`0600`), nunca no repositório, e cada mensagem do chat leva o `projectId` associado — é ele que liga o RAG e as regras do projeto no servidor.

Com projeto associado, **[Pedir plano]** (tecla `g`, ou `:GrandoJAI agent <instrução>`) manda o objetivo, os arquivos do workspace que você escolheu (os anexos texto em chips) e o pedido de RAG do projeto, e recebe as **propostas** do agente na ordem dos passos, cada uma com motivo, estado de aprovação e a política do servidor ao lado. Você pode **[Aprovar]**/**[Rejeitar]** no servidor e **[Cancelar run]** a qualquer momento. Aprovar não executa nada sozinho: executar é o botão **[Executar aqui]**, e ele só roda **nesta máquina**, com workspace confiável (`:GrandoJTrust`) e sua confirmação explícita mostrando exatamente o que vai rodar. A saída vira evidência local no chat, que dá para anexar à conversa com **[Anexar evidência ao chat]** (print vai por **[Colar imagem]**).

| Proposta do agente | Onde executa | Como |
| --- | --- | --- |
| `READ_FILE` / `SEARCH_CODE` | Nesta máquina | Leitura/busca local dentro do projeto, com confirmação; segredo (`.env`, chave, `.git`) e caminho fora do projeto são recusados |
| `RUN_COMMAND` | Nesta máquina | Só comando da lista permitida (testes/build/lint conhecidos, git de leitura, `rg`/`grep`/`ls`), pela tarefa do GrandoJ com saída ao vivo; instalar, apagar, encadear shell e comando arbitrário são recusados |
| `WRITE_FILE` | Não executa | A proposta vem **sem conteúdo**, então não é aplicável: peça o texto no chat e aplique pelo preview com diff |
| `BROWSER_TEST` / `E2E_RUN` / `DESKTOP_ACTION` | Nesta máquina, pela CLI local `creatingj` | O backend não tem executor de browser/e2e/desktop: quem faz é a ferramenta local `creatingj` (`creatingj e2e run <cenário> --json`, `creatingj browser snapshot --screenshot --json`, `creatingj desktop windows`/`screenshot --json`), com a saída JSON parseada como evidência quando a CLI a suporta (sem suporte, roda de novo sem a flag e declara) e o screenshot do browser anexável ao chat como imagem. O `:GrandoJHealth` pergunta `creatingj --version`/`status` quando a CLI responde e cai para a presença no PATH quando não; nada é baixado. Ausente, a proposta é recusada nomeando a ferramenta, com plano/evidência em texto para anexar ao chat |
| `PERFORMANCE` | Nesta máquina, se houver `k6` | O backend não executa performance; com `k6` no PATH e confirmação, roda `k6 run <arquivo>` local e captura a saída como evidência; sem `k6`, recusa honesta com plano em texto |

Nada disso finge execução no servidor: toda evidência é rotulada como local, e proposta rejeitada não executa.

O endereço da instância é configurável na sua configuração (`~/.config/grandoj/grandoj.lua`) — configuração de projeto nunca liga IA, troca provedor nem faz login por você:

```lua
ai = {
  provider = 'creatingj', -- padrão
  base_url = 'https://api-creatingj.jgnx.com.br',
  -- model = 'modelo-opcional', -- vazio usa o padrão do servidor
}
```

Quem preferir outro provedor pode usar qualquer serviço **OpenAI-compatible** com a própria chave (`provider = 'openai'`, `ai.base_url` + `ai.model`, chave só de variável de ambiente ou arquivo privado `0600` — nunca na configuração, no repositório, em log ou no diagnóstico). O consentimento é por provedor+modelo: trocar um dos dois pede de novo, e `:GrandoJAI disable` desliga na hora. Para falar com o servidor o editor usa o `curl` do sistema, descoberto no PATH e nunca baixado; sem ele, o painel declara a ausência.

---

## Ferramentas integradas, sem sair da IDE

Tudo carrega sob demanda (lazy), usa só ferramenta já instalada na máquina — nada é baixado — e ação destrutiva ou de escrita pede confirmação.

- **Cliente de API lateral** (faixa de tool windows **API** ou `:GrandoJHttp`): coleções em arquivos texto versionáveis no projeto (`.bru` compatível com o formato do Bruno e `.http`/`.rest`), pastas, ambientes com variáveis mascaradas, método/URL/headers/body/auth, botão enviar e resposta no próprio painel com status, tempo, tamanho, headers e corpo formatado. Histórico sem segredo, importar/exportar curl e importar OpenAPI. Escrita fora de localhost pede confirmação.
- **Banco de dados** (**DB** ou `:GrandoJDB`): PostgreSQL, MySQL e SQLite pelo CLI do sistema (`psql`/`mysql`/`sqlite3` detectados), schema/tabelas/colunas, **banco visual** (`:GrandoJDBVisual` ou `v` no painel): desenho das tabelas com PK/FK e relacionamentos clicável, grade de dados paginada com filtro, busca, ordenação, editar célula, inserir e apagar com preview do SQL e confirmação, exportar CSV/JSON; query do buffer ou seleção com confirmação para escrita e resultado em tabela. Senha nunca é salva em texto: prompt mascarado ou variável de ambiente.
- **Várias tarefas ao mesmo tempo**: o painel roda até `tasks_max_parallel` tarefas simultâneas (padrão 4, Lite 2), cada uma com saída, erros clicáveis e cancelar individual. **Cobertura** (`:GrandoJCoverage`) pinta linha coberta/não coberta na margem a partir de lcov, JaCoCo, Cobertura, coverage.py ou Go coverprofile.
- **Docker** (**Dock** ou `:GrandoJDocker`): containers, imagens, volumes, redes e serviços compose, logs, start/stop/restart/remover e compose up/down — remoção e compose sempre confirmados, compose só em workspace confiável.
- **GitHub** (**GH** ou `:GrandoJGitHub`): PRs e issues pelo `gh` já autenticado por você — listar, detalhe com comentários, checks, comentar e checkout de PR confirmados, sem token próprio da IDE.
- **Preview** (`:GrandoJPreview`): imagem desenhada no terminal quando ele suporta graphics (kitty/iTerm2/sixel), com fallback honesto de metadados; diagrama Mermaid renderizado em texto ou via `mmdc` detectado.
- **REPL** (`:GrandoJREPL`): interpretador da linguagem detectado no PATH em painel próprio, enviar linha, seleção ou arquivo; iniciar exige workspace confiável ou confirmação.
- **E2E de browser com evidência** (`:GrandoJE2E <url> [texto esperado]` ou cenário `.grandoj/e2e.json` em workspace confiável): usa o Chromium/Chrome/Edge já instalado — nada é baixado —, abre a página, confere texto presente/ausente e tira print PNG de cada página. Antes de gerar, a IDE pergunta onde salvar **na máquina da pessoa**: padrão `.grandoj/evidence/` do projeto, outra pasta pelo seletor ou caminho digitado; a escolha fica lembrada por projeto, cancelar não gera nada e pasta fora do projeto pede confirmação. O relatório vai para `<pasta escolhida>/<data-hora>/` com `report.pdf`, `report.html`, `results.json` e os prints — nada é enviado para servidor. Clique/digitar continua pela CLI local `creatingj`, quando instalada.
- **Aviso de release nova** (`:GrandoJUpdate`): opt-in na configuração (`update.enabled`), checagem manual ou automática em intervalo configurável, sem telemetria e sem conta; Lite nunca checa sozinho.

---

## Linguagens e formatos

O GrandoJ é uma IDE universal: ele não é feito para uma linguagem, e sim para o projeto que você abrir. Quem conhece cada framework ou biblioteca é o servidor da linguagem lendo os arquivos do projeto (`pom.xml`, `package.json`, `angular.json`, `Cargo.toml`, `go.mod` e afins) — por isso qualquer lib ou framework da linguagem funciona sem o editor precisar conhecê-los um a um. O GrandoJ garante detecção automática, root por marcadores, destaque, comentário correto, tarefas pelo tipo de projeto e ativação do servidor conhecido quando ele já está instalado; quando falta, o `:GrandoJHealth` diz o que instalar, sem baixar nada sozinho. A tabela abaixo resume o estado honesto por ecossistema: profundidade extra em alguns, caminho universal completo nos demais.

| Linguagem | Suporte hoje |
|---|---|
| Qualquer linguagem com servidor LSP | Caminho universal: edição modal e atalhos do IntelliJ, explorador, pesquisa, declaração/referências/renomear/formatar pelo LSP, tarefas, Git, testes e depuração DAP quando há adaptador; servidor novo entra pelo registro extensível, sem tocar no núcleo |
| Java / Spring Boot | Profundidade extra: Maven/Gradle multi-módulo, JDT LS configurado, endpoints/beans, classe↔teste, criar tipo, properties com perfis, tarefas com filtro classe/método |
| Angular / TypeScript | Profundidade extra: workspace e projetos, componente↔template/estilo/teste, rotas, tsconfig paths, TS + Angular Language Service, tarefas `ng`, gerar componente/serviço |
| Kotlin / KMP | Profundidade extra: Gradle Kotlin DSL, source sets por alvo, classe↔teste, servidor Kotlin, tarefas Gradle |
| React / Vue / Svelte / Astro | Filetype e tarefas pelo `package.json` (npm/pnpm/yarn/bun, `packageManager` respeitado), servidores TypeScript/Vue/Svelte/Astro/ESLint conhecidos, binário local em `node_modules/.bin` com confiança, testes Jest/Vitest/node:test/bun descobertos |
| Node / Deno / Bun | Scripts e `main`, tarefas `deno task` (string ou objeto), executar arquivo JS/TS com o runtime do projeto, debug js-debug |
| Go | `go.mod`/`go.work`, gopls, build/test/vet/run (raiz e `cmd/*`) |
| Python | pyright ou pylsp (um por vez), venv detectado (sem ativar em silêncio), pytest no venv, Django (run/test/migrate/check), FastAPI via uvicorn, `[project.scripts]` chamando a função |
| Rust | Cargo (workspace virtual sem run ambíguo), rust-analyzer, build/test/run |
| C / C++ | clangd, CMake (gera `compile_commands.json`) e Meson em diretórios separados, ctest |
| C# / F# / VB | `.sln`/`.slnx`/`.csproj`/`.fsproj`/`.vbproj`, csharp-ls ou OmniSharp (um por vez), tarefas dotnet, run no projeto executável |
| PHP / Laravel | Composer (scripts), intelephense, PHPUnit, artisan serve |
| Ruby / Rails | Gemfile, ruby-lsp, RSpec/Rake/Rails server |
| Scala | sbt e Mill, Metals, compile/test/run |
| Elixir / Erlang | mix (compile/test/format, Phoenix server), rebar3 (compile/eunit/ct), ElixirLS/erlang_ls conhecidos |
| Haskell | cabal/stack build/test/run, Haskell Language Server conhecido |
| Dart / Flutter | pubspec, analyze/test/run/build, servidor Dart e debug adapter conhecidos |
| Swift | SwiftPM build/test/run, sourcekit-lsp conhecido |
| HTML/CSS/SCSS/JSON/YAML | Servidores conhecidos, formatar com prettier ou formatador nativo da linguagem, validar JSON/JSONC/YAML |
| Zig / Nim / Crystal / Julia / R / Perl / OCaml | Root por marcador, servidor conhecido (zls, nimlangserver, crystalline, LanguageServer.jl, languageserver, perlnavigator, ocamllsp), tarefas build/teste/run, erro clicável no formato da toolchain, debug nativo via codelldb onde compila (Zig/Nim/Crystal/Assembly) e declarado onde não há adaptador |
| Solidity / Prisma / GraphQL / Protobuf | Foundry (`forge build/test/fmt`) e Hardhat, Prisma generate/validate/studio, buf lint/generate/format, servidores conhecidos, erro clicável |
| Helm / Kubernetes / Ansible / Bazel / Nix | Root e tarefas próprias (helm lint/template, kustomize/dry-run, syntax-check/lint, bazel build/test, flake check/build), template Helm sem formatação automática que quebre Go template, servidores conhecidos |
| Notebook Jupyter | `.ipynb` anexado à IA vira células de markdown/código/saída em texto, sem base64 de imagem |
| Configs e infra | `.properties`, `.env`, YAML de CI/compose, Dockerfile, Jenkinsfile (stages somente leitura), TOML (taplo), INI, XML, Terraform (fmt/validate/plan), shell/PowerShell, Makefile/CMake/Meson, SQL (sqls), GraphQL, Proto, HTTP, Markdown/AsciiDoc/MDX (marksman), CSV |

---

## Arquitetura e Detalhes Técnicos

O GrandoJ TUI é um **fork do código-fonte do Neovim**, organizado em núcleo herdado e camada IDE própria:

| Parte | Stack | Responsabilidade |
|---|---|---|
| Núcleo do editor | C, libuv, Tree-sitter | TUI, buffers, edição modal, API `vim.*`, macros, undo/redo, RPC — compatibilidade com o ecossistema Neovim preservada |
| Camada IDE | Lua, módulos sob demanda | Ações, keymaps, workspace e confiança, explorador, pesquisa, LSP genérico, tarefas, terminal, Git, depuração e módulos de profundidade extra por ecossistema |
| Distribuição | CMake, GitHub Actions, Jenkins | Build e testes nativos em Linux/Windows/macOS a cada merge, pacotes com checksum e release automática |

O núcleo é o do Neovim em C, com TUI, API `vim.*`, buffers, macros, undo/redo e RPC preservados — compatibilidade com o ecossistema existente é requisito. A camada IDE vive em Lua, em módulos pequenos e carregados sob demanda: núcleo e registro de ações, keymaps, workspace e confiança, explorador, pesquisa, LSP genérico, tarefas, terminal, Git e depuração universais, mais módulos de profundidade extra por ecossistema. Menus, paleta, atalhos e testes chamam as mesmas ações pelo mesmo identificador.

Dois princípios atravessam o desenho. **Baixo consumo medido:** recurso pesado só carrega quando é usado, e os números de startup e memória são acompanhados como orçamento, não como curiosidade. **Segurança desde a fundação:** abrir um repositório não executa código dele; um editor executa código por design, e aqui isso é decisão explícita do usuário, revogável a qualquer momento.

Sem backend obrigatório, conta, telemetria, Electron, navegador embarcado, servidor web ou JVM para a interface. Linux, Windows e macOS com instalador a cada merge, gerado e testado em máquina nativa de cada sistema.

### Qualidade

A suíte própria do GrandoJ cobre bootstrap e isolamento de diretórios, configuração e confiança de workspace, layout e temas, perfis de atalhos, explorador e clique, pesquisa universal, LSP com servidor de teste falando o protocolo de verdade, terminal e tarefas, Java/Spring, Angular/Kotlin e demais linguagens, Git integrado com repositório e remoto locais de teste, depuração DAP com adaptador de teste falando o protocolo e uma bateria de segurança/robustez: testes negativos de confiança e symlink, injeção ANSI/Ex/shell, fuzz de arquivos de configuração do projeto, segredo mascarado, plugin adulterado barrado pelo SHA-256, compatibilidade com plugin no estilo upstream e `--clean` intacto, contraste WCAG AA medido nos temas, modo ASCII sem Nerd Font, layout em 80×24 só com teclado e recuperação de sessão corrompida. São mais de noventa testes funcionais próprios sobre a infraestrutura de testes upstream, ao lado dos testes unitários e funcionais herdados da base. Defeito encontrado em sessão real de uso vira correção com captura de prova, não nota de rodapé.

---

## Limitações

O que ainda não existe, declarado sem maquiagem:

- **IA opcional é um cliente, não um serviço**: sem provedor configurado por você ela não faz nada; a qualidade, o custo e a retenção de dados são do provedor escolhido, e completar é sob demanda com preview — não há sugestão fantasma ao digitar nem agente autônomo mexendo no projeto — o agente do CreatingJ só propõe; executar é nesta máquina, com confiança e confirmação, e browser/e2e/desktop dependem da CLI local `creatingj` no PATH. Print/imagem vai de verdade ao modelo de visão (attachment base64 no CreatingJ, `image_url` no OpenAI-compatible), com os limites da matriz de anexos; BMP no CreatingJ e documento corrompido/protegido são recusados com o motivo, nunca fingindo que o modelo viu. Anexo pode ser de qualquer lugar da máquina, com confirmação fora do projeto e confirmação forte para segredo/.git.
- **Ecossistema de plugins** ainda pequeno: manifesto, permissões declaradas, SHA-256 conferido a cada carga e rollback existem, mas plugin continua sendo código Lua com acesso local total — permissões são contrato e transparência, não sandbox.
- **Servidor de linguagem que só lê** (pyright, clangd e afins) pode iniciar sem confiança quando o binário já existe no PATH: ele lê os arquivos do projeto para diagnosticar, como em qualquer editor. Quem importa, constrói ou carrega código do projeto exige confiança, e download de schema JSON/YAML fica desligado.
- **Distribuição**: cada merge publica instaladores Linux (tarball e `.deb`), Windows (zip) e macOS (tarball), compilados em máquina nativa de cada sistema; o pipeline faz smoke test do binário empacotado (versão e abertura headless) e o Jenkins valida instalar/desinstalar o tarball Linux em prefixo temporário — instalação completa em sistema limpo de cada plataforma não é provada a cada merge. Ainda sem AppImage, sem assinatura/notarização de pacote; atualização é manual com checksum conferido, e o aviso de release nova é opt-in (`update.enabled`), sem telemetria. Windows e macOS são o caminho mais novo: a prova contínua é a automação verde a cada merge, e uso real nessas plataformas ainda está amadurecendo.
- Servidores de linguagem e parsers Tree-sitter além dos embarcados dependem do que você instalar — o editor diagnostica e instrui, nunca baixa sozinho. Alvos iOS de KMP compilam só em macOS com Xcode.
- **Debug por linguagem**: adaptadores conhecidos são debugpy (Python), js-debug (JS/TS e variantes React), Delve (Go), codelldb (Rust/C/C++, sobre o binário já compilado), netcoredbg (C#, sobre a DLL de Debug já compilada) e Java/Kotlin; Dart tem o debug adapter do SDK; PHP tem adaptador stdio (vscode-php-debug/Xdebug); Ruby (rdbg) e Scala (Metals) são detectados com launch derivado, mas falam DAP por socket/TCP e a sessão completa aguarda esse transporte no cliente; Elixir, Erlang, Haskell, Lua, PowerShell e shell não têm adaptador conhecido — rodam e testam pelas tarefas, e o diagnóstico declara a ausência.
- Reconhecimentos textuais (endpoints Spring, rotas Angular) têm limite declarado: constantes e montagens em runtime quem resolve é o servidor da linguagem.

---

## Desenvolvimento

Pré-requisitos de build conforme o [`BUILD.md`](BUILD.md) (compilador C, CMake e Make ou Ninja; em Linux, as dependências são compiladas pelo próprio build). Verificado em Ubuntu 24.04 x86_64 com GCC 13.3 e CMake 3.28:

```bash
git clone https://github.com/jvpgjava/GrandoJ-TUI.git grandoj-tui
cd grandoj-tui
make -j2 CMAKE_BUILD_TYPE=RelWithDebInfo
./build/bin/grandoj --version
./build/bin/grandoj .
cmake --install build --prefix ~/.local
~/.local/bin/grandoj .
```

O `--version` mostra as duas versões: `GrandoJ TUI 0.1.0-dev` e a base `NVIM v0.13.0`. A instalação coloca binário, runtime (`share/grandoj/runtime`), página de manual `grandoj.1`, entrada de desktop e ícone próprios — nada por cima do Neovim que você já usa. Configuração, dados, cache e estado ficam em diretórios próprios (`~/.config/grandoj` e equivalentes XDG), separados dos do Neovim; `NVIM_APPNAME` continua valendo como override deliberado. `--clean` e `-u NONE` abrem sem a camada IDE, como no upstream. Os testes próprios ficam em `test/functional/grandoj/` e rodam sobre a infraestrutura de testes upstream; o benchmark de leveza é `python3 scripts/grandoj/benchmark.py`.

## Origem do código

O GrandoJ TUI parte de um snapshot do código-fonte do [Neovim](https://github.com/neovim/neovim) na versão estável **v0.13.0** (commit upstream `16d7f0183c8213197910de9c444f7e918d30cf30`), importado sem o histórico de commits do projeto original. O código dessa base é de autoria do projeto Neovim e de seus contribuidores, sob as licenças em [`LICENSE.txt`](LICENSE.txt), preservadas integralmente; os commits de importação estarem no nome do mantenedor deste repositório não transfere essa autoria. Arquivos que a importação não pôde carregar (binários e encodings legados) são conhecidos e declarados, sem exclusão silenciosa.

## Licença

O GrandoJ é software livre e aberto. As partes originais do projeto — a camada IDE, os temas, os scripts e a documentação — são de **João Vitor Prestes Grando** e estão sob a **[Apache License 2.0](LICENSE)**: use, copie, modifique, personalize e distribua, inclusive comercialmente, mantendo os avisos de copyright. A base herdada do Neovim segue as licenças dela em [`LICENSE.txt`](LICENSE.txt), preservadas integralmente. O mapa do que é original e do que é herdado está no [`NOTICE`](NOTICE).

O código é livre; a identidade é do projeto. O nome **GrandoJ**, o slogan e a logo são marca do autor — fork e versão modificada são bem-vindos, com nome e logo próprios, sem se passar pelo projeto oficial ([`TRADEMARK.md`](TRADEMARK.md)).

## Como contribuir

O GrandoJ é feito para ser modificado, personalizado e receber coisas novas — inclusive as suas. Correção de bug, tema, atalho, suporte a uma linguagem, ideia nova: issues e pull requests são bem-vindos, sem burocracia e sem CLA; sua contribuição entra sob a mesma Apache-2.0, com a sua autoria no commit.

O caminho completo — ambiente, testes, padrão de commits e os princípios que a revisão cobra (tudo no terminal, leve para PC fraco, qualquer linguagem, segurança por padrão, estado honesto) — está no [`CONTRIBUTING.md`](CONTRIBUTING.md). Comece por uma issue se a mudança for grande; se for pequena, abra o PR direto.

---

<p align="center">Feito por <strong>João Vitor Prestes Grando</strong> — para quem quer uma IDE de verdade, para qualquer projeto, sem sair do terminal.</p>
