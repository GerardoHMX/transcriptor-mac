#!/bin/zsh
# Genera build/Transcriptor.dmg para publicarlo en GitHub. Firma local: macOS mostrará una advertencia al abrirlo.
set -e
cd "$(dirname "$0")"
./compilar.sh
TMP=$(mktemp -d)
cp -R build/Transcriptor.app $TMP/
ln -s /Applications $TMP/Aplicaciones
hdiutil create -volname Transcriptor -srcfolder $TMP -ov -format UDZO build/Transcriptor.dmg >/dev/null
rm -rf $TMP
echo "Listo: $PWD/build/Transcriptor.dmg"
