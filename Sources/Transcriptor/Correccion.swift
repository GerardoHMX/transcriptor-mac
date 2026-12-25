import SwiftUI
import TranscriptorBase

/// Permite corregir quién dijo una frase y su texto, o dividirla si la dijeron dos personas.
struct CorreccionDeFrase: View {
    var llamada: Llamada
    var indice: Int
    var guardar: (Llamada) -> Void

    @State private var texto: String

    init(llamada: Llamada, indice: Int, guardar: @escaping (Llamada) -> Void) {
        self.llamada = llamada
        self.indice = indice
        self.guardar = guardar
        _texto = State(initialValue: llamada.frases[indice].texto)
    }

    private var frase: Frase { llamada.frases[indice] }
    private var limpio: String { texto.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("¿Quién lo dijo?").font(.system(size: 15, weight: .semibold))
            VStack(alignment: .leading, spacing: 6) {
                ForEach(llamada.personas, id: \.self) { persona in
                    opcion(persona, elegida: llamada.nombre(de: frase) == persona) { asignar(persona) }
                }
                if frase.persona != nil { opcion("Dejarlo como lo detectó la app", elegida: false) { asignar(nil) } }
            }
            Divider()
            Text("Texto").font(.system(size: 15, weight: .semibold))
            TextEditor(text: $texto)
                .font(.system(size: 14)).scrollContentBackground(.hidden).padding(6)
                .frame(height: 90)
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(Color.linea) }
                .accessibilityLabel("Texto de la frase")
            Button("Guardar texto") {
                var nueva = llamada
                nueva.frases[indice].texto = limpio
                nueva.frases[indice].editada = true
                guardar(nueva)
            }
            .buttonStyle(.suave).disabled(limpio.isEmpty || limpio == frase.texto)
            let palabras = frase.palabras
            // Con texto sin guardar no se divide, para no perder el cambio.
            if palabras.count > 1, limpio == frase.texto {
                Divider()
                Text("¿Lo dijeron dos personas? Haz clic en la primera palabra de la segunda.")
                    .font(.system(size: 13)).foregroundStyle(Color.gris).fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    Renglones(espacio: 4) {
                        ForEach(Array(palabras.enumerated()), id: \.offset) { i, palabra in
                            Button(palabra) { dividir(i) }
                                .buttonStyle(.plain).padding(.horizontal, 5).padding(.vertical, 2)
                                .background(i == 0 ? .clear : Color.azulClaro, in: .rect(cornerRadius: 5))
                                .disabled(i == 0)
                        }
                    }
                }
                .frame(maxHeight: 140)
            }
        }
        .padding(18)
        .frame(width: 380)
        .foregroundStyle(Color.tinta)
    }

    private func opcion(_ texto: String, elegida: Bool, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Label(texto, systemImage: elegida ? "checkmark.circle.fill" : "circle").frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(elegida ? .isSelected : [])
    }

    private func asignar(_ persona: String?) {
        var nueva = llamada
        nueva.frases[indice].persona = persona
        guardar(nueva)
    }

    private func dividir(_ palabra: Int) {
        var nueva = llamada
        nueva.dividir(frase: indice, antesDe: palabra)
        guardar(nueva)
    }
}

/// Coloca los elementos uno tras otro y salta de renglón cuando no caben.
struct Renglones: Layout {
    var espacio: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 340
        return CGSize(width: ancho, height: posiciones(ancho, subviews).alto)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (vista, punto) in zip(subviews, posiciones(bounds.width, subviews).puntos) {
            vista.place(at: CGPoint(x: bounds.minX + punto.x, y: bounds.minY + punto.y), proposal: .unspecified)
        }
    }

    private func posiciones(_ ancho: CGFloat, _ vistas: Subviews) -> (puntos: [CGPoint], alto: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, renglon: CGFloat = 0
        var puntos: [CGPoint] = []
        for vista in vistas {
            let medida = vista.sizeThatFits(.unspecified)
            if x > 0, x + medida.width > ancho {
                x = 0
                y += renglon + espacio
                renglon = 0
            }
            puntos.append(CGPoint(x: x, y: y))
            x += medida.width + espacio
            renglon = max(renglon, medida.height)
        }
        return (puntos, y + renglon)
    }
}
