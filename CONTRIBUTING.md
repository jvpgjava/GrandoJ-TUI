# Contribuindo com o GrandoJ

Que bom que você quer contribuir. O GrandoJ TUI é uma IDE de terminal
aberta, feita para ser usada, modificada e personalizada — e para
receber coisas novas de quem programa nela. Correção de bug, tema,
atalho, suporte a uma linguagem, melhoria de documentação, ideia
maluca que funciona: tudo é bem-vindo.

Não precisa pedir permissão para começar. Faça um fork, mexa,
experimente. Se a mudança for grande ou mudar o comportamento do
editor, vale abrir uma issue antes para conversar o desenho — evita
retrabalho dos dois lados.

## Antes de codar

- **Issues** são o lugar para relatar bug, propor ideia e discutir
  desenho. Bug bom traz: sistema operacional, versão do GrandoJ
  (`grandoj --version`), o que você fez, o que esperava e o que
  aconteceu. Se der, um arquivo ou projeto mínimo que reproduza.
- **Personalização** não precisa de contribuição: temas, atalhos,
  plugins e configuração são seus, na sua máquina. Contribua quando
  achar que a sua melhoria serve para todo mundo.
- A base do editor vem do [Neovim](https://github.com/neovim/neovim).
  Bug ou melhoria que é do núcleo upstream, sem relação com a camada
  IDE do GrandoJ, provavelmente rende mais contribuída lá — e aqui a
  gente acompanha a base. Na dúvida, abra a issue aqui que a gente
  direciona.

## Preparando o ambiente

Pré-requisitos e detalhes de build estão no [`BUILD.md`](BUILD.md).
O caminho curto, em Linux:

```bash
git clone https://github.com/<seu-usuario>/GrandoJ-TUI.git grandoj-tui
cd grandoj-tui
make -j2 CMAKE_BUILD_TYPE=RelWithDebInfo
./build/bin/grandoj --version
```

Use o editor que você está construindo: rode o `grandoj` compilado no
seu dia a dia, abra seus projetos de verdade nele. É assim que os
defeitos reais aparecem.

## Fazendo a mudança

1. Crie uma branch a partir da `main` com nome descritivo, por
   exemplo `fix/explorador-clique-duplo` ou `feat/tema-novo`.
2. Faça commits pequenos e focados, no padrão
   [Conventional Commits](https://www.conventionalcommits.org/pt-br/)
   em português: `feat:`, `fix:`, `docs:`, `test:`, `refactor:`,
   `ci:`, `build:` — descrição objetiva do que mudou.
3. **Teste o que você tocou.** A suíte própria do GrandoJ fica em
   `test/functional/grandoj/` e roda sobre a infraestrutura de testes
   da base:

   ```bash
   TEST_FILE=test/functional/grandoj/ make functionaltest
   ```

   Feature nova precisa de teste novo; correção de bug, de um teste
   que falhava antes e passa depois. Se a mudança é visual, inclua
   captura de tela no pull request.
4. Confira a leveza se a mudança pode pesar: o orçamento de abertura
   e memória é medido com `python3 scripts/grandoj/benchmark.py`.

## Princípios que a revisão vai cobrar

Estes são os compromissos do projeto com quem usa — contribuição que
quebra um deles precisa de uma conversa muito boa:

- **Tudo no terminal.** Sem GUI, sem Electron, sem navegador
  embarcado. Tem que funcionar via SSH e tmux.
- **Leve para PC fraco.** Módulo pesado carrega sob demanda, nada de
  serviço subindo à toa na abertura.
- **Qualquer linguagem, qualquer projeto.** Nada de editor morto
  diante de um formato de arquivo ou stack diferente.
- **Segurança por padrão.** Abrir um repositório não executa código
  dele: tarefa, script, servidor e binário do projeto só rodam com
  confiança explícita do usuário. Nada de download automático, nada
  de segredo em log.
- **Estado honesto.** O que não funciona fica declarado na interface
  e na documentação, não escondido. Sem promessa que o código não
  cumpre.
- **Acessibilidade e teclado.** Atalhos do IntelliJ são o padrão,
  Vim/híbrido continuam vivos, e tudo que o mouse faz o teclado
  também faz.

## Abrindo o pull request

- Título no mesmo padrão dos commits, descrição contando o problema,
  a mudança e como você testou.
- Um assunto por PR. Mudança grande, quebre em PRs menores que fazem
  sentido sozinhos.
- A automação compila e testa em Linux, Windows e macOS; PR verde
  nos três é o caminho normal. Se alguma plataforma quebrar por
  motivo alheio à sua mudança, diga isso no PR.
- Revisão pode pedir ajuste — é sobre o código, não sobre você.
  Discordou? Argumente com exemplo e medição, que a gente decide
  junto.

## Licença da sua contribuição

Sem burocracia: não há CLA para assinar. Ao abrir um pull request,
você concorda que a sua contribuição é licenciada sob a
[Apache License 2.0](LICENSE), a mesma licença das partes originais
do GrandoJ, **mantendo a sua autoria** — seu nome fica no commit e
no histórico do projeto. Contribuição sobre a base herdada segue as
licenças em [`LICENSE.txt`](LICENSE.txt), como o resto dela.

O nome GrandoJ, o slogan e a logo são marca do mantenedor
(veja [`TRADEMARK.md`](TRADEMARK.md)): contribuir não transfere a
marca, e fork com identidade própria continua livre para existir.

## Conduta

Seja gente boa. Crítica a código é bem-vinda e esperada; ataque a
pessoa, não. Quem chega agora merece a mesma paciência que você
quis quando chegou. Mantenedor pode fechar discussão que sair desse
trilho.

Obrigado por construir junto. Your terminal. Your IDE.
