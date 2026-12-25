import CoreAudio
import Foundation

public struct ErrorCaptura: LocalizedError, Equatable {
    public let paso: String
    public var codigo: OSStatus?

    public var errorDescription: String? {
        codigo.map { "\(paso) falló (código \($0))." } ?? "\(paso) falló."
    }
}

func comprobar(_ estado: OSStatus, _ paso: String) throws {
    if estado != noErr { throw ErrorCaptura(paso: paso, codigo: estado) }
}

/// Acceso a propiedades de objetos de Core Audio.
extension AudioObjectID {
    static let sistema = AudioObjectID(kAudioObjectSystemObject)
    static let ninguno = AudioObjectID(kAudioObjectUnknown)

    private func direccion(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    func valor<T>(_ selector: AudioObjectPropertySelector, inicial: T, _ paso: String) throws -> T {
        var dir = direccion(selector)
        var valor = inicial
        var tamano = UInt32(MemoryLayout<T>.size)
        try withUnsafeMutablePointer(to: &valor) {
            try comprobar(AudioObjectGetPropertyData(self, &dir, 0, nil, &tamano, $0), paso)
        }
        return valor
    }

    func lista(_ selector: AudioObjectPropertySelector, _ paso: String) throws -> [AudioObjectID] {
        var dir = direccion(selector)
        var tamano: UInt32 = 0
        try comprobar(AudioObjectGetPropertyDataSize(self, &dir, 0, nil, &tamano), paso)
        var ids = [AudioObjectID](repeating: .ninguno, count: Int(tamano) / MemoryLayout<AudioObjectID>.size)
        try comprobar(AudioObjectGetPropertyData(self, &dir, 0, nil, &tamano, &ids), paso)
        return Array(ids.prefix(Int(tamano) / MemoryLayout<AudioObjectID>.size))
    }

    func asignar<T>(_ selector: AudioObjectPropertySelector, _ nuevo: T, _ paso: String) throws {
        var dir = direccion(selector)
        var valor = nuevo
        try withUnsafePointer(to: &valor) {
            try comprobar(AudioObjectSetPropertyData(self, &dir, 0, nil, UInt32(MemoryLayout<T>.size), $0), paso)
        }
    }

    func frecuencia() throws -> Double {
        try valor(kAudioDevicePropertyNominalSampleRate, inicial: 0.0, "Leer la frecuencia de audio")
    }

    /// Identificador del micrófono elegido en macOS.
    static func microfonoActual() throws -> String {
        let id = try sistema.valor(kAudioHardwarePropertyDefaultInputDevice, inicial: AudioObjectID.ninguno, "Buscar el micrófono")
        guard id != .ninguno else { throw ErrorCaptura(paso: "Buscar el micrófono") }
        return try id.valor(kAudioDevicePropertyDeviceUID, inicial: "" as CFString, "Leer el micrófono") as String
    }
}
