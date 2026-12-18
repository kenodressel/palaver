// The final transcriber: Cohere Transcribe Nano after the meeting once it is here, Parakeet otherwise and when it
// fails; the live worker's Parakeet text transcribed again, and kept when that fails.
import Foundation
import Testing
import PalaverCore
import PalaverDomain
@testable import PalaverWorker

private func seg(_ start: Double, _ end: Double, _ text: String) -> String {
    #"{"start": \#(start), "end": \#(end), "text": "\#(text)", "speaker": null, "words": []}"#
}

private let BOTH = """
{"cohere_ready": true,
 "transcribe": {"mic.wav": [\(seg(0.5, 1.5, "Parakeet mic."))], "system.wav": [\(seg(2.0, 4.0, "Parakeet system."))]},
 "transcribe_cohere": {"mic.wav": [\(seg(0.5, 1.5, "Cohere mic."))], "system.wav": [\(seg(2.0, 4.0, "Cohere system."))]}}
"""

private func texts(_ paths: RecordingPaths) -> [String] {
    readJSON(paths.transcriptJson)?.arrayValue?.compactMap { $0["text"]?.stringValue } ?? []
}

private func meeting(_ h: Harness) throws -> RecordingPaths {
    try h.meeting(mic: track(10, loud: [(0.5, 1.5)]), system: track(10, loud: [(2.0, 4.0)], seed: 2))
}

/// What the live worker leaves: Parakeet's windows for both tracks, the system track marked "live".
private func liveText(_ paths: RecordingPaths) throws {
    try Pipeline.saveSegments(paths.systemSegments, [Segment(start: 2, end: 4, text: "Live system.")])
    try Pipeline.saveSegments(paths.micSegments, [Segment(start: 0.5, end: 1.5, text: "Live mic.", speaker: "Timo")])
    try TranscriptionMarker.write(paths, track: "system", info: [("engine", .string("live"))])
}

@Suite(.serialized) struct FinalTranscriberTests {
    @Test func cohereTranscribesBothTracksWithTheLanguageHeard() async throws {
        let t = Temp(); defer { t.remove() }
        let h = Harness(t)
        let paths = try meeting(h)
        try Data("de\n".utf8).write(to: paths.language)
        let engine = fake(BOTH)
        #expect(try await Pipeline.process(paths.folder, h.setup(engine), notes: false) == 0)
        #expect(Array(engine.calls.prefix(2)) == ["transcribe system.wav cohere de", "transcribe mic.wav cohere de"])
        #expect(Set(texts(paths)) == ["Cohere mic.", "Cohere system."])
        #expect(readJSON(paths.transcription)?["system"]?["model"] == .string("cohere-nano"))
    }

    @Test func withoutItsFilesParakeetTranscribes() async throws {
        let t = Temp(); defer { t.remove() }
        let h = Harness(t)
        let paths = try meeting(h)
        let engine = fake(BOTH.replacingOccurrences(of: #""cohere_ready": true"#, with: #""cohere_ready": false"#))
        #expect(try await Pipeline.process(paths.folder, h.setup(engine), notes: false) == 0)
        #expect(Array(engine.calls.prefix(2)) == ["transcribe system.wav", "transcribe mic.wav"])
        #expect(Set(texts(paths)) == ["Parakeet mic.", "Parakeet system."])
        #expect(readJSON(paths.transcription)?["system"]?["model"] == .string("parakeet"))
    }

    @Test func parakeetChosenInConfigNeverAsksCohere() async throws {
        let t = Temp(); defer { t.remove() }
        let h = Harness(t)
        let paths = try meeting(h)
        try liveText(paths)
        let engine = fake(BOTH)
        var setup = h.setup(engine)
        setup.config.transcriber = "parakeet"
        #expect(try await Pipeline.process(paths.folder, setup, notes: false) == 0)
        #expect(!engine.calls.contains { $0.hasPrefix("transcribe") })  // the live text is final
        #expect(Set(texts(paths)) == ["Live mic.", "Live system."])
        #expect(readJSON(paths.transcription)?["system"]?["engine"] == .string("local"))
    }

    @Test func cohereFailingFallsBackToParakeetAndSaysSo() async throws {
        let t = Temp(); defer { t.remove() }
        let h = Harness(t)
        let paths = try meeting(h)
        let engine = fake(BOTH.replacingOccurrences(of: #""cohere_ready": true,"#,
                                                    with: #""cohere_ready": true, "fail": {"transcribe_cohere": "decoder blew up"},"#))
        #expect(try await Pipeline.process(paths.folder, h.setup(engine), notes: false) == 0)
        #expect(Array(engine.calls.prefix(4)) == ["transcribe system.wav cohere", "transcribe system.wav",
                                                  "transcribe mic.wav cohere", "transcribe mic.wav"])
        #expect(Set(texts(paths)) == ["Parakeet mic.", "Parakeet system."])
        #expect(readJSON(paths.transcription)?["system"]?["model"] == .string("parakeet"))
        #expect(events(paths).filter { $0 == "final_transcriber_failed" }.count == 2)
    }

    @Test func liveTextIsTranscribedAgain() async throws {
        let t = Temp(); defer { t.remove() }
        let h = Harness(t)
        let paths = try meeting(h)
        try liveText(paths)
        let engine = fake(BOTH)
        #expect(try await Pipeline.process(paths.folder, h.setup(engine), notes: false) == 0)
        #expect(Array(engine.calls.prefix(2)) == ["transcribe system.wav cohere", "transcribe mic.wav cohere"])
        #expect(Set(texts(paths)) == ["Cohere mic.", "Cohere system."])
        let marker = readJSON(paths.transcription)?["system"]
        #expect(marker?["engine"] == .string("local") && marker?["model"] == .string("cohere-nano"))
        #expect(h.said.contains("Transcribing again with Cohere Transcribe (the live text was a first pass)"))
        // Done once: a second run keeps what Cohere wrote.
        try FileManager.default.removeItem(at: paths.transcriptJson)
        let again = fake(BOTH)
        #expect(try await Pipeline.process(paths.folder, h.setup(again), notes: false) == 0)
        #expect(!again.calls.contains { $0.hasPrefix("transcribe") })
    }

    @Test func liveTextStaysWhenTranscribingAgainFails() async throws {
        let t = Temp(); defer { t.remove() }
        let h = Harness(t)
        let paths = try meeting(h)
        try liveText(paths)
        let engine = fake(#"{"cohere_ready": true, "fail": {"transcribe": "no GPU", "transcribe_cohere": "no GPU"}}"#)
        #expect(try await Pipeline.process(paths.folder, h.setup(engine), notes: false) == 0)
        #expect(Set(texts(paths)) == ["Live mic.", "Live system."])
        #expect(readJSON(paths.transcription)?["system"]?["engine"] == .string("local"))
        #expect(h.said.contains { $0.hasPrefix("Transcribing the system track again failed") })
        #expect(h.said.contains { $0.hasPrefix("Transcribing the mic track again failed") })
    }
}
