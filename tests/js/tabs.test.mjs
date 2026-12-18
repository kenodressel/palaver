// A meeting's tabs: Summary (the generated notes, key "notes"), Timeline, Transcript, My notes, Coach; and which
// one a meeting opens on (web/logic.js).
import { test } from "node:test";
import assert from "node:assert/strict";

import { meetingTabs, meetingTab, TAB_LABELS } from "../../web/logic.js";

const ready = { status: "ready", notes: { summary: "…" }, my_notes_revision: "" };
const live = { status: "recording", live: { until: 60 }, notes: null, my_notes_revision: "" };

test("the tabs, in order; Timeline once there are lines, Coach once it records or is ready, Ask in a narrow live window", () => {
  assert.deepEqual(meetingTabs(ready), ["notes", "timeline", "transcript", "mine", "coach"]);
  assert.deepEqual(meetingTabs(live), ["notes", "transcript", "mine", "coach"]);  // the coach from what is transcribed so far
  assert.deepEqual(meetingTabs({ ...live, transcript: [{ start: 0 }] }), ["notes", "timeline", "transcript", "mine", "coach"]);
  assert.deepEqual(meetingTabs(live, { ask: true }), ["notes", "transcript", "mine", "coach", "ask"]);  // a narrow window
  assert.deepEqual(meetingTabs({ status: "processing" }), ["notes", "transcript", "mine"]);
  assert.deepEqual(meetingTabs(ready).map((t) => TAB_LABELS[t]), ["Summary", "Timeline", "Transcript", "My notes", "Coach"]);
});

test("a live meeting opens on its transcript", () => {
  assert.equal(meetingTab(live), "transcript");
  assert.equal(meetingTab({ ...live, my_notes_revision: "abc" }), "transcript");
  assert.equal(meetingTab({ status: "recording", notes: null, my_notes_revision: "" }), "transcript");  // its first minute
});

test("a ready meeting opens on its summary, or on my notes when there is no summary", () => {
  assert.equal(meetingTab(ready), "notes");
  assert.equal(meetingTab({ ...ready, my_notes_revision: "abc" }), "notes");
  assert.equal(meetingTab({ ...ready, notes: null, my_notes_revision: "abc" }), "mine");
  assert.equal(meetingTab({ ...ready, notes: null }), "notes");  // nothing yet: Write notes is there
});

test("the tab asked for (history, a link) wins when the meeting has it", () => {
  assert.equal(meetingTab(ready, { asked: "transcript" }), "transcript");
  assert.equal(meetingTab(ready, { asked: "mine" }), "mine");
  assert.equal(meetingTab(ready, { asked: "notes" }), "notes");  // an old entry: the Summary
  assert.equal(meetingTab(ready, { asked: "coach" }), "coach");
  assert.equal(meetingTab(live, { asked: "coach" }), "coach");  // the live coach
  assert.equal(meetingTab(ready, { asked: "nonsense" }), "notes");
});

test("a time to play opens the transcript; no tab carries over from the meeting before", () => {
  assert.equal(meetingTab(ready, { at: 15 }), "transcript");
  assert.equal(meetingTab(ready, { current: "coach" }), "notes");
  assert.equal(meetingTab(ready, { current: "timeline" }), "notes");
  assert.equal(meetingTab(ready, { asked: "timeline" }), "timeline");
});

test("chapters: the sections that say when they began, in time order, each up to the next", async () => {
  const { chaptersOf } = await import("../../web/logic.js");
  const m = { duration: 600, notes: { sections: [
    { heading: "B", start: 120, points: [] }, { heading: "A", start: 0, points: [{ text: "a" }] },
    { heading: "no time", points: [] }, { heading: "past the end", start: 700, points: [] }, { heading: "same", start: 120, points: [] }] } };
  assert.deepEqual(chaptersOf(m).map((c) => [c.heading, c.start, c.end]), [["A", 0, 120], ["B", 120, 600]]);
  assert.deepEqual(chaptersOf({ duration: 60, notes: { sections: [{ heading: "old notes", points: [] }] } }), []);
  assert.deepEqual(chaptersOf({ status: "processing" }), []);
});
