import AVFoundation
import Foundation
import Testing
import TranscriptorBase
import TranscriptorVoz

/// Genera voz con macOS en PCM de 16 bits a 16 kHz.
private func voz(_ texto: String, _ quien: String, retraso: Double) throws -> Data {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let say = try Process.run(URL(filePath: "/usr/bin/say"),
                              arguments: ["-v", quien, "-o", url.path, "--data-format=LEI16@16000", texto])
    say.waitUntilExit()
    let archivo = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
    let bufer = try #require(AVAudioPCMBuffer(pcmFormat: archivo.processingFormat, frameCapacity: AVAudioFrameCount(archivo.length)))
    try archivo.read(into: bufer)
    return Data(count: Int(retraso * 16_000) * 2) + Data(bytes: bufer.int16ChannelData![0], count: Int(bufer.frameLength) * 2)
}

@Test(.enabled(if: Parakeet.descargado, "Falta descargar el modelo de voz"))
func transcribe_una_llamada_en_dos_idiomas() async throws {
    let raiz = FileManager.default.temporaryDirectory.appending(path: "pruebas-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: raiz) }
    let almacen = try AlmacenSesiones(raiz: raiz.appending(path: "temporal"))
    var sesion = Sesion(nombre: "Dos idiomas", fuente: "Prueba", consentimiento: Consentimiento(
        participantes: [Participante(nombre: "Ana", transcribir: .si, audio: .no)]))
    sesion.tramos = [Tramo(indice: 1, inicio: 10, cierre: .detenida)]
    try almacen.guardar(sesion)
    try voz("¿Ya quedó listo el contrato con el proveedor?", "Paulina", retraso: 0.5)
        .write(to: almacen.archivo(de: sesion.id, tramo: 1, pista: .yo))
    try voz("Yes, I sent it this morning, but they asked for one more change.", "Samantha", retraso: 5)
        .write(to: almacen.archivo(de: sesion.id, tramo: 1, pista: .demas))

    let llamada = try await Procesador(almacen: almacen, biblioteca: Biblioteca(raiz: raiz.appending(path: "biblioteca")),
                                       reconocedor: Parakeet(), separador: SeparadorLocal()).procesar(sesion)
    #expect(llamada.frases.map(\.quien) == [.yo, .demas])
    #expect(llamada.frases.first?.texto.localizedCaseInsensitiveContains("contrato con el proveedor") == true)
    #expect(llamada.frases.last?.texto.localizedCaseInsensitiveContains("sent it this morning") == true)
    #expect((10...12).contains(llamada.frases.first?.inicio ?? 0))
    #expect((14.5...16).contains(llamada.frases.last?.inicio ?? 0))
    #expect(try almacen.pendientes().isEmpty)
}

@Test(.enabled(if: Parakeet.descargado, "Falta descargar el modelo de voz"))
func distingue_dos_voces_en_el_mismo_microfono() async throws {
    var audio = Data()
    var limites: [Double] = []
    for (texto, quien) in [("Buenas tardes, hoy vamos a revisar el presupuesto del proyecto y las fechas de entrega.", "Paulina"),
                           ("I think we should move the deadline to the end of January, because the design is not ready.", "Daniel"),
                           ("De acuerdo, entonces cambiamos la fecha y avisamos a todo el equipo mañana.", "Paulina")] {
        audio += try voz(texto, quien, retraso: 0.4)
        limites.append(Double(audio.count) / 32_000)
    }
    let muestras = audio.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32_768 } }
    let turnos = try await SeparadorLocal().turnos(en: muestras, personas: 2)
    func voces(_ desde: Double, _ hasta: Double) -> Set<Int> {
        Set(turnos.filter { min($0.fin, hasta) - max($0.inicio, desde) > 0.5 }.map(\.voz))
    }
    let primera = voces(0, limites[0]), segunda = voces(limites[0], limites[1]), tercera = voces(limites[1], limites[2])
    #expect(primera.count == 1 && segunda.count == 1)
    #expect(primera != segunda && primera == tercera)
}
