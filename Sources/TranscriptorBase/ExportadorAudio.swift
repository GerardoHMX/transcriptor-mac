import AVFoundation

/// Guarda el micrófono más hacia la izquierda y a los demás más hacia la derecha. Ambos se oyen en los dos
/// oídos, no se saturan al sumarse y la diferencia permite volver a separarlos. Los huecos quedan en silencio para que
/// coincida con las marcas de tiempo de la transcripción.
enum ExportadorAudio {
    private static let cerca: Float = 0.65
    private static let lejos: Float = 0.35

    static func exportar(_ sesion: Sesion, de almacen: AlmacenSesiones, a url: URL) throws {
        let archivo = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: AlmacenSesiones.frecuencia,
            AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 64_000,
        ])
        var escritas = 0
        func escribir(cantidad: Int, muestra: (_ canal: Int, _ i: Int) -> Float) throws {
            for desde in stride(from: 0, to: cantidad, by: 65_536) {
                let n = min(65_536, cantidad - desde)
                guard let bufer = AVAudioPCMBuffer(pcmFormat: archivo.processingFormat, frameCapacity: AVAudioFrameCount(n)) else {
                    throw ErrorCaptura(paso: "Exportar el audio")
                }
                bufer.frameLength = AVAudioFrameCount(n)
                for canal in 0..<2 {
                    for i in 0..<n { bufer.floatChannelData![canal][i] = muestra(canal, desde + i) }
                }
                try archivo.write(from: bufer)
            }
            escritas += cantidad
        }
        for tramo in sesion.tramos {
            try escribir(cantidad: max(0, Int(tramo.inicio * AlmacenSesiones.frecuencia) - escritas)) { _, _ in 0 }
            let pistas = try Pista.allCases.map { try almacen.muestras(de: sesion.id, tramo: tramo.indice, pista: $0) }
            try escribir(cantidad: pistas.map(\.count).max() ?? 0) { canal, i in
                (i < pistas[canal].count ? pistas[canal][i] * cerca : 0)
                    + (i < pistas[1 - canal].count ? pistas[1 - canal][i] * lejos : 0)
            }
        }
    }
}
