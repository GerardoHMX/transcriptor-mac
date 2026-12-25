/// Intervalo en el que habla una de las personas que comparten el micrófono.
public struct Turno: Equatable, Sendable {
    public var voz: Int
    public var inicio: Double
    public var fin: Double

    public init(voz: Int, inicio: Double, fin: Double) {
        self.voz = voz
        self.inicio = inicio
        self.fin = fin
    }
}

/// Distingue por el timbre a quienes hablan en una misma pista. Se ejecuta en el Mac.
public protocol SeparadorVoces: Sendable {
    func turnos(en muestras: [Float], personas: Int) async throws -> [Turno]
}

enum Voces {
    /// Asigna una voz a cada palabra, numeradas según el orden en que hablan. Si dos personas hablan a la vez,
    /// no se puede saber de quién es la palabra y se marca como simultánea.
    static func asignar(_ turnos: [Turno], a palabras: [Palabra], maximo: Int) -> [Palabra] {
        // Si el modelo encuentra voces de más, se conservan las que más hablan.
        let duraciones = Dictionary(grouping: turnos, by: \.voz).mapValues { $0.reduce(0) { $0 + $1.fin - $1.inicio } }
        let elegidas = Set(duraciones.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(maximo).map(\.key))
        let utiles = turnos.filter { elegidas.contains($0.voz) }
        guard !utiles.isEmpty else { return palabras }

        var numeros: [Int: Int] = [:]
        var anterior: Int?
        let asignadas = palabras.map { palabra in
            // Cuánto se traslapa con cada voz; si no toca ninguna, cuenta la cercanía.
            var cercania: [Int: Double] = [:]
            for turno in utiles {
                let traslape = min(turno.fin, palabra.fin) - max(turno.inicio, palabra.inicio)
                cercania[turno.voz] = max(cercania[turno.voz] ?? -.infinity, traslape)
            }
            let mejor = cercania.values.max() ?? 0
            let candidatas = cercania.filter { $0.value >= mejor - 0.01 }.keys.sorted()
            var asignada = palabra
            let minimo = max(0.05, (palabra.fin - palabra.inicio) / 2)
            if cercania.values.count(where: { $0 >= minimo }) > 1 {
                asignada.simultanea = true
                return asignada
            }
            let voz = candidatas.first { $0 == anterior } ?? candidatas[0]
            anterior = voz
            if numeros[voz] == nil { numeros[voz] = numeros.count }
            asignada.voz = numeros[voz]
            return asignada
        }
        return suavizar(asignadas)
    }

    /// Une al resto los cambios de una o dos palabras entre voces simultáneas y una sola voz.
    private static func suavizar(_ palabras: [Palabra]) -> [Palabra] {
        var resultado = palabras
        var inicio = 0
        while inicio < resultado.count {
            let fin = resultado[inicio...].firstIndex { !$0.mismaVoz(que: resultado[inicio]) } ?? resultado.count
            if inicio > 0, fin < resultado.count, fin - inicio <= 2 {
                let antes = resultado[inicio - 1], despues = resultado[fin]
                if antes.mismaVoz(que: despues), antes.simultanea || resultado[inicio].simultanea,
                   despues.inicio - antes.fin < 2.5 {
                    for i in inicio..<fin {
                        resultado[i].voz = antes.voz
                        resultado[i].simultanea = antes.simultanea
                    }
                }
            }
            inicio = fin
        }
        return resultado
    }
}
