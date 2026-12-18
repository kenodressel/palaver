// Which model transcribes a track after the meeting: Cohere Transcribe 2.0 Nano (config.toml's
// `[model].transcriber = "cohere-nano"`, the default) once its files are on this Mac, else the engine's Parakeet.
// Cohere failing on a track is said in session.log and Parakeet transcribes it: a meeting never waits for the
// better model. The live worker's windows stay Parakeet's.
import Foundation
import PalaverCore
import PalaverDomain

public final class FinalTranscriber {
    /// config.toml's name for it.
    public static let CONFIG_NAME = "cohere-nano"
    /// What session.log and the progress lines call it.
    public static let LABEL = "Cohere Transcribe"

    private let engine: EngineCalls
    /// "cohere" when the config chooses it and its files are here; nil: Parakeet.
    public let model: String?
    /// The language Cohere is told when nothing else is known: config.toml's (nil for "auto": it detects).
    private let configLanguage: String?
    /// What the last track was transcribed with ("cohere-nano" or "parakeet").
    public private(set) var used = "parakeet"

    public init(_ setup: Pipeline.Setup) {
        engine = setup.engine
        let chosen = setup.config.transcriber == Self.CONFIG_NAME
        model = chosen && setup.engine.modelReady("cohere") ? "cohere" : nil
        let language = setup.config.language
        configLanguage = language.isEmpty || language == "auto" ? nil : language
    }

    /// transcription.json's fields for a track transcribed here.
    public var marker: [(String, JSONValue)] { [("model", .string(used))] }

    /// The segments of `wav`: Cohere (told `language`, else config.toml's), Parakeet when Cohere is not chosen or
    /// fails. `info` gets the model that wrote them.
    public func transcribe(_ wav: URL, language: String?, log: SessionLog?, info: Stage.Info) async throws -> [Segment] {
        if let model {
            do {
                let segments = try await engine.transcribe(wav: wav, model: model, language: language ?? configLanguage)
                used = Self.CONFIG_NAME
                info["model"] = .string(used)
                return segments
            } catch {
                Stage.event("final_transcriber_failed", log: log, [("track", .string(wav.lastPathComponent)),
                                                                     ("error", .string("\(error)"))])
            }
        }
        used = "parakeet"
        info["model"] = .string(used)
        return try await engine.transcribe(wav: wav)
    }
}
