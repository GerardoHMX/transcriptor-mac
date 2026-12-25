import AppKit
import TranscriptorBase

/// Busca versiones nuevas en GitHub y las instala: descarga el .dmg, reemplaza la app y la vuelve a abrir.
@MainActor
final class Actualizador: ObservableObject {
    struct Publicacion: Equatable, Sendable {
        let version: String
        let notas: String
        let pagina: URL
        let instalador: URL?
    }

    enum Estado: Equatable {
        case inicial, buscando, alDia, sinPublicar
        case disponible(Publicacion), descargando(Publicacion), instalando(Publicacion)
        case error(String)
    }

    static let shared = Actualizador()
    static let pagina = URL(string: "https://github.com/GerardoHMX/transcriptor-mac/releases/latest")!
    private static let consulta = URL(string: "https://api.github.com/repos/GerardoHMX/transcriptor-mac/releases/latest")!

    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    @Published private(set) var estado = Estado.inicial
    @Published private(set) var ultimaRevision = UserDefaults.standard.object(forKey: "actualizaciones.ultima") as? Date
    /// Una revisión al día. Apagada de inicio: la app no se conecta a nada sin que el usuario lo decida.
    @Published var automatica = UserDefaults.standard.bool(forKey: "actualizaciones.automatica") {
        didSet {
            UserDefaults.standard.set(automatica, forKey: "actualizaciones.automatica")
            revisarSiToca()
        }
    }
    private var reloj: Timer?

    var disponible: Publicacion? {
        switch estado {
        case .disponible(let p), .descargando(let p), .instalando(let p): p
        default: nil
        }
    }

    var ocupado: Bool {
        switch estado {
        case .buscando, .descargando, .instalando: true
        default: false
        }
    }

    func iniciar() {
        reloj = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.revisarSiToca() }
        }
        revisarSiToca()
    }

    private func revisarSiToca() {
        guard automatica, !ocupado, disponible == nil else { return }
        if let ultimaRevision, Date().timeIntervalSince(ultimaRevision) < 20 * 3600 { return }
        Task { await buscar() }
    }

    func buscar() async {
        guard !ocupado else { return }
        estado = .buscando
        do {
            guard let publicacion = try await consultar() else {
                estado = .sinPublicar
                return
            }
            ultimaRevision = Date()
            UserDefaults.standard.set(ultimaRevision, forKey: "actualizaciones.ultima")
            estado = Version.esMasNueva(publicacion.version, que: version) ? .disponible(publicacion) : .alDia
        } catch {
            estado = .error("No se pudo consultar GitHub. Revisa tu conexión e inténtalo de nuevo.")
        }
    }

    private var direccion: URL {
        #if DEBUG
        if let prueba = ProcessInfo.processInfo.environment["TRANSCRIPTOR_PRUEBA"].flatMap(URL.init) { return prueba }
        #endif
        return Self.consulta
    }

    /// `nil` si todavía no hay ninguna versión publicada.
    private func consultar() async throws -> Publicacion? {
        var solicitud = URLRequest(url: direccion, timeoutInterval: 20)
        solicitud.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        solicitud.setValue("Transcriptor/\(version)", forHTTPHeaderField: "User-Agent")
        let (datos, respuesta) = try await URLSession.shared.data(for: solicitud)
        let codigo = (respuesta as? HTTPURLResponse)?.statusCode
        if codigo == 404 { return nil }
        guard codigo == 200 else { throw URLError(.badServerResponse) }
        struct Archivo: Decodable { let name: String; let browser_download_url: URL }
        struct Contenido: Decodable { let tag_name: String; let body: String?; let html_url: URL; let assets: [Archivo] }
        let contenido = try JSONDecoder().decode(Contenido.self, from: datos)
        return Publicacion(
            version: contenido.tag_name.hasPrefix("v") ? String(contenido.tag_name.dropFirst()) : contenido.tag_name,
            notas: contenido.body ?? "", pagina: contenido.html_url,
            instalador: contenido.assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.browser_download_url)
    }

    // MARK: Instalación

    private struct Falla: LocalizedError {
        let errorDescription: String?
        init(_ texto: String) { errorDescription = texto }
    }

    private struct Plan { let trabajo, volumen, nueva, destino: URL }

    func instalar() {
        guard case .disponible(let publicacion) = estado else { return }
        // Reemplazar la app la cierra: no debe cortar una grabación ni una transcripción.
        if let modelo = Delegado.modelo, modelo.activa || !modelo.progreso.isEmpty {
            estado = .error("Espera a que termine la grabación o la transcripción en curso y vuelve a buscar.")
            return
        }
        estado = .descargando(publicacion)
        Task {
            do {
                let plan = try await preparar(publicacion)
                guard Delegado.modelo?.activa != true, Delegado.modelo?.progreso.isEmpty != false else {
                    await limpiar(plan.volumen, plan.trabajo)
                    throw Falla("Empezó una grabación durante la descarga. Vuelve a intentarlo al terminar.")
                }
                estado = .instalando(publicacion)
                try lanzarReemplazo(plan)
                NSApp.terminate(nil)
            } catch {
                estado = .error(error.localizedDescription)
            }
        }
    }

    private func limpiar(_ volumen: URL, _ trabajo: URL) async {
        _ = await ejecutar("/usr/bin/hdiutil", ["detach", "-force", volumen.path])
        try? FileManager.default.removeItem(at: trabajo)
    }

    /// Descarga y monta el .dmg, y comprueba que traiga esta misma app en la versión anunciada.
    private func preparar(_ publicacion: Publicacion) async throws -> Plan {
        guard let instalador = publicacion.instalador, instalador.host() == "github.com" || direccion != Self.consulta else {
            throw Falla("Esta versión no trae instalador.")
        }
        let destino = Bundle.main.bundleURL
        let archivos = FileManager.default
        guard archivos.isWritableFile(atPath: destino.deletingLastPathComponent().path), archivos.isWritableFile(atPath: destino.path),
              !destino.path.contains("/AppTranslocation/") else {
            throw Falla("No hay permiso para reemplazar la app. Muévela a Aplicaciones e inténtalo de nuevo.")
        }
        let (descarga, respuesta) = try await URLSession.shared.download(from: instalador)
        guard (respuesta as? HTTPURLResponse)?.statusCode == 200 else { throw Falla("La descarga no se completó.") }
        let trabajo = archivos.temporaryDirectory.appending(path: "transcriptor-actualizacion-\(UUID().uuidString)")
        try archivos.createDirectory(at: trabajo, withIntermediateDirectories: true)
        let dmg = trabajo.appending(path: "Transcriptor.dmg"), volumen = trabajo.appending(path: "volumen")
        try archivos.moveItem(at: descarga, to: dmg)
        guard await ejecutar("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", volumen.path, dmg.path]) else {
            try? archivos.removeItem(at: trabajo)
            throw Falla("El instalador descargado no es válido.")
        }
        let nueva = volumen.appending(path: "Transcriptor.app")
        let datos = Bundle(url: nueva)
        guard let identificador = datos?.bundleIdentifier, identificador == Bundle.main.bundleIdentifier,
              datos?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == publicacion.version,
              await ejecutar("/usr/bin/codesign", ["--verify", "--deep", "--strict", nueva.path]) else {
            await limpiar(volumen, trabajo)
            throw Falla("El instalador descargado no es válido.")
        }
        return Plan(trabajo: trabajo, volumen: volumen, nueva: nueva, destino: destino)
    }

    /// Cuando la app termina, otro proceso la reemplaza y abre la versión nueva. La anterior se conserva hasta el final.
    private func lanzarReemplazo(_ plan: Plan) throws {
        let carpeta = plan.destino.deletingLastPathComponent()
        let copia = carpeta.appending(path: ".Transcriptor-nueva.app"), anterior = carpeta.appending(path: ".Transcriptor-anterior.app")
        let (destino, nueva, vieja) = (Consola.citar(plan.destino.path), Consola.citar(copia.path), Consola.citar(anterior.path))
        try Consola.alCerrar("""
        rm -rf \(nueva) \(vieja)
        if /usr/bin/ditto \(Consola.citar(plan.nueva.path)) \(nueva) && mv \(destino) \(vieja); then
          mv \(nueva) \(destino) || mv \(vieja) \(destino)
        fi
        rm -rf \(nueva) \(vieja)
        /usr/bin/hdiutil detach -force \(Consola.citar(plan.volumen.path)) >/dev/null 2>&1
        rm -rf \(Consola.citar(plan.trabajo.path))
        /usr/bin/open \(destino)
        """)
    }

    nonisolated private func ejecutar(_ herramienta: String, _ argumentos: [String]) async -> Bool {
        await withCheckedContinuation { continuacion in
            let proceso = Process()
            proceso.executableURL = URL(filePath: herramienta)
            proceso.arguments = argumentos
            proceso.standardOutput = FileHandle.nullDevice
            proceso.standardError = FileHandle.nullDevice
            proceso.terminationHandler = { continuacion.resume(returning: $0.terminationStatus == 0) }
            do { try proceso.run() } catch { continuacion.resume(returning: false) }
        }
    }
}

enum Consola {
    static func citar(_ texto: String) -> String { "'" + texto.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Ejecuta instrucciones de shell cuando esta app ya se cerró.
    static func alCerrar(_ instrucciones: String) throws {
        let proceso = Process()
        proceso.executableURL = URL(filePath: "/bin/sh")
        proceso.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done\n" + instrucciones]
        proceso.standardOutput = FileHandle.nullDevice
        proceso.standardError = FileHandle.nullDevice
        try proceso.run()
    }
}
