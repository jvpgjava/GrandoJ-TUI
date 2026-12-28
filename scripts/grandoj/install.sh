#!/bin/sh
# Instala o GrandoJ TUI a partir do tarball extraido, em qualquer prefixo,
# sem sudo e sem tocar na instalacao ou configuracao do Neovim.
# Uso: ./install.sh [PREFIXO]   (padrao: ~/.local, ou $PREFIX)
# Idempotente: rodar de novo sobrescreve os mesmos arquivos e regrava o
# manifesto usado pelo uninstall.sh.
set -eu

src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
prefix=${1:-${PREFIX:-"$HOME/.local"}}

case "$prefix" in
  ''|/)
    echo "install.sh: prefixo invalido: '$prefix'" >&2
    exit 1
    ;;
esac
mkdir -p "$prefix"
prefix=$(CDPATH= cd -- "$prefix" && pwd)

if [ ! -x "$src/bin/grandoj" ] || [ ! -d "$src/share/grandoj/runtime" ]; then
  echo "install.sh: rode a partir da raiz do tarball extraido" >&2
  echo "  (esperado bin/grandoj e share/grandoj/runtime ao lado do script)" >&2
  exit 1
fi

manifest="$prefix/share/grandoj/install-manifest.txt"
tmp_manifest=$(mktemp)
trap 'rm -f "$tmp_manifest"' EXIT

# Copia bin/, lib/ e share/ preservando permissoes; registra cada arquivo
# instalado (caminho relativo ao prefixo) para a desinstalacao limpa.
for tree in bin lib share; do
  [ -d "$src/$tree" ] || continue
  (cd "$src" && find "$tree" -type f -o -type l | LC_ALL=C sort) |
  while IFS= read -r rel; do
    mkdir -p "$prefix/$(dirname -- "$rel")"
    cp -p "$src/$rel" "$prefix/$rel"
    printf '%s\n' "$rel" >> "$tmp_manifest"
  done
done

# O desinstalador viaja junto, para nao depender do tarball depois.
mkdir -p "$prefix/share/grandoj"
cp -p "$src/uninstall.sh" "$prefix/share/grandoj/uninstall.sh"
printf '%s\n' "share/grandoj/uninstall.sh" >> "$tmp_manifest"
LC_ALL=C sort -u "$tmp_manifest" > "$manifest"

version=$(cat "$src/VERSION" 2>/dev/null || echo "?")
echo "GrandoJ TUI $version instalado em $prefix"
echo "  binario:  $prefix/bin/grandoj"
echo "  runtime:  $prefix/share/grandoj/runtime"
case ":$PATH:" in
  *":$prefix/bin:"*) ;;
  *) echo "  aviso: $prefix/bin nao esta no PATH; adicione para chamar 'grandoj' direto" ;;
esac
echo "  remover:  $prefix/share/grandoj/uninstall.sh $prefix"
