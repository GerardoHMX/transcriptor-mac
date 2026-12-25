#!/bin/zsh
# Ejecuta las pruebas con las Command Line Tools, sin Xcode.
set -e
cd "$(dirname "$0")"
# Recompila siempre el código propio: la compilación parcial llegó a mezclar versiones de una misma estructura.
find Sources Tests -name '*.swift' -exec touch {} +
D=$(xcode-select -p)/Library/Developer
[[ -d $D/Frameworks/Testing.framework ]] || exec swift test "$@"
exec swift test -Xswiftc -F -Xswiftc $D/Frameworks \
  -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
  -Xlinker -F -Xlinker $D/Frameworks -Xlinker -rpath -Xlinker $D/Frameworks "$@"
