#!/bin/sh
# Empacota o GrandoJ TUI para Linux: tarball instalavel em qualquer
# prefixo (install.sh/uninstall.sh) e pacote .deb, com checksums SHA-256.
# Sem sudo, sem download: usa o build existente (ou compila com --build).
#
# Uso: scripts/grandoj/package.sh [--build] [--out DIR] [--skip-deb]
#   --build     compila antes (make -j2, RelWithDebInfo)
#   --out DIR   onde deixar os artefatos (padrao: dist/)
#   --skip-deb  gera so o tarball
#
# Reproduzivel: ordem de arquivos, dono e mtime do tarball sao fixos
# (SOURCE_DATE_EPOCH, padrao 0) e o gzip vai sem nome/timestamp; com o
# mesmo binario de entrada, o tarball sai byte a byte igual.
# AppImage nao e gerado: a ferramenta oficial nao vem no sistema e este
# script nao baixa nada; tarball e .deb cobrem a instalacao no Linux.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"

out=dist
build=0
skip_deb=0
while [ $# -gt 0 ]; do
  case "$1" in
    --build) build=1 ;;
    --skip-deb) skip_deb=1 ;;
    --out) shift; out=$1 ;;
    *) echo "package.sh: opcao desconhecida: $1" >&2; exit 1 ;;
  esac
  shift
done

version=$(tr -d ' \t\r\n' < VERSION)
case "$version" in
  [0-9]*.[0-9]*.[0-9]*|'')
    ;;
  *)
    echo "package.sh: VERSION invalido: '$version'" >&2; exit 1 ;;
esac

# Fonte unica conferida: VERSION == camada Lua == binario.
lua_version=$(sed -n "s/^M\.version = '\([^']*\)'.*/\1/p" runtime/lua/grandoj/init.lua)
if [ "$lua_version" != "$version" ]; then
  echo "package.sh: versao divergente: VERSION=$version, init.lua=$lua_version" >&2
  exit 1
fi

if [ "$build" = 1 ]; then
  make -j2 CMAKE_BUILD_TYPE=RelWithDebInfo
fi
if [ ! -x build/bin/grandoj ]; then
  echo "package.sh: build/bin/grandoj nao existe; compile ou use --build" >&2
  exit 1
fi
bin_version=$(./build/bin/grandoj --version | sed -n '1s/^GrandoJ TUI //p')
if [ "$bin_version" != "$version" ]; then
  echo "package.sh: versao divergente: VERSION=$version, binario=$bin_version" >&2
  echo "  recompile para injetar a versao nova (make -j2)" >&2
  exit 1
fi

arch=$(uname -m)
case "$arch" in
  x86_64) deb_arch=amd64 ;;
  aarch64|arm64) deb_arch=arm64 ;;
  *) deb_arch=$arch ;;
esac
# SemVer pre-release vira ~ no Debian (0.1.0-dev -> 0.1.0~dev, ordena antes).
deb_version=$(printf '%s' "$version" | sed 's/-/~/')

# Nome interno estavel (sem versao): o README manda extrair e rodar
# ./grandoj-linux-<arch>/install.sh, igual ao artefato da release.
name="grandoj-linux-$arch"
mkdir -p "$out"
out=$(CDPATH= cd -- "$out" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Arvore instalavel: exatamente o que o cmake instala (binario, parsers,
# runtime share/grandoj/runtime, man, desktop, icone), mais os arquivos
# de distribuicao na raiz do tarball.
pkg="$work/$name"
mkdir -p "$pkg"
cmake --install build --prefix "$pkg" > /dev/null
strip --strip-unneeded "$pkg/bin/grandoj"
cp LICENSE.txt README.md CHANGELOG.md VERSION "$pkg/"
# Marcador portatil: rodar da pasta extraida guarda tudo nela;
# install.sh nao copia o marcador, instalado segue normal.
printf 'GrandoJ portatil: config e estado ficam em data/ nesta pasta. Apague este arquivo para usar as pastas do sistema.\n' > "$pkg/portable"
cp scripts/grandoj/install.sh scripts/grandoj/uninstall.sh "$pkg/"
chmod +x "$pkg/install.sh" "$pkg/uninstall.sh" "$pkg/bin/grandoj"

for required in \
  bin/grandoj share/grandoj/runtime/lua/grandoj/init.lua \
  share/man/man1/grandoj.1 share/applications/org.grandoj.grandoj.desktop \
  share/icons/hicolor/128x128/apps/grandoj.png LICENSE.txt
do
  if [ ! -e "$pkg/$required" ]; then
    echo "package.sh: arquivo obrigatorio ausente no pacote: $required" >&2
    exit 1
  fi
done

# Permissoes normalizadas: legivel por todos, executavel so onde ja era
# (o dpkg-deb recusa DEBIAN fora de 0755-0775, e tarball nao deve vazar
# o umask de quem empacotou).
chmod -R a+rX,go-w "$pkg"
find "$pkg" -perm /6000 -exec chmod a-s {} +

epoch=${SOURCE_DATE_EPOCH:-0}
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$epoch" \
  -cf - -C "$work" "$name" | gzip -n -9 > "$out/$name.tar.gz"
artifacts="$name.tar.gz"

if [ "$skip_deb" = 0 ]; then
  if command -v dpkg-deb > /dev/null 2>&1; then
    debroot="$work/deb"
    mkdir -p "$debroot/DEBIAN" "$debroot/usr/share/doc/grandoj"
    cp -a "$pkg/bin" "$pkg/lib" "$pkg/share" "$debroot/usr/"
    cp LICENSE.txt "$debroot/usr/share/doc/grandoj/copyright"
    cp CHANGELOG.md "$debroot/usr/share/doc/grandoj/changelog.md"
    installed_kb=$(du -sk "$debroot/usr" | cut -f1)
    cat > "$debroot/DEBIAN/control" <<EOF
Package: grandoj
Version: $deb_version
Section: editors
Priority: optional
Architecture: $deb_arch
Installed-Size: $installed_kb
Depends: libc6, libgcc-s1
Maintainer: João Vitor Prestes Grando
Homepage: https://github.com/jvpgjava/GrandoJ-TUI
Description: GrandoJ TUI - IDE de terminal leve
 IDE que roda inteiramente no terminal (SSH e tmux inclusos), fork real
 do Neovim com atalhos familiares ao IntelliJ, explorador de projeto,
 pesquisa universal, LSP sob demanda e workspace nao confiavel por
 padrao. Binario e runtime proprios, coexistindo com o Neovim.
EOF
    chmod -R a+rX,go-w "$debroot"
    find "$debroot" -perm /6000 -exec chmod a-s {} +
    chmod 755 "$debroot/DEBIAN"
    find "$debroot" -exec touch -h -d "@$epoch" {} +
    SOURCE_DATE_EPOCH=$epoch dpkg-deb --build --root-owner-group "$debroot" \
      "$out/grandoj_${deb_version}_${deb_arch}.deb" > /dev/null
    artifacts="$artifacts grandoj_${deb_version}_${deb_arch}.deb"
  else
    echo "package.sh: dpkg-deb ausente; .deb nao gerado (tarball gerado)" >&2
  fi
fi

# Checksums conferidos na hora, no formato que o sha256sum -c entende.
(cd "$out" && sha256sum $artifacts > SHA256SUMS && sha256sum -c SHA256SUMS > /dev/null)

echo "Artefatos em $out:"
for artifact in $artifacts SHA256SUMS; do
  size=$(wc -c < "$out/$artifact" | tr -d ' ')
  echo "  $artifact ($size bytes)"
done
cat "$out/SHA256SUMS"
