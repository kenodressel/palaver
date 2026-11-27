// Recognize Speakers Again: the speakers of a finished meeting are worked out afresh. The diarizer may have been told
// too few voices (the calendar's invitees, #21, while more people joined or two calls ran into one recording), and
// then everyone on the call's side is one lane, named by a voice that happened to be nearest. The user's own names
// stay: each goes with its voice and is given again to the new lane with that voice (as names given while recording
// are). Everything else that hangs on the old lanes — the voice bank's names, merges, removals, the transcript built
// on them and the notes from it — is moved aside (into a folder of the meeting, nothing is deleted) and `process`
// makes it again, without the calendar's limit.
import Foundation
import PalaverCore

public enum SpeakersRedo {
    /// Why the speakers can't be recognized again.
    public struct Refusal: Error, CustomStringConvertible {
        public let description: String
    }

    public static let NO_AUDIO = "The audio of this meeting is gone, so its speakers can't be recognized again."

    /// The files that hang on the old lanes, moved aside.
    static func derived(_ p: RecordingPaths) -> [URL] {
        [p.systemTurns, p.speakerEmbeddings, p.speakers, p.speakersAuto, p.speakersIgnored, p.speakersInferred,
         p.speakersRejected, p.speakersUnknown, p.speakersMerged, p.speakersLines, p.speakersShared, p.speakersLive,
         p.transcriptJson, p.transcriptMd, p.notes]
    }

    /// Whether the user asked for this meeting's speakers again: then its system track is diarized without a limit.
    public static func asked(_ paths: RecordingPaths) -> Bool {
        FileManager.default.fileExists(atPath: paths.speakersRedo.path)
    }

    /// Moves the files on the old lanes into `.speakers-<when>/`, keeps the names the user gave as names with their
    /// voices (speakers_live.json) and marks the meeting (speakers_redo.json). `process` does the rest. Returns the
    /// folder the old files went to.
    @discardableResult
    public static func prepare(_ paths: RecordingPaths, now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: paths.systemWav.path) else { throw Refusal(description: NO_AUDIO) }
        return try StoreLock.meeting(paths) {
            let kept = try namedVoices(paths)
            let stamp = Py.isoNow(timespec: "seconds", now: now).replacingOccurrences(of: ":", with: "-")
            let aside = paths.folder.appendingPathComponent(".speakers-\(stamp)", isDirectory: true)
            try fm.createDirectory(at: aside, withIntermediateDirectories: true)
            for url in derived(paths) where fm.fileExists(atPath: url.path) {
                try fm.moveItem(at: url, to: aside.appendingPathComponent(url.lastPathComponent))
            }
            if !kept.isEmpty {
                try PythonJSON.write(.array(kept), to: paths.speakersLive, indent: nil, ensureAscii: false)
            }
            try PythonJSON.write(.object([("asked_at", .string(Py.isoNow(timespec: "seconds", now: now))),
                                          ("before", .string(aside.lastPathComponent))]),
                                 to: paths.speakersRedo, indent: 2, ensureAscii: false)
            return aside
        }
    }

    /// The names the user gave (speakers.json, a merged lane's name going with the lane it was merged into) and those
    /// given while recording, each with its voice: `[{"name", "embedding"}]`, one per name.
    static func namedVoices(_ paths: RecordingPaths) throws -> [JSONValue] {
        var out: [JSONValue] = []
        var seen = Set<ScalarKey>()
        let names = try Speakers.loadSpeakerNames(paths)
        if !names.isEmpty, case .object(let voices)? = PythonJSON.read(paths.speakerEmbeddings) {
            let voice = PyDict(voices.map { ($0.0, $0.1) })
            let merges = Speakers.loadMerges(paths)
            for (label, name) in names where !Py.strip(name).isEmpty {
                guard let v = voice[merges[label] ?? label] ?? voice[label], !v.isNull else { continue }
                if seen.insert(ScalarKey(name)).inserted {
                    out.append(.object([("name", .string(name)), ("embedding", v)]))
                }
            }
        }
        for n in Speakers.loadLiveNames(paths) {
            guard case .string(let name)? = n["name"], seen.insert(ScalarKey(name)).inserted else { continue }
            out.append(n)
        }
        return out
    }
}
