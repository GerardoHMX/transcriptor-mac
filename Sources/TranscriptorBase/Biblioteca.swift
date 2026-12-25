import Foundation

/// Hueco sin grabar dentro de una llamada.
public struct Corte: Codable, Equatable, Sendable {
    public var inicio: Double
    public var fin: Double
    public var motivo: MotivoCorte

    public var descripcion: String {
        if motivo == .eco {
            return "El eco de la bocina tapó el micrófono (\(formatoTiempo(fin - inicio))): puede faltar algo de lo dicho"
        }
        let causa = switch motivo {
        case .pausa: "Pausa"
        case .cambioDeAudio: "Corte por cambio de audio"
        case .suspension: "Corte porque el Mac se suspendió"
        default: "Corte"
        }
        return "\(causa) (\(formatoTiempo(fin - inicio)))"
    }
}

public struct Llamada: Codable, Identifiable, Equatable, Sendable {
    public var version = 2
    public let id: UUID
    public var nombre: String
    /// Nombre de quien transcribió.
    public var yo: String
    /// Nombres de las voces que compartieron el micrófono, cuando ya se indicó de quién es cada una.
    public var voces: [Int: String] = [:]
    public var fecha: Date
    public var duracion: Double
    public var fuente: String
    public var consentimiento: Consentimiento
    public var frases: [Frase]
    public var cortes: [Corte]
    public var audioConservado: Bool
    /// Carpeta donde está guardada. No se escribe en el archivo.
    public var carpeta: URL?

    init(id: UUID, nombre: String, yo: String, fecha: Date, duracion: Double, fuente: String,
         consentimiento: Consentimiento, frases: [Frase], cortes: [Corte], audioConservado: Bool) {
        self.id = id
        self.nombre = nombre
        self.yo = yo
        self.fecha = fecha
        self.duracion = duracion
        self.fuente = fuente
        self.consentimiento = consentimiento
        self.frases = frases
        self.cortes = cortes
        self.audioConservado = audioConservado
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        id = try c.decode(UUID.self, forKey: .id)
        nombre = try c.decode(String.self, forKey: .nombre)
        // La versión 1 no guardaba el nombre ni las voces.
        yo = try c.decodeIfPresent(String.self, forKey: .yo) ?? Pista.yo.nombre
        voces = try c.decodeIfPresent([Int: String].self, forKey: .voces) ?? [:]
        fecha = try c.decode(Date.self, forKey: .fecha)
        duracion = try c.decode(Double.self, forKey: .duracion)
        fuente = try c.decode(String.self, forKey: .fuente)
        consentimiento = try c.decode(Consentimiento.self, forKey: .consentimiento)
        frases = try c.decode([Frase].self, forKey: .frases)
        cortes = try c.decode([Corte].self, forKey: .cortes)
        audioConservado = try c.decode(Bool.self, forKey: .audioConservado)
    }

    enum CodingKeys: String, CodingKey {
        case version, id, nombre, yo, voces, fecha, duracion, fuente, consentimiento, frases, cortes, audioConservado
    }

    /// Voces distintas que se oyeron por el micrófono, si había alguien al lado.
    public var vocesDelMicrofono: [Int] { Set(frases.compactMap(\.voz)).sorted() }

    /// Quien transcribió y los participantes, sin repetir.
    public var personas: [String] {
        ([yo] + consentimiento.participantes.map(\.nombre)).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Separa una frase en dos. La hora de la segunda es aproximada, según el largo del texto.
    public mutating func dividir(frase indice: Int, antesDe palabra: Int) {
        let palabras = frases[indice].palabras
        guard palabras.indices.contains(palabra), palabra > 0 else { return }
        var primera = frases[indice], segunda = primera
        primera.texto = palabras[..<palabra].joined(separator: " ")
        segunda.texto = palabras[palabra...].joined(separator: " ")
        let proporcion = Double(primera.texto.count + 1) / Double(primera.texto.count + segunda.texto.count + 1)
        primera.fin = primera.inicio + (primera.fin - primera.inicio) * proporcion
        segunda.inicio = primera.fin
        frases.replaceSubrange(indice...indice, with: [primera, segunda])
    }

    public func nombre(de frase: Frase) -> String {
        if let persona = frase.persona { return persona }
        return switch frase.quien {
        case .demas: consentimiento.remotos.count == 1 ? consentimiento.remotos[0].nombre : frase.quien.nombre
        case .yo:
            if frase.simultanea == true {
                consentimiento.presenciales.count == 1
                    ? "\(yo) y \(consentimiento.presenciales[0].nombre) a la vez" : "Varias personas a la vez"
            } else {
                frase.voz.map { voces[$0] ?? "Voz \($0 + 1)" } ?? yo
            }
        }
    }

    public var hayVocesSimultaneas: Bool { frases.contains { $0.simultanea == true && $0.persona == nil } }

    public var archivoTexto: URL? { carpeta?.appending(path: Biblioteca.texto) }
    public var archivoAudio: URL? { audioConservado ? carpeta?.appending(path: Biblioteca.audio) : nil }
}

public func formatoTiempo(_ segundos: Double) -> String {
    let s = Int(max(0, segundos))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
}

/// Llamadas ya transcritas, una carpeta por llamada.
public struct Biblioteca: Sendable {
    static let texto = "transcripcion.md"
    static let datos = "datos.json"
    static let resumen = "resumen.md"
    static let audio = "audio.m4a"

    public let raiz: URL

    /// En la carpeta de inicio, que iCloud no sincroniza, a diferencia de Documentos.
    public static var raizPredeterminada: URL {
        URL.homeDirectory.appending(path: "Transcripciones", directoryHint: .isDirectory)
    }

    public init(raiz: URL = Biblioteca.raizPredeterminada) {
        self.raiz = raiz
    }

    /// Escribe todo en una carpeta provisional y la mueve al final, para no dejar llamadas a medias.
    func guardar(_ llamada: Llamada, audio exportarAudio: (URL) throws -> Void) throws -> Llamada {
        let archivos = FileManager.default
        try archivos.createDirectory(at: raiz, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let provisional = raiz.appending(path: ".incompleta-\(llamada.id.uuidString)", directoryHint: .isDirectory)
        try? archivos.removeItem(at: provisional)
        try archivos.createDirectory(at: provisional, withIntermediateDirectories: false)
        do {
            try escribir(llamada, en: provisional)
            if llamada.audioConservado { try exportarAudio(provisional.appending(path: Self.audio)) }
            let destino = carpetaLibre(para: llamada)
            try archivos.moveItem(at: provisional, to: destino)
            var guardada = llamada
            guardada.carpeta = destino
            return guardada
        } catch {
            try? archivos.removeItem(at: provisional)
            throw error
        }
    }

    /// Vuelve a escribir una llamada ya guardada, por ejemplo al indicar de quién es cada voz.
    public func actualizar(_ llamada: Llamada) throws {
        guard let carpeta = llamada.carpeta else { return }
        try escribir(llamada, en: carpeta)
    }

    private func escribir(_ llamada: Llamada, en carpeta: URL) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        codificador.dateEncodingStrategy = .iso8601
        let datos = try codificador.encode(llamada)
        try Data(markdown(llamada).utf8).write(to: carpeta.appending(path: Self.texto), options: .atomic)
        try datos.write(to: carpeta.appending(path: Self.datos), options: .atomic)
    }

    /// Llamadas guardadas, de la más reciente a la más antigua.
    public func cargar() -> [Llamada] {
        let decodificador = JSONDecoder()
        decodificador.dateDecodingStrategy = .iso8601
        let carpetas = (try? FileManager.default.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil,
                                                                     options: .skipsHiddenFiles)) ?? []
        return carpetas.compactMap { carpeta in
            guard let datos = try? Data(contentsOf: carpeta.appending(path: Self.datos)),
                  var llamada = try? decodificador.decode(Llamada.self, from: datos) else { return nil }
            llamada.carpeta = carpeta
            return llamada
        }
        .sorted { $0.fecha > $1.fecha }
    }

    public func enviarALaPapelera(_ llamada: Llamada) throws {
        guard let carpeta = llamada.carpeta else { return }
        try FileManager.default.trashItem(at: carpeta, resultingItemURL: nil)
    }

    private func carpetaLibre(para llamada: Llamada) -> URL {
        let nombre = llamada.nombre.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: "-").trimmingCharacters(in: .whitespaces).prefix(80)
        let base = "\(llamada.fecha.formatted(.iso8601.year().month().day().dateSeparator(.dash).timeZone(separator: .omitted).locale(.current)).prefix(10)) \(nombre)"
        var destino = raiz.appending(path: base, directoryHint: .isDirectory)
        var numero = 2
        while FileManager.default.fileExists(atPath: destino.path) {
            destino = raiz.appending(path: "\(base) \(numero)", directoryHint: .isDirectory)
            numero += 1
        }
        return destino
    }

    func markdown(_ llamada: Llamada) -> String {
        let idioma = Locale(identifier: "es_MX")
        let consentimiento = llamada.consentimiento
        var lineas = [
            "# \(llamada.nombre)", "",
            "- **Fecha:** \(llamada.fecha.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: idioma)))",
            "- **Duración:** \(formatoTiempo(llamada.duracion))",
            "- **Transcribió:** \(llamada.yo)",
            "- **Participantes:** \(consentimiento.participantes.map { $0.presencial ? "\($0.nombre) (junto a \(llamada.yo))" : $0.nombre }.formatted(.list(type: .and).locale(idioma)))",
            "- **Audio:** \(llamada.audioConservado ? "conservado, con el acuerdo de todos" : "borrado al terminar la transcripción")",
            "", llamada.frases.contains { $0.editada == true }
                ? "Transcripción automática, con correcciones de \(llamada.yo). Puede contener errores."
                : "Transcripción automática: puede contener errores.", "",
            "## Transcripción", "",
        ]
        if llamada.hayVocesSimultaneas {
            lineas += ["En lo marcado “a la vez” puede faltar lo que dijo alguna de las personas.", ""]
        }
        if llamada.frases.isEmpty { lineas += ["No se detectó voz.", ""] }
        let eventos = llamada.frases.map { ($0.inicio, "**[\(formatoTiempo($0.inicio))] \(llamada.nombre(de: $0)):** \($0.texto)") }
            + llamada.cortes.map { ($0.inicio, "*\($0.descripcion)*") }
        for evento in eventos.sorted(by: { $0.0 < $1.0 }) { lineas += [evento.1, ""] }
        lineas += ["## Consentimiento", "",
                   "Aviso leído en \(consentimiento.idioma.nombre). Respuestas: \(consentimiento.medio.descripcion.lowercased()).",
                   consentimiento.avisoServicioExterno == true
                       ? "El aviso mencionó que el texto podría procesarse con un servicio externo para hacer un resumen." : "", "",
                   "| Participante | Transcribir | Conservar audio | Hora |", "|---|---|---|---|"]
        for persona in consentimiento.participantes {
            let hora = persona.respondio?.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: idioma)) ?? "—"
            lineas.append("| \(persona.nombre) | \(texto(persona.transcribir)) | \(texto(persona.audio)) | \(hora) |")
        }
        return lineas.joined(separator: "\n") + "\n"
    }

    private func texto(_ respuesta: Respuesta) -> String {
        switch respuesta {
        case .pendiente: "Sin respuesta"
        case .si: "Sí"
        case .no: "No"
        }
    }
}
