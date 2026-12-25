import FluidAudio
import Foundation
import TranscriptorBase

/// Distingue voces en el Mac con pyannote. No identifica a nadie ni guarda huellas de voz: solo numera las que oye.
/// El modelo (22 MB) se descarga la primera vez que se necesita.
public actor SeparadorLocal: SeparadorVoces {
    private var modelos: OfflineDiarizerModels?

    public init() {}

    /// Libera la memoria del modelo.
    public func liberar() { modelos = nil }

    public func turnos(en muestras: [Float], personas: Int) async throws -> [Turno] {
        if modelos == nil { modelos = try await OfflineDiarizerModels.load() }
        guard let modelos else { return [] }
        var ajustes = OfflineDiarizerConfig()
        // Saber cuántas personas hay evita que junte voces parecidas.
        ajustes.clustering.numSpeakers = personas
        ajustes.segmentation.stepRatio = 0.1
        ajustes.embedding.minSegmentDurationSeconds = 0.3
        let motor = OfflineDiarizerManager(config: ajustes)
        motor.initialize(models: modelos)
        do {
            let segmentos = try await motor.process(audio: muestras).segments
            var numeros: [String: Int] = [:]
            return segmentos.map { segmento in
                let voz = numeros[segmento.speakerId] ?? numeros.count
                numeros[segmento.speakerId] = voz
                return Turno(voz: voz, inicio: Double(segmento.startTimeSeconds), fin: Double(segmento.endTimeSeconds))
            }
        } catch OfflineDiarizationError.noSpeechDetected {
            return []
        }
    }
}
