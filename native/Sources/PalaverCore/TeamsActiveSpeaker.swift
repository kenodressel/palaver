// Who Teams highlights as speaking (Accessibility): each remote participant's video tile in new Teams is an
// AXMenuItem whose label starts with their name ("Ben Weiss, Context menu is available"), and whose
// border-overlay child carries the DOM class "vdi-frame-occlusion" while their active-speaker highlight is on.
// Both the main call window and the compact view expose the same structure.
//
// While a Teams call is recorded, `ActiveSpeakerWatcher` polls the call window and:
// - appends finished stretches to `active-speaker.jsonl` (`{"name", "start", "end"}` in seconds since start),
// - keeps `active-speaker-now.json` updated with who is highlighted right now (for live transcript attribution).
//
// To avoid putting continuous AX IPC load on Teams, `AXTeamsActiveSpeaker` caches the discovered participant
// tiles and their border-overlay elements: routine polls only read `AXDOMClassList` on those few cached elements
// (a few milliseconds), and re-scan the call window periodically (every 5 s) or when a cached element goes stale.
// Without Accessibility (the permission the mute already uses: nothing is asked here), nothing is written.
import AppKit
import ApplicationServices
import Foundation

/// Who Teams currently highlights as speaking.
public enum ActiveSpeakerReading: Equatable, Sendable {
    /// Names highlighted right now (empty when nobody is highlighted).
    case speakers([String])
    /// No Teams call window found right now.
    case noWindow
    /// Palaver may not use Accessibility.
    case notTrusted
}

public protocol ActiveSpeakerReader: AnyObject {
    func read() -> ActiveSpeakerReading
}

/// One stretch during which Teams highlighted a person as speaking, in seconds since the recording started.
public struct ActiveSpeakerSpan: Equatable, Sendable {
    public var name: String
    public var start: Double
    public var end: Double

    public init(name: String, start: Double, end: Double) {
        self.name = name
        self.start = start
        self.end = end
    }
}

/// How Teams' active-speaker highlights are read from its Accessibility tree.
public enum TeamsActiveSpeaker {
    /// DOM class Teams puts on the tile's border overlay while its active-speaker highlight is visible.
    public static let activeClass = "vdi-frame-occlusion"
    /// Per-window element budget so a large non-call window (Chat/Calendar) can never starve the call window.
    public static let maxElementsPerWindow = 3_000

    /// Self-view tile prefixes (never a remote speaker).
    private static let selfPrefixes = ["myself", "me,", "mein video", "ich selbst"]

    /// Window title prefixes that belong to non-call Teams main windows (checked last so call windows come first).
    private static let nonCallTitlePrefixes = [
        "calendar |", "chat |", "activity |", "calls |", "teams |",
        "kalender |", "aktivität |", "anrufe |",
    ]

    /// A remote participant's name from a video tile's label ("Ben Weiss, Context menu is available"),
    /// or nil for the user's own tile or any non-person control.
    public static func tileName(_ label: String) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if selfPrefixes.contains(where: { lower.hasPrefix($0) }) { return nil }
        return TeamsCallWindow.personName(trimmed)
    }

    /// Whether a window title looks like Teams' main non-call window (Chat, Calendar, Activity).
    static func isLikelyNonCallWindow(_ windowTitle: String?) -> Bool {
        guard let lower = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !lower.isEmpty else {
            return false
        }
        return nonCallTitlePrefixes.contains { lower.hasPrefix($0) }
    }

    /// Orders call windows (and compact views) ahead of main Chat/Calendar windows.
    static func prioritized(_ windows: [AXNode]) -> [AXNode] {
        let likelyCall = windows.filter { !isLikelyNonCallWindow($0.string("AXTitle")) }
        let likelyOther = windows.filter { isLikelyNonCallWindow($0.string("AXTitle")) }
        return likelyCall + likelyOther
    }

    /// Whether a tile has a border-overlay descendant carrying `activeClass` (depth at most 2).
    static func hasActiveHighlight(_ tile: AXNode) -> Bool {
        for child in tile.children() {
            if child.strings("AXDOMClassList").contains(activeClass) { return true }
            for grand in child.children() {
                if grand.strings("AXDOMClassList").contains(activeClass) { return true }
            }
        }
        return false
    }

    /// Names currently highlighted as speaking across any Teams call window (holding the mic button),
    /// or nil when no call window is present.
    public static func read(windows: [AXNode], maxElements: Int = maxElementsPerWindow,
                            deadline: Double = .infinity,
                            now: () -> Double = { ProcessInfo.processInfo.systemUptime }) -> [String]? {
        var foundCall = false
        var active: [String] = []
        for window in prioritized(windows) {
            if now() >= deadline { break }
            var seen = 0
            var hasMic = false
            var windowActive: [String] = []
            var queue: [AXNode] = [window], next = 0
            while next < queue.count, seen < maxElements, now() < deadline {
                let e = queue[next]
                next += 1
                seen += 1
                if e.string("AXDOMIdentifier") == AXTeamsMuteButton.domId { hasMic = true }
                if TeamsCallWindow.skipped(e) { continue }
                if e.string("AXRole") == "AXMenuItem",
                   let label = TeamsCallWindow.label(e),
                   let name = tileName(label) {
                    if hasActiveHighlight(e),
                       !windowActive.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                        windowActive.append(name)
                    }
                    continue  // never descend further into a participant tile
                }
                queue.append(contentsOf: e.children())
            }
            if hasMic {
                foundCall = true
                for name in windowActive where !active.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                    active.append(name)
                }
            }
        }
        return foundCall ? active : nil
    }
}

/// Teams' active-speaker highlights through the Accessibility API, with element caching so routine polls only
/// touch the participant tiles' border elements instead of walking the whole tree on every tick.
public final class AXTeamsActiveSpeaker: ActiveSpeakerReader, @unchecked Sendable {
    public static let walkSeconds = 0.5
    /// Per-window time cap so a large non-call window (Chat/Calendar/Channel) cannot burn the full deadline.
    public static let perWindowSeconds = 0.25
    /// Re-scan the call window(s) this often to pick up participants who joined, left, or moved views.
    public static let refreshSeconds = 5.0
    /// Minimum wait between full scans when no call window was found.
    public static let missingRetrySeconds = 2.0

    private struct CachedTile {
        let name: String
        let tile: AXUIElement
        /// Border-overlay child candidates (depth <= 2 `AXGroup`s, checked directly for `AXDOMClassList`).
        let overlays: [AXUIElement]
    }

    private let lock = NSLock()
    private var enabledPids: Set<pid_t> = []
    private var cachedMic: AXUIElement?
    private var cachedTiles: [CachedTile] = []
    private var lastScan: Double = -.infinity

    public init() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), AXTeamsMuteButton.timeout)
    }

    public func read() -> ActiveSpeakerReading {
        guard AXIsProcessTrusted() else { return .notTrusted }
        return lock.withLock { readLocked() }
    }

    private func readLocked() -> ActiveSpeakerReading {
        let now = ProcessInfo.processInfo.systemUptime
        // Fast path: check cached mic button + cached tile overlays directly (a handful of AX calls).
        if let mic = cachedMic, now - lastScan < Self.refreshSeconds,
           AXTeamsMuteButton.label(mic) != nil,
           let fast = readCachedTiles() {
            return .speakers(fast)
        }
        // When no call window was found recently, back off before walking again.
        if cachedMic == nil, now - lastScan < Self.missingRetrySeconds {
            return .noWindow
        }
        lastScan = now
        return scanAndCache(deadline: now + Self.walkSeconds)
    }

    /// Reads `AXDOMClassList` on the cached tile overlays. Returns nil if any cached tile or overlay went stale.
    private func readCachedTiles() -> [String]? {
        var active: [String] = []
        for entry in cachedTiles {
            // Confirm the tile is still alive and still belongs to this participant.
            guard let label = AXTeamsMuteButton.label(entry.tile),
                  let currentName = TeamsActiveSpeaker.tileName(label),
                  currentName.caseInsensitiveCompare(entry.name) == .orderedSame else {
                return nil
            }
            var highlighted = false
            for overlay in entry.overlays {
                guard let classes = Self.classList(overlay) else { return nil }  // stale overlay element: re-scan
                if classes.contains(TeamsActiveSpeaker.activeClass) {
                    highlighted = true
                    break
                }
            }
            if highlighted, !active.contains(where: { $0.caseInsensitiveCompare(entry.name) == .orderedSame }) {
                active.append(entry.name)
            }
        }
        return active
    }

    private func scanAndCache(deadline: Double) -> ActiveSpeakerReading {
        var windows: [AXUIElement] = []
        for id in AXTeamsMuteButton.bundleIds {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                let root = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetMessagingTimeout(root, AXTeamsMuteButton.timeout)
                if enabledPids.insert(app.processIdentifier).inserted {
                    AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                    AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
                }
                var value: CFTypeRef?
                if AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &value) == .success,
                   let list = value as? [AXUIElement] {
                    windows += list
                }
            }
        }
        // Prioritize likely call windows ahead of Chat/Calendar windows.
        let ordered = windows.filter { !TeamsActiveSpeaker.isLikelyNonCallWindow(AXTeamsMuteButton.string($0, kAXTitleAttribute as String)) }
            + windows.filter { TeamsActiveSpeaker.isLikelyNonCallWindow(AXTeamsMuteButton.string($0, kAXTitleAttribute as String)) }

        var foundMic: AXUIElement?
        var tiles: [CachedTile] = []
        var active: [String] = []

        for window in ordered {
            let windowStart = ProcessInfo.processInfo.systemUptime
            if windowStart >= deadline { break }
            let windowDeadline = min(deadline, windowStart + Self.perWindowSeconds)
            var seen = 0
            var windowMic: AXUIElement?
            var windowTiles: [CachedTile] = []
            var queue: [AXUIElement] = [window], next = 0
            while next < queue.count, seen < TeamsActiveSpeaker.maxElementsPerWindow,
                  ProcessInfo.processInfo.systemUptime < windowDeadline {
                let e = queue[next]
                next += 1
                seen += 1
                let (role, domId) = Self.roleAndDomId(e)
                if domId == AXTeamsMuteButton.domId {
                    windowMic = e
                }
                if let role, TeamsCallWindow.skippedRoles.contains(role) { continue }
                if let domId = domId?.lowercased(),
                   TeamsCallWindow.skippedIds.contains(where: { domId.contains($0) }) { continue }

                if role == "AXMenuItem",
                   let label = AXTeamsMuteButton.label(e),
                   let name = TeamsActiveSpeaker.tileName(label) {
                    var overlays: [AXUIElement] = []
                    for c in Self.children(e) {
                        if AXTeamsMuteButton.string(c, kAXRoleAttribute as String) == "AXGroup" {
                            overlays.append(c)
                        }
                        for g in Self.children(c) {
                            if AXTeamsMuteButton.string(g, kAXRoleAttribute as String) == "AXGroup" {
                                overlays.append(g)
                            }
                        }
                    }
                    if !overlays.isEmpty {
                        windowTiles.append(CachedTile(name: name, tile: e, overlays: overlays))
                    }
                    continue
                }
                queue.append(contentsOf: Self.children(e))
            }
            if let windowMic {
                if foundMic == nil { foundMic = windowMic }
                tiles.append(contentsOf: windowTiles)
                for entry in windowTiles {
                    if entry.overlays.contains(where: { (Self.classList($0) ?? []).contains(TeamsActiveSpeaker.activeClass) }),
                       !active.contains(where: { $0.caseInsensitiveCompare(entry.name) == .orderedSame }) {
                        active.append(entry.name)
                    }
                }
            }
        }
        cachedMic = foundMic
        cachedTiles = foundMic != nil ? tiles : []
        return foundMic != nil ? .speakers(active) : .noWindow
    }

    /// Fetches `AXRole` and `AXDOMIdentifier` in a single AX IPC call.
    private static func roleAndDomId(_ e: AXUIElement) -> (role: String?, domId: String?) {
        var values: CFArray?
        let attrs = [kAXRoleAttribute as String, "AXDOMIdentifier"] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(e, attrs, [], &values) == .success,
              let list = values as? [AnyObject], list.count >= 2 else { return (nil, nil) }
        return (list[0] as? String, list[1] as? String)
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    /// Returns the element's `AXDOMClassList`, `[]` when the element has no class list, or `nil` when the element
    /// itself is no longer valid (so callers know to re-scan).
    private static func classList(_ e: AXUIElement) -> [String]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(e, "AXDOMClassList" as CFString, &value)
        if err == .attributeUnsupported || err == .noValue { return [] }
        guard err == .success else { return nil }
        if let list = value as? [String] { return list }
        if let s = value as? String { return s.split(whereSeparator: \.isWhitespace).map(String.init) }
        return []
    }
}

/// Polls Teams' active-speaker highlights during a recording and appends finished stretches to `active-speaker.jsonl`,
/// while keeping `active-speaker-now.json` updated for live transcript attribution.
public final class ActiveSpeakerWatcher: @unchecked Sendable {
    public static let fileName = "active-speaker.jsonl"
    public static let nowFileName = "active-speaker-now.json"
    public static let pollSeconds = 0.5
    /// How often `active-speaker-now.json` is refreshed while someone stays highlighted (keeps `at` and `updated_at` fresh).
    public static let nowHeartbeatSeconds = 2.0
    /// `active-speaker-now.json` older than this is treated as stale (no one currently highlighted).
    public static let nowStaleSeconds = 10.0

    private let app: String
    private let reader: ActiveSpeakerReader
    private let file: URL
    private let nowFile: URL
    private let clock: @Sendable () -> Double
    private let wall: @Sendable () -> Double
    private let log: @Sendable (String) -> Void
    private let poll: Double?
    private let queue = DispatchQueue(label: "palaver.active-speaker", qos: .utility)
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var startedAt: Double?
    /// Lowercased name → (display name, stretch start in seconds since `startedAt`).
    private var open: [String: (name: String, start: Double)] = [:]
    private var lastNowKeys: [String] = []
    private var lastNowAt: Double = -.infinity
    private var told: Set<String> = []
    private var stopped = false

    /// `poll`: nil reads only on `check()` (tests).
    public init(app: String, reader: ActiveSpeakerReader, folder: URL,
                clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
                wall: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 },
                poll: Double? = ActiveSpeakerWatcher.pollSeconds,
                log: @escaping @Sendable (String) -> Void) {
        self.app = app
        self.reader = reader
        self.file = folder.appendingPathComponent(Self.fileName)
        self.nowFile = folder.appendingPathComponent(Self.nowFileName)
        self.clock = clock
        self.wall = wall
        self.poll = poll
        self.log = log
    }

    public func start() {
        lock.withLock {
            startedAt = clock()
            stopped = false
        }
        guard let poll else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + poll, repeating: poll, leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.check() }
        t.resume()
        lock.withLock { timer = t }
    }

    public func stop() {
        let t: DispatchSourceTimer? = lock.withLock {
            stopped = true
            let t = timer
            timer = nil
            let at = elapsedLocked()
            let spans = closeAllLocked(at: at)
            lastNowKeys = []
            write(spans)
            unlink(nowFile.path)
            return t
        }
        t?.cancel()
    }

    /// One look at the call window (on the watcher's queue; tests call it).
    public func check() {
        let isStopped = lock.withLock { stopped }
        if isStopped { return }
        switch reader.read() {
        case .notTrusted:
            let (t, shouldLog): (DispatchSourceTimer?, Bool) = lock.withLock {
                guard !stopped else { return (nil, false) }
                let t = timer
                timer = nil
                return (t, told.insert("trust").inserted)
            }
            t?.cancel()
            if shouldLog {
                log("Palaver may not use Accessibility: active speakers aren't read from \(appName) call window")
            }
        case .noWindow:
            lock.withLock {
                guard !stopped else { return }
                let at = elapsedLocked()
                let hadOpen = !lastNowKeys.isEmpty
                lastNowKeys = []
                let flushed = closeAllLocked(at: at)
                write(flushed)
                if hadOpen { writeNow(open: [], at: at) }
            }
        case .speakers(let names):
            let shouldLog: Bool = lock.withLock {
                guard !stopped else { return false }
                let at = elapsedLocked()
                var current: [String: String] = [:]
                for name in names { current[name.lowercased()] = name }
                var closed: [ActiveSpeakerSpan] = []
                for (key, entry) in open where current[key] == nil {
                    if at > entry.start {
                        closed.append(ActiveSpeakerSpan(name: entry.name, start: entry.start, end: at))
                    }
                    open.removeValue(forKey: key)
                }
                for (key, name) in current where open[key] == nil {
                    open[key] = (name: name, start: at)
                }
                write(closed)
                let keys = open.keys.sorted()
                if keys != lastNowKeys || (!keys.isEmpty && at - lastNowAt >= Self.nowHeartbeatSeconds) {
                    lastNowKeys = keys
                    lastNowAt = at
                    let live = open.values.map { ActiveSpeakerSpan(name: $0.name, start: $0.start, end: max(at, $0.start)) }
                        .sorted { ($0.start, $0.name) < ($1.start, $1.name) }
                    writeNow(open: live, at: at)
                }
                return !names.isEmpty && told.insert("active").inserted
            }
            if shouldLog {
                log("following \(appName) active speaker highlights")
            }
        }
    }

    private var appName: String { app == "teams" ? "Teams'" : app.capitalized + "'s" }

    private func elapsedLocked() -> Double {
        let base = startedAt ?? clock()
        return max(0, clock() - base)
    }

    private func closeAllLocked(at: Double) -> [ActiveSpeakerSpan] {
        var closed: [ActiveSpeakerSpan] = []
        for (_, entry) in open {
            if at > entry.start {
                closed.append(ActiveSpeakerSpan(name: entry.name, start: entry.start, end: at))
            }
        }
        open.removeAll()
        return closed.sorted { ($0.start, $0.name) < ($1.start, $1.name) }
    }

    private func once(_ key: String, _ text: String) {
        let first = lock.withLock { told.insert(key).inserted }
        if first { log(text) }
    }

    private func write(_ spans: [ActiveSpeakerSpan]) {
        guard !spans.isEmpty else { return }
        var text = ""
        for span in spans {
            let start = (span.start * 100).rounded() / 100
            let end = (span.end * 100).rounded() / 100
            guard end > start else { continue }
            text += JSONLines.object([("name", span.name), ("start", start), ("end", end)]) + "\n"
        }
        guard !text.isEmpty else { return }
        let fd = Darwin.open(file.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }
        _ = text.utf8CString.withUnsafeBufferPointer { Darwin.write(fd, $0.baseAddress, $0.count - 1) }
    }

    private func writeNow(open: [ActiveSpeakerSpan], at: Double) {
        let items: [[String: Any]] = open.map {
            ["name": $0.name, "start": ($0.start * 100).rounded() / 100]
        }
        let object: [String: Any] = [
            "open": items,
            "at": (at * 100).rounded() / 100,
            "updated_at": (wall() * 100).rounded() / 100,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        let tmp = nowFile.appendingPathExtension("tmp")
        guard (try? data.write(to: tmp)) != nil else { return }
        _ = rename(tmp.path, nowFile.path)
    }

    /// Reads finished spans from `active-speaker.jsonl`, ignoring malformed lines; empty when missing.
    public static func load(_ url: URL) -> [ActiveSpeakerSpan] {
        guard let data = FileManager.default.contents(atPath: url.path),
              let content = String(data: data, encoding: .utf8) else { return [] }
        var out: [ActiveSpeakerSpan] = []
        for raw in content.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty,
                  let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let name = obj["name"] as? String, !name.isEmpty,
                  let start = (obj["start"] as? NSNumber)?.doubleValue,
                  let end = (obj["end"] as? NSNumber)?.doubleValue,
                  start.isFinite, end.isFinite, end > start else { continue }
            out.append(ActiveSpeakerSpan(name: name, start: start, end: end))
        }
        return out
    }

    /// Reads currently highlighted speakers from `active-speaker-now.json` if fresh; empty when missing or stale.
    /// Projects `end` forward by `now - updated_at` so newly opened spans cover lines settled before the next heartbeat.
    public static func loadNow(_ url: URL, now: Double = Date().timeIntervalSince1970,
                               staleAfter: Double = nowStaleSeconds) -> [ActiveSpeakerSpan] {
        guard let data = FileManager.default.contents(atPath: url.path),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let updated = (obj["updated_at"] as? NSNumber)?.doubleValue,
              let at = (obj["at"] as? NSNumber)?.doubleValue,
              updated.isFinite, at.isFinite, now - updated <= staleAfter,
              let items = obj["open"] as? [[String: Any]] else { return [] }
        let projectedAt = at + max(0, now - updated)
        var out: [ActiveSpeakerSpan] = []
        for item in items {
            guard let name = item["name"] as? String, !name.isEmpty,
                  let start = (item["start"] as? NSNumber)?.doubleValue, start.isFinite else { continue }
            out.append(ActiveSpeakerSpan(name: name, start: start, end: max(projectedAt, start)))
        }
        return out
    }

    /// Combines finished spans (`active-speaker.jsonl`) and currently open spans (`active-speaker-now.json`).
    public static func loadLive(history: URL, nowFile: URL, now: Double = Date().timeIntervalSince1970,
                                staleAfter: Double = nowStaleSeconds) -> (spans: [ActiveSpeakerSpan], current: [String]) {
        let open = loadNow(nowFile, now: now, staleAfter: staleAfter)
        return (spans: load(history) + open, current: open.map(\.name))
    }

    /// Dominant highlighted speaker overlapping `[start, end]` (at least `minOverlap` s and > 50% of matched time).
    public static func speaker(for start: Double, end: Double, in spans: [ActiveSpeakerSpan],
                               minOverlap: Double = 0.1) -> String? {
        guard end > start, !spans.isEmpty else { return nil }
        var totals: [String: (name: String, seconds: Double)] = [:]
        for span in spans {
            let overlap = min(end, span.end) - max(start, span.start)
            guard overlap > 0 else { continue }
            let key = span.name.lowercased()
            if let existing = totals[key] {
                totals[key] = (existing.name, existing.seconds + overlap)
            } else {
                totals[key] = (span.name, overlap)
            }
        }
        guard !totals.isEmpty else { return nil }
        let ranked = totals.values.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
        let best = ranked[0]
        let sum = ranked.reduce(0.0) { $0 + $1.seconds }
        guard best.seconds >= minOverlap, sum > 0, best.seconds / sum > 0.5 else { return nil }
        return best.name
    }
}
