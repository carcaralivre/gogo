#!/bin/bash
# Monta e assina o GoGo.app a partir de um binário.
# Uso: Scripts/bundle.sh <binário> <destino>/GoGo.app
#
# Tudo é montado numa pasta temporária: dentro de pastas sincronizadas (iCloud Drive,
# ~/Documents) o file provider grava FinderInfo no .app e isso invalida a assinatura.
set -euo pipefail
cd "$(dirname "$0")/.."

BINARY=$1
DEST=$2
[[ $DEST == */GoGo.app ]] || { echo "destino precisa terminar em /GoGo.app: $DEST" >&2; exit 1; }

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/gogo-bundle.XXXXXX")
trap 'rm -rf "${STAGE:?}"' EXIT
APP=$STAGE/GoGo.app

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/GoGo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Os símbolos de depuração trazem os caminhos da máquina que compilou.
strip -S "$APP/Contents/MacOS/GoGo"
xattr -cr "$APP"
codesign --force --options runtime --sign - "$APP"
codesign --verify --strict "$APP"

mkdir -p "$(dirname "$DEST")"
rm -rf "${DEST:?}"
ditto --norsrc --noextattr "$APP" "$DEST"
echo "✓ $DEST"
