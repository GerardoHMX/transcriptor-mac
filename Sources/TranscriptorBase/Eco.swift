import Accelerate

/// Encuentra los momentos en que el micrófono repite el sonido de los demás que sale por la bocina.
///
/// La bocina suele cancelar su propio eco, pero tarda uno o dos segundos en adaptarse. Ese eco llega deformado
/// y se transcribe con otras palabras, por lo que se detecta comparando el sonido y no el texto.
enum Eco {
    private static let reduccion = 4 // De 16 a 4 kHz: basta para comparar y es más rápido.
    private static let ventana = 2_000 // Medio segundo.
    private static let paso = 1_000
    private static let antes = 200 // Se buscan retrasos de -50 a 350 ms.
    private static let despues = 1_400
    private static let nivelMinimo: Float = 0.0056 // -45 dB
    /// En las pruebas, dos voces a la vez no pasaron de 0.25 y el eco llegó a entre 0.57 y 0.93.
    private static let parecidoSeguro: Float = 0.45
    private static let parecidoVecino: Float = 0.15
    private static let toleranciaRetraso = 40 // 10 ms

    private struct Coincidencia {
        var parecido: Float
        var retraso: Int
    }

    /// Ecos de tres segundos o más, en segundos. En ellos pudo perderse algo dicho al mismo tiempo.
    static func prolongados(_ rangos: [Range<Int>]) -> [Range<Double>] {
        var unidos: [Range<Int>] = []
        for rango in rangos.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let ultimo = unidos.last, rango.lowerBound - ultimo.upperBound <= 12_000 {
                unidos[unidos.count - 1] = ultimo.lowerBound..<max(ultimo.upperBound, rango.upperBound)
            } else {
                unidos.append(rango)
            }
        }
        return unidos.filter { $0.count >= 48_000 }.map {
            Double($0.lowerBound) / AlmacenSesiones.frecuencia..<Double($0.upperBound) / AlmacenSesiones.frecuencia
        }
    }

    /// Partes de `yo` que son eco, en muestras.
    static func rangos(yo: [Float], demas: [Float]) -> [Range<Int>] {
        let y = reducir(yo), d = reducir(demas)
        let inicios = Array(stride(from: antes, to: min(d.count, y.count) - ventana - despues, by: paso))
        let encontradas = inicios.map { comparar(y, d, en: $0) }
        var esEco = encontradas.map { ($0?.parecido ?? 0) >= parecidoSeguro }
        // Desde cada eco seguro se avanza a los lados mientras el retraso sea el mismo.
        func extender(_ indices: some Sequence<Int>, desde vecino: Int) {
            for i in indices where !esEco[i] && encontradas.indices.contains(i + vecino) && esEco[i + vecino] {
                guard let actual = encontradas[i], let previa = encontradas[i + vecino] else { continue }
                esEco[i] = actual.parecido >= parecidoVecino && abs(actual.retraso - previa.retraso) <= toleranciaRetraso
            }
        }
        extender(encontradas.indices, desde: -1)
        extender(encontradas.indices.reversed(), desde: 1)
        return encontradas.indices.compactMap { i in
            guard esEco[i], let retraso = encontradas[i]?.retraso else { return nil }
            let inicio = (inicios[i] + retraso) * reduccion
            return max(0, inicio)..<min(yo.count, inicio + ventana * reduccion)
        }
    }

    private static func comparar(_ y: [Float], _ d: [Float], en inicio: Int) -> Coincidencia? {
        y.withUnsafeBufferPointer { y in
            d.withUnsafeBufferPointer { d in
                let referencia = d.baseAddress! + inicio
                guard vDSP.rootMeanSquare(UnsafeBufferPointer(start: referencia, count: ventana)) > nivelMinimo,
                      vDSP.rootMeanSquare(UnsafeBufferPointer(start: y.baseAddress! + inicio, count: ventana)) > nivelMinimo
                else { return nil }
                let retrasos = antes + despues + 1
                let segmento = y.baseAddress! + inicio - antes
                var productos = [Float](repeating: 0, count: retrasos)
                vDSP_conv(segmento, 1, referencia, 1, &productos, 1, vDSP_Length(retrasos), vDSP_Length(ventana))
                let energiaReferencia = Double(vDSP.sumOfSquares(UnsafeBufferPointer(start: referencia, count: ventana)))
                var energia = Double(vDSP.sumOfSquares(UnsafeBufferPointer(start: segmento, count: ventana)))
                var mejor = Coincidencia(parecido: 0, retraso: 0)
                for k in 0..<retrasos {
                    let parecido = Float(abs(Double(productos[k])) / (max(energia, 1e-6) * energiaReferencia).squareRoot())
                    if parecido > mejor.parecido { mejor = Coincidencia(parecido: parecido, retraso: k - antes) }
                    if k + 1 < retrasos {
                        energia += Double(segmento[k + ventana] * segmento[k + ventana]) - Double(segmento[k] * segmento[k])
                    }
                }
                return mejor
            }
        }
    }

    private static func reducir(_ muestras: [Float]) -> [Float] {
        guard muestras.count >= reduccion else { return [] }
        return vDSP.downsample(muestras, decimationFactor: reduccion,
                               filter: [Float](repeating: 1 / Float(reduccion), count: reduccion))
    }
}
