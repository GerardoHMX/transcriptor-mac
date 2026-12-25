import Foundation

public struct Palabra: Equatable, Sendable {
    public var texto: String
    public var inicio: Double
    public var fin: Double
    /// Cuál de las voces que comparten el micrófono la dijo.
    public var voz: Int?
    /// Se dijo mientras hablaban dos o más de esas voces.
    public var simultanea = false

    public init(texto: String, inicio: Double, fin: Double) {
        self.texto = texto
        self.inicio = inicio
        self.fin = fin
    }

    func mismaVoz(que otra: Palabra) -> Bool { voz == otra.voz && simultanea == otra.simultanea }
}

public struct Frase: Codable, Equatable, Sendable {
    public var inicio: Double
    public var fin: Double
    public var quien: Pista
    public var voz: Int?
    /// `true` si por el micrófono hablaban varias personas a la vez.
    public var simultanea: Bool?
    /// Quién la dijo según el usuario, si corrigió lo que detectó la app.
    public var persona: String?
    /// `true` si el usuario cambió el texto.
    public var editada: Bool?
    public var texto: String

    public var palabras: [String] { texto.split(separator: " ").map(String.init) }
}

extension Pista: Codable {
    public var nombre: String {
        switch self {
        case .yo: "Yo"
        case .demas: "Los demás"
        }
    }
}

/// Convierte palabras en texto a 16 kHz. Se ejecuta en el Mac.
public protocol Reconocedor: Sendable {
    func palabras(en muestras: [Float]) async throws -> [Palabra]
}

public enum Transcripcion {
    /// Une las dos pistas en orden y descarta el eco de los demás que captó el micrófono.
    public static func unir(yo: [Palabra], demas: [Palabra]) -> [Frase] {
        let mias = oraciones(yo).filter { !esEco($0, de: demas) }.map { frase($0, .yo) }
        let otras = oraciones(demas).map { frase($0, .demas) }
        var unidas: [Frase] = []
        for nueva in (mias + otras).sorted(by: { $0.inicio < $1.inicio }) {
            if let anterior = unidas.last, anterior.quien == nueva.quien, anterior.voz == nueva.voz, anterior.simultanea == nueva.simultanea,
               nueva.inicio - anterior.fin < 1.5, nueva.fin - anterior.inicio < 45 {
                unidas[unidas.count - 1].fin = nueva.fin
                unidas[unidas.count - 1].texto += " " + nueva.texto
            } else {
                unidas.append(nueva)
            }
        }
        return unidas
    }

    /// Corta al terminar una oración, al cambiar de voz o cuando hay más de un segundo de silencio.
    static func oraciones(_ palabras: [Palabra]) -> [[Palabra]] {
        var resultado: [[Palabra]] = []
        for palabra in palabras {
            if let ultima = resultado.last?.last, palabra.mismaVoz(que: ultima), palabra.inicio - ultima.fin <= 1,
               !(ultima.texto.last.map { ".?!".contains($0) } ?? false) {
                resultado[resultado.count - 1].append(palabra)
            } else {
                resultado.append([palabra])
            }
        }
        return resultado
    }

    /// Un eco repite las mismas palabras casi al mismo tiempo. Con una sola palabra no se descarta,
    /// porque dos personas pueden decir "sí" a la vez.
    static func esEco(_ oracion: [Palabra], de demas: [Palabra]) -> Bool {
        guard oracion.count > 1 else { return false }
        let repetidas = oracion.count { mia in
            demas.contains { abs($0.inicio - mia.inicio) < 0.6 && normalizar($0.texto) == normalizar(mia.texto) }
        }
        return Double(repetidas) / Double(oracion.count) >= 0.7
    }

    private static func normalizar(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    private static func frase(_ palabras: [Palabra], _ quien: Pista) -> Frase {
        Frase(inicio: palabras[0].inicio, fin: palabras[palabras.count - 1].fin, quien: quien, voz: palabras[0].voz,
              simultanea: palabras[0].simultanea ? true : nil,
              texto: palabras.map(\.texto).joined(separator: " "))
    }
}

/// Transcribe una llamada, guarda el resultado y solo entonces borra el audio temporal.
public struct Procesador: Sendable {
    let almacen: AlmacenSesiones
    let biblioteca: Biblioteca
    let reconocedor: any Reconocedor
    let separador: any SeparadorVoces

    public init(almacen: AlmacenSesiones, biblioteca: Biblioteca, reconocedor: any Reconocedor, separador: any SeparadorVoces) {
        self.almacen = almacen
        self.biblioteca = biblioteca
        self.reconocedor = reconocedor
        self.separador = separador
    }

    public func procesar(_ sesion: Sesion, progreso: @Sendable (Double) -> Void = { _ in }) async throws -> Llamada {
        guard sesion.consentimiento.permiteTranscribir else { throw ErrorTranscripcion.sinConsentimiento }
        var palabras: [Pista: [Palabra]] = [:]
        let total = Double(max(1, sesion.tramos.count * Pista.allCases.count))
        var hechas = 0.0
        var ecos: [Corte] = []
        // Todos los tramos del micrófono juntos, para reconocer las mismas voces en toda la llamada.
        let presenciales = sesion.consentimiento.presenciales.count
        var microfono: [Float] = []
        var posiciones: [(muestra: Double, inicio: Double)] = []
        for tramo in sesion.tramos {
            for pista in Pista.allCases {
                try Task.checkCancellation()
                var muestras = try almacen.muestras(de: sesion.id, tramo: tramo.indice, pista: pista)
                if pista == .yo {
                    let rangos = Eco.rangos(yo: muestras, demas: try almacen.muestras(de: sesion.id, tramo: tramo.indice, pista: .demas))
                    for rango in rangos { for i in rango { muestras[i] = 0 } }
                    ecos += Eco.prolongados(rangos).map {
                        Corte(inicio: tramo.inicio + $0.lowerBound, fin: tramo.inicio + $0.upperBound, motivo: .eco)
                    }
                    if presenciales > 0 {
                        posiciones.append((Double(microfono.count) / AlmacenSesiones.frecuencia, tramo.inicio))
                        microfono += muestras
                    }
                }
                // Un tramo en silencio absoluto o de menos de medio segundo no tiene voz.
                if Double(muestras.count) > AlmacenSesiones.frecuencia / 2, muestras.contains(where: { $0 != 0 }) {
                    palabras[pista, default: []] += try await reconocedor.palabras(en: muestras).map {
                        Palabra(texto: $0.texto, inicio: $0.inicio + tramo.inicio, fin: $0.fin + tramo.inicio)
                    }
                }
                hechas += 1
                progreso(hechas / total)
            }
        }
        if presenciales > 0, let mias = palabras[.yo], !mias.isEmpty {
            let turnos = try await separador.turnos(en: microfono, personas: presenciales + 1).map { turno in
                let desfase = posiciones.last { $0.muestra <= turno.inicio }.map { $0.inicio - $0.muestra } ?? 0
                return Turno(voz: turno.voz, inicio: turno.inicio + desfase, fin: turno.fin + desfase)
            }
            palabras[.yo] = Voces.asignar(turnos, a: mias, maximo: presenciales + 1)
        }
        let cortes = zip(sesion.tramos, sesion.tramos.dropFirst()).compactMap { anterior, siguiente -> Corte? in
            let fin = anterior.inicio + almacen.duracion(de: sesion.id, tramo: anterior.indice)
            guard siguiente.inicio - fin > 1 else { return nil }
            return Corte(inicio: fin, fin: siguiente.inicio, motivo: anterior.cierre ?? .error)
        }
        let ultimo = sesion.tramos.last
        let llamada = Llamada(
            id: sesion.id, nombre: sesion.nombre, yo: sesion.yo, fecha: sesion.creada,
            duracion: ultimo.map { $0.inicio + almacen.duracion(de: sesion.id, tramo: $0.indice) } ?? 0,
            fuente: sesion.fuente, consentimiento: sesion.consentimiento,
            frases: Transcripcion.unir(yo: palabras[.yo] ?? [], demas: palabras[.demas] ?? []),
            cortes: (cortes + ecos).sorted { $0.inicio < $1.inicio }, audioConservado: sesion.consentimiento.permiteConservarAudio && !sesion.tramos.isEmpty)
        let guardada = try biblioteca.guardar(llamada) { url in
            try ExportadorAudio.exportar(sesion, de: almacen, a: url)
        }
        try almacen.borrar(sesion.id)
        return guardada
    }
}

public enum ErrorTranscripcion: LocalizedError {
    case sinConsentimiento

    public var errorDescription: String? { "No consta que todos aceptaran la transcripción." }
}
