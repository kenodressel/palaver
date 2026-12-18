// Debug builds only: the engine's answers from a JSON file (`PALAVER_TEST_ENGINE`), for the end-to-end and
// parity runs of the worker without models. The file:
//
//   {"models_ready": true, "cohere_ready": false,
//    "transcribe": {"system.wav": [segment, ...], "mic.wav": [...], "*": [...]},
//    "transcribe_cohere": {...},
//    "windows": [word, ...],
//    "diarize": {"system.wav": {"turns": [turn, ...], "embeddings": {"SPEAKER_00": [numbers]}}},
//    "embed": {"system.wav": {"Anna": [numbers]}},
//    "fail": {"transcribe": "message", "diarize": "models missing: diarizer"},
//    "cloud": {"segments": [segment, ...], "language": "de", "model": "m", "sent_seconds": 20.0}}
//
// "transcribe_cohere" answers a transcribe with model "cohere" ("transcribe" when it is not there; "fail" takes the same
// key). "cloud" is what the chosen transcription service hears (CloudServices.heard): no service, key or network is reached.
// Segments, words and turns are written as the meeting files write them; a WAV is looked up by its file name,
// then "*"; anything not listed answers nothing. The dictionary is applied as the real engine's mapping does.
#if DEBUG
import Foundation
import PalaverCloud
import PalaverCore
import PalaverDomain

public final class FakeEngine: EngineCalls {
    public static let ENV = "PALAVER_TEST_ENGINE"

    private let spec: JSONValue
    private let dictionary: TranscriberDictionary
    public private(set) var succeeded: Set<String> = []
    /// The calls in order ("transcribe mic.wav", "diarize system.wav", "diarize system.wav max_speakers=1", "release"):
    /// what a test checks.
    public private(set) var calls: [String] = []

    public init(spec: JSONValue, dictionary: TranscriberDictionary = TranscriberDictionary()) {
        self.spec = spec
        self.dictionary = dictionary
    }

    /// The fake `env` names, if any.
    public static func fromEnvironment(_ env: [String: String], dictionary: TranscriberDictionary) -> FakeEngine? {
        guard let file = env[ENV], !file.isEmpty else { return nil }
        return FakeEngine(spec: PythonJSON.read(URL(fileURLWithPath: file)) ?? .object([]), dictionary: dictionary)
    }

    /// The spec's `"cloud"` as the service's answer; nil without one.
    public static func cloudHeard(_ env: [String: String]) -> ((RecordingPaths, String) throws -> CloudTranscription.Outcome)? {
        guard let file = env[ENV], !file.isEmpty, let cloud = PythonJSON.read(URL(fileURLWithPath: file))?["cloud"],
              case .object = cloud else { return nil }
        return { _, _ in
            CloudTranscription.Outcome(segments: try (cloud["segments"]?.arrayValue ?? []).map { try Segment(json: $0) },
                                       language: cloud["language"]?.stringValue, sentSeconds: cloud["sent_seconds"]?.doubleValue ?? 0,
                                       model: cloud["model"]?.stringValue ?? "fake")
        }
    }

    private func entry(_ cmd: String, _ wav: URL) -> JSONValue? {
        spec[cmd]?[wav.lastPathComponent] ?? spec[cmd]?["*"]
    }

    private func failure(_ cmd: String) throws {
        guard let message = spec["fail"]?[cmd]?.stringValue else { return }
        if message.hasPrefix("models missing") { throw ModelsMissing(message) }
        throw WorkerError(message)
    }

    public func release() async { calls.append("release") }

    public func modelsReady() -> Bool { spec["models_ready"]?.truthy ?? true }

    /// "cohere" only when the spec says so (`"cohere_ready": true`): the other models with `modelsReady`.
    public func modelReady(_ name: String) -> Bool {
        name == "cohere" ? spec["cohere_ready"]?.truthy ?? false : modelsReady()
    }

    public func transcribe(wav: URL, model: String?, language: String?) async throws -> [Segment] {
        calls.append("transcribe \(wav.lastPathComponent)" + (model.map { " \($0)" } ?? "") + (language.map { " \($0)" } ?? ""))
        let key = model.map { spec["transcribe_\($0)"] != nil || spec["fail"]?["transcribe_\($0)"] != nil ? "transcribe_\($0)" : "transcribe" }
            ?? "transcribe"
        try failure(key)
        guard EngineAudio.holdsAudio(wav) else { return [] }
        succeeded.insert("transcribe")
        return try (entry(key, wav)?.arrayValue ?? []).map {
            var s = try Segment(json: $0)
            s.text = Py.strip(dictionary.apply(s.text))
            s.speaker = nil
            s.words = s.words.map { var w = $0; w.text = dictionary.apply(w.text); return w }
            return s
        }
    }

    public func transcribeWindow(_ samples: [Float]) async throws -> [Word] {
        try failure("transcribe_window")
        return try (spec["windows"]?.arrayValue ?? []).map {
            var w = try Word(json: $0)
            w.text = dictionary.apply(w.text)
            return w
        }
    }

    /// The spans asked for, by key, as a test checks them.
    public private(set) var embedded: [PyDict<[Range<Double>]>] = []

    public func embed(wav: URL, spans: PyDict<[Range<Double>]>) async throws -> PyDict<[Double]> {
        calls.append("embed \(wav.lastPathComponent)")
        try failure("embed")
        embedded.append(spans)
        succeeded.insert("embed")
        guard case .object(let fields)? = entry("embed", wav) else { return PyDict() }
        return PyDict(fields.compactMap { key, row in spans[key] == nil ? nil : (key, (row.arrayValue ?? []).compactMap(\.doubleValue)) })
    }

    public func diarize(wav: URL, maxSpeakers: Int?) async throws -> (turns: [SpeakerTurn], embeddings: PyDict<[Double]>) {
        calls.append("diarize \(wav.lastPathComponent)" + (maxSpeakers.map { " max_speakers=\($0)" } ?? ""))
        try failure("diarize")
        guard EngineAudio.holdsAudio(wav) else { return ([], PyDict()) }
        succeeded.insert("diarize")
        guard let found = entry("diarize", wav) else { return ([], PyDict()) }
        let turns = try (found["turns"]?.arrayValue ?? []).map { try SpeakerTurn(json: $0) }
        var embeddings = PyDict<[Double]>()
        if case .object(let fields)? = found["embeddings"] {
            for (label, row) in fields { embeddings[label] = (row.arrayValue ?? []).compactMap(\.doubleValue) }
        }
        return (Py.stableSorted(turns) { $0.start < $1.start }, embeddings)
    }
}
#endif
