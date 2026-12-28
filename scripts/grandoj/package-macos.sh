#!/bin/sh
# Empacota o GrandoJ TUI para macOS: tarball com binario, runtime
# completo, manual e icone, instalavel em qualquer prefixo com o
# install.sh. Sem sudo e sem download: usa o build existente.
#
# Uso: scripts/grandoj/package-macos.sh [--out DIR]
# O nome do artefato e estavel entre releases (links releases/latest
# do README); a versao vai no arquivo VERSION dentro do pacote.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"

out=dist
while [ $# -gt 0 ]; do
  case "$1" in
    --out) shift; out=$1 ;;
    *) echo "package-macos.sh: opcao desconhecida: $1" >&2; exit 1 ;;
  esac
  shift
done

version=$(tr -d ' \t\r\n' < VERSION)
if [ ! -x build/bin/grandoj ]; then
  echo "package-macos.sh: build/bin/grandoj nao existe; compile antes" >&2
  exit 1
fi
bin_version=$(./build/bin/grandoj --version | sed -n '1s/^GrandoJ TUI //p')
if [ "$bin_version" != "$version" ]; then
  echo "package-macos.sh: versao divergente: VERSION=$version, binario=$bin_version" >&2
  exit 1
fi

arch=$(uname -m)
name="grandoj-macos-$arch"
mkdir -p "$out"
out=$(CDPATH= cd -- "$out" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

pkg="$work/$name"
mkdir -p "$pkg"
cmake --install build --prefix "$pkg" > /dev/null
strip "$pkg/bin/grandoj" 2>/dev/null || true
cp LICENSE.txt README.md CHANGELOG.md VERSION "$pkg/"
# Marcador portatil: rodar da pasta extraida guarda tudo nela;
# install.sh nao copia o marcador, instalado segue normal.
printf 'GrandoJ portatil: config e estado ficam em data/ nesta pasta. Apague este arquivo para usar as pastas do sistema.\n' > "$pkg/portable"
cp scripts/grandoj/install.sh scripts/grandoj/uninstall.sh "$pkg/"
chmod +x "$pkg/install.sh" "$pkg/uninstall.sh" "$pkg/bin/grandoj"

for required in \
  bin/grandoj share/grandoj/runtime/lua/grandoj/init.lua \
  share/man/man1/grandoj.1 LICENSE.txt
do
  if [ ! -e "$pkg/$required" ]; then
    echo "package-macos.sh: arquivo obrigatorio ausente no pacote: $required" >&2
    exit 1
  fi
done

chmod -R a+rX "$pkg"
tar -czf "$out/$name.tar.gz" -C "$work" "$name"

echo "Artefato em $out:"
ls -la "$out/$name.tar.gz"
shasum -a 256 "$out/$name.tar.gz"
