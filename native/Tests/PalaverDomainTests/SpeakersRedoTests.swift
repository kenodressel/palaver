// Recognize Speakers Again: the old lanes' files go aside (nothing deleted), the user's names stay with their voices,
// and the meeting is marked so `process` diarizes without the calendar's limit.
import Foundation
import PalaverCore
import Testing
@testable import PalaverDomain

@Suite struct SpeakersRedoTests {
    /// A finished meeting whose call side came out as two lanes: one the user named (and merged a third into), one
    /// the voice bank named wrongly; with a transcript and notes built on them.
    private func finished(_ m: SpeakerMeeting) {
        try! Data(count: 100).write(to: m.paths.systemWav)
        m.write(m.paths.systemTurns, SpeakerMeeting.turns([("SPEAKER_00", 0, 10), ("SPEAKER_01", 10, 20), ("SPEAKER_02", 20, 30)]))
        m.write(m.paths.speakerEmbeddings, .object([
            ("SPEAKER_00", .array([.double(1), .double(0)])), ("SPEAKER_01", .array([.double(0), .double(1)])),
            ("SPEAKER_02", .array([.double(0.9), .double(0.1)]))]))
        m.write(m.paths.speakers, .object([("SPEAKER_02", .string("Carla"))]))
        m.write(m.paths.speakersMerged, .object([("SPEAKER_02", .string("SPEAKER_00"))]))
        m.write(m.paths.speakersAuto, .object([("SPEAKER_01", .object([("name", .string("Bernd")), ("similarity", .double(0.75))]))]))
        m.write(m.paths.transcriptJson, .array([SpeakerMeeting.line("Carla", 0, 10, "Hallo.")]))
        m.write(m.paths.notes, .object([("summary", .string("Bernd said hello."))]))
    }

    @Test func theOldLanesGoAsideTheUsersNamesStayWithTheirVoices() throws {
        let m = SpeakerMeeting(); defer { m.remove() }
        finished(m)
        #expect(!SpeakersRedo.asked(m.paths))

        let aside = try SpeakersRedo.prepare(m.paths)

        #expect(SpeakersRedo.asked(m.paths))
        for url in [m.paths.systemTurns, m.paths.speakerEmbeddings, m.paths.speakers, m.paths.speakersMerged,
                    m.paths.speakersAuto, m.paths.transcriptJson, m.paths.notes] {
            #expect(!FileManager.default.fileExists(atPath: url.path))  // made again by `process`
            #expect(FileManager.default.fileExists(atPath: aside.appendingPathComponent(url.lastPathComponent).path))
        }
        #expect(FileManager.default.fileExists(atPath: m.paths.systemWav.path))  // the audio stays, of course
        // Carla's lane was merged into SPEAKER_00: her name goes with that voice. The bank's wrong guess does not stay.
        #expect(m.read(m.paths.speakersLive) == .array([
            .object([("name", .string("Carla")), ("embedding", .array([.double(1), .double(0)]))])]))
        #expect(m.read(m.paths.speakersRedo)?["before"] == .string(aside.lastPathComponent))
    }

    @Test func theNamesComeBackOnTheNewLaneWithTheirVoice() throws {
        let m = SpeakerMeeting(); defer { m.remove() }
        finished(m)
        try SpeakersRedo.prepare(m.paths)
        // `process` diarizes again: now three voices, the old SPEAKER_00 voice is the new SPEAKER_01.
        m.write(m.paths.speakerEmbeddings, .object([
            ("SPEAKER_00", .array([.double(0), .double(1)])), ("SPEAKER_01", .array([.double(1), .double(0)])),
            ("SPEAKER_02", .array([.double(-1), .double(0)]))]))
        #expect(try Speakers.adoptLiveNames(m.paths) == PyDict([("SPEAKER_01", "Carla")]))
    }

    @Test func withoutTheAudioThereIsNothingToRecognize() throws {
        let m = SpeakerMeeting(); defer { m.remove() }
        finished(m)
        try FileManager.default.removeItem(at: m.paths.systemWav)
        #expect(throws: SpeakersRedo.Refusal.self) { try SpeakersRedo.prepare(m.paths) }
        #expect(FileManager.default.fileExists(atPath: m.paths.speakers.path))  // nothing moved
        #expect(!SpeakersRedo.asked(m.paths))
    }
}
