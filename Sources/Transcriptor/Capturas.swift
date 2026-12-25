#if DEBUG
import SwiftUI
@testable import TranscriptorBase

/// Genera imágenes de las pantallas con datos ficticios: `Transcriptor --capturas <carpeta>`.
@MainActor
enum Capturas {
    static func generarSiSePide() {
        let argumentos = CommandLine.arguments
        guard let i = argumentos.firstIndex(of: "--capturas"), argumentos.indices.contains(i + 1) else { return }
        let carpeta = URL(filePath: argumentos[i + 1])
        let acuerdo = Consentimiento(participantes: [Participante(nombre: "Ana", transcribir: .si, audio: .si),
                                                     Participante(nombre: "Luis", transcribir: .si, audio: .no, presencial: true)])
        let frases = [("¿Ya quedó el deploy del sitio?", Pista.demas, 42.0), ("Sí, lo subimos ayer. Solo falta el feedback de los textos.", .yo, 46),
                      ("Perfecto, I’ll review it tonight y te aviso mañana.", .demas, 53), ("Va. Entonces publicamos el viernes.", .yo, 80),
                      ("Yo aviso a los demás.", .yo, 90)]
            .map { Frase(inicio: $0.2, fin: $0.2 + 3, quien: $0.1, voz: $0.1 == .yo ? ($0.2 == 90 ? 1 : 0) : nil, texto: $0.0) }
        var llamada = Llamada(id: UUID(), nombre: "Rediseño del sitio", yo: "Carla", fecha: Date(), duracion: 1920, fuente: "Teams",
                              consentimiento: acuerdo, frases: frases, cortes: [Corte(inicio: 58, fin: 76, motivo: .pausa)], audioConservado: argumentos.count > i + 2)
        if argumentos.count > i + 2 { llamada.carpeta = URL(filePath: argumentos[i + 2]) }
        // Biblioteca temporal: las capturas nunca muestran llamadas reales.
        let ficticia = FileManager.default.temporaryDirectory.appending(path: "capturas-\(UUID().uuidString)")
        let biblioteca = Biblioteca(raiz: ficticia.appending(path: "llamadas"))
        guard let almacen = try? AlmacenSesiones(raiz: ficticia.appending(path: "temporal")) else { return }
        var asignada = llamada
        asignada.voces = [0: "Carla", 1: "Luis"]
        asignada.audioConservado = false
        for (dias, nombre) in [(0, asignada.nombre), (2, "Viaje a Oaxaca"), (6, "Presupuesto de la casa"), (9, "Podcast, episodio 3")] {
            var otra = Llamada(id: dias == 0 ? asignada.id : UUID(), nombre: nombre, yo: "Carla", fecha: Date().addingTimeInterval(Double(-dias) * 86_400),
                               duracion: 1920 - Double(dias) * 97, fuente: "Teams", consentimiento: acuerdo, frases: frases, cortes: asignada.cortes, audioConservado: false)
            otra.voces = asignada.voces
            _ = try? biblioteca.guardar(otra) { _ in }
        }
        let modelo = Modelo(almacen: almacen, biblioteca: biblioteca)
        modelo.yo = "Carla"
        modelo.nombre = "Rediseño del sitio"
        modelo.consentimiento = acuerdo
        for tema in ["claro", "oscuro"] {
            oscuro = tema == "oscuro"
            Preferencias.shared.tema = oscuro ? .oscuro : .claro
            modelo.seleccion = .actual
            guardar(VistaPrincipal(modelo: modelo), carpeta.appending(path: "\(tema)-nueva.png"))
            guardar(VistaEnCurso(modelo: modelo, grabadora: modelo.grabadora).background(Color.fondo), carpeta.appending(path: "\(tema)-en-curso.png"), alto: 640)
            guardar(VistaLlamada(modelo: modelo, llamada: llamada).background(Color.fondo), carpeta.appending(path: "\(tema)-llamada.png"))
            guardar(CorreccionDeFrase(llamada: llamada, indice: 1) { _ in }.background(Color.fondo), carpeta.appending(path: "\(tema)-corregir.png"))
            guardar(OpcionesCompartir(llamada: llamada).background(Color.fondo), carpeta.appending(path: "\(tema)-compartir.png"), alto: 400)
            guardar(VistaResumen(modelo: modelo, llamada: llamada).padding(32).background(Color.fondo), carpeta.appending(path: "\(tema)-resumen.png"), alto: 520)
            guardar(HojaSeUnioAlguien(consentimiento: acuerdo) { _, _ in }, carpeta.appending(path: "\(tema)-se-unio.png"))
            modelo.seleccion = .llamada(asignada.id)
            guardar(VistaPrincipal(modelo: modelo), carpeta.appending(path: "\(tema)-principal.png"))
            modelo.seleccion = .ajustes
            guardar(VistaPrincipal(modelo: modelo), carpeta.appending(path: "\(tema)-ajustes.png"), alto: 1300)
        }
        try? FileManager.default.removeItem(at: ficticia)
        exit(0)
    }

    private static var oscuro = false

    private static func guardar(_ vista: some View, _ url: URL, alto: CGFloat = 860) {
        let anfitrion = NSHostingView(rootView: vista.font(.system(size: 15)).foregroundStyle(Color.tinta).environment(\.colorScheme, oscuro ? .dark : .light))
        let ventana = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: alto), styleMask: .borderless, backing: .buffered, defer: false)
        ventana.appearance = NSAppearance(named: oscuro ? .darkAqua : .aqua)
        ventana.contentView = anfitrion
        anfitrion.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let mapa = anfitrion.bitmapImageRepForCachingDisplay(in: anfitrion.bounds) else { return }
        anfitrion.cacheDisplay(in: anfitrion.bounds, to: mapa)
        try? mapa.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
