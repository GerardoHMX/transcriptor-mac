import Foundation

public enum Respuesta: String, Codable, CaseIterable, Sendable {
    case pendiente, si, no
}

public struct Participante: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var nombre: String
    public var transcribir: Respuesta { didSet { if transcribir != oldValue { respondio = Date() } } }
    public var audio: Respuesta { didSet { if audio != oldValue { respondio = Date() } } }
    /// Está junto a quien transcribe y habla por el mismo micrófono.
    public var presencial = false
    /// Momento de la última respuesta registrada.
    public private(set) var respondio: Date?

    public init(nombre: String = "", transcribir: Respuesta = .pendiente, audio: Respuesta = .pendiente,
                presencial: Bool = false) {
        id = UUID()
        self.nombre = nombre
        self.transcribir = transcribir
        self.audio = audio
        self.presencial = presencial
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        nombre = try c.decode(String.self, forKey: .nombre)
        transcribir = try c.decode(Respuesta.self, forKey: .transcribir)
        audio = try c.decode(Respuesta.self, forKey: .audio)
        presencial = try c.decodeIfPresent(Bool.self, forKey: .presencial) ?? false
        respondio = try c.decodeIfPresent(Date.self, forKey: .respondio)
    }
}

public enum MedioRespuesta: String, Codable, CaseIterable, Sendable {
    case voz, chat

    public var descripcion: String {
        switch self {
        case .voz: "De viva voz"
        case .chat: "Por el chat"
        }
    }
}

public enum IdiomaAviso: String, Codable, CaseIterable, Sendable {
    case es, en

    public var nombre: String {
        switch self {
        case .es: "español"
        case .en: "inglés"
        }
    }

    public var texto: String {
        switch self {
        case .es:
            "Hola. Con su permiso, voy a grabar el audio de esta llamada para generar una transcripción, que recibirán al final. El audio se borrará después, salvo que todos acepten conservarlo. El texto podría procesarse con un servicio externo para hacer un resumen. ¿Están de acuerdo?"
        case .en:
            "Hi. With your permission, I’m going to record the audio of this call to create a transcript, which you will receive at the end. The audio will be deleted afterwards, unless everyone agrees to keep it. The text may be processed by an external service to create a summary. Do you all agree?"
        }
    }
}

/// Lo que respondieron los participantes. El silencio no cuenta como aceptación.
public struct Consentimiento: Codable, Equatable, Sendable {
    public var participantes: [Participante]
    public var medio = MedioRespuesta.voz
    public var idioma = IdiomaAviso.es
    /// El aviso mencionó que el texto podría procesarse con un servicio externo. `nil` en llamadas anteriores.
    public private(set) var avisoServicioExterno: Bool?

    public init(participantes: [Participante] = []) {
        self.participantes = participantes
        avisoServicioExterno = true
    }

    public var presenciales: [Participante] { participantes.filter(\.presencial) }
    public var remotos: [Participante] { participantes.filter { !$0.presencial } }

    public var permiteTranscribir: Bool {
        !participantes.isEmpty && participantes.allSatisfy {
            $0.transcribir == .si && !$0.nombre.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    public var permiteConservarAudio: Bool {
        permiteTranscribir && participantes.allSatisfy { $0.audio == .si }
    }

    /// Aplica las respuestas dadas a mitad de la llamada.
    ///
    /// Quien ya fue grabado siempre queda en el registro, con su respuesta más reciente. Quien acaba de unirse
    /// se agrega solo cuando todos aceptan; hasta entonces no se le ha grabado y la llamada sigue en pausa.
    func aplicando(_ nuevo: Consentimiento) -> (registro: Consentimiento, porConfirmar: Consentimiento?) {
        var registro = self
        registro.participantes = participantes.map { actual in nuevo.participantes.first { $0.id == actual.id } ?? actual }
        var completo = nuevo
        completo.participantes = registro.participantes
            + nuevo.participantes.filter { persona in !participantes.contains { $0.id == persona.id } }
        return completo.permiteTranscribir ? (completo, nil) : (registro, completo)
    }

    /// Nombres de quienes no han aceptado conservar el audio.
    public var sinPermisoDeAudio: [String] {
        participantes.filter { $0.audio != .si }.map(\.nombre)
    }
}
