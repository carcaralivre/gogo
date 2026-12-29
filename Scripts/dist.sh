#!/bin/bash
# Gera DMG (arraste para Aplicativos), zip e SHA256SUMS em dist/, com binário universal
# (Apple Silicon + Intel).
# Uso: Scripts/dist.sh <versão>
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$1

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/gogo-dist.XXXXXX")
cleanup() {
    hdiutil detach -quiet -force "$STAGE/mnt" 2>/dev/null || true
    rm -rf "${STAGE:?}"
}
trap cleanup EXIT
mkdir -p "$STAGE/mnt" "$STAGE/zip" "$STAGE/out"

# Uma arquitetura por vez: com as duas no mesmo comando o SwiftPM troca de sistema de build,
# e em algumas versões (6.1, por exemplo) ele recusa o swiftLanguageMode do pacote.
for arch in arm64 x86_64; do
    swift build -c release --arch "$arch"
    cp "$(swift build -c release --arch "$arch" --show-bin-path)/GoGo" "$STAGE/GoGo-$arch"
done
lipo -create "$STAGE/GoGo-arm64" "$STAGE/GoGo-x86_64" -output "$STAGE/GoGo-universal"

Scripts/bundle.sh "$STAGE/GoGo-universal" "$STAGE/GoGo.app"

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
echo "✓ dist/ ($(lipo -archs "$STAGE/zip/GoGo.app/Contents/MacOS/GoGo"), assinaturas conferidas no DMG e no zip)"
cat dist/SHA256SUMS
