import CoreAudio
import Foundation
import Testing
@testable import TranscriptorBase

private func almacenTemporal() throws -> AlmacenSesiones {
    try AlmacenSesiones(raiz: FileManager.default.temporaryDirectory.appending(path: "pruebas-\(UUID().uuidString)"))
}

private func tono(segundos: Double, frecuencia: Double) -> [Float] {
    (0..<Int(segundos * frecuencia)).map { 0.5 * sin(Float($0) * 2 * .pi * 440 / Float(frecuencia)) }
}

@Test(arguments: [16_000.0, 24_000, 44_100, 48_000])
func conserva_duracion_y_tono_al_convertir(frecuencia: Double) throws {
    let almacen = try almacenTemporal()
    defer { try? FileManager.default.removeItem(at: almacen.raiz) }
    let sesion = Sesion(nombre: "Tono", fuente: "Prueba")
    try almacen.guardar(sesion)
    let url = almacen.archivo(de: sesion.id, tramo: 1, pista: .yo)
    let escritor = try EscritorPista(url: url, frecuencia: frecuencia)
    let muestras = tono(segundos: 3, frecuencia: frecuencia)
    for inicio in stride(from: 0, to: muestras.count, by: 512) {
        try escritor.escribir(Array(muestras[inicio..<min(inicio + 512, muestras.count)]))
    }
    try escritor.cerrar()

    #expect(abs(almacen.duracion(de: sesion.id, tramo: 1) - 3) < 0.01)
    let pcm = try Data(contentsOf: url).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    let cruces = zip(pcm, pcm.dropFirst()).count { $0 < 0 && $1 >= 0 }
    #expect(abs(Double(cruces) / 3 - 440) < 2)
    let pico = pcm.map { abs(Int($0)) }.max() ?? 0
    #expect((15_500...17_500).contains(pico))
}

@Test func recupera_una_llamada_sin_cerrar() throws {
    let almacen = try almacenTemporal()
    defer { try? FileManager.default.removeItem(at: almacen.raiz) }
    var sesion = Sesion(nombre: "Interrumpida", fuente: "Prueba")
    sesion.tramos = [Tramo(indice: 1, inicio: 0, cierre: nil)]
    try almacen.guardar(sesion)
    let escritor = try EscritorPista(url: almacen.archivo(de: sesion.id, tramo: 1, pista: .demas), frecuencia: 16_000)
    try escritor.escribir(tono(segundos: 2, frecuencia: 16_000)) // no se cierra

    let recuperada = try #require(try almacen.pendientes().first)
    #expect(recuperada.nombre == "Interrumpida")
    #expect(!recuperada.terminada)
    #expect(almacen.duracion(de: recuperada) > 1.9)
    #expect(try almacen.pendientes(excepto: sesion.id).isEmpty)
}

@Test func reconstruye_un_estado_danado() throws {
    let almacen = try almacenTemporal()
    defer { try? FileManager.default.removeItem(at: almacen.raiz) }
    let sesion = Sesion(nombre: "Dañada", fuente: "Prueba")
    try almacen.guardar(sesion)
    try Data("{".utf8).write(to: almacen.carpeta(de: sesion.id).appending(path: "estado.json"))
    for tramo in [1, 2] {
        try Data(count: 32_000).write(to: almacen.archivo(de: sesion.id, tramo: tramo, pista: .yo))
    }
    let recuperada = try #require(try almacen.pendientes().first)
    #expect(recuperada.tramos.map(\.inicio) == [0, 1])
    #expect(almacen.duracion(de: recuperada) == 2)
}

@Test func borra_todo_el_audio() throws {
    let almacen = try almacenTemporal()
    defer { try? FileManager.default.removeItem(at: almacen.raiz) }
    let sesion = Sesion(nombre: "Borrar", fuente: "Prueba")
    try almacen.guardar(sesion)
    try Data(count: 100).write(to: almacen.archivo(de: sesion.id, tramo: 1, pista: .yo))
    try almacen.borrar(sesion.id)
    #expect(try FileManager.default.contentsOfDirectory(atPath: almacen.raiz.path).isEmpty)
}

@Test func el_audio_queda_fuera_de_respaldos_y_privado() throws {
    let almacen = try almacenTemporal()
    defer { try? FileManager.default.removeItem(at: almacen.raiz) }
    #expect(try URL(filePath: almacen.raiz.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    let permisos = try FileManager.default.attributesOfItem(atPath: almacen.raiz.path)[.posixPermissions] as? Int
    #expect(permisos == 0o700)
    #expect(try almacen.espacioLibre() > 0)
}

@Test(arguments: [
    ("/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper", "/Applications/Google Chrome.app"),
    ("/Applications/zoom.us.app/Contents/MacOS/zoom.us", "/Applications/zoom.us.app"),
    ("/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU", "/Applications/Safari.app"),
    ("/usr/libexec/avconferenced", "/System/Applications/FaceTime.app"),
    ("/usr/sbin/coreaudiod", nil),
    ("/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", nil),
] as [(String, String?)])
func agrupa_procesos_por_app(ejecutable: String, app: String?) {
    #expect(FuenteAudio.appPrincipal(de: ejecutable) == app)
}

@Test func avisa_cuando_una_pista_esta_en_silencio() {
    let ahora = Date()
    var lectura = CapturaTramo.Lectura()
    lectura.ultimoSonido = [.yo: ahora.addingTimeInterval(-11), .demas: ahora.addingTimeInterval(-11)]
    #expect(Grabadora.avisos(lectura: lectura, ahora: ahora) == [.microfonoEnSilencio])
    lectura.ultimoSonido = [.yo: ahora, .demas: ahora.addingTimeInterval(-31)]
    #expect(Grabadora.avisos(lectura: lectura, ahora: ahora) == [.llamadaEnSilencio])
}

@Test func espera_mas_al_primer_audio() {
    let ahora = Date()
    var lectura = CapturaTramo.Lectura()
    lectura.ultimoBufer = ahora.addingTimeInterval(-5)
    #expect(!CapturaTramo.sinAudio(lectura, ahora: ahora)) // el Bluetooth aún se está conectando
    lectura.primerBufer = ahora.addingTimeInterval(-60)
    #expect(CapturaTramo.sinAudio(lectura, ahora: ahora)) // dejó de llegar audio
}

@Test func mezcla_canales_a_mono() {
    var datos: [Float] = [1, 0, 0.5, 0.5]
    datos.withUnsafeMutableBytes { bytes in
        let bufer = AudioBuffer(mNumberChannels: 2, mDataByteSize: 16, mData: bytes.baseAddress)
        #expect(CapturaTramo.mono(bufer, soloPrimerCanal: false) == [0.5, 0.5])
        #expect(CapturaTramo.mono(bufer, soloPrimerCanal: true) == [1, 0.5])
    }
}

@Test func compara_versiones() {
    #expect(Version.esMasNueva("1.10.0", que: "1.9.2"))
    #expect(Version.esMasNueva("0.2", que: "0.1.9"))
    #expect(!Version.esMasNueva("1.0", que: "1.0.0"))
    #expect(!Version.esMasNueva("0.9", que: "1.0"))
}

@Test func al_desinstalar_no_toca_transcripciones_ni_otras_apps() {
    let inicio = URL(filePath: "/Users/prueba")
    let rutas = Rastros.rutas(inicio: inicio, identificador: "local.transcriptor.app").map(\.path)
    #expect(rutas.allSatisfy { $0.hasPrefix("/Users/prueba/Library/") && $0.split(separator: "/").count >= 5 })
    #expect(rutas.allSatisfy { ruta in ["transcriptor", "parakeet", "speaker-diarization"].contains { ruta.lowercased().contains($0) } })
    #expect(rutas.contains(AlmacenSesiones.raizPredeterminada.deletingLastPathComponent().path
        .replacingOccurrences(of: URL.homeDirectory.path(percentEncoded: false).trimmingSuffix("/"), with: "/Users/prueba")))
    #expect(!rutas.contains { $0.contains("Transcripciones") })
}

private extension String {
    func trimmingSuffix(_ sufijo: String) -> String { hasSuffix(sufijo) ? String(dropLast(sufijo.count)) : self }
}
