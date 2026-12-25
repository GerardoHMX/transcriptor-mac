#!/bin/zsh
# Compila Transcriptor.app sin necesitar Xcode.
set -e
cd "$(dirname "$0")"
# Recompila siempre el código propio: la compilación parcial llegó a mezclar versiones de una misma estructura.
find Sources Tests -name '*.swift' -exec touch {} +
swift build -c release --product Transcriptor
APP=build/Transcriptor.app
rm -rf $APP # no sobrescribe el ejecutable de una app abierta
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp recursos/Licencias.txt recursos/AppIcon.icns $APP/Contents/Resources/
cp recursos/Info.plist $APP/Contents/Info.plist
cp .build/release/Transcriptor $APP/Contents/MacOS/Transcriptor
codesign --force --sign - $APP
echo "Lista: $PWD/$APP"
