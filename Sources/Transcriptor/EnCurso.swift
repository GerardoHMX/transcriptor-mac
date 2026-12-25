import SwiftUI
import TranscriptorBase

struct VistaEnCurso: View {
    @ObservedObject var modelo: Modelo
    @ObservedObject var grabadora: Grabadora
    @State private var respuestas: Consentimiento?
    @State private var avisoVisible = true
    @State private var idioma: IdiomaAviso?
    @State private var confirmarDescarte = false
    @State private var historial: [Pista: [Float]] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(grabadora.estado == .grabando ? Color.rojo : Color.gris).frame(width: 16, height: 16)
                Text(titulo).font(.system(size: 32, weight: .bold))
                    .foregroundStyle(grabadora.estado == .grabando ? Color.rojo : Color.tinta)
                Spacer()
                Text(formatoTiempo(modelo.transcurrido)).font(.system(size: 44, weight: .bold)).monospacedDigit()
            }
            Text("\(grabadora.sesion?.nombre ?? "") · \(grabadora.sesion?.fuente ?? "")")
                .font(.system(size: 17)).foregroundStyle(Color.gris)
            controles
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(Array(grabadora.avisos).map(texto).sorted(), id: \.self) { Advertencia(texto: $0) }
                    if grabadora.avisos.contains(.llamadaEnSilencio) {
                        Button("Revisar el permiso de audio") { Ajustes.abrir("Privacy_ScreenCapture") }.buttonStyle(.suave)
                    }
                    if let mensaje = grabadora.mensaje { MensajeDeError(texto: mensaje) }
                    if avisoVisible {
                        TarjetaAviso(titulo: "Léelo otra vez y pide que confirmen en voz alta, para que quede en la transcripción",
                                     idioma: Binding(get: { idioma ?? grabadora.sesion?.consentimiento.idioma ?? .es }, set: { idioma = $0 }),
                                     ocultar: { avisoVisible = false })
                    }
                    Onda(titulo: grabadora.sesion?.yo ?? "Yo", niveles: historial[.yo] ?? [], color: .azul)
                    Onda(titulo: "Los demás", niveles: historial[.demas] ?? [], color: Color(hex: 0x7A8496))
                    if !avisoVisible { Button("Mostrar el aviso de permiso") { avisoVisible = true }.buttonStyle(.suave) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Descartar la grabación…") { confirmarDescarte = true }
                .buttonStyle(.plain).foregroundStyle(Color.rojo)
                .disabled(grabadora.estado == .preparando)
        }
        .padding(32)
        .frame(maxWidth: 820, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onReceive(grabadora.$picos) { picos in
            for pista in Pista.allCases {
                historial[pista] = ((historial[pista] ?? []) + [picos[pista] ?? 0]).suffix(60)
            }
        }
        .sheet(item: $respuestas) { inicial in
            HojaSeUnioAlguien(consentimiento: inicial) { nuevo, reanudar in
                grabadora.actualizar(nuevo)
                respuestas = nil
                if reanudar { Task { await grabadora.reanudar() } }
            }
        }
        .confirmationDialog("¿Detener y borrar todo lo grabado?", isPresented: $confirmarDescarte) {
            Button("Borrar todo", role: .destructive) { grabadora.descartar() }
        } message: { Text("No se generará ninguna transcripción. No se puede deshacer.") }
    }

    private var controles: some View {
        HStack(spacing: 10) {
            if grabadora.estado == .pausada {
                Button("Reanudar") {
                    if grabadora.puedeReanudar {
                        Task { await grabadora.reanudar() }
                    } else {
                        respuestas = grabadora.porConfirmar
                    }
                }
                .buttonStyle(.principal).keyboardShortcut("p")
            } else {
                Button("Pausar") { grabadora.pausar() }.buttonStyle(.suave).keyboardShortcut("p")
            }
            Button("Se unió alguien") {
                grabadora.pausar()
                var actual = grabadora.porConfirmar ?? grabadora.sesion?.consentimiento
                if grabadora.porConfirmar == nil { actual?.participantes.append(Participante()) }
                respuestas = actual
            }
            .buttonStyle(.suave)
            Spacer()
            Button("Detener y transcribir") { modelo.detener() }.buttonStyle(.peligro).keyboardShortcut(".")
        }
        .disabled(grabadora.estado == .preparando || grabadora.estado == .suspendida)
    }

    private var titulo: String {
        switch grabadora.estado {
        case .detenida: "Detenida"
        case .preparando: "Preparando"
        case .conectando: "Conectando"
        case .grabando: "Grabando"
        case .pausada: "En pausa"
        case .suspendida: "Suspendida"
        }
    }

    private func texto(_ aviso: Grabadora.Aviso) -> String {
        switch aviso {
        case .microfonoEnSilencio: "Tu micrófono no recibe sonido. Revisa cuál está elegido en Ajustes, Sonido."
        case .llamadaEnSilencio: "No se oye a los demás. Si están hablando, revisa la app elegida y el permiso de audio."
        case .pocoEspacio: "Queda menos de 1 GB libre en el Mac."
        }
    }
}

extension Consentimiento: Identifiable {
    public var id: [UUID] { participantes.map(\.id) }
}

struct Onda: View {
    var titulo: String
    var niveles: [Float]
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gris)
            HStack(spacing: 3) {
                ForEach(0..<60, id: \.self) { i in
                    let indice = i - (60 - niveles.count)
                    let nivel = indice >= 0 ? CGFloat(min(1, niveles[indice].squareRoot())) : 0
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(height: max(3, nivel * 36))
                }
            }
            .frame(height: 36)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nivel de audio, \(titulo)")
    }
}

struct HojaSeUnioAlguien: View {
    @State var consentimiento: Consentimiento
    var terminar: (Consentimiento, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("La grabación está en pausa").font(.system(size: 22, weight: .bold))
            EditorConsentimiento(consentimiento: $consentimiento)
            HStack {
                Button("Seguir en pausa") { terminar(consentimiento, false) }.buttonStyle(.suave).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Reanudar la grabación") { terminar(consentimiento, true) }
                    .buttonStyle(.principal).disabled(!consentimiento.permiteTranscribir)
            }
        }
        .padding(28)
        .frame(width: 720)
        .background(Color.fondo)
    }
}
