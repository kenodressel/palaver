import Foundation
import Testing
@testable import PalaverCore

private final class FakeAXNode: AXNode {
    let attributes: [String: String]
    let listAttributes: [String: [String]]
    let kids: [FakeAXNode]

    init(_ attributes: [String: String] = [:], lists: [String: [String]] = [:], _ kids: [FakeAXNode] = []) {
        self.attributes = attributes
        self.listAttributes = lists
        self.kids = kids
    }

    func string(_ attribute: String) -> String? { attributes[attribute] }
    func strings(_ attribute: String) -> [String] {
        if let list = listAttributes[attribute] { return list }
        return attributes[attribute]?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
    }
    func children() -> [AXNode] { kids }
}

private func micButton() -> FakeAXNode {
    FakeAXNode(["AXRole": "AXButton", "AXDOMIdentifier": "microphone-button", "AXDescription": "Mute mic"])
}

private func tile(_ name: String, speaking: Bool) -> FakeAXNode {
    let borderClasses = speaking
        ? ["fui-Flex", "vdi-frame-occlusion", "___1vvhwjq"]
        : ["fui-Flex", "___dv8x4j0", "f1429bq1"]
    return FakeAXNode(["AXRole": "AXMenuItem", "AXDescription": "\(name), Context menu is available"], [
        FakeAXNode(["AXRole": "AXGroup"]),
        FakeAXNode(["AXRole": "AXGroup"]),
        FakeAXNode(["AXRole": "AXGroup"], [
            FakeAXNode(["AXRole": "AXGroup"], lists: ["AXDOMClassList": ["fui-Flex", "vdi-occlusion"]]),
        ]),
        FakeAXNode(["AXRole": "AXGroup", "AXSubrole": "AXEmptyGroup"], lists: ["AXDOMClassList": borderClasses]),
    ])
}

private final class FakeActiveSpeakerReader: ActiveSpeakerReader {
    var reading: ActiveSpeakerReading = .noWindow
    func read() -> ActiveSpeakerReading { reading }
}

private final class TestClock: @unchecked Sendable {
    var now: Double = 100.0
    var logs: [String] = []
}

@Suite struct TeamsActiveSpeakerTests {
    @Test func readsHighlightedRemoteTilesAndSkipsSilentAndSelfView() {
        let selfTile = FakeAXNode(
            ["AXRole": "AXMenuItem", "AXDescription": "Myself video, Anna Lindqvist, Unmuted, Has context menu"],
            [FakeAXNode(["AXRole": "AXGroup"], lists: ["AXDOMClassList": ["vdi-frame-occlusion"]])]
        )
        let window = FakeAXNode(["AXRole": "AXWindow", "AXTitle": "Weekly sync | Microsoft Teams"], [
            micButton(),
            selfTile,
            tile("Ben Weiss", speaking: true),
            tile("Anna Huber", speaking: false),
            tile("Valerie (Guest)", speaking: true),
        ])
        let speakers = TeamsActiveSpeaker.read(windows: [window])
        #expect(speakers == ["Ben Weiss", "Valerie"])
    }

    @Test func combinesMainAndCompactCallWindows() {
        let compact = FakeAXNode(["AXRole": "AXWindow", "AXTitle": "Meeting compact view | Microsoft Teams"], [
            micButton(),
            tile("Ben Weiss", speaking: true),
        ])
        let main = FakeAXNode(["AXRole": "AXWindow", "AXTitle": "Sync | Microsoft Teams"], [
            micButton(),
            tile("Ben Weiss", speaking: false),
            tile("Anna Huber", speaking: true),
        ])
        #expect(TeamsActiveSpeaker.read(windows: [compact, main]) == ["Ben Weiss", "Anna Huber"])
    }

    @Test func ignoresNonCallWindowAndChat() {
        let chat = FakeAXNode(["AXRole": "AXGroup", "AXDOMIdentifier": "chat-pane-list"], [
            tile("Carla", speaking: true),
        ])
        let callWin = FakeAXNode(["AXRole": "AXWindow", "AXTitle": "Sync | Microsoft Teams"], [micButton(), chat])
        #expect(TeamsActiveSpeaker.read(windows: [callWin]) == [])

        let noMic = FakeAXNode(["AXRole": "AXWindow", "AXTitle": "Calendar | Microsoft Teams"], [
            tile("Ben Weiss", speaking: true),
        ])
        #expect(TeamsActiveSpeaker.read(windows: [noMic]) == nil)
    }

    @Test func watcherRecordsIntervalsAndFlushesOnStop() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("palaver-active-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let reader = FakeActiveSpeakerReader()
        let state = TestClock()
        let watcher = ActiveSpeakerWatcher(app: "teams", reader: reader, folder: dir,
                                           clock: { state.now }, poll: nil, log: { state.logs.append($0) })
        watcher.start()

        state.now = 102.0
        reader.reading = .speakers(["Ben Weiss"])
        watcher.check()

        state.now = 110.5
        reader.reading = .speakers(["Anna Huber"])
        watcher.check()

        state.now = 115.0
        watcher.stop()

        let spans = ActiveSpeakerWatcher.load(dir.appendingPathComponent(ActiveSpeakerWatcher.fileName))
        #expect(spans == [
            ActiveSpeakerSpan(name: "Ben Weiss", start: 2.0, end: 10.5),
            ActiveSpeakerSpan(name: "Anna Huber", start: 10.5, end: 15.0),
        ])
        #expect(state.logs == ["following Teams' active speaker highlights"])
    }

    @Test func watcherUpdatesLiveNowFileAndRemovesItOnStop() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("palaver-active-live-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let reader = FakeActiveSpeakerReader()
        let state = TestClock()
        let history = dir.appendingPathComponent(ActiveSpeakerWatcher.fileName)
        let nowFile = dir.appendingPathComponent(ActiveSpeakerWatcher.nowFileName)
        let watcher = ActiveSpeakerWatcher(app: "teams", reader: reader, folder: dir,
                                           clock: { state.now }, wall: { 1000.0 + state.now }, poll: nil,
                                           log: { state.logs.append($0) })
        watcher.start()

        state.now = 102.0
        reader.reading = .speakers(["Ben Weiss"])
        watcher.check()

        state.now = 105.0  // heartbeat refreshes `at`
        watcher.check()

        let live = ActiveSpeakerWatcher.loadLive(history: history, nowFile: nowFile, now: 1105.0)
        #expect(live.current == ["Ben Weiss"])
        #expect(live.spans == [ActiveSpeakerSpan(name: "Ben Weiss", start: 2.0, end: 5.0)])
        #expect(ActiveSpeakerWatcher.speaker(for: 2.5, end: 4.5, in: live.spans) == "Ben Weiss")
        // Before the next heartbeat (1.5 s later), `loadNow` projects `end` forward so newly settled lines still match.
        let projected = ActiveSpeakerWatcher.loadLive(history: history, nowFile: nowFile, now: 1106.5)
        #expect(ActiveSpeakerWatcher.speaker(for: 5.1, end: 6.3, in: projected.spans) == "Ben Weiss")
        // Stale now file is ignored
        #expect(ActiveSpeakerWatcher.loadLive(history: history, nowFile: nowFile, now: 1200.0).current.isEmpty)

        watcher.stop()
        #expect(!FileManager.default.fileExists(atPath: nowFile.path))
    }

    @Test func largeNonCallWindowNeverStarvesCallWindow() {
        let hugeCalendar = FakeAXNode(
            ["AXRole": "AXWindow", "AXTitle": "Calendar | Microsoft Teams"],
            (0..<40).map { _ in FakeAXNode(["AXRole": "AXGroup"], (0..<100).map { _ in FakeAXNode(["AXRole": "AXGroup"]) }) }
        )
        let callWin = FakeAXNode(["AXRole": "AXWindow", "AXTitle": "Weekly sync | Microsoft Teams"], [
            micButton(),
            tile("Ben Weiss", speaking: true),
        ])
        #expect(TeamsActiveSpeaker.read(windows: [hugeCalendar, callWin], maxElements: 500) == ["Ben Weiss"])
    }
}
