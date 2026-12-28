#!/bin/sh
# Remove o GrandoJ TUI instalado pelo install.sh, usando o manifesto
# gravado na instalacao: so apaga arquivo que o instalador colocou la,
# nunca configuracao do usuario (~/.config/grandoj) nem do Neovim.
# Uso: uninstall.sh [PREFIXO]   (padrao: ~/.local, ou $PREFIX; se o script
# estiver em <prefixo>/share/grandoj/, o prefixo e deduzido dele)
# Idempotente: sem manifesto, avisa e sai com sucesso.
set -eu

if [ $# -ge 1 ]; then
  prefix=$1
elif [ -n "${PREFIX:-}" ]; then
  prefix=$PREFIX
else
  self_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
  case "$self_dir" in
    */share/grandoj) prefix=$(dirname -- "$(dirname -- "$self_dir")") ;;
    *) prefix="$HOME/.local" ;;
  esac
fi

case "$prefix" in
  ''|/)
    echo "uninstall.sh: prefixo invalido: '$prefix'" >&2
    exit 1
    ;;
esac

manifest="$prefix/share/grandoj/install-manifest.txt"
if [ ! -f "$manifest" ]; then
  echo "uninstall.sh: nenhum manifesto em $manifest; nada a remover"
  exit 0
fi

removed=0
while IFS= read -r rel; do
  case "$rel" in
    ''|/*|*..*) continue ;; # manifesto adulterado nao apaga fora do prefixo
  esac
  if [ -e "$prefix/$rel" ] || [ -L "$prefix/$rel" ]; then
    rm -f "$prefix/$rel"
    removed=$((removed + 1))
  fi
done < "$manifest"
rm -f "$manifest"

# Poda diretorios que ficaram vazios (so os do GrandoJ e os genericos
# criados pela instalacao; rmdir falha em silencio se houver conteudo).
# Runtime tem subdiretorios: poda recursiva apenas dentro de share/grandoj.
if [ -d "$prefix/share/grandoj" ]; then
  find "$prefix/share/grandoj" -depth -type d -exec rmdir {} + 2>/dev/null || true
fi
for dir in \
  "$prefix/share/applications" "$prefix/share/icons/hicolor/128x128/apps" \
  "$prefix/share/icons/hicolor/128x128" "$prefix/share/icons/hicolor" \
  "$prefix/share/icons" "$prefix/share/man/man1" "$prefix/share/man" \
  "$prefix/lib/nvim/parser" "$prefix/lib/nvim" \
  "$prefix/bin" "$prefix/lib" "$prefix/share"
do
  rmdir "$dir" 2>/dev/null || true
done

echo "GrandoJ TUI removido de $prefix ($removed arquivos)"
echo "  sua configuracao em ~/.config/grandoj foi mantida"
