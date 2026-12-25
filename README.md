<img src="docs/icon.png" alt="" width="96">

# Transcriptor

**[Página y guía de uso](https://gerardohmx.github.io/transcriptor-mac/)**

App para Mac que graba una llamada cuando tú lo decides, la transcribe en tu propio equipo y guarda el texto en una carpeta tuya.

- **Activación manual.** Nunca empieza a grabar sola, y mientras graba siempre se ve en la barra de menús.
- **Con permiso.** Muestra el aviso que lees a los participantes y registra lo que respondió cada quien.
- **En tu Mac.** El audio no se envía a ningún servicio. Se borra al terminar, salvo que todos acepten conservarlo.
- **Cualquier llamada.** Captura el sonido de la app que elijas, sin depender de la plataforma.
- **Español e inglés**, también mezclados, con marcas de tiempo y quién habló.

La app se conecta a internet para descargar los modelos de voz y, si lo pides o activas el aviso diario, para consultar en GitHub si hay una versión nueva.

## Cómo se ve

Antes de grabar, lees el aviso y marcas lo que respondió cada persona:

![Pantalla de una llamada nueva, con el aviso para leer en voz alta y las respuestas de cada participante](docs/nueva-llamada.png)

Al terminar, obtienes la transcripción con el nombre de quien habló:

![Transcripción de una llamada con marcas de tiempo y nombres, en el tema oscuro](docs/transcripcion.png)

Las llamadas de las imágenes son ficticias.

## Instalar

1. Descarga `Transcriptor.dmg` de la [última versión](https://github.com/GerardoHMX/transcriptor-mac/releases/latest). Necesitas un Mac con Apple Silicon y macOS 15 o posterior.
2. Ábrelo y arrastra Transcriptor a Aplicaciones.
3. Abre la app. **macOS mostrará una advertencia**, porque todavía no contamos con una cuenta de Apple Developer para certificarla. Para permitirla, ve a Ajustes del Sistema › Privacidad y seguridad y pulsa "Abrir de todos modos".

La primera vez descarga los modelos de voz, unos 500 MB. La app está en pruebas y puede tener fallos.

## Compilar

Requiere un Mac con Apple Silicon, macOS 15 o posterior y las herramientas de línea de comandos de Xcode.

```sh
./compilar.sh     # genera build/Transcriptor.app
./probar.sh       # ejecuta las pruebas
./empaquetar.sh   # genera build/Transcriptor.dmg
```

## Aviso legal

Graba solo si todas las personas aceptan. Las leyes sobre grabación y datos personales cambian según el lugar: cumplirlas es responsabilidad de quien usa la app.

La transcripción puede tener errores. Revísala antes de usarla o compartirla. La app se ofrece tal cual, sin garantías, y nada de lo que muestra es asesoría legal.

## Créditos

- **Transcripción:** [Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3), de NVIDIA. Licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.es).
- **Distinguir voces:** [Community-1](https://huggingface.co/pyannote/speaker-diarization-community-1), de pyannote, con WeSpeaker y BUT Speech@FIT. Licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.es).
- **Modelos en el Mac:** [FluidAudio](https://github.com/FluidInference/FluidAudio), de Fluid Inference, que convirtió ambos modelos a Core ML. Licencia Apache 2.0.

Los textos completos están en [Licencias.txt](recursos/Licencias.txt).
