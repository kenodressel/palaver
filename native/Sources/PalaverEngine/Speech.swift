import FluidAudio
import Foundation

// MARK: - Words and sentences (pure, no model)

public struct Word: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double
    public var confidence: Double

    public init(text: String, start: Double, end: Double, confidence: Double) {
        self.text = text; self.start = start; self.end = end; self.confidence = confidence
    }

    /// A negative confidence means unknown (`unknownConfidence`): the reply leaves it out.
    var json: [String: Any] {
        confidence < 0 ? ["text": text, "start": start, "end": end]
            : ["text": text, "start": start, "end": end, "confidence": confidence]
    }
}

/// A token's confidence when its recognizer has none worth keeping.
let unknownConfidence: Float = -1

public struct Segment: Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String
    public var words: [Word]

    var json: [String: Any] {
        ["start": start, "end": end, "text": text, "words": words.map(\.json)]
    }
}

/// Joins SentencePiece tokens into words: a leading "▁" (or space) starts a
/// word, anything else extends the previous one. A word is as sure as its
/// least sure piece, rounded to 3 decimals. Mirrors `_words_from_tokens` in
/// `palaver/transcriber.py`.
public func words(from tokens: [TokenTiming]) -> [Word] {
    let marks = CharacterSet(charactersIn: "▁ ")
    var out: [Word] = []
    for t in tokens {
        let confidence = (Double(t.confidence) * 1000).rounded(.toNearestOrEven) / 1000
        if t.token.hasPrefix("▁") || t.token.hasPrefix(" ") || out.isEmpty {
            let text = t.token.trimmingCharacters(in: marks)
            if text.isEmpty { continue }
            out.append(Word(text: text, start: t.startTime, end: t.endTime, confidence: confidence))
        } else {
            out[out.count - 1].text += t.token
            out[out.count - 1].end = t.endTime
            out[out.count - 1].confidence = min(out[out.count - 1].confidence, confidence)
        }
    }
    return out
}

private func hasLetterOrDigit(_ s: String) -> Bool {
    s.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
}

/// Word-start marks: FluidAudio prefixes a word's first piece with a space
/// (SentencePiece itself uses "▁"); both count.
private func hasSpace(_ t: TokenTiming) -> Bool { t.token.contains(" ") || t.token.contains("▁") }
private func plain(_ t: TokenTiming) -> String { t.token.replacingOccurrences(of: "▁", with: " ") }

/// Groups tokens into segments exactly like parakeet-mlx's
/// `tokens_to_sentences`, as Palaver uses it today: a sentence closes after a
/// token that (a) holds ! ? 。 ？ ！, or holds "." and is the last token or is
/// followed by a word start; (b) is followed by a pause of at least `gap`
/// seconds; or (c) ends `maxDuration` or more after the sentence's first
/// token (so a sentence may run slightly past it). Then Palaver's rule: a
/// sentence with no letter or digit (orphaned punctuation) is attached to the
/// previous segment, text and last word, and the previous end stays.
public func sentences(_ tokens: [TokenTiming], gap: Double = 1.0, maxDuration: Double = 15.0) -> [Segment] {
    var groups: [[TokenTiming]] = []
    var current: [TokenTiming] = []
    for (i, t) in tokens.enumerated() {
        current.append(t)
        let isLast = i == tokens.count - 1
        let punctuation = ["!", "?", "。", "？", "！"].contains { t.token.contains($0) }
            || (t.token.contains(".") && (isLast || hasSpace(tokens[i + 1])))
        let pause = !isLast && tokens[i + 1].startTime - t.endTime >= gap
        let tooLong = t.endTime - current[0].startTime >= maxDuration
        if punctuation || pause || tooLong {
            groups.append(current)
            current = []
        }
    }
    if !current.isEmpty { groups.append(current) }

    var out: [Segment] = []
    for g in groups {
        let ws = words(from: g)
        if ws.isEmpty { continue }
        let text = g.map(plain).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.isEmpty, !hasLetterOrDigit(text) {
            out[out.count - 1].text += text
            out[out.count - 1].words[out[out.count - 1].words.count - 1].text += text
            continue
        }
        out.append(Segment(start: g.first!.startTime, end: g.last!.endTime, text: text, words: ws))
    }
    return out
}

// MARK: - Models folder

/// Where the models live and whether each is ready. The one source of truth
/// for `hello` and `prepare`.
public struct ModelStore: Sendable {
    /// `<home>/Library/Application Support/palaver/models/fluidaudio`, the home being `PALAVER_HOME` when it is set
    /// (as every Swift executable takes it). In a debug test process PALAVER_HOME is required, so a test never
    /// reaches the user's real models folder (PalaverCore's TestIsolation; this target does not depend on it).
    public static var defaultDirectory: URL {
        let env = ProcessInfo.processInfo.environment
        #if DEBUG
        let name = ProcessInfo.processInfo.processName
        let testing = name == "swiftpm-testing-helper" || name == "xctest" || Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }
        if testing && (env["PALAVER_HOME"] ?? "").isEmpty {
            fatalError("ModelStore.defaultDirectory: PALAVER_HOME is not set in a test; run make engine-test or make swift-test")
        }
        #endif
        let home = env["PALAVER_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Library/Application Support/palaver/models/fluidaudio")
    }

    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    /// Folder of the speech model (FluidAudio's repo folder name for Parakeet v3).
    var asrDirectory: URL { directory.appendingPathComponent(AsrModels.defaultCacheDirectory(for: .v3).lastPathComponent) }
    static let diarizerFolder = "speaker-diarization"
    var diarizerDirectory: URL { directory.appendingPathComponent(Self.diarizerFolder) }

    /// The final transcriber after a meeting (Cohere Transcribe 2.0 Nano, with word timestamps): FluidAudio's own
    /// folder for the repo, `cohere-transcribe-2.0-nano/q8`.
    static let cohereRepo = Repo.cohereTranscribe2NanoCoreml
    var cohereDirectory: URL { directory.appendingPathComponent(Self.cohereRepo.folderName) }

    /// Every model the engine knows. `required` are the ones without which nothing runs (Parakeet, also the live
    /// windows', and the diarizer); `cohere` is the better transcriber after the meeting, used once it is here.
    public static let names = ["asr", "diarizer", "cohere"]
    public static let required = ["asr", "diarizer"]

    public func isReady(_ name: String) -> Bool {
        switch name {
        case "asr":
            return AsrModels.modelsExist(at: asrDirectory, version: .v3)
        case "diarizer":
            let files = ["Segmentation.mlmodelc", "Embedding.mlmodelc", "FBank.mlmodelc",
                         "PldaRho.mlmodelc", "plda-parameters.json"]
            return files.allSatisfy {
                FileManager.default.fileExists(atPath: diarizerDirectory.appendingPathComponent($0).path)
            }
        case "cohere":
            return ModelNames.CohereTranscribe.requiredModelsWithWordTimestamps.allSatisfy {
                FileManager.default.fileExists(atPath: cohereDirectory.appendingPathComponent($0).path)
            }
        default:
            return false
        }
    }

    public func readiness() -> [String: Bool] {
        Dictionary(uniqueKeysWithValues: Self.names.map { ($0, isReady($0)) })
    }
}

// MARK: - Recognizer

/// Turns 16 kHz mono samples into token timings, times from the first sample. `language` ("de", "en", …; nil:
/// detect) is a hint a recognizer may ignore (Parakeet has no language setting).
public protocol Recognizer: Sendable {
    func recognize(_ samples: [Float]) async throws -> [TokenTiming]
    func recognize(_ samples: [Float], language: String?) async throws -> [TokenTiming]
}

extension Recognizer {
    public func recognize(_ samples: [Float], language: String?) async throws -> [TokenTiming] {
        try await recognize(samples)
    }
}

/// Parakeet v3 through FluidAudio.
public final class ParakeetRecognizer: Recognizer, @unchecked Sendable {
    private let manager: AsrManager
    init(manager: AsrManager) { self.manager = manager }

    public func recognize(_ samples: [Float]) async throws -> [TokenTiming] {
        // A fresh decoder state per call: calls are independent.
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(samples, decoderState: &state)
        return result.tokenTimings ?? []
    }
}

/// Cohere Transcribe 2.0 Nano through FluidAudio: the whole file in one call (35 s windows, stitched), verbatim
/// (fillers kept, as Parakeet writes them). Its token timings are one per word ("▁" + the word), so `words(from:)`
/// and `sentences` take them as they take Parakeet's. Their confidence (the mean CTC posterior of the word's labels)
/// underflows to 0 for every word in FluidAudio 0.18.7 (the alignment head's logits reach ±2000), so it is left out:
/// unknown, not unsure.
public final class CohereRecognizer: Recognizer, @unchecked Sendable {
    private let models: CoherePipeline.LoadedModels
    private let pipeline = CoherePipeline()
    init(models: CoherePipeline.LoadedModels) { self.models = models }

    public func recognize(_ samples: [Float]) async throws -> [TokenTiming] {
        try await recognize(samples, language: nil)
    }

    public func recognize(_ samples: [Float], language: String?) async throws -> [TokenTiming] {
        let result = try await pipeline.transcribeLong(
            audio: samples, models: models, language: language.flatMap(CohereAsrConfig.Language.init(rawValue:)),
            transcriptMode: .verbatim)
        guard let tokens = result.tokenTimings else {
            throw EngineError("cohere: no word timings (\(result.alignmentError ?? "the alignment heads did not load"))")
        }
        return tokens.map {
            TokenTiming(token: $0.token, tokenId: $0.tokenId, startTime: $0.startTime, endTime: $0.endTime,
                        confidence: unknownConfidence)
        }
    }
}

/// Less audio than this (50 ms at 16 kHz) holds no word: no model call.
let minSamples = 800
/// FluidAudio refuses less than 0.3 s (`ASRConstants.minimumRequiredSamples`),
/// so shorter audio is padded with silence at the end; word times don't move.
let modelMinSamples = 4_800

/// `samples` ready for the model, or nil when there is too little audio to bother.
func preparedForModel(_ samples: [Float]) -> [Float]? {
    if samples.count < minSamples { return nil }
    if samples.count >= modelMinSamples { return samples }
    return samples + [Float](repeating: 0, count: modelMinSamples - samples.count)
}

/// Segments of a WAV (or a slice of it); `[]` without a model call when it holds too little audio.
public func transcribeFile(_ url: URL, start: Int?, end: Int?, language: String? = nil,
                           with recognizer: Recognizer) async throws -> [Segment] {
    let samples = try readWav(url, start: start, end: end)
    guard let ready = preparedForModel(samples) else { return [] }
    return sentences(try await recognizer.recognize(ready, language: language))
}

// MARK: - Commands

final class SpeechEngine: @unchecked Sendable {
    let store: ModelStore
    private let makeRecognizer: (() async throws -> Recognizer)?
    private let makeCohere: (() async throws -> Recognizer)?
    private var recognizer: Recognizer?
    private var cohere: Recognizer?

    init(store: ModelStore, recognizer: (() async throws -> Recognizer)?, cohere: (() async throws -> Recognizer)? = nil) {
        self.store = store
        self.makeRecognizer = recognizer
        self.makeCohere = cohere
    }

    /// Parakeet, loaded on first use and kept. Never downloads: that is `prepare`'s job.
    func loadedRecognizer() async throws -> Recognizer {
        if let r = recognizer { return r }
        let r: Recognizer
        if let make = makeRecognizer {
            r = try await make()
        } else {
            guard store.isReady("asr") else { throw EngineError("models missing: asr") }
            r = try await Self.offline { try await self.loadParakeet(directory: self.store.asrDirectory) }
        }
        recognizer = r
        return r
    }

    /// Cohere Transcribe Nano, loaded on first use and kept. Never downloads.
    func loadedCohere() async throws -> Recognizer {
        if let r = cohere { return r }
        let r: Recognizer
        if let make = makeCohere {
            r = try await make()
        } else {
            guard store.isReady("cohere") else { throw EngineError("models missing: cohere") }
            r = try await Self.offline { try await self.loadCohere() }
        }
        cohere = r
        return r
    }

    /// A load must never download: that is `prepare`'s job.
    private static func offline<T>(_ load: () async throws -> T) async rethrows -> T {
        let was = ModelHub.offlineMode
        ModelHub.offlineMode = true
        defer { ModelHub.offlineMode = was }
        return try await load()
    }

    private func loadParakeet(directory: URL) async throws -> Recognizer {
        let models = try await AsrModels.load(from: directory, version: .v3)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        return ParakeetRecognizer(manager: manager)
    }

    private func loadCohere() async throws -> Recognizer {
        let dir = store.cohereDirectory
        let models = try await CoherePipeline.loadModels(encoderDir: dir, decoderDir: dir, vocabDir: dir,
                                                         model: .transcribe2Nano, wordTimestamps: true)
        guard models.alignment != nil else { throw EngineError("models missing: cohere (its word timestamp heads)") }
        return CohereRecognizer(models: models)
    }

    func prepare(_ requested: Any?, emit: Emitter) async throws -> [String: Any] {
        var names = ModelStore.names
        if let requested {
            guard let list = requested as? [String] else { throw EngineError("prepare: models must be an array of names") }
            names = list
        }
        if let bad = names.first(where: { !ModelStore.names.contains($0) }) {
            throw EngineError("unknown model: \(bad)")
        }
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        for name in names {
            let report: ProgressHandler = { p in
                let phase: String
                switch p.phase {
                case .listing, .downloading: phase = "downloading"
                case .compiling: phase = "compiling"
                }
                emit.progress(p.fractionCompleted, phase: phase)
            }
            switch name {
            case "asr":
                try await AsrModels.download(to: store.asrDirectory, version: .v3, progressHandler: report)
                if recognizer == nil {  // already loaded: nothing to reload
                    emit.progress(0, phase: "loading")
                    recognizer = try await loadParakeet(directory: store.asrDirectory)
                    emit.progress(1, phase: "loading")
                }
            case "cohere":
                try await ModelHub.download(ModelStore.cohereRepo, to: store.directory, progressHandler: report)
                if cohere == nil {  // the first load compiles it for the Neural Engine: done here, not after a meeting
                    emit.progress(0, phase: "loading")
                    cohere = try await loadCohere()
                    emit.progress(1, phase: "loading")
                }
            default:  // diarizer: loading downloads and compiles what is missing
                _ = try await OfflineDiarizerModels.load(from: store.directory, progressHandler: report)
            }
        }
        return ["ready": names.filter { store.isReady($0) }]
    }

    /// `model`: "parakeet" (the default) or "cohere"; `language` ("de", "en", …) a hint for Cohere, nil: detect.
    func transcribe(_ args: [String: Any]) async throws -> [String: Any] {
        guard let wav = args["wav"] as? String else { throw EngineError("transcribe needs a wav path") }
        let start = try optionalInt(args["start"], "start"), end = try optionalInt(args["end"], "end")
        if let start, start < 0 { throw EngineError("start must not be negative") }
        if let start, let end, end < start { throw EngineError("end must not be before start") }
        let model = try optionalString(args["model"], "model") ?? "parakeet"
        guard ["parakeet", "cohere"].contains(model) else { throw EngineError("unknown model: \(model)") }
        let language = try optionalString(args["language"], "language")
        let url = URL(fileURLWithPath: wav)
        // Check the file before the model, so a bad path says so even without models.
        guard FileManager.default.fileExists(atPath: url.path) else { throw EngineError("no such file: \(wav)") }
        let r = model == "cohere" ? try await loadedCohere() : try await loadedRecognizer()
        let segments = try await transcribeFile(url, start: start, end: end, language: language, with: r)
        return ["segments": segments.map(\.json), "model": model]
    }

    /// The live worker's windows: always Parakeet (fast, made for short windows).
    func transcribeWindow(_ args: [String: Any]) async throws -> [String: Any] {
        guard let b64 = args["pcm"] as? String, let data = Data(base64Encoded: b64), data.count % 4 == 0 else {
            throw EngineError("transcribe_window needs pcm: base64 of float32 little-endian samples")
        }
        let samples: [Float] = data.withUnsafeBytes { raw in
            (0..<data.count / 4).map { Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) }
        }
        guard let ready = preparedForModel(samples) else { return ["words": [Any]()] }
        let r = try await loadedRecognizer()
        return ["words": words(from: try await r.recognize(ready)).map(\.json)]
    }
}

/// A string argument, or nil when absent or empty; anything else is an error.
func optionalString(_ value: Any?, _ name: String) throws -> String? {
    guard let value, !(value is NSNull) else { return nil }
    guard let text = value as? String else { throw EngineError("\(name) must be a string") }
    return text.isEmpty ? nil : text
}

/// An integer argument, or nil when absent; anything else is an error.
func optionalInt(_ value: Any?, _ name: String) throws -> Int? {
    guard let value, !(value is NSNull) else { return nil }
    // JSONSerialization gives NSNumber: reject booleans and non-integral numbers.
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
          n.doubleValue == n.doubleValue.rounded(), abs(n.doubleValue) < 1e15 else {
        throw EngineError("\(name) must be an integer sample index")
    }
    return n.intValue
}
