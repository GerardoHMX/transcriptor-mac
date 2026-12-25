import AppKit
import Combine
import TranscriptorBase
import TranscriptorVoz
import UniformTypeIdentifiers

enum Seleccion: Hashable {
    /// Preparar una llamada nueva o controlar la que está en curso.
    case actual
    case llamada(UUID)
    case pendiente(UUID)
    case ajustes
}

@MainActor
final class Modelo: ObservableObject {
    enum EstadoVoz: Equatable {
        case falta, lista
        case descargando(Double)
        case error(String)
    }

    let grabadora: Grabadora
    let biblioteca: Biblioteca
    private let parakeet = Parakeet()
    private let separador = SeparadorLocal()
    private var suscripciones: Set<AnyCancellable> = []
    private var cola: [Sesion] = []
    private var trabajando = false

    @Published var seleccion = Seleccion.actual
    @Published private(set) var llamadas: [Llamada] = []
    /// Avance de las transcripciones en curso o en espera.
    @Published private(set) var progreso: [UUID: Double] = [:]
    @Published private(set) var errores: [UUID: String] = [:]
    @Published private(set) var voz = Parakeet.descargado ? EstadoVoz.lista : .falta
    @Published private(set) var transcurrido = 0.0
    @Published var mensaje: String?

    /// Nombre de quien usa la app. Se recuerda para las siguientes llamadas.
    @Published var yo = UserDefaults.standard.string(forKey: "yo") ?? "" {
        didSet { UserDefaults.standard.set(yo, forKey: "yo") }
    }

    // Datos de la llamada que se está preparando.
    @Published var nombre = ""
    @Published var fuente = FuenteAudio.todoElMac
    @Published var fuentes: [FuenteAudio] = []
    @Published var consentimiento = Consentimiento(participantes: [Participante()])

    init(almacen: AlmacenSesiones, biblioteca: Biblioteca = Biblioteca()) {
        grabadora = Grabadora(almacen: almacen)
        self.biblioteca = biblioteca
        llamadas = biblioteca.cargar()
        // Los niveles cambian diez veces por segundo; solo interesa lo que afecta a toda la ventana.
        grabadora.$estado.map { _ in }.merge(with: grabadora.$pendientes.map { _ in })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &suscripciones)
        Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
            .sink { [weak self] ahora in
                guard let self, let creada = self.grabadora.sesion?.creada else { return }
                self.transcurrido = ahora.timeIntervalSince(creada)
            }
            .store(in: &suscripciones)
    }

    var activa: Bool { grabadora.sesion != nil }

    /// Qué falta para poder empezar, o `nil` si todo está listo.
    var pendienteParaEmpezar: String? {
        if yo.trimmingCharacters(in: .whitespaces).isEmpty { return "Escribe tu nombre." }
        let personas = consentimiento.participantes
        if personas.isEmpty { return "Agrega a los participantes." }
        if personas.contains(where: { $0.nombre.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return "Escribe el nombre de cada participante."
        }
        if let persona = personas.first(where: { $0.transcribir == .no }) {
            return "\(persona.nombre) no aceptó la transcripción, así que no se puede grabar."
        }
        if let persona = personas.first(where: { $0.transcribir == .pendiente }) {
            return "Falta la respuesta de \(persona.nombre)."
        }
        return nil
    }

    func actualizarFuentes() {
        fuentes = FuenteAudio.disponibles()
        if !fuentes.contains(fuente) { fuente = .todoElMac }
    }

    func empezar() async {
        transcurrido = 0
        await grabadora.iniciar(nombre: nombre, yo: yo.trimmingCharacters(in: .whitespaces), fuente: fuente, consentimiento: consentimiento)
        guard activa else { return }
        nombre = ""
        consentimiento = Consentimiento(participantes: [Participante()])
    }

    func detener() {
        guard let sesion = grabadora.detener() else { return }
        seleccion = .pendiente(sesion.id)
        transcribir(sesion)
    }

    func transcribir(_ sesion: Sesion) {
        guard progreso[sesion.id] == nil else { return }
        errores[sesion.id] = nil
        progreso[sesion.id] = 0
        cola.append(sesion)
        guard !trabajando else { return }
        trabajando = true
        Task {
            while !cola.isEmpty { await procesar(cola.removeFirst()) }
            await parakeet.liberar()
            await separador.liberar()
            trabajando = false
        }
    }

    private func procesar(_ sesion: Sesion) async {
        defer { progreso[sesion.id] = nil }
        do {
            try await prepararVoz()
            let procesador = Procesador(almacen: grabadora.almacen, biblioteca: biblioteca,
                                        reconocedor: parakeet, separador: separador)
            let llamada = try await procesador.procesar(sesion) { avance in
                Task { @MainActor in
                    if self.progreso[sesion.id] != nil { self.progreso[sesion.id] = avance }
                }
            }
            llamadas = biblioteca.cargar()
            if seleccion == .pendiente(sesion.id) { seleccion = .llamada(llamada.id) }
        } catch {
            errores[sesion.id] = error.localizedDescription
        }
        grabadora.actualizarPendientes()
    }

    func buscarActualizaciones() {
        seleccion = .ajustes
        Task { await Actualizador.shared.buscar() }
    }

    func descargarVoz() {
        Task { try? await prepararVoz() }
    }

    private func prepararVoz() async throws {
        if case .descargando = voz {} else if voz != .lista { voz = .descargando(0) }
        do {
            try await parakeet.preparar { avance in
                Task { @MainActor in
                    if case .descargando = self.voz { self.voz = .descargando(avance) }
                }
            }
            voz = .lista
        } catch {
            voz = .error("No se pudo preparar el modelo de voz: \(error.localizedDescription)")
            throw error
        }
    }

    func borrarPendiente(_ id: UUID) {
        guard progreso[id] == nil else { return }
        grabadora.borrar(id)
        if seleccion == .pendiente(id) { seleccion = .actual }
    }

    func nombrar(voz: Int, de llamada: Llamada, como nombre: String?) {
        var nueva = llamada
        nueva.voces[voz] = nombre
        actualizar(nueva)
    }

    func actualizar(_ llamada: Llamada) {
        do { try biblioteca.actualizar(llamada) } catch { mensaje = error.localizedDescription }
        llamadas = biblioteca.cargar()
    }

    func guardarResumen(_ texto: String, de llamada: Llamada) -> Bool {
        do {
            try biblioteca.guardarResumen(texto, de: llamada)
            return true
        } catch {
            mensaje = error.localizedDescription
            return false
        }
    }

    /// Guarda una copia del audio donde elija el usuario.
    func descargarAudio(de llamada: Llamada) {
        guard let origen = llamada.archivoAudio, let carpeta = llamada.carpeta else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(carpeta.lastPathComponent).m4a"
        panel.allowedContentTypes = [.mpeg4Audio]
        panel.directoryURL = .downloadsDirectory
        guard panel.runModal() == .OK, let destino = panel.url else { return }
        // Elegir el propio archivo de la llamada no debe tocarlo.
        guard destino.standardizedFileURL != origen.standardizedFileURL else { return }
        // El panel ya pidió confirmar si había un archivo con ese nombre.
        do { try Data(contentsOf: origen, options: .mappedIfSafe).write(to: destino, options: .atomic) } catch {
            mensaje = error.localizedDescription
        }
    }

    func borrar(_ llamada: Llamada) {
        do { try biblioteca.enviarALaPapelera(llamada) } catch { mensaje = error.localizedDescription }
        llamadas = biblioteca.cargar()
        if !llamadas.contains(where: { $0.id == llamada.id }) { seleccion = .actual }
    }
}
