#!/bin/bash
# Gera DMG (arraste para Aplicativos), zip e SHA256SUMS em dist/, com binário universal.
# Uso: Scripts/dist.sh <binário universal> <versão>
set -euo pipefail
cd "$(dirname "$0")/.."

BINARY=$1
VERSION=$2
ARCHS=$(lipo -archs "$BINARY")
[[ $ARCHS == *x86_64* && $ARCHS == *arm64* ]] || { echo "binário não é universal ($ARCHS): $BINARY" >&2; exit 1; }

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/gogo-dist.XXXXXX")
cleanup() {
    hdiutil detach -quiet -force "$STAGE/mnt" 2>/dev/null || true
    rm -rf "${STAGE:?}"
}
trap cleanup EXIT
mkdir -p "$STAGE/mnt" "$STAGE/zip" "$STAGE/out"

Scripts/bundle.sh "$BINARY" "$STAGE/GoGo.app"

ditto -c -k --norsrc --noextattr --keepParent "$STAGE/GoGo.app" "$STAGE/out/GoGo-$VERSION.zip"

# Imagem vazia + ditto + convert, em vez de -srcfolder, para não herdar atributos da pasta de origem.
hdiutil create -quiet -fs APFS -size 32m -volname "GoGo $VERSION" -ov "$STAGE/rw.dmg"
hdiutil attach -quiet -nobrowse -mountpoint "$STAGE/mnt" "$STAGE/rw.dmg"
ditto "$STAGE/GoGo.app" "$STAGE/mnt/GoGo.app"
ln -s /Applications "$STAGE/mnt/Aplicativos"
hdiutil detach -quiet "$STAGE/mnt"
hdiutil convert -quiet -format UDZO -ov -o "$STAGE/out/GoGo-$VERSION.dmg" "$STAGE/rw.dmg"

# Confere o que o usuário vai receber. O unzip, ao contrário do ditto, não esconde arquivos extras.
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$STAGE/mnt" "$STAGE/out/GoGo-$VERSION.dmg"
codesign --verify --strict "$STAGE/mnt/GoGo.app"
hdiutil detach -quiet "$STAGE/mnt"
unzip -q "$STAGE/out/GoGo-$VERSION.zip" -d "$STAGE/zip"
codesign --verify --strict "$STAGE/zip/GoGo.app"

(cd "$STAGE/out" && shasum -a 256 GoGo-* > SHA256SUMS)
mkdir -p dist
cp "$STAGE/out/"* dist/
echo "✓ dist/ (assinaturas conferidas no DMG e no zip)"
cat dist/SHA256SUMS
