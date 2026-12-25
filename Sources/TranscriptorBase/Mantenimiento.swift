import Foundation

public enum Version {
    /// Compara versiones numéricas: 1.10.0 es más nueva que 1.9.2.
    public static func esMasNueva(_ a: String, que b: String) -> Bool {
        func partes(_ version: String) -> [Int] { version.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let x = partes(a), y = partes(b)
        for i in 0..<max(x.count, y.count) {
            let izquierda = i < x.count ? x[i] : 0, derecha = i < y.count ? y[i] : 0
            if izquierda != derecha { return izquierda > derecha }
        }
        return false
    }
}

/// Lo que la app deja en el Mac fuera de su propia carpeta. No incluye las transcripciones.
public enum Rastros {
    public static func rutas(inicio: URL, identificador: String) -> [URL] {
        let biblioteca = inicio.appending(path: "Library")
        return [
            "Application Support/Transcriptor",
            // Solo los modelos que usa esta app: otras pueden compartir la carpeta.
            "Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3",
            "Application Support/FluidAudio/Models/speaker-diarization",
            "Preferences/\(identificador).plist",
            "Saved Application State/\(identificador).savedState",
            "Caches/\(identificador)",
            "HTTPStorages/\(identificador)",
        ].map { biblioteca.appending(path: $0) }
    }
}
