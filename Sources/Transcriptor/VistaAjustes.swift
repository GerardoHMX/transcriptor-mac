import SwiftUI
import TranscriptorBase

struct VistaAjustes: View {
    @ObservedObject private var ajustes = Preferencias.shared
    @ObservedObject private var actualizador = Actualizador.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Ajustes").font(.system(size: 32, weight: .bold))
                Tarjeta {
                    titulo("Inicio y ventana")
                    fila("Abrir al iniciar sesión", "Queda lista al encender el Mac. No empieza a grabar sola.", Binding(
                        get: { ajustes.inicioDeSesion == .enabled || ajustes.inicioDeSesion == .requiresApproval },
                        set: { ajustes.abrirAlIniciarSesion($0) }))
                    if ajustes.inicioDeSesion == .requiresApproval {
                        HStack {
                            Advertencia(texto: "Falta aprobarlo en Ajustes del Sistema, Ítems de inicio.")
                            Spacer()
                            Button("Abrir ajustes") { Ajustes.abrirItemsDeInicio() }.buttonStyle(.suave)
                        }
                    }
                    if let error = ajustes.errorDeInicio { Advertencia(texto: error) }
                    Divider()
                    fila("Abrir solo en la barra de menús", "Al abrirse no muestra la ventana; está en el ícono de la barra de menús.",
                         $ajustes.soloBarraDeMenus)
                    Divider()
                    fila("Quitar del Dock al cerrar la ventana",
                         "Sigue disponible en la barra de menús. Durante una grabación siempre se ve en el Dock.", $ajustes.quitarDelDock)
                }
                actualizaciones
                avisoLegal
                creditos
                Tarjeta {
                    titulo("Desinstalar")
                    HStack {
                        Text("Quita la app, sus ajustes, los modelos de voz y los permisos. Tus transcripciones se conservan, salvo que elijas borrarlas.")
                            .foregroundStyle(Color.gris).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Desinstalar…") { Desinstalador.confirmar() }.buttonStyle(EstiloBoton(texto: .rojo))
                    }
                }
            }
            .padding(32)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { ajustes.consultarInicioDeSesion() }
    }

    private var actualizaciones: some View {
        Tarjeta {
            titulo("Actualizaciones")
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Versión \(actualizador.version)").fontWeight(.medium)
                    Text(estado).font(.system(size: 13)).foregroundStyle(Color.gris).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if actualizador.ocupado { ProgressView().controlSize(.small) }
                if case .disponible = actualizador.estado {
                    Button("Instalar y reiniciar") { actualizador.instalar() }.buttonStyle(.principal)
                } else {
                    Button("Buscar actualizaciones") { Task { await actualizador.buscar() } }
                        .buttonStyle(.suave).disabled(actualizador.ocupado)
                }
            }
            if let publicacion = actualizador.disponible {
                if !publicacion.notas.isEmpty { Text(publicacion.notas).textSelection(.enabled) }
                Text("Se conservan tus ajustes y transcripciones. macOS puede volver a pedir los permisos.")
                    .font(.system(size: 13)).foregroundStyle(Color.gris)
            }
            Divider()
            fila("Avisar de versiones nuevas", "Consulta GitHub una vez al día, solo para conocer el número de versión.", $actualizador.automatica)
        }
    }

    private var avisoLegal: some View {
        Tarjeta {
            titulo("Aviso legal")
            Text("Graba solo si todas las personas aceptan. Las leyes sobre grabación y datos personales cambian según el lugar: cumplirlas es responsabilidad de quien usa la app.")
                .fixedSize(horizontal: false, vertical: true)
            Text("La transcripción puede tener errores. Revísala antes de usarla o compartirla. La app se ofrece tal cual, sin garantías, y nada de lo que muestra es asesoría legal.")
                .foregroundStyle(Color.gris).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var creditos: some View {
        Tarjeta {
            titulo("Créditos")
            credito("Transcripción", "[Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3), de NVIDIA. Licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.es).")
            credito("Distinguir voces", "[Community-1](https://huggingface.co/pyannote/speaker-diarization-community-1), de pyannote, con WeSpeaker y BUT Speech@FIT. Licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.es).")
            credito("Modelos en el Mac", "[FluidAudio](https://github.com/FluidInference/FluidAudio), de Fluid Inference, que convirtió ambos modelos a Core ML. Licencia Apache 2.0.")
            if let licencias = Bundle.main.url(forResource: "Licencias", withExtension: "txt") {
                Button("Ver licencias completas") { NSWorkspace.shared.open(licencias) }.buttonStyle(.suave)
            }
        }
    }

    private func credito(_ titulo: String, _ texto: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo).fontWeight(.medium)
            Text(texto).font(.system(size: 13)).foregroundStyle(Color.gris).tint(.azul).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var estado: String {
        switch actualizador.estado {
        case .inicial: actualizador.ultimaRevision.map { "Última revisión: \($0.formatted(.relative(presentation: .named)))" } ?? "Sin revisar"
        case .buscando: "Buscando…"
        case .alDia: "Tienes la versión más reciente."
        case .sinPublicar: "Todavía no hay versiones publicadas."
        case .disponible(let p): "La versión \(p.version) está disponible."
        case .descargando: "Descargando…"
        case .instalando: "Instalando…"
        case .error(let texto): texto
        }
    }

    private func titulo(_ texto: String) -> some View { Text(texto).font(.system(size: 17, weight: .semibold)) }

    private func fila(_ titulo: String, _ detalle: String, _ valor: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).fontWeight(.medium)
                Text(detalle).font(.system(size: 13)).foregroundStyle(Color.gris).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(titulo, isOn: valor).toggleStyle(.switch).labelsHidden()
        }
    }
}

/// Selector de tema del menú lateral.
struct CajaDeTema: View {
    @ObservedObject private var ajustes = Preferencias.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tema").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gris)
                Spacer()
                Text(ajustes.tema.nombre).font(.system(size: 13)).foregroundStyle(Color.gris)
            }
            HStack(spacing: 2) {
                ForEach(Tema.allCases, id: \.self) { tema in
                    let elegido = ajustes.tema == tema
                    Button { ajustes.tema = tema } label: {
                        Image(systemName: tema.icono).font(.system(size: 13))
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .foregroundStyle(elegido ? Color.azul : Color.gris)
                            .background(elegido ? Color.azulClaro : .clear, in: .rect(cornerRadius: 7))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Tema \(tema.nombre.lowercased())").accessibilityLabel("Tema \(tema.nombre.lowercased())")
                    .accessibilityAddTraits(elegido ? .isSelected : [])
                }
            }
            HStack {
                Text("Translúcida").font(.system(size: 13, weight: .medium))
                Spacer()
                Toggle("Ventana translúcida", isOn: $ajustes.translucida).toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
        }
        .padding(10)
        .background(Color.fondo.opacity(0.7), in: .rect(cornerRadius: 10))
    }
}

/// Desenfoca lo que hay detrás de la ventana, para que el texto se siga leyendo.
struct Desenfoque: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let vista = NSVisualEffectView()
        vista.material = .underWindowBackground
        vista.blendingMode = .behindWindow
        vista.state = .active
        return vista
    }

    func updateNSView(_ vista: NSVisualEffectView, context: Context) {}
}
