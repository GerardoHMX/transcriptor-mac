import SwiftUI
import TranscriptorBase

struct VistaLlamada: View {
    enum Pestana: String, CaseIterable { case transcripcion = "Transcripción", resumen = "Resumen", consentimiento = "Consentimiento" }

    @ObservedObject var modelo: Modelo
    var llamada: Llamada
    @State private var pestana = Pestana.transcripcion
    @State private var confirmar = false
    @State private var editandoVoces = false
    @State private var corrigiendo: Int?
    @State private var compartiendo = false
    @State private var textoCopiado: String?
    @StateObject private var reproductor: Reproductor

    init(modelo: Modelo, llamada: Llamada) {
        self.modelo = modelo
        self.llamada = llamada
        _reproductor = StateObject(wrappedValue: Reproductor(llamada.archivoAudio))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text(llamada.nombre).font(.system(size: 32, weight: .bold)).textSelection(.enabled)
                Text("\(llamada.fecha.formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "es_MX")))) · \(formatoTiempo(llamada.duracion)) · con \(nombres)")
                    .font(.system(size: 15)).foregroundStyle(Color.gris)
            }
            HStack(spacing: 10) {
                Button("Compartir…") { compartiendo = true }
                    .buttonStyle(.principal)
                    .popover(isPresented: $compartiendo) { OpcionesCompartir(llamada: llamada) }
                Button("Abrir carpeta") {
                    if let carpeta = llamada.carpeta { NSWorkspace.shared.activateFileViewerSelecting([carpeta]) }
                }
                .buttonStyle(.suave)
                Spacer()
                Button { confirmar = true } label: { Image(systemName: "trash") }
                    .buttonStyle(.suave).help("Mover a la Papelera").accessibilityLabel("Mover a la Papelera")
            }
            if !llamada.vocesDelMicrofono.isEmpty { voces }
            HStack(spacing: 24) {
                ForEach(Pestana.allCases, id: \.self) { opcion in
                    Button { pestana = opcion } label: {
                        Text(opcion.rawValue)
                            .font(.system(size: 15, weight: pestana == opcion ? .bold : .medium))
                            .foregroundStyle(pestana == opcion ? Color.azul : Color.gris)
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) { if pestana == opcion { Color.azul.frame(height: 3) } }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(pestana == opcion ? .isSelected : [])
                }
                Spacer()
                if pestana == .transcripcion {
                    Button(textoCopiado == llamada.textoCompleto ? "Copiado" : "Copiar todo el texto") {
                        NSPasteboard.general.clearContents()
                        if NSPasteboard.general.setString(llamada.textoCompleto, forType: .string) {
                            textoCopiado = llamada.textoCompleto
                        }
                    }
                    .buttonStyle(.suave).disabled(llamada.frases.isEmpty)
                }
            }
            .overlay(alignment: .bottom) { Color.linea.frame(height: 1) }
            ScrollView {
                switch pestana {
                case .transcripcion: transcripcion
                case .resumen: VistaResumen(modelo: modelo, llamada: llamada)
                case .consentimiento: consentimiento
                }
            }
            if llamada.audioConservado {
                BarraDeAudio(modelo: modelo, reproductor: reproductor, llamada: llamada)
            } else {
                Tarjeta {
                    Text("El audio se borró al terminar la transcripción.").font(.system(size: 14, weight: .semibold))
                }
            }
        }
        .padding(32)
        .onDisappear { reproductor.pausar() }
        .confirmationDialog("¿Mover “\(llamada.nombre)” a la Papelera?", isPresented: $confirmar) {
            Button("Mover a la Papelera", role: .destructive) { modelo.borrar(llamada) }
        }
    }

    private var nombres: String {
        llamada.consentimiento.participantes.map(\.nombre).formatted(.list(type: .and).locale(Locale(identifier: "es_MX")))
    }

    private var transcripcion: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            Text("Haz clic en un nombre para corregir quién habló o lo que dijo.").font(.system(size: 13)).foregroundStyle(Color.gris)
            if llamada.hayVocesSimultaneas {
                Text("En lo marcado “a la vez” puede faltar lo que dijo alguna de las personas.")
                    .font(.system(size: 13)).foregroundStyle(Color.gris)
            }
            if llamada.frases.isEmpty { Text("No se detectó voz en esta llamada.").foregroundStyle(Color.gris) }
            ForEach(Array(eventos.enumerated()), id: \.offset) { _, evento in
                switch evento {
                case .frase(let indice, let frase):
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Button { reproductor.reproducir(desde: frase.inicio) } label: {
                            Text(formatoTiempo(frase.inicio)).font(.system(size: 13)).monospacedDigit()
                                .foregroundStyle(reproductor.disponible ? Color.azul : Color.gris)
                        }
                        .buttonStyle(.plain).frame(width: 56, alignment: .leading)
                        .disabled(!reproductor.disponible || modelo.activa)
                        .accessibilityLabel("Escuchar desde \(formatoTiempo(frase.inicio))")
                        Button { corrigiendo = indice } label: {
                            Text(llamada.nombre(de: frase)).font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(color(frase)).lineLimit(3).multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain).frame(width: 100, alignment: .leading)
                        .help("Corregir quién lo dijo o el texto")
                        .popover(isPresented: Binding(get: { corrigiendo == indice }, set: { if !$0 { corrigiendo = nil } })) {
                            CorreccionDeFrase(llamada: llamada, indice: indice) {
                                corrigiendo = nil
                                modelo.actualizar($0)
                            }
                        }
                        Text(frase.texto).font(.system(size: 16)).lineSpacing(3).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .corte(let corte):
                    Text(corte.descripcion).font(.system(size: 13)).italic().foregroundStyle(Color.gris).padding(.leading, 68)
                }
            }
        }
    }

    private func color(_ frase: Frase) -> Color {
        if let persona = frase.persona {
            if persona == llamada.yo { return .azul }
            return llamada.consentimiento.presenciales.contains { $0.nombre == persona } ? .verde : Color.demas
        }
        guard frase.quien == .yo else { return Color.demas }
        if frase.simultanea == true { return .ambar }
        return frase.voz == nil || llamada.nombre(de: frase) == llamada.yo ? .azul : .verde
    }

    @ViewBuilder private var voces: some View {
        if editandoVoces || llamada.vocesDelMicrofono.contains(where: { llamada.voces[$0] == nil }) {
            Tarjeta {
                HStack {
                    Text("¿De quién es cada voz?").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if editandoVoces { Button("Listo") { editandoVoces = false }.buttonStyle(.suave) }
                }
                ForEach(llamada.vocesDelMicrofono, id: \.self) { voz in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Picker("Voz \(voz + 1)", selection: Binding(get: { llamada.voces[voz] }, set: {
                            editandoVoces = true
                            modelo.nombrar(voz: voz, de: llamada, como: $0)
                        })) {
                            Text("Sin indicar").tag(String?.none)
                            ForEach([llamada.yo] + llamada.consentimiento.presenciales.map(\.nombre), id: \.self) {
                                Text($0).tag(Optional($0))
                            }
                        }
                        .fixedSize()
                        Text("“\(muestra(voz))”").foregroundStyle(Color.gris).lineLimit(1)
                    }
                }
                if llamada.vocesDelMicrofono.count <= llamada.consentimiento.presenciales.count {
                    Text("Se oyeron menos voces que personas. Puede que alguien no hablara o que sus voces se parezcan.")
                        .font(.system(size: 13)).foregroundStyle(Color.gris)
                }
            }
        } else {
            Button("Cambiar de quién es cada voz") { editandoVoces = true }.buttonStyle(.suave)
        }
    }

    /// La frase más larga de una voz, para reconocerla.
    private func muestra(_ voz: Int) -> String {
        llamada.frases.filter { $0.voz == voz }.max { $0.texto.count < $1.texto.count }?.texto ?? ""
    }

    private enum Evento {
        case frase(Int, Frase), corte(Corte)
        var inicio: Double {
            switch self {
            case .frase(_, let f): f.inicio
            case .corte(let c): c.inicio
            }
        }
    }

    private var eventos: [Evento] {
        (llamada.frases.enumerated().map { Evento.frase($0.offset, $0.element) } + llamada.cortes.map(Evento.corte)).sorted { $0.inicio < $1.inicio }
    }

    private var consentimiento: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Aviso leído en \(llamada.consentimiento.idioma.nombre). Respuestas: \(llamada.consentimiento.medio.descripcion.lowercased()).")
                .foregroundStyle(Color.gris)
            Grid(alignment: .leading, horizontalSpacing: 32, verticalSpacing: 12) {
                GridRow { Text("Participante"); Text("Transcribir"); Text("Conservar audio"); Text("Hora") }
                    .font(.system(size: 13)).foregroundStyle(Color.gris)
                ForEach(llamada.consentimiento.participantes) { persona in
                    GridRow {
                        Text(persona.nombre)
                        respuesta(persona.transcribir)
                        respuesta(persona.audio)
                        Text(persona.respondio?.formatted(date: .omitted, time: .shortened) ?? "—")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func respuesta(_ valor: Respuesta) -> some View {
        switch valor {
        case .si: Text("Sí").foregroundStyle(Color.verde)
        case .no: Text("No").foregroundStyle(Color.rojo)
        case .pendiente: Text("Sin respuesta").foregroundStyle(Color.gris)
        }
    }
}

/// Llamada cuyo audio temporal todavía no se ha transcrito.
struct VistaPendiente: View {
    @ObservedObject var modelo: Modelo
    var sesion: Sesion
    @State private var confirmar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(sesion.nombre).font(.system(size: 32, weight: .bold))
            Text("\(formatoTiempo(modelo.grabadora.almacen.duracion(de: sesion))) grabados\(sesion.terminada ? "" : ". La app se cerró antes de terminar.")")
                .foregroundStyle(Color.gris)
            if let avance = modelo.progreso[sesion.id] {
                if case .descargando(let descarga) = modelo.voz {
                    ProgressView("Descargando el modelo de voz", value: descarga)
                } else {
                    ProgressView("Transcribiendo en tu Mac", value: avance)
                }
                Text("El audio se borrará en cuanto la transcripción quede guardada\(sesion.consentimiento.permiteConservarAudio ? ", y habrá una copia para compartir" : "").")
                    .foregroundStyle(Color.gris)
            } else {
                if let error = modelo.errores[sesion.id] { Advertencia(texto: "No se pudo transcribir: \(error)") }
                if sesion.consentimiento.permiteTranscribir {
                    Text("El audio temporal sigue en tu Mac.").foregroundStyle(Color.gris)
                } else {
                    Advertencia(texto: "No consta que todos aceptaran la transcripción, así que solo se puede borrar.")
                }
                HStack(spacing: 10) {
                    if sesion.consentimiento.permiteTranscribir {
                        Button("Transcribir") { modelo.transcribir(sesion) }.buttonStyle(.principal)
                    }
                    Button("Borrar el audio…") { confirmar = true }.buttonStyle(.suave)
                }
            }
            Spacer()
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog("¿Borrar el audio de “\(sesion.nombre)”?", isPresented: $confirmar) {
            Button("Borrar", role: .destructive) { modelo.borrarPendiente(sesion.id) }
        } message: { Text("No se puede deshacer.") }
    }
}
