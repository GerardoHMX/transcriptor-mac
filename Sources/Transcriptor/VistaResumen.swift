import SwiftUI
import TranscriptorBase

/// Resumen con el asistente que elija el usuario: la app prepara el texto y guarda la respuesta, sin conectarse a nada.
struct VistaResumen: View {
    @ObservedObject var modelo: Modelo
    var llamada: Llamada
    @State private var texto = ""
    @State private var guardado = ""
    @State private var copiado = false
    @State private var confirmar = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("1. Copia el texto y pégalo en el asistente que prefieras.").font(.system(size: 15, weight: .semibold))
            HStack(spacing: 12) {
                Button(copiado ? "Copiado" : "Copiar texto para resumir") {
                    if llamada.consentimiento.avisoServicioExterno == true { copiar() } else { confirmar = true }
                }
                .buttonStyle(.principal).disabled(llamada.frases.isEmpty)
                Text("Incluye las instrucciones y la transcripción, sin audio.").foregroundStyle(Color.gris)
            }
            Text("2. Pega aquí el resumen para guardarlo con la llamada.").font(.system(size: 15, weight: .semibold))
            TextEditor(text: $texto)
                .font(.system(size: 15)).scrollContentBackground(.hidden).padding(10)
                .frame(minHeight: 220)
                .overlay { RoundedRectangle(cornerRadius: 10).stroke(Color.linea) }
                .accessibilityLabel("Resumen")
            HStack(spacing: 12) {
                Button("Guardar resumen") { if modelo.guardarResumen(texto, de: llamada) { guardado = texto } }
                    .buttonStyle(.suave)
                    .disabled(texto == guardado || texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !guardado.isEmpty {
                    Text(texto == guardado ? "Guardado" : "Hay cambios sin guardar").foregroundStyle(Color.gris)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(2)
        .onAppear {
            guardado = modelo.biblioteca.resumen(de: llamada) ?? ""
            texto = guardado
        }
        // Al cambiar de pestaña o de llamada no se pierde lo pegado.
        .onDisappear {
            if texto != guardado, !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = modelo.guardarResumen(texto, de: llamada)
            }
        }
        .confirmationDialog("En esta llamada no se avisó que el texto podría procesarse con un servicio externo", isPresented: $confirmar) {
            Button("Ya tengo su permiso, copiar") { copiar() }
        } message: { Text("Antes de pegarlo en un asistente en línea, pide permiso a los participantes.") }
    }

    private func copiar() {
        NSPasteboard.general.clearContents()
        copiado = NSPasteboard.general.setString(llamada.textoParaResumir, forType: .string)
    }
}
