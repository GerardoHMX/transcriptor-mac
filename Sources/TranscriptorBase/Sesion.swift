import Foundation

public enum Pista: String, CaseIterable, Sendable {
    case yo
    case demas
}

public enum MotivoCorte: String, Codable, Sendable {
    case detenida, pausa, cambioDeAudio, suspension, discoLleno, error
    /// El eco de la bocina tapó el micrófono. No es un hueco de la captura.
    case eco
}

/// Intervalo continuo de captura. Entre dos tramos hay un hueco sin audio.
public struct Tramo: Codable, Equatable, Sendable {
    public let indice: Int
    /// Segundos desde el inicio de la llamada.
    public var inicio: Double
    /// `nil` mientras se graba o si la app se cerró de forma inesperada.
    public var cierre: MotivoCorte?

    public init(indice: Int, inicio: Double, cierre: MotivoCorte?) {
        self.indice = indice
        self.inicio = inicio
        self.cierre = cierre
    }
}

public struct Sesion: Codable, Identifiable, Equatable, Sendable {
    public var version = 3
    public let id: UUID
    public var nombre: String
    /// Nombre de quien transcribe.
    public var yo: String
    public var consentimiento: Consentimiento
    public let creada: Date
    public var fuente: String
    public var terminada = false
    public var tramos: [Tramo] = []

    public init(id: UUID = UUID(), nombre: String, yo: String = Pista.yo.nombre, creada: Date = Date(), fuente: String,
                consentimiento: Consentimiento = Consentimiento()) {
        self.id = id
        self.nombre = nombre
        self.yo = yo
        self.creada = creada
        self.fuente = fuente
        self.consentimiento = consentimiento
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        id = try c.decode(UUID.self, forKey: .id)
        nombre = try c.decode(String.self, forKey: .nombre)
        yo = try c.decodeIfPresent(String.self, forKey: .yo) ?? Pista.yo.nombre
        creada = try c.decode(Date.self, forKey: .creada)
        fuente = try c.decode(String.self, forKey: .fuente)
        terminada = try c.decode(Bool.self, forKey: .terminada)
        tramos = try c.decode([Tramo].self, forKey: .tramos)
        // Las sesiones de la versión 1 no registraban el consentimiento.
        consentimiento = try c.decodeIfPresent(Consentimiento.self, forKey: .consentimiento) ?? Consentimiento()
    }
}

/// Guarda el audio temporal fuera de iCloud y de Time Machine hasta que se transcribe.
///
/// El audio es PCM de 16 bits, mono y a 16 kHz, sin encabezado: lo escrito se puede
/// recuperar aunque la app se cierre a la mitad.
public final class AlmacenSesiones: Sendable {
    public static let frecuencia = 16_000.0
    static let bytesPorMuestra = 2
    private static let archivoEstado = "estado.json"

    public let raiz: URL

    public static var raizPredeterminada: URL {
        URL.applicationSupportDirectory.appending(path: "Transcriptor/temporal", directoryHint: .isDirectory)
    }

    public init(raiz: URL = AlmacenSesiones.raizPredeterminada) throws {
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var sinRespaldo = URLResourceValues()
        sinRespaldo.isExcludedFromBackup = true
        var url = raiz
        try url.setResourceValues(sinRespaldo)
        self.raiz = raiz
    }

    public func carpeta(de id: UUID) -> URL {
        raiz.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    public func archivo(de id: UUID, tramo: Int, pista: Pista) -> URL {
        carpeta(de: id).appending(path: String(format: "tramo-%04d-%@.pcm", tramo, pista.rawValue))
    }

    public func guardar(_ sesion: Sesion) throws {
        try FileManager.default.createDirectory(at: carpeta(de: sesion.id), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try codificador.encode(sesion)
            .write(to: carpeta(de: sesion.id).appending(path: Self.archivoEstado), options: .atomic)
    }

    public func borrar(_ id: UUID) throws {
        try FileManager.default.removeItem(at: carpeta(de: id))
    }

    /// Sesiones cuyo audio sigue en disco, de la más reciente a la más antigua.
    public func pendientes(excepto activa: UUID? = nil) throws -> [Sesion] {
        try FileManager.default.contentsOfDirectory(at: raiz, includingPropertiesForKeys: nil)
            .compactMap { UUID(uuidString: $0.lastPathComponent) }
            .filter { $0 != activa }
            .map(leer)
            .sorted { $0.creada > $1.creada }
    }

    /// Si el estado está dañado, lo reconstruye a partir de los archivos de audio.
    private func leer(_ id: UUID) -> Sesion {
        let url = carpeta(de: id).appending(path: Self.archivoEstado)
        if let datos = try? Data(contentsOf: url), let sesion = try? JSONDecoder().decode(Sesion.self, from: datos) {
            return sesion
        }
        let atributos = try? FileManager.default.attributesOfItem(atPath: carpeta(de: id).path)
        var sesion = Sesion(id: id, nombre: "Llamada recuperada",
                            creada: atributos?[.creationDate] as? Date ?? .distantPast, fuente: "Desconocida")
        let nombres = (try? FileManager.default.contentsOfDirectory(atPath: carpeta(de: id).path)) ?? []
        let indices = Set(nombres.filter { $0.hasSuffix(".pcm") }.compactMap { Int($0.dropFirst(6).prefix(4)) })
        var inicio = 0.0
        for indice in indices.sorted() {
            sesion.tramos.append(Tramo(indice: indice, inicio: inicio, cierre: nil))
            inicio += duracion(de: id, tramo: indice)
        }
        return sesion
    }

    func muestras(de id: UUID, tramo: Int, pista: Pista) throws -> [Float] {
        let datos = try Data(contentsOf: archivo(de: id, tramo: tramo, pista: pista), options: .mappedIfSafe)
        return datos.withUnsafeBytes { bytes in
            (0..<bytes.count / Self.bytesPorMuestra).map {
                Float(bytes.loadUnaligned(fromByteOffset: $0 * Self.bytesPorMuestra, as: Int16.self)) / 32_768
            }
        }
    }

    public func duracion(de id: UUID, tramo: Int) -> Double {
        let muestras = Pista.allCases.map { pista in
            let ruta = archivo(de: id, tramo: tramo, pista: pista).path
            let bytes = (try? FileManager.default.attributesOfItem(atPath: ruta))?[.size] as? Int ?? 0
            return bytes / Self.bytesPorMuestra
        }
        return Double(muestras.max() ?? 0) / Self.frecuencia
    }

    public func duracion(de sesion: Sesion) -> Double {
        sesion.tramos.reduce(0) { $0 + duracion(de: sesion.id, tramo: $1.indice) }
    }

    public func espacioLibre() throws -> Int64 {
        let url = URL(filePath: raiz.path) // evita el valor guardado en caché por URL
        return try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
    }
}
