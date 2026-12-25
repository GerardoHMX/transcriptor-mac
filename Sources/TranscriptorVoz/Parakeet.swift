import FluidAudio
import Foundation
import TranscriptorBase

/// Reconocimiento de voz local con Parakeet v3. Internet solo se usa para descargar el modelo la primera vez.
public actor Parakeet: Reconocedor {
    private var motor: AsrManager?

    public init() {}

    public static var descargado: Bool {
        AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3), version: .v3)
    }

    /// Descarga el modelo si falta y lo carga en memoria.
    public func preparar(progreso: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard motor == nil else { return }
        let modelos = try await AsrModels.downloadAndLoad(version: .v3) { progreso($0.fractionCompleted) }
        motor = AsrManager(config: .default, models: modelos)
    }

    /// Libera la memoria del modelo.
    public func liberar() { motor = nil }

    public func palabras(en muestras: [Float]) async throws -> [Palabra] {
        try await preparar()
        guard let motor else { return [] }
        var estado = try TdtDecoderState()
        let resultado = try await motor.transcribe(muestras, decoderState: &estado)
        return buildWordTimings(from: resultado.tokenTimings ?? []).map {
            Palabra(texto: $0.word, inicio: $0.startTime, fin: $0.endTime)
        }
    }
}
