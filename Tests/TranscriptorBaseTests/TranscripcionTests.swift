import AVFoundation
import Foundation
import Testing
@testable import TranscriptorBase

private func palabras(_ texto: String, desde: Double, cada: Double = 0.3) -> [Palabra] {
    texto.split(separator: " ").enumerated().map {
        Palabra(texto: String($1), inicio: desde + Double($0) * cada, fin: desde + Double($0) * cada + 0.2)
    }
}

private func acuerdo(audio: Respuesta = .no) -> Consentimiento {
    Consentimiento(participantes: [Participante(nombre: "Ana", transcribir: .si, audio: .si),
                                   Participante(nombre: "Luis", transcribir: .si, audio: audio)])
}

private struct ReconocedorFijo: Reconocedor {
    var falla = false
    func palabras(en muestras: [Float]) async throws -> [Palabra] {
        if falla { throw CocoaError(.featureUnsupported) }
        // El valor de la primera muestra identifica la pista.
        return muestras[0] > 0 ? [Palabra(texto: "Hola.", inicio: 0.2, fin: 0.5)] : [Palabra(texto: "Hello.", inicio: 0.6, fin: 0.9)]
    }
}

/// Dos voces: una en cada tramo de la sesión de prueba.
private struct SeparadorFijo: SeparadorVoces {
    func turnos(en muestras: [Float], personas: Int) async throws -> [Turno] {
        [Turno(voz: 3, inicio: 0, fin: 1), Turno(voz: 1, inicio: 1, fin: 2)]
    }
}

private struct Entorno {
    let raiz = FileManager.default.temporaryDirectory.appending(path: "pruebas-\(UUID().uuidString)")
    let almacen: AlmacenSesiones
    let biblioteca: Biblioteca

    init() throws {
        almacen = try AlmacenSesiones(raiz: raiz.appending(path: "temporal"))
        biblioteca = Biblioteca(raiz: raiz.appending(path: "biblioteca"))
    }

    /// Dos tramos de un segundo, con una pausa de cuatro entre ellos.
    func sesion(nombre: String = "Rediseño del sitio", _ consentimiento: Consentimiento) throws -> Sesion {
        var sesion = Sesion(nombre: nombre, yo: "Juan", fuente: "Teams", consentimiento: consentimiento)
        sesion.tramos = [Tramo(indice: 1, inicio: 0, cierre: .pausa), Tramo(indice: 2, inicio: 5, cierre: .detenida)]
        sesion.terminada = true
        try almacen.guardar(sesion)
        for tramo in [1, 2] {
            for (pista, valor) in [(Pista.yo, Int16(8_000)), (.demas, -8_000)] {
                // Tonos distintos, para que una pista no parezca eco de la otra.
                let periodo = pista == .yo ? 80 : 50
                let datos = (0..<16_000).map { $0 % periodo < periodo / 2 ? valor : -valor }.withUnsafeBytes { Data($0) }
                try datos.write(to: almacen.archivo(de: sesion.id, tramo: tramo, pista: pista))
            }
        }
        return sesion
    }
}

@Test func exige_que_todos_acepten() {
    #expect(!Consentimiento().permiteTranscribir)
    #expect(acuerdo().permiteTranscribir)
    #expect(!acuerdo().permiteConservarAudio)
    #expect(acuerdo().sinPermisoDeAudio == ["Luis"])
    #expect(acuerdo(audio: .si).permiteConservarAudio)
    var pendiente = acuerdo(audio: .si)
    pendiente.participantes.append(Participante(nombre: "Eva"))
    #expect(!pendiente.permiteTranscribir)
    pendiente.participantes[2].transcribir = .si
    #expect(pendiente.permiteTranscribir && !pendiente.permiteConservarAudio)
    #expect(pendiente.participantes[2].respondio != nil)
    pendiente.participantes[2].nombre = " "
    #expect(!pendiente.permiteTranscribir)
}

@Test func quien_se_une_y_no_acepta_no_bloquea_lo_ya_autorizado() {
    let inicial = acuerdo()
    var nuevo = inicial
    nuevo.participantes.append(Participante(nombre: "Eva", transcribir: .no))
    let rechazo = inicial.aplicando(nuevo)
    #expect(rechazo.registro == inicial && rechazo.porConfirmar == nuevo)

    nuevo.participantes[2].transcribir = .si
    let acepta = inicial.aplicando(nuevo)
    #expect(acepta.registro == nuevo && acepta.porConfirmar == nil)

    nuevo.participantes[0].transcribir = .no // Ana se retracta
    #expect(!inicial.aplicando(nuevo).registro.permiteTranscribir)

    let sinAna = Consentimiento(participantes: Array(inicial.participantes.dropFirst()))
    #expect(inicial.aplicando(sinAna).registro.participantes.map(\.nombre) == ["Ana", "Luis"])
}

@Test func une_las_voces_en_orden() {
    let frases = Transcripcion.unir(yo: palabras("Sí, lo subimos ayer.", desde: 3) + palabras("Va.", desde: 9),
                                    demas: palabras("¿Ya quedó? Dime.", desde: 0) + palabras("I’ll review it", desde: 6))
    #expect(frases.map(\.quien) == [.demas, .yo, .demas, .yo])
    #expect(frases.map(\.texto) == ["¿Ya quedó? Dime.", "Sí, lo subimos ayer.", "I’ll review it", "Va."])
}

@Test func descarta_el_eco_pero_no_las_voces_simultaneas() {
    let demas = palabras("Son las veintidós.", desde: 31.4) + palabras("sí", desde: 50)
    let eco = palabras("son las veintidos", desde: 31.5)
    #expect(Transcripcion.unir(yo: eco, demas: demas).map(\.quien) == [.demas, .demas])
    #expect(Transcripcion.unir(yo: palabras("Ahora hablamos los dos", desde: 31.5), demas: demas).contains { $0.quien == .yo })
    #expect(Transcripcion.unir(yo: palabras("sí", desde: 50), demas: demas).contains { $0.quien == .yo })
    #expect(Transcripcion.unir(yo: palabras("Son las veintidós.", desde: 40), demas: demas).contains { $0.quien == .yo })
}

@Test func guarda_la_transcripcion_y_borra_el_audio() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    let sesion = try entorno.sesion(nombre: "Plan: web/app", acuerdo())
    let llamada = try await Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca,
                                       reconocedor: ReconocedorFijo(), separador: SeparadorFijo()).procesar(sesion)
    #expect(llamada.frases.map(\.inicio) == [0.2, 0.6, 5.2, 5.6])
    #expect(llamada.cortes == [Corte(inicio: 1, fin: 5, motivo: .pausa)])
    #expect(llamada.duracion == 6)
    #expect(try entorno.almacen.pendientes().isEmpty)

    let carpeta = try #require(llamada.carpeta)
    #expect(carpeta.lastPathComponent.hasSuffix(" Plan- web-app"))
    #expect(try Set(FileManager.default.contentsOfDirectory(atPath: carpeta.path)) == ["transcripcion.md", "datos.json"])
    let texto = try String(contentsOf: #require(llamada.archivoTexto), encoding: .utf8)
    #expect(texto.contains("**[00:05] Juan:** Hola."))
    #expect(texto.contains("*Pausa (00:04)*"))
    #expect(texto.contains("| Luis | Sí | No |"))
    let cargada = try #require(entorno.biblioteca.cargar().first)
    #expect(cargada.frases == llamada.frases)
    #expect(cargada.carpeta?.lastPathComponent == carpeta.lastPathComponent)
}

@Test func conserva_el_audio_solo_con_acuerdo_de_todos() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    let llamada = try await Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca, reconocedor: ReconocedorFijo(), separador: SeparadorFijo())
        .procesar(entorno.sesion(acuerdo(audio: .si)))
    let audio = try AVAudioFile(forReading: #require(llamada.archivoAudio))
    #expect(abs(Double(audio.length) / audio.fileFormat.sampleRate - 6) < 0.2)
    // Las dos voces se oyen en ambos canales y nada se satura.
    #expect(audio.fileFormat.channelCount == 2)
    let bufer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 16_000))
    try audio.read(into: bufer, frameCount: 16_000)
    for canal in 0..<2 {
        let pico = (0..<Int(bufer.frameLength)).map { abs(bufer.floatChannelData![canal][$0]) }.max() ?? 0
        #expect(pico > 0.1 && pico < 0.9)
    }
}

@Test func si_falla_no_pierde_el_audio() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    let sesion = try entorno.sesion(acuerdo())
    await #expect(throws: (any Error).self) {
        try await Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca,
                             reconocedor: ReconocedorFijo(falla: true), separador: SeparadorFijo()).procesar(sesion)
    }
    #expect(try entorno.almacen.pendientes() == [sesion])
    #expect(entorno.biblioteca.cargar().isEmpty)
}

@Test func no_transcribe_sin_consentimiento() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    let sesion = try entorno.sesion(Consentimiento(participantes: [Participante(nombre: "Ana")]))
    await #expect(throws: ErrorTranscripcion.self) {
        try await Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca,
                             reconocedor: ReconocedorFijo(), separador: SeparadorFijo()).procesar(sesion)
    }
}

@Test func no_sobrescribe_llamadas_con_el_mismo_nombre() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    let procesador = Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca, reconocedor: ReconocedorFijo(), separador: SeparadorFijo())
    let primera = try await procesador.procesar(entorno.sesion(acuerdo()))
    let segunda = try await procesador.procesar(entorno.sesion(acuerdo()))
    #expect(primera.carpeta != segunda.carpeta)
    #expect(entorno.biblioteca.cargar().count == 2)
}

@Test func lee_sesiones_anteriores_sin_consentimiento() throws {
    let json = #"{"creada":0,"fuente":"Brave","id":"696A42AC-04E7-4C64-8A17-138BF1377F6F","nombre":"Vieja","terminada":true,"tramos":[],"version":1}"#
    let sesion = try JSONDecoder().decode(Sesion.self, from: Data(json.utf8))
    #expect(!sesion.consentimiento.permiteTranscribir)
}

/// Ruido con intensidad variable; cada semilla equivale a una voz distinta.
private func ruido(_ segundos: Double, semilla: UInt64) -> [Float] {
    var estado = semilla
    var anterior: Float = 0
    return (0..<Int(segundos * 16_000)).map { i in
        estado = estado &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let azar = Float(estado >> 40) / Float(1 << 23) - 1
        anterior = 0.8 * anterior + 0.05 * azar
        let intensidad: Float = 1 + sin(Float(i) / 3_000)
        return anterior * intensidad
    }
}

@Test func silencia_el_eco_por_su_sonido() {
    let demas = ruido(6, semilla: 1)
    let mia = ruido(6, semilla: 2)
    let retraso = 1_100
    // Dos segundos de eco y después solo mi voz.
    var yo = mia
    for i in 0..<32_000 { yo[i] = mia[i] * 0.2 + (i >= retraso ? demas[i - retraso] * 0.7 : 0) }
    let rangos = Eco.rangos(yo: yo, demas: demas)
    #expect(stride(from: 4_000, to: 28_000, by: 500).allSatisfy { i in rangos.contains { $0.contains(i) } })
    #expect(rangos.allSatisfy { $0.upperBound <= 44_000 })
    #expect(Eco.prolongados(rangos).isEmpty)
    #expect(Eco.prolongados([0..<30_000, 24_000..<64_000, 100_000..<108_000]) == [0..<4])
}

@Test func no_silencia_dos_voces_a_la_vez() {
    let demas = ruido(6, semilla: 1)
    let mezcla = zip(ruido(6, semilla: 2), demas).map { $0 + $1 * 0.1 }
    #expect(Eco.rangos(yo: mezcla, demas: demas).isEmpty)
    #expect(Eco.rangos(yo: [], demas: demas).isEmpty)
}

@Test func distingue_a_quien_esta_al_lado() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    let consentimiento = Consentimiento(participantes: [Participante(nombre: "Ana", transcribir: .si),
                                                        Participante(nombre: "Mateo", transcribir: .si, presencial: true)])
    var llamada = try await Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca, reconocedor: ReconocedorFijo(),
                                       separador: SeparadorFijo()).procesar(entorno.sesion(consentimiento))
    // El segundo tramo empieza en el segundo 5 de la llamada, aunque el audio se analice seguido.
    #expect(llamada.vocesDelMicrofono == [0, 1])
    #expect(llamada.frases.map { llamada.nombre(de: $0) } == ["Voz 1", "Ana", "Voz 2", "Ana"])

    llamada.voces = [0: "Juan", 1: "Mateo"]
    try entorno.biblioteca.actualizar(llamada)
    let cargada = try #require(entorno.biblioteca.cargar().first)
    #expect(cargada.frases.map { cargada.nombre(de: $0) } == ["Juan", "Ana", "Mateo", "Ana"])
    let texto = try String(contentsOf: #require(cargada.archivoTexto), encoding: .utf8)
    #expect(texto.contains("**[00:05] Mateo:** Hola."))
    #expect(texto.contains("Ana y Mateo (junto a Juan)"))
}

@Test func asigna_voces_y_descarta_las_sobrantes() {
    let turnos = [Turno(voz: 2, inicio: 0, fin: 2), Turno(voz: 0, inicio: 2, fin: 5), Turno(voz: 1, inicio: 3, fin: 3.2)]
    let resultado = Voces.asignar(turnos, a: palabras("uno dos", desde: 0.5) + palabras("tres cuatro", desde: 3) + palabras("cinco", desde: 9), maximo: 2)
    #expect(resultado.map(\.voz) == [0, 0, 1, 1, 1])
    #expect(!resultado.contains { $0.simultanea })
    #expect(Voces.asignar([], a: palabras("uno", desde: 0), maximo: 2).map(\.voz) == [nil])
}

@Test func marca_las_voces_simultaneas() {
    // La voz 0 calla un instante (3.0 a 3.6) sin que por eso la palabra pase a ser solo de la 1.
    let turnos = [Turno(voz: 0, inicio: 0, fin: 3), Turno(voz: 1, inicio: 1.4, fin: 5), Turno(voz: 0, inicio: 3.6, fin: 5), Turno(voz: 1, inicio: 5, fin: 9)]
    let resultado = Voces.asignar(turnos, a: palabras("a b c d e f g h i j k l", desde: 0, cada: 0.6), maximo: 2)
    #expect(resultado.map(\.simultanea) == [false, false, false] + Array(repeating: true, count: 6) + [false, false, false])
    #expect(resultado.map(\.voz) == [0, 0, 0, nil, nil, nil, nil, nil, nil, 1, 1, 1])
    let frases = Transcripcion.unir(yo: resultado, demas: [])
    #expect(frases.map(\.simultanea) == [nil, true, nil])
}

@Test func corrige_quien_dijo_una_frase() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    var llamada = try await Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca, reconocedor: ReconocedorFijo(),
                                       separador: SeparadorFijo()).procesar(entorno.sesion(acuerdo()))
    #expect(llamada.personas == ["Juan", "Ana", "Luis"])
    llamada.frases[0].texto = "uno dos tres ya tienes"
    llamada.frases[0].fin = 10.2
    llamada.dividir(frase: 0, antesDe: 3)
    llamada.dividir(frase: 0, antesDe: 0) // No hace nada.
    llamada.frases[1].persona = "Luis"
    #expect(llamada.frases.prefix(2).map(\.texto) == ["uno dos tres", "ya tienes"])
    #expect(llamada.frases[0].fin == llamada.frases[1].inicio && llamada.frases[1].fin == 10.2)

    try entorno.biblioteca.actualizar(llamada)
    let cargada = try #require(entorno.biblioteca.cargar().first)
    #expect(cargada.frases.prefix(2).map { cargada.nombre(de: $0) } == ["Juan", "Luis"])
    #expect(try String(contentsOf: #require(cargada.archivoTexto), encoding: .utf8).contains("Luis:** ya tienes"))
}

@Test func guarda_correcciones_y_resumen() async throws {
    let entorno = try Entorno()
    defer { try? FileManager.default.removeItem(at: entorno.raiz) }
    var llamada = try await Procesador(almacen: entorno.almacen, biblioteca: entorno.biblioteca, reconocedor: ReconocedorFijo(),
                                       separador: SeparadorFijo()).procesar(entorno.sesion(acuerdo()))
    #expect(entorno.biblioteca.resumen(de: llamada) == nil)
    llamada.frases[0].texto = "Soy Ramos."
    llamada.frases[0].editada = true
    try entorno.biblioteca.actualizar(llamada)
    try entorno.biblioteca.guardarResumen("## Puntos clave", de: llamada)

    let cargada = try #require(entorno.biblioteca.cargar().first)
    #expect(entorno.biblioteca.resumen(de: cargada) == "## Puntos clave")
    #expect(cargada.consentimiento.avisoServicioExterno == true)
    #expect(try String(contentsOf: #require(cargada.archivoTexto), encoding: .utf8).contains("con correcciones de Juan"))
    #expect(cargada.textoParaResumir.contains("[00:00] Juan: Soy Ramos."))
    #expect(!cargada.textoParaResumir.contains("Conservar audio"))
    #expect(cargada.textoCompleto.hasPrefix("Rediseño del sitio\n"))
    #expect(cargada.textoCompleto.contains("\n\n[00:00] Juan: Soy Ramos.\n\n[00:00] Los demás: Hello."))
    #expect(cargada.textoCompleto.components(separatedBy: "\n\n").count == cargada.frases.count + 1)
    for idioma in IdiomaAviso.allCases { #expect(idioma.texto.contains(idioma == .es ? "servicio externo" : "external service")) }
}

@Test func lee_llamadas_de_la_version_anterior() throws {
    let json = """
    {"audioConservado":false,"consentimiento":{"idioma":"es","medio":"voz","participantes":[{"audio":"no","id":"696A42AC-04E7-4C64-8A17-138BF1377F6F","nombre":"Ana","transcribir":"si"}]},"cortes":[],"duracion":3,"fecha":"2026-12-25T10:00:00Z","frases":[{"fin":1,"inicio":0,"quien":"yo","texto":"Hola"}],"fuente":"Teams","id":"696A42AC-04E7-4C64-8A17-138BF1377F6F","nombre":"Vieja","version":1}
    """
    let decodificador = JSONDecoder()
    decodificador.dateDecodingStrategy = .iso8601
    let llamada = try decodificador.decode(Llamada.self, from: Data(json.utf8))
    #expect(llamada.nombre(de: llamada.frases[0]) == "Yo")
    #expect(!llamada.consentimiento.participantes[0].presencial)
    #expect(llamada.consentimiento.avisoServicioExterno == nil)
}
