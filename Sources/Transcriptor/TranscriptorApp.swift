import Combine
import SwiftUI
import TranscriptorBase

/// Guía en la página web. Solo se abre cuando el usuario lo pide.
let guiaDeUso = URL(string: "https://gerardohmx.github.io/transcriptor-mac/#como-usar")!

struct VistaPrincipal: View {
    @ObservedObject var modelo: Modelo
    @ObservedObject private var ajustes = Preferencias.shared
    @Environment(\.openWindow) private var abrirVentana

    var body: some View {
        HStack(spacing: 0) {
            Lateral(modelo: modelo).frame(width: 240)
            contenido.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.fondo.opacity(ajustes.translucida ? 0.75 : 1))
        }
        .background { if ajustes.translucida { Desenfoque().ignoresSafeArea() } }
        .foregroundStyle(Color.tinta)
        .font(.system(size: 15))
        .frame(minWidth: 860, minHeight: 640)
        .onAppear {
            Ventana.abrir = { abrirVentana(id: "principal") }
            // La ventana existe hasta la siguiente vuelta.
            DispatchQueue.main.async { Ventana.aplicarApariencia() }
        }
        .alert("No se pudo completar", isPresented: Binding(get: { modelo.mensaje != nil }, set: { if !$0 { modelo.mensaje = nil } })) {
        } message: { Text(modelo.mensaje ?? "") }
    }

    @ViewBuilder private var contenido: some View {
        switch modelo.seleccion {
        case .llamada(let id):
            if let llamada = modelo.llamadas.first(where: { $0.id == id }) {
                VistaLlamada(modelo: modelo, llamada: llamada).id(id)
            }
        case .pendiente(let id):
            if let sesion = modelo.grabadora.pendientes.first(where: { $0.id == id }) {
                VistaPendiente(modelo: modelo, sesion: sesion).id(id)
            }
        case .ajustes: VistaAjustes()
        case .actual:
            if modelo.activa {
                VistaEnCurso(modelo: modelo, grabadora: modelo.grabadora)
            } else {
                VistaNuevaLlamada(modelo: modelo, grabadora: modelo.grabadora)
            }
        }
    }
}

struct Lateral: View {
    @ObservedObject var modelo: Modelo
    @ObservedObject private var ajustes = Preferencias.shared
    @ObservedObject private var actualizador = Actualizador.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { modelo.seleccion = .actual } label: {
                Text(modelo.activa ? "Grabación en curso  \(formatoTiempo(modelo.transcurrido))" : "Nueva llamada")
                    .monospacedDigit().frame(maxWidth: .infinity)
            }
            .buttonStyle(modelo.activa ? .peligro : .principal)
            .keyboardShortcut("n")
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if !modelo.grabadora.pendientes.isEmpty {
                        encabezado("Por transcribir")
                        ForEach(modelo.grabadora.pendientes) { sesion in
                            fila(sesion.nombre, detalle(sesion), .pendiente(sesion.id))
                        }
                    }
                    ForEach(meses, id: \.nombre) { mes in
                        encabezado(mes.nombre)
                        ForEach(mes.llamadas) { llamada in
                            fila(llamada.nombre, "\(llamada.fecha.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "es_MX")))), \(formatoTiempo(llamada.duracion))",
                                 .llamada(llamada.id))
                        }
                    }
                }
            }
            Link(destination: guiaDeUso) {
                HStack {
                    Label("Cómo usar", systemImage: "questionmark.circle").font(.system(size: 14, weight: .medium))
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 11)).foregroundStyle(Color.gris)
                }
                .foregroundStyle(Color.tinta)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Abre la guía en el navegador")
            CajaDeTema()
            Button { modelo.seleccion = .ajustes } label: {
                HStack {
                    Label("Ajustes", systemImage: "gearshape").font(.system(size: 14, weight: .medium))
                    Spacer()
                    if actualizador.disponible != nil {
                        Circle().fill(Color.azul).frame(width: 8, height: 8).accessibilityLabel("Hay una versión nueva")
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(modelo.seleccion == .ajustes ? Color.fondo : .clear, in: .rect(cornerRadius: 9))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(modelo.seleccion == .ajustes ? .isSelected : [])
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.azulFondo.opacity(ajustes.translucida ? 0.6 : 1))
    }

    private var meses: [(nombre: String, llamadas: [Llamada])] {
        var resultado: [(nombre: String, llamadas: [Llamada])] = []
        for llamada in modelo.llamadas {
            let mes = llamada.fecha.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "es_MX")))
            let nombre = mes.prefix(1).uppercased() + mes.dropFirst()
            if resultado.last?.nombre == nombre { resultado[resultado.count - 1].llamadas.append(llamada) } else { resultado.append((nombre, [llamada])) }
        }
        return resultado
    }

    private func detalle(_ sesion: Sesion) -> String {
        if modelo.progreso[sesion.id] != nil { return "Transcribiendo…" }
        if modelo.errores[sesion.id] != nil { return "Falló la transcripción" }
        return sesion.terminada ? "Audio pendiente" : "Interrumpida"
    }

    private func encabezado(_ texto: String) -> some View {
        Text(texto).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gris)
            .padding(.horizontal, 12).padding(.top, 10)
    }

    private func fila(_ titulo: String, _ detalle: String, _ destino: Seleccion) -> some View {
        let elegida = modelo.seleccion == destino
        return Button { modelo.seleccion = destino } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.system(size: 14, weight: elegida ? .semibold : .medium)).lineLimit(1)
                Text(detalle).font(.system(size: 13)).foregroundStyle(Color.gris).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(elegida ? Color.fondo : .clear, in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }
}

/// Indicador en la barra de menús, visible aunque la ventana esté cerrada u oculta.
struct MenuGrabacion: View {
    @ObservedObject var modelo: Modelo
    @ObservedObject var grabadora: Grabadora
    @Environment(\.openWindow) private var abrirVentana

    var body: some View {
        if modelo.activa {
            if grabadora.estado == .grabando || grabadora.estado == .conectando {
                Button("Pausar") { grabadora.pausar() }
            } else if grabadora.puedeReanudar {
                Button("Reanudar") { Task { await grabadora.reanudar() } }
            }
            Button("Detener y transcribir") {
                modelo.detener()
                mostrar()
            }
            Divider()
        }
        Button("Abrir Transcriptor") { mostrar() }
        Button("Nueva llamada") {
            modelo.seleccion = .actual
            mostrar()
        }
        .disabled(modelo.activa)
        Divider()
        Link("Cómo usar", destination: guiaDeUso)
        Button("Ajustes…") {
            modelo.seleccion = .ajustes
            mostrar()
        }
        Button("Buscar actualizaciones…") {
            mostrar()
            modelo.buscarActualizaciones()
        }
        Button("Desinstalar Transcriptor…") {
            mostrar()
            Desinstalador.confirmar()
        }
        Divider()
        Button("Salir de Transcriptor") { NSApp.terminate(nil) }
    }

    private func mostrar() {
        Ventana.abrir = { abrirVentana(id: "principal") }
        Ventana.mostrar()
    }
}

final class Delegado: NSObject, NSApplicationDelegate {
    @MainActor static var modelo: Modelo?

    @MainActor private static var suscripcion: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            Ventana.aplicarApariencia()
            Actualizador.shared.iniciar()
            let avisos = NotificationCenter.default
            for nombre in [NSWindow.willCloseNotification, NSWindow.didBecomeMainNotification] {
                avisos.addObserver(forName: nombre, object: nil, queue: .main) { aviso in
                    MainActor.assumeIsolated {
                        guard let ventana = aviso.object as? NSWindow, ventana === Ventana.principal else { return }
                        if aviso.name == NSWindow.didBecomeMainNotification { Ventana.seMostro = true }
                        // Al cerrarse, `isVisible` cambia hasta la siguiente vuelta.
                        DispatchQueue.main.async { MainActor.assumeIsolated { Ventana.actualizarDock() } }
                    }
                }
            }
            // Una grabación hace visible la app aunque la ventana esté cerrada.
            Self.suscripcion = Self.modelo?.grabadora.$estado.receive(on: DispatchQueue.main).sink { _ in Ventana.actualizarDock() }
            if Preferencias.shared.soloBarraDeMenus {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        Ventana.principal?.orderOut(nil)
                        Ventana.seMostro = false
                        Ventana.actualizarDock()
                    }
                }
            }
        }
    }

    /// Clic en el Dock con la ventana cerrada.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        guard !visible else { return true }
        MainActor.assumeIsolated { Ventana.mostrar() }
        return false
    }

    /// Sigue en la barra de menús; para cerrarla está «Salir».
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard Self.modelo?.activa == true else { return .terminateNow }
            let alerta = NSAlert()
            alerta.messageText = "Hay una grabación en curso"
            alerta.informativeText = "Si sales, se detendrá. El audio quedará guardado y podrás transcribirlo al volver a abrir la app."
            alerta.addButton(withTitle: "Seguir grabando")
            alerta.addButton(withTitle: "Detener y salir")
            return alerta.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { _ = Self.modelo?.grabadora.detener() }
    }
}

@main
struct TranscriptorApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) private var delegado
    private let resultado: Result<Modelo, Error>

    init() {
        // Sin restaurar ventanas: la app decide si la muestra al abrir.
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
        resultado = Result { Modelo(almacen: try AlmacenSesiones()) }
        Delegado.modelo = try? resultado.get()
        #if DEBUG
        Capturas.generarSiSePide()
        #endif
    }

    var body: some Scene {
        Window("Transcriptor", id: "principal") {
            switch resultado {
            case .success(let modelo): VistaPrincipal(modelo: modelo)
            case .failure(let error): Text("No se pudo abrir la carpeta de datos: \(error.localizedDescription)").padding(40)
            }
        }
        .defaultSize(width: 1080, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Ajustes…") { Delegado.modelo?.seleccion = .ajustes; Ventana.mostrar() }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .help) { Link("Cómo usar Transcriptor", destination: guiaDeUso) }
            CommandGroup(after: .appInfo) {
                Button("Buscar actualizaciones…") { Ventana.mostrar(); Delegado.modelo?.buscarActualizaciones() }
                Button("Desinstalar Transcriptor…") { Desinstalador.confirmar() }
            }
        }
        BarraDeMenus(modelo: try? resultado.get())
    }
}

struct BarraDeMenus: Scene {
    @StateObject private var estado: EstadoBarra

    init(modelo: Modelo?) { _estado = StateObject(wrappedValue: EstadoBarra(modelo)) }

    var body: some Scene {
        MenuBarExtra {
            if let modelo = estado.modelo { MenuGrabacion(modelo: modelo, grabadora: modelo.grabadora) }
        } label: {
            Image(nsImage: estado.icono)
            if estado.visible { Text(estado.texto).monospacedDigit() }
        }
    }
}

@MainActor
final class EstadoBarra: ObservableObject {
    let modelo: Modelo?
    private var suscripciones: Set<AnyCancellable> = []
    @Published private(set) var visible = false
    @Published private(set) var texto = ""
    @Published private(set) var icono = EstadoBarra.enReposo

    init(_ modelo: Modelo?) {
        self.modelo = modelo
        modelo?.$transcurrido.map { _ in }.merge(with: modelo!.grabadora.$estado.map { _ in })
            .receive(on: DispatchQueue.main)
            .map { [weak modelo] in (modelo?.activa ?? false, formatoTiempo(modelo?.transcurrido ?? 0), modelo?.grabadora.estado == .grabando) }
            .removeDuplicates { $0 == $1 }
            .sink { [weak self] in self?.aplicar($0) }
            .store(in: &suscripciones)
    }

    private static var enReposo: NSImage {
        let imagen = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Transcriptor, sin grabar") ?? NSImage()
        imagen.isTemplate = true
        return imagen
    }

    private func aplicar(_ valor: (Bool, String, Bool)) {
        visible = valor.0
        texto = valor.1
        guard visible else {
            icono = Self.enReposo
            return
        }
        let simbolo = NSImage(systemSymbolName: valor.2 ? "record.circle.fill" : "pause.circle.fill", accessibilityDescription: valor.2 ? "Grabando" : "Sin grabar")
        icono = simbolo?.withSymbolConfiguration(.init(paletteColors: [.white, valor.2 ? .systemRed : .systemGray])) ?? NSImage()
        icono.isTemplate = false
    }
}
