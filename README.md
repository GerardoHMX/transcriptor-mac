# Transcriptor

App para Mac que graba una llamada cuando tú lo decides, la transcribe en tu propio equipo y guarda el texto en una carpeta tuya.

- **Activación manual.** Nunca empieza a grabar sola, y mientras graba siempre se ve en la barra de menús.
- **Con permiso.** Muestra el aviso que lees a los participantes y registra lo que respondió cada quien.
- **En tu Mac.** El audio no se envía a ningún servicio. Se borra al terminar, salvo que todos acepten conservarlo.
- **Cualquier llamada.** Captura el sonido de la app que elijas, sin depender de la plataforma.
- **Español e inglés**, también mezclados, con marcas de tiempo y quién habló.

La app se conecta a internet para descargar los modelos de voz y, si lo pides o activas el aviso diario, para consultar en GitHub si hay una versión nueva.

## Estado

En pruebas. Todavía no hay una versión publicada.

## Compilar

Requiere un Mac con Apple Silicon, macOS 15 o posterior y las herramientas de línea de comandos de Xcode.

```sh
./compilar.sh     # genera build/Transcriptor.app
./probar.sh       # ejecuta las pruebas
./empaquetar.sh   # genera build/Transcriptor.dmg
```

## Uso responsable

Avisa a todas las personas y graba solo si aceptan. Las leyes cambian según el lugar; cumplirlas es responsabilidad de quien usa la app.

## Créditos

- [FluidAudio](https://github.com/FluidInference/FluidAudio), licencia Apache 2.0.
- Parakeet TDT 0.6B v3, de NVIDIA, licencia CC BY 4.0. Se usa la versión convertida a Core ML por FluidInference.
- pyannote, para distinguir voces, licencia CC BY 4.0. Se usa la versión convertida a Core ML por FluidInference.
