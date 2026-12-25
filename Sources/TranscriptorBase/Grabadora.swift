import AppKit
import AVFoundation

/// Controla una llamada. Nunca empieza a grabar por su cuenta.
@MainActor
public final class Grabadora: ObservableObject {
    public enum Estado: Equatable, Sendable {
        case detenida, preparando, grabando, conectando, pausada, suspendida
    }

    public enum Aviso: Hashable, Sendable {
        case microfonoEnSilencio, llamadaEnSilencio, pocoEspacio
    }

    static let espacioParaEmpezar: Int64 = 1_000_000_000
    static let espacioMinimo: Int64 = 300_000_000

    @Published public private(set) var estado = Estado.detenida
    @Published public private(set) var sesion: Sesion?
    @Published public private(set) var picos: [Pista: Float] = [:]
    @Published public private(set) var avisos: Set<Aviso> = []
    /// Respuestas incompletas de una llamada en pausa. Mientras existan, no se puede reanudar.
    @Published public private(set) var porConfirmar: Consentimiento?
    @Published public private(set) var pendientes: [Sesion] = []
    /// Último problema que el usuario debe conocer.
    @Published public var mensaje: String?

    public let almacen: AlmacenSesiones
    private var fuente = FuenteAudio.todoElMac
    private var captura: CapturaTramo?
    private var vigilancia: Task<Void, Never>?
    private var actividad: NSObjectProtocol?
    /// Cambia con cada orden, para descartar una captura que terminó de abrir demasiado tarde.
    private var orden = 0
    private var abriendo = false
    /// Core Audio puede tardar con dispositivos Bluetooth; no debe bloquear la interfaz.
    private let cola = DispatchQueue(label: "transcriptor.control", qos: .userInitiated)

    public init(almacen: AlmacenSesiones) {
        self.almacen = almacen
        actualizarPendientes()
        let centro = NSWorkspace.shared.notificationCenter
        centro.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.suspender() }
        }
        centro.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.despertar() }
        }
    }

    // MARK: Acciones del usuario

    public func iniciar(nombre: String, yo: String, fuente: FuenteAudio, consentimiento: Consentimiento) async {
        guard estado == .detenida, consentimiento.permiteTranscribir else { return }
        mensaje = nil
        estado = .preparando
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            estado = .detenida
            mensaje = "Falta el permiso de Micrófono. Actívalo en Ajustes del Sistema."
            return
        }
        do {
            guard try almacen.espacioLibre() >= Self.espacioParaEmpezar else {
                estado = .detenida
                mensaje = "Se necesita al menos 1 GB libre para empezar."
                return
            }
            let limpio = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
            let nueva = Sesion(nombre: limpio.isEmpty ? "Llamada sin nombre" : limpio, yo: yo, fuente: fuente.nombre,
                               consentimiento: consentimiento)
            try almacen.guardar(nueva)
            sesion = nueva
            self.fuente = fuente
        } catch {
            estado = .detenida
            mensaje = error.localizedDescription
            return
        }
        actividad = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                          reason: "Grabación de una llamada")
        await abrirTramo()
        if captura == nil { // el primer intento falló: no hay nada que conservar
            let motivo = mensaje
            if let id = sesion?.id { try? almacen.borrar(id) }
            terminar()
            mensaje = motivo
        } else {
            vigilar()
        }
    }

    public func pausar() {
        guard [.grabando, .conectando].contains(estado) else { return }
        cerrarTramo(.pausa)
        estado = .pausada
    }

    public var puedeReanudar: Bool { estado == .pausada && porConfirmar == nil }

    public func reanudar() async {
        guard puedeReanudar else { return }
        estado = .conectando
        await abrirTramo()
    }

    /// Actualiza las respuestas, por ejemplo cuando se une alguien. Solo se permite en pausa.
    public func actualizar(_ consentimiento: Consentimiento) {
        guard estado == .pausada, let actual = sesion?.consentimiento else { return }
        let resultado = actual.aplicando(consentimiento)
        sesion?.consentimiento = resultado.registro
        porConfirmar = resultado.porConfirmar
        guardar()
    }

    /// Termina la llamada y devuelve la sesión lista para transcribir.
    @discardableResult
    public func detener() -> Sesion? {
        guard let id = sesion?.id, estado != .preparando else { return nil }
        finalizar(.detenida)
        return pendientes.first { $0.id == id }
    }

    /// Termina la llamada y borra todo lo grabado.
    public func descartar() {
        guard let id = sesion?.id, estado != .preparando else { return }
        finalizar(.detenida)
        borrar(id)
    }

    public func borrar(_ id: UUID) {
        guard id != sesion?.id else { return }
        do { try almacen.borrar(id) } catch { mensaje = error.localizedDescription }
        actualizarPendientes()
    }

    // MARK: Tramos

    private func abrirTramo() async {
        // Si ya se está abriendo uno, la vigilancia lo reintenta en caso necesario.
        guard let sesion, !abriendo else { return }
        abriendo = true
        defer { abriendo = false }
        orden += 1
        let mia = orden
        let indice = (sesion.tramos.last?.indice ?? 0) + 1
        let (almacen, fuente, id) = (almacen, fuente, sesion.id)
        let resultado: Result<CapturaTramo, Error> = await withCheckedContinuation { continuacion in
            cola.async {
                continuacion.resume(returning: Result {
                    try CapturaTramo(fuente: fuente) { almacen.archivo(de: id, tramo: indice, pista: $0) }
                })
            }
        }
        guard mia == orden else { // el usuario pausó o detuvo mientras se abría
            if case .success(let tardia) = resultado {
                cola.async {
                    tardia.detener()
                    for pista in Pista.allCases {
                        try? FileManager.default.removeItem(at: almacen.archivo(de: id, tramo: indice, pista: pista))
                    }
                }
            }
            return
        }
        switch resultado {
        case .success(let nueva):
            captura = nueva
            estado = .conectando // pasa a `grabando` cuando llega el primer audio
            mensaje = nil
        case .failure(let error):
            mensaje = error.localizedDescription
        }
    }

    /// Añade el tramo a la sesión con la hora real de su primer audio.
    private func registrar(_ lectura: CapturaTramo.Lectura) {
        guard let sesion, let primero = lectura.primerBufer else { return }
        if let ultimo = sesion.tramos.last, ultimo.cierre == nil { return } // ya registrado
        self.sesion?.tramos.append(Tramo(indice: (sesion.tramos.last?.indice ?? 0) + 1,
                                         inicio: primero.timeIntervalSince(sesion.creada), cierre: nil))
        guardar()
    }

    private func cerrarTramo(_ motivo: MotivoCorte) {
        orden += 1
        if let captura {
            cola.sync { captura.detener() }
            self.captura = nil
            registrar(captura.leer())
            if let ultimo = sesion?.tramos.indices.last, sesion?.tramos[ultimo].cierre == nil {
                sesion?.tramos[ultimo].cierre = motivo
            }
            guardar()
        }
        picos = [:]
        avisos = []
    }

    private func finalizar(_ motivo: MotivoCorte) {
        cerrarTramo(motivo)
        sesion?.terminada = true
        guardar()
        terminar()
    }

    private func terminar() {
        vigilancia?.cancel()
        vigilancia = nil
        if let actividad { ProcessInfo.processInfo.endActivity(actividad) }
        actividad = nil
        sesion = nil
        porConfirmar = nil
        estado = .detenida
        actualizarPendientes()
    }

    private func guardar() {
        guard let sesion else { return }
        do { try almacen.guardar(sesion) } catch { mensaje = error.localizedDescription }
    }

    public func actualizarPendientes() {
        do { pendientes = try almacen.pendientes(excepto: sesion?.id) } catch { mensaje = error.localizedDescription }
    }

    // MARK: Vigilancia

    private func vigilar() {
        vigilancia = Task { [weak self] in
            var vuelta = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                self.leerNiveles()
                vuelta += 1
                if vuelta % 10 == 0 { await self.revisar() }
            }
        }
    }

    private func leerNiveles() {
        guard [.conectando, .grabando].contains(estado), let captura else { return }
        let lectura = captura.leer()
        if estado == .conectando, lectura.primerBufer != nil {
            registrar(lectura)
            estado = .grabando
        }
        picos = lectura.pico
        if let error = lectura.error {
            finalizar(.error)
            mensaje = "La grabación se detuvo: \(error) Lo grabado se conservó."
            return
        }
        guard estado == .grabando else { return }
        avisos = Self.avisos(lectura: lectura, ahora: Date()).union(avisos.intersection([.pocoEspacio]))
    }

    nonisolated static func avisos(lectura: CapturaTramo.Lectura, ahora: Date) -> Set<Aviso> {
        var avisos: Set<Aviso> = []
        func silencio(_ pista: Pista) -> Double { ahora.timeIntervalSince(lectura.ultimoSonido[pista] ?? ahora) }
        if silencio(.yo) > 10 { avisos.insert(.microfonoEnSilencio) }
        if silencio(.demas) > 30 { avisos.insert(.llamadaEnSilencio) }
        return avisos
    }

    private func revisar() async {
        if estado == .conectando, captura == nil {
            await abrirTramo()
            return
        }
        guard [.conectando, .grabando].contains(estado), let captura else { return }
        if let libre = try? almacen.espacioLibre() {
            if libre < Self.espacioMinimo {
                finalizar(.discoLleno)
                mensaje = "La grabación se detuvo por falta de espacio. Lo grabado se conservó."
                return
            }
            if libre < Self.espacioParaEmpezar { avisos.insert(.pocoEspacio) } else { avisos.remove(.pocoEspacio) }
        }
        let mia = orden
        let reiniciar = await withCheckedContinuation { continuacion in
            cola.async { continuacion.resume(returning: captura.necesitaReinicio()) }
        }
        guard reiniciar, mia == orden else { return }
        cerrarTramo(.cambioDeAudio)
        estado = .conectando
        await abrirTramo()
    }

    private func suspender() {
        guard [.grabando, .conectando].contains(estado) else { return }
        cerrarTramo(.suspension)
        estado = .suspendida
    }

    private func despertar() {
        guard estado == .suspendida else { return }
        estado = .conectando // la vigilancia abre el siguiente tramo
    }
}
