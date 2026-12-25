import AppKit
import ServiceManagement

enum Tema: String, CaseIterable {
    case oscuro, claro, automatico

    var nombre: String {
        switch self {
        case .oscuro: "Oscuro"
        case .claro: "Claro"
        case .automatico: "Automático"
        }
    }

    var icono: String {
        switch self {
        case .oscuro: "moon.fill"
        case .claro: "sun.max.fill"
        case .automatico: "circle.lefthalf.filled"
        }
    }
}

@MainActor
final class Preferencias: ObservableObject {
    static let shared = Preferencias()
    private let datos = UserDefaults.standard

    @Published var tema: Tema { didSet { datos.set(tema.rawValue, forKey: "tema"); Ventana.aplicarApariencia() } }
    @Published var translucida: Bool { didSet { datos.set(translucida, forKey: "translucida"); Ventana.aplicarApariencia() } }
    /// Al abrirse no muestra la ventana.
    @Published var soloBarraDeMenus: Bool { didSet { datos.set(soloBarraDeMenus, forKey: "soloBarraDeMenus") } }
    @Published var quitarDelDock: Bool { didSet { datos.set(quitarDelDock, forKey: "quitarDelDock"); Ventana.actualizarDock() } }
    @Published private(set) var inicioDeSesion = SMAppService.mainApp.status
    @Published private(set) var errorDeInicio: String?

    private init() {
        tema = datos.string(forKey: "tema").flatMap(Tema.init) ?? .claro
        translucida = datos.bool(forKey: "translucida")
        soloBarraDeMenus = datos.bool(forKey: "soloBarraDeMenus")
        quitarDelDock = datos.bool(forKey: "quitarDelDock")
    }

    func consultarInicioDeSesion() { inicioDeSesion = SMAppService.mainApp.status }

    func abrirAlIniciarSesion(_ activar: Bool) {
        errorDeInicio = nil
        do {
            if activar { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorDeInicio = activar ? "No se pudo activar. Mueve la app a Aplicaciones e inténtalo de nuevo." : error.localizedDescription
        }
        consultarInicioDeSesion()
    }
}

/// Ventana principal, Dock y apariencia de toda la app.
@MainActor
enum Ventana {
    /// La pone la interfaz: abre la ventana si SwiftUI ya la cerró.
    static var abrir: (() -> Void)?

    static var principal: NSWindow? {
        NSApp?.windows.first { $0.identifier?.rawValue.hasPrefix("principal") == true }
    }

    static func mostrar() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if let ventana = principal { ventana.makeKeyAndOrderFront(nil) } else { abrir?() }
    }

    static func aplicarApariencia() {
        let ajustes = Preferencias.shared
        NSApp?.appearance = switch ajustes.tema {
        case .oscuro: NSAppearance(named: .darkAqua)
        case .claro: NSAppearance(named: .aqua)
        case .automatico: nil
        }
        principal?.isOpaque = !ajustes.translucida
        principal?.backgroundColor = ajustes.translucida ? .clear : .windowBackgroundColor
    }

    /// Sin ventana, la app puede quedar solo en la barra de menús. Durante una grabación siempre está en el Dock.
    static func actualizarDock() {
        let oculta = Preferencias.shared.quitarDelDock || (Preferencias.shared.soloBarraDeMenus && !seMostro)
        let enUso = principal?.isVisible == true || principal?.isMiniaturized == true || Delegado.modelo?.activa == true
        let politica: NSApplication.ActivationPolicy = oculta && !enUso ? .accessory : .regular
        if NSApp.activationPolicy() != politica { NSApp.setActivationPolicy(politica) }
    }

    /// `false` mientras la app siga como arrancó, sin haber mostrado la ventana.
    static var seMostro = false
}
