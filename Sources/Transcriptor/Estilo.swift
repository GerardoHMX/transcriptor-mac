import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// Color que cambia con el tema.
    init(claro: UInt32, oscuro: UInt32) {
        self.init(nsColor: NSColor(name: nil) {
            NSColor(Color(hex: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? oscuro : claro))
        })
    }

    static let fondo = Color(claro: 0xFFFFFF, oscuro: 0x14171C)
    static let azulFondo = Color(claro: 0xEEF3FB, oscuro: 0x1C222C)
    static let azulClaro = Color(claro: 0xE4EDFB, oscuro: 0x28364C)
    static let linea = Color(claro: 0xE3E6EB, oscuro: 0x343B47)
    static let tinta = Color(claro: 0x16181D, oscuro: 0xE9ECF2)
    static let gris = Color(claro: 0x5C6370, oscuro: 0xA6AEBB)
    static let demas = Color(claro: 0x3F4754, oscuro: 0xC6CDD8)
    // Texto e íconos
    static let azul = Color(claro: 0x0A5FD8, oscuro: 0x86B6FF)
    static let rojo = Color(claro: 0xC81E2B, oscuro: 0xFF8A85)
    static let verde = Color(claro: 0x146C3A, oscuro: 0x6CD79A)
    static let ambar = Color(claro: 0x8A5200, oscuro: 0xF3B95F)
    // Fondo de botones con texto blanco
    static let azulBoton = Color(claro: 0x0A5FD8, oscuro: 0x2468D6)
    static let rojoBoton = Color(hex: 0xC81E2B)
    static let verdeBoton = Color(claro: 0x146C3A, oscuro: 0x1B7A44)
}

struct EstiloBoton: ButtonStyle {
    var fondo = Color.azulClaro
    var texto = Color.azul
    @Environment(\.isEnabled) private var activo

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: 38)
            .foregroundStyle(texto)
            .background(fondo, in: .rect(cornerRadius: 10))
            .opacity(activo ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == EstiloBoton {
    static var suave: EstiloBoton { EstiloBoton() }
    static var principal: EstiloBoton { EstiloBoton(fondo: .azulBoton, texto: .white) }
    static var peligro: EstiloBoton { EstiloBoton(fondo: .rojoBoton, texto: .white) }
}

struct Tarjeta<Contenido: View>: View {
    @ViewBuilder var contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { contenido }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.azulFondo, in: .rect(cornerRadius: 10))
    }
}

struct Advertencia: View {
    var texto: String

    var body: some View {
        Label(texto, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 14))
            .foregroundStyle(Color.ambar)
            .fixedSize(horizontal: false, vertical: true)
    }
}
