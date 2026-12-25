import AVFoundation

/// Convierte audio mono a 16 kHz y lo escribe de inmediato, sin búfer propio.
final class EscritorPista {
    private let archivo: FileHandle
    private let entrada: AVAudioFormat
    private let salida: AVAudioFormat
    private let conversor: AVAudioConverter

    init(url: URL, frecuencia: Double) throws {
        guard let entrada = AVAudioFormat(standardFormatWithSampleRate: frecuencia, channels: 1),
              let salida = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: AlmacenSesiones.frecuencia,
                                         channels: 1, interleaved: true),
              let conversor = AVAudioConverter(from: entrada, to: salida) else {
            throw ErrorCaptura(paso: "Preparar el formato de audio")
        }
        guard FileManager.default.createFile(atPath: url.path, contents: nil,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        archivo = try FileHandle(forWritingTo: url)
        self.entrada = entrada
        self.salida = salida
        self.conversor = conversor
    }

    func escribir(_ muestras: [Float]) throws {
        guard !muestras.isEmpty,
              let bufer = AVAudioPCMBuffer(pcmFormat: entrada, frameCapacity: AVAudioFrameCount(muestras.count)) else { return }
        bufer.frameLength = AVAudioFrameCount(muestras.count)
        muestras.withUnsafeBufferPointer { bufer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        try convertir(bufer)
    }

    /// Escribe lo que quede en el conversor y cierra el archivo.
    func cerrar() throws {
        defer { try? archivo.close() }
        try convertir(nil)
    }

    private func convertir(_ bufer: AVAudioPCMBuffer?) throws {
        var pendiente = bufer
        let cuadros = Double(bufer?.frameLength ?? 0) * salida.sampleRate / entrada.sampleRate
        while true {
            guard let destino = AVAudioPCMBuffer(pcmFormat: salida, frameCapacity: AVAudioFrameCount(cuadros) + 512) else { return }
            var fallo: NSError?
            let estado = conversor.convert(to: destino, error: &fallo) { _, siguiente in
                if let actual = pendiente {
                    pendiente = nil
                    siguiente.pointee = .haveData
                    return actual
                }
                siguiente.pointee = bufer == nil ? .endOfStream : .noDataNow
                return nil
            }
            if let fallo { throw fallo }
            if destino.frameLength > 0 {
                let bytes = Int(destino.frameLength) * AlmacenSesiones.bytesPorMuestra
                try archivo.write(contentsOf: Data(bytes: destino.int16ChannelData![0], count: bytes))
            }
            if estado != .haveData { return }
        }
    }
}
