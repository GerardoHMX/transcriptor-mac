import CoreAudio
import Darwin
import Foundation

/// De dónde sale el audio de los demás participantes.
public enum FuenteAudio: Hashable, Sendable {
    case todoElMac
    /// Ruta de la app, por ejemplo `/Applications/zoom.us.app`.
    case app(ruta: String)

    public var nombre: String {
        switch self {
        case .todoElMac: "Todo el sonido del Mac"
        case .app(let ruta): URL(filePath: ruta).deletingPathExtension().lastPathComponent
        }
    }

    /// Apps que macOS tiene registradas con audio en este momento.
    public static func disponibles() -> [FuenteAudio] {
        let rutas = Set(procesosDeAudio().map(\.app)).subtracting([appPrincipal(de: Bundle.main.executablePath ?? "")])
        return rutas.compactMap { $0 }.map(FuenteAudio.app).sorted {
            $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending
        }
    }

    /// Procesos que se deben capturar: una app suele reproducir audio desde procesos auxiliares.
    func procesos() -> Set<AudioObjectID> {
        guard case .app(let ruta) = self else { return [] }
        return Set(Self.procesosDeAudio().filter { $0.app == ruta }.map(\.id))
    }

    private static func procesosDeAudio() -> [(id: AudioObjectID, app: String?)] {
        let ids = (try? AudioObjectID.sistema.lista(kAudioHardwarePropertyProcessObjectList, "Buscar apps con audio")) ?? []
        return ids.compactMap { id in
            guard let pid = try? id.valor(kAudioProcessPropertyPID, inicial: pid_t(-1), "Leer proceso"), pid > 0 else { return nil }
            var ruta = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(pid, &ruta, UInt32(ruta.count)) > 0 else { return nil }
            return (id, appPrincipal(de: String(cString: ruta)))
        }
    }

    /// App que contiene un ejecutable, incluidos los auxiliares anidados.
    static func appPrincipal(de ejecutable: String) -> String? {
        // Safari y FaceTime reproducen el audio desde servicios del sistema.
        if ejecutable.contains("/com.apple.WebKit.GPU.xpc/") { return "/Applications/Safari.app" }
        if ejecutable.hasSuffix("/avconferenced") { return "/System/Applications/FaceTime.app" }
        guard let fin = ejecutable.range(of: ".app/") else { return nil }
        let ruta = String(ejecutable[..<fin.lowerBound]) + ".app"
        // Agentes del sistema, como el Centro de control: no son apps de llamadas.
        return ruta.hasPrefix("/System/Library/") ? nil : ruta
    }
}
