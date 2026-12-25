import CoreAudio
import Foundation

/// Captura continua del micrófono y del audio de la llamada con un mismo reloj.
/// Si cambia el dispositivo, se cierra y se crea otra.
final class CapturaTramo: @unchecked Sendable {
    struct Lectura {
        var pico: [Pista: Float] = [:]
        /// `nil` hasta que llega audio: un micrófono Bluetooth puede tardar varios segundos.
        var primerBufer: Date?
        var ultimoBufer = Date()
        var ultimoSonido: [Pista: Date] = [:]
        var error: String?
    }

    let microfono: String
    let frecuencia: Double
    private let fuente: FuenteAudio
    private var procesos: Set<AudioObjectID>
    private let descripcion: CATapDescription
    private var tap = AudioObjectID.ninguno
    private var dispositivo = AudioObjectID.ninguno
    private var rutina: AudioDeviceIOProcID?
    private let cola = DispatchQueue(label: "transcriptor.audio", qos: .userInitiated)
    // `escritores` solo se usa en `cola`.
    private var escritores: [Pista: EscritorPista] = [:]
    private let candado = NSLock()
    private var lectura = Lectura()

    init(fuente: FuenteAudio, archivos: (Pista) -> URL) throws {
        self.fuente = fuente
        microfono = try AudioObjectID.microfonoActual()
        procesos = fuente.procesos()
        descripcion = fuente == .todoElMac
            ? CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            : CATapDescription(stereoMixdownOfProcesses: Array(procesos))
        descripcion.uuid = UUID()
        descripcion.name = "Transcriptor"
        descripcion.isPrivate = true
        descripcion.muteBehavior = .unmuted

        var tap = AudioObjectID.ninguno
        try comprobar(AudioHardwareCreateProcessTap(descripcion, &tap), "Capturar el audio de la llamada")
        var dispositivo = AudioObjectID.ninguno
        do {
            let ajustes: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Transcriptor",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: microfono,
                kAudioAggregateDeviceIsPrivateKey: true,
                // Con `true`, no se grabaría nada hasta que los demás emitieran sonido.
                kAudioAggregateDeviceTapAutoStartKey: false,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: microfono]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: descripcion.uuid.uuidString,
                                                   kAudioSubTapDriftCompensationKey: true]],
            ]
            try comprobar(AudioHardwareCreateAggregateDevice(ajustes as CFDictionary, &dispositivo), "Unir las dos pistas")
            frecuencia = try dispositivo.frecuencia()
        } catch {
            if dispositivo != .ninguno { AudioHardwareDestroyAggregateDevice(dispositivo) }
            AudioHardwareDestroyProcessTap(tap)
            throw error
        }
        self.tap = tap
        self.dispositivo = dispositivo

        do {
            for pista in Pista.allCases {
                escritores[pista] = try EscritorPista(url: archivos(pista), frecuencia: frecuencia)
                lectura.ultimoSonido[pista] = Date()
            }
            try comprobar(AudioDeviceCreateIOProcIDWithBlock(&rutina, dispositivo, cola) { [weak self] _, entrada, _, _, _ in
                self?.recibir(entrada)
            }, "Preparar la captura")
            try comprobar(AudioDeviceStart(dispositivo, rutina), "Iniciar la captura")
        } catch {
            detener()
            throw error
        }
    }

    deinit { detener() }

    func detener() {
        if let rutina {
            AudioDeviceStop(dispositivo, rutina)
            AudioDeviceDestroyIOProcID(dispositivo, rutina)
            self.rutina = nil
        }
        cola.sync {
            for escritor in escritores.values {
                do { try escritor.cerrar() } catch { anotar(error) }
            }
            escritores = [:]
        }
        if dispositivo != .ninguno { AudioHardwareDestroyAggregateDevice(dispositivo) }
        if tap != .ninguno { AudioHardwareDestroyProcessTap(tap) }
        dispositivo = .ninguno
        tap = .ninguno
    }

    /// Devuelve la lectura actual y reinicia los picos.
    func leer() -> Lectura {
        candado.withLock {
            defer { lectura.pico = [:] }
            return lectura
        }
    }

    /// Indica si el audio cambió y hay que abrir otro tramo. También sigue a los procesos nuevos de la app.
    func necesitaReinicio() -> Bool {
        guard (try? AudioObjectID.microfonoActual()) == microfono,
              (try? dispositivo.frecuencia()) == frecuencia,
              !Self.sinAudio(candado.withLock { lectura }, ahora: Date()) else { return true }
        if fuente == .todoElMac { return false }
        let actuales = fuente.procesos()
        guard actuales != procesos else { return false }
        descripcion.processes = Array(actuales)
        do {
            try tap.asignar(kAudioTapPropertyDescription, descripcion, "Actualizar la app capturada")
            procesos = actuales
            return false
        } catch { return true }
    }

    static func sinAudio(_ lectura: Lectura, ahora: Date) -> Bool {
        ahora.timeIntervalSince(lectura.ultimoBufer) > (lectura.primerBufer == nil ? 10 : 3)
    }

    private func recibir(_ entrada: UnsafePointer<AudioBufferList>) {
        // El micrófono va primero y el audio de la llamada al final.
        let buferes = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: entrada))
        guard buferes.count >= 2 else { return } // sin las dos pistas, `necesitaReinicio` lo detecta
        let muestras: [Pista: [Float]] = [
            .yo: Self.mono(buferes[0], soloPrimerCanal: true),
            .demas: Self.mono(buferes[buferes.count - 1], soloPrimerCanal: false),
        ]
        for (pista, datos) in muestras {
            do { try escritores[pista]?.escribir(datos) } catch { anotar(error) }
        }
        let ahora = Date()
        candado.withLock {
            if lectura.primerBufer == nil {
                lectura.primerBufer = ahora
                for pista in Pista.allCases { lectura.ultimoSonido[pista] = ahora }
            }
            lectura.ultimoBufer = ahora
            for (pista, datos) in muestras {
                let pico = datos.reduce(0) { max($0, abs($1)) }
                lectura.pico[pista] = max(lectura.pico[pista] ?? 0, pico)
                if pico > 0.0001 { lectura.ultimoSonido[pista] = ahora }
            }
        }
    }

    private func anotar(_ error: Error) {
        candado.withLock { lectura.error = lectura.error ?? error.localizedDescription }
    }

    static func mono(_ bufer: AudioBuffer, soloPrimerCanal: Bool) -> [Float] {
        let canales = Int(bufer.mNumberChannels)
        guard canales > 0, let datos = bufer.mData?.assumingMemoryBound(to: Float.self) else { return [] }
        let usados = soloPrimerCanal ? 1 : canales
        return (0..<Int(bufer.mDataByteSize) / MemoryLayout<Float>.size / canales).map { cuadro in
            (0..<usados).reduce(Float(0)) { $0 + datos[cuadro * canales + $1] } / Float(usados)
        }
    }
}
