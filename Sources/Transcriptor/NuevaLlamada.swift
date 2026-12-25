import ServiceManagement
import SwiftUI
import TranscriptorBase

struct VistaNuevaLlamada: View {
    @ObservedObject var modelo: Modelo
    @ObservedObject var grabadora: Grabadora

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Nueva llamada").font(.system(size: 32, weight: .bold))
                HStack(alignment: .bottom, spacing: 16) {
                    Campo(titulo: "Tu nombre") { TextField("Quién transcribe", text: $modelo.yo).textFieldStyle(.roundedBorder) }
                    Campo(titulo: "Nombre de la llamada") { TextField("Rediseño del sitio", text: $modelo.nombre).textFieldStyle(.roundedBorder) }
                    Campo(titulo: "App de la llamada") {
                        HStack {
                            Picker("App de la llamada", selection: $modelo.fuente) {
                                Text(FuenteAudio.todoElMac.nombre).tag(FuenteAudio.todoElMac)
                                ForEach(modelo.fuentes, id: \.self) { Text($0.nombre).tag($0) }
                            }
                            .labelsHidden()
                            Button { modelo.actualizarFuentes() } label: { Image(systemName: "arrow.clockwise") }
                                .help("Buscar apps con audio").accessibilityLabel("Buscar apps con audio")
                        }
                    }
                }
                EditorConsentimiento(consentimiento: $modelo.consentimiento)
                Label("Con audífonos se entiende mejor: la bocina puede tapar tu voz cuando hablan a la vez.", systemImage: "headphones")
                    .font(.system(size: 13)).foregroundStyle(Color.gris)
                modeloDeVoz
                if let mensaje = grabadora.mensaje { MensajeDeError(texto: mensaje) }
                HStack(spacing: 14) {
                    Button("Empezar a grabar") { Task { await modelo.empezar() } }
                        .buttonStyle(.principal)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(modelo.pendienteParaEmpezar != nil || grabadora.estado != .detenida)
                    if let falta = modelo.pendienteParaEmpezar {
                        Text(falta).foregroundStyle(Color.gris)
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { modelo.actualizarFuentes() }
    }

    @ViewBuilder private var modeloDeVoz: some View {
        switch modelo.voz {
        case .lista: EmptyView()
        case .falta:
            HStack {
                Text("Falta descargar el modelo de voz (cerca de 480 MB). Solo se hace una vez.")
                Spacer()
                Button("Descargar") { modelo.descargarVoz() }.buttonStyle(.suave)
            }
        case .descargando(let avance): ProgressView("Preparando el modelo de voz", value: avance)
        case .error(let texto):
            HStack {
                Advertencia(texto: texto)
                Spacer()
                Button("Reintentar") { modelo.descargarVoz() }.buttonStyle(.suave)
            }
        }
    }
}

struct Campo<Contenido: View>: View {
    var titulo: String
    @ViewBuilder var contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gris)
            contenido
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MensajeDeError: View {
    var texto: String

    var body: some View {
        HStack {
            Advertencia(texto: texto)
            Spacer()
            if texto.localizedCaseInsensitiveContains("permiso") {
                Button("Abrir ajustes") { Ajustes.abrir("Privacy_Microphone") }.buttonStyle(.suave)
            }
        }
    }
}

enum Ajustes {
    static func abrirItemsDeInicio() { SMAppService.openSystemSettingsLoginItems() }

    static func abrir(_ panel: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(panel)")!)
    }
}

/// Texto para pedir permiso, en español o inglés.
struct TarjetaAviso: View {
    var titulo: String
    @Binding var idioma: IdiomaAviso
    var ocultar: (() -> Void)?
    @State private var copiado = false

    var body: some View {
        Tarjeta {
            Text(titulo).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gris)
            Text(idioma.texto).font(.system(size: 17)).lineSpacing(3).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(idioma == .es ? "Ver en inglés" : "Ver en español") {
                    idioma = idioma == .es ? .en : .es
                    copiado = false
                }
                Button(copiado ? "Copiado" : "Copiar al chat") {
                    NSPasteboard.general.clearContents()
                    copiado = NSPasteboard.general.setString(idioma.texto, forType: .string)
                }
                if let ocultar {
                    Spacer()
                    Button("Ocultar", action: ocultar)
                }
            }
            .buttonStyle(.suave)
        }
    }
}

/// Aviso para leer y respuesta de cada participante.
struct EditorConsentimiento: View {
    @Binding var consentimiento: Consentimiento

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TarjetaAviso(titulo: "Lee esto en voz alta", idioma: $consentimiento.idioma)
            participantes
            Text("Marca solo lo que cada persona respondió; quedarse callado no cuenta como sí. Si van a hablar de salud, religión, política u otros datos sensibles, la ley mexicana pide el consentimiento por escrito.")
                .font(.system(size: 13)).foregroundStyle(Color.gris).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var participantes: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Participantes").font(.system(size: 17, weight: .semibold))
                Spacer()
                Picker("Respondieron", selection: $consentimiento.medio) {
                    ForEach(MedioRespuesta.allCases, id: \.self) { Text($0.descripcion).tag($0) }
                }
                .fixedSize()
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("Nombre")
                    Text("¿Dónde está?")
                    Text("¿Transcribir?")
                    Text("¿Conservar audio?")
                    Color.clear.frame(width: 20, height: 1)
                }
                .font(.system(size: 13)).foregroundStyle(Color.gris)
                ForEach($consentimiento.participantes) { $persona in
                    GridRow {
                        TextField("Nombre", text: $persona.nombre).textFieldStyle(.roundedBorder)
                        Picker("Dónde está \(persona.nombre)", selection: $persona.presencial) {
                            Text("En la llamada").tag(false)
                            Text("A mi lado").tag(true)
                        }
                        .labelsHidden().fixedSize()
                        BotonesRespuesta(respuesta: $persona.transcribir, etiqueta: "Transcribir, \(persona.nombre)")
                        BotonesRespuesta(respuesta: $persona.audio, etiqueta: "Conservar audio, \(persona.nombre)")
                        Button {
                            consentimiento.participantes.removeAll { $0.id == persona.id }
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).foregroundStyle(Color.gris)
                            .accessibilityLabel("Quitar a \(persona.nombre)")
                    }
                }
            }
            Button("Agregar participante") { consentimiento.participantes.append(Participante()) }.buttonStyle(.suave)
            if !consentimiento.presenciales.isEmpty {
                Text("Quienes están a tu lado se distinguen por su voz. Si hablan a la vez, puede perderse algo.")
                    .foregroundStyle(Color.gris)
            }
            if consentimiento.permiteTranscribir {
                Text(consentimiento.permiteConservarAudio
                     ? "Todos aceptaron conservar el audio: se guardará junto a la transcripción."
                     : "El audio se borrará. Falta el permiso de \(consentimiento.sinPermisoDeAudio.formatted(.list(type: .and).locale(Locale(identifier: "es_MX")))) para conservarlo.")
                    .foregroundStyle(Color.gris)
            }
        }
    }
}

struct BotonesRespuesta: View {
    @Binding var respuesta: Respuesta
    var etiqueta: String

    var body: some View {
        HStack(spacing: 4) {
            boton("Sí", .si, .verdeBoton)
            boton("No", .no, .rojoBoton)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(etiqueta)
    }

    private func boton(_ texto: String, _ valor: Respuesta, _ color: Color) -> some View {
        let elegido = respuesta == valor
        return Button(texto) { respuesta = elegido ? .pendiente : valor }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: 44, height: 28)
            .foregroundStyle(elegido ? .white : Color.tinta)
            .background(elegido ? color : Color.linea, in: .rect(cornerRadius: 7))
            .accessibilityAddTraits(elegido ? .isSelected : [])
    }
}
