import SwiftUI
import TranscriptorBase

/// Muestra exactamente qué archivos se van a compartir antes de elegir el destino.
struct OpcionesCompartir: View {
    var llamada: Llamada
    @State private var transcripcion = true
    @State private var resumen = false
    @State private var audio = false

    private var hayResumen: Bool { llamada.archivoResumen.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    private var archivos: [URL] {
        [transcripcion ? llamada.archivoTexto : nil, resumen ? llamada.archivoResumen : nil, audio ? llamada.archivoAudio : nil]
            .compactMap { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("¿Qué quieres compartir?").font(.system(size: 15, weight: .semibold))
            Toggle("Transcripción (texto y registro de consentimiento)", isOn: $transcripcion)
            if hayResumen { Toggle("Resumen (texto)", isOn: $resumen) }
            if llamada.audioConservado {
                Toggle("Audio de la llamada", isOn: $audio)
            } else {
                Text("El audio no está disponible porque se borró.").foregroundStyle(Color.gris)
            }
            Text("La app no graba video. Nada se envía hasta que elijas a dónde.")
                .font(.system(size: 13)).foregroundStyle(Color.gris).fixedSize(horizontal: false, vertical: true)
            ShareLink("Elegir a dónde enviarlo", items: archivos).buttonStyle(.principal).disabled(archivos.isEmpty)
        }
        .toggleStyle(.checkbox)
        .padding(18)
        .frame(width: 380, alignment: .leading)
        .foregroundStyle(Color.tinta)
    }
}
