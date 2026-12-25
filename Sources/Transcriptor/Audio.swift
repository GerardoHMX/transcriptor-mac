import AppKit
import AVFoundation
import SwiftUI
import TranscriptorBase

@MainActor
final class Reproductor: ObservableObject {
    @Published private(set) var sonando = false
    @Published private(set) var posicion = 0.0
    let duracion: Double
    private let audio: AVAudioPlayer?
    private var reloj: Timer?

    init(_ url: URL?) {
        audio = url.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        duracion = audio?.duration ?? 0
    }

    var disponible: Bool { audio != nil }

    func alternar() { sonando ? pausar() : reproducir() }

    func reproducir(desde segundo: Double? = nil) {
        if let segundo { ir(a: segundo) }
        guard let audio, audio.play() else { return }
        sonando = true
        reloj?.invalidate()
        reloj = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.actualizar() }
        }
    }

    func pausar() {
        audio?.pause()
        actualizar()
    }

    func ir(a segundo: Double) {
        audio?.currentTime = min(max(0, segundo), max(0, duracion - 0.1))
        posicion = audio?.currentTime ?? 0
    }

    private func actualizar() {
        guard let audio else { return }
        posicion = audio.currentTime
        sonando = audio.isPlaying
        if !sonando { reloj?.invalidate() }
    }
}

struct BarraDeAudio: View {
    @ObservedObject var modelo: Modelo
    @ObservedObject var reproductor: Reproductor
    var llamada: Llamada

    var body: some View {
        Tarjeta {
            if reproductor.disponible {
                HStack(spacing: 14) {
                    Button { reproductor.alternar() } label: {
                        Image(systemName: reproductor.sonando ? "pause.fill" : "play.fill").frame(width: 14)
                    }
                    .buttonStyle(.principal)
                    .accessibilityLabel(reproductor.sonando ? "Pausar el audio" : "Escuchar el audio")
                    // Lo que suene en el Mac entraría en la grabación en curso.
                    .disabled(modelo.activa)
                    Text(formatoTiempo(reproductor.posicion)).monospacedDigit()
                    Slider(value: Binding(get: { reproductor.posicion }, set: { reproductor.ir(a: $0) }), in: 0...max(1, reproductor.duracion))
                        .labelsHidden().accessibilityLabel("Posición del audio")
                    Text(formatoTiempo(reproductor.duracion)).monospacedDigit().foregroundStyle(Color.gris)
                    Button("Descargar audio") { modelo.descargarAudio(de: llamada) }.buttonStyle(.suave)
                }
                Text("Se conservó con el acuerdo de todos. Haz clic en la hora de una frase para escucharla.")
                    .font(.system(size: 13)).foregroundStyle(Color.gris)
            } else {
                Advertencia(texto: "No se encontró el archivo de audio en la carpeta de esta llamada.")
            }
        }
        .onChange(of: modelo.activa) { _, activa in if activa { reproductor.pausar() } }
    }
}
