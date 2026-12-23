#!/usr/bin/env bash
# Instala claude-switch (línea de comandos) y la app Claude Switch. Uso: ./install.sh
set -eo pipefail
cd "$(dirname "$0")"

[ "$(uname)" = Darwin ] || { echo "Claude Switch solo funciona en macOS."; exit 1; }
for c in jq sqlite3 security shasum; do
  command -v "$c" >/dev/null || { echo "Falta '$c'."; exit 1; }
done
command -v swiftc >/dev/null || { echo "Falta el compilador de Swift: corré  xcode-select --install"; exit 1; }

STORE="$HOME/.claude-accounts"
mkdir -p "$STORE/bin" "$STORE/logos"; chmod 700 "$STORE"
install -m 755 claude-switch "$STORE/bin/claude-switch"
[ -f "$STORE/accounts.json" ] || echo '[]' >"$STORE/accounts.json"
echo "CLI instalada en $STORE/bin/claude-switch"

./build.sh
echo
echo "Listo. Abrí «Claude Switch» desde Spotlight o desde ~/Applications."
echo "Opcional: agregá la CLI al PATH →  ln -s \"$STORE/bin/claude-switch\" /usr/local/bin/claude-switch"
