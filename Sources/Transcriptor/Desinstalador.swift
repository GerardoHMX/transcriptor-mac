import AppKit
import ServiceManagement
import TranscriptorBase

/// Manda la app a la Papelera y borra lo que dejó en el Mac. Las transcripciones se conservan salvo que se pida lo contrario.
@MainActor
enum Desinstalador {
    static func confirmar() {
        guard let modelo = Delegado.modelo, let identificador = Bundle.main.bundleIdentifier else { return }
        Ventana.mostrar()
        guard !modelo.activa, modelo.progreso.isEmpty else {
            let aviso = NSAlert()
            aviso.messageText = "Hay una grabación o transcripción en curso"
            aviso.informativeText = "Termínala antes de desinstalar."
            aviso.runModal()
            return
        }
        let pendientes = modelo.grabadora.pendientes.count
        let alerta = NSAlert()
        alerta.alertStyle = .warning
        alerta.messageText = "¿Desinstalar Transcriptor?"
        alerta.informativeText = """
        • La app se mueve a la Papelera.
        • Se borran tus ajustes y los modelos de voz descargados.
        • \(pendientes == 0 ? "No hay audio pendiente de transcribir." : "Se borra para siempre el audio de \(pendientes) \(pendientes == 1 ? "grabación" : "grabaciones") sin transcribir.")
        • Se retiran los permisos de micrófono y de audio.
        • Deja de abrirse al iniciar sesión.

        Tus transcripciones se quedan en la carpeta Transcripciones, a menos que marques la casilla.
        """
        let casilla = NSButton(checkboxWithTitle: "Mover también mis transcripciones a la Papelera", target: nil, action: nil)
        casilla.isEnabled = !modelo.llamadas.isEmpty
        alerta.accessoryView = casilla
        alerta.addButton(withTitle: "Cancelar")
        alerta.addButton(withTitle: "Desinstalar").hasDestructiveAction = true
        guard alerta.runModal() == .alertSecondButtonReturn else { return }
        desinstalar(identificador, conTranscripciones: casilla.state == .on ? modelo.biblioteca.raiz : nil)
    }

    private static func desinstalar(_ identificador: String, conTranscripciones carpeta: URL?) {
        if SMAppService.mainApp.status != .notRegistered { try? SMAppService.mainApp.unregister() }
        let app = Bundle.main.bundleURL
        NSWorkspace.shared.recycle([app] + [carpeta].compactMap { $0 }) { _, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let rutas = Rastros.rutas(inicio: .homeDirectory, identificador: identificador)
                        .map { Consola.citar($0.path) }.joined(separator: " ")
                    let id = Consola.citar(identificador)
                    // Se borra al cerrar, para que el sistema no vuelva a escribir los ajustes.
                    try? Consola.alCerrar("""
                    defaults delete \(id)
                    rm -rf \(rutas)
                    tccutil reset Microphone \(id)
                    tccutil reset AudioCapture \(id)
                    """)
                    if let error {
                        let aviso = NSAlert()
                        aviso.messageText = "Falta mover algo a la Papelera"
                        aviso.informativeText = "\(error.localizedDescription)\n\nArrastra tú la app a la Papelera para terminar."
                        aviso.runModal()
                        NSWorkspace.shared.activateFileViewerSelecting([app])
                    }
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
