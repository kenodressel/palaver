# Palaver

Aus dem Palaver wird ein Plan. Palaver is a meeting notetaker for the Mac
that runs on the Mac. It records your Microsoft Teams calls and Slack
huddles by itself, writes down who said what, and turns the call into notes:
a summary, the topics, decisions and next steps with their owners. The
recording, the transcript and the notes stay on your Mac.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/kenodressel/palaver/master/install.sh | sh
```

macOS 15 or later on Apple Silicon. Palaver opens its window and a setup
assistant that downloads the models you choose (about 9.3 GB in all) and asks
for the microphone and system audio; updates come through the app. To start Palaver at
login and get the `palaver` command in `~/.local/bin`:

```bash
curl -fsSL https://raw.githubusercontent.com/kenodressel/palaver/master/install.sh | sh -s -- --autostart --cli
```

More in [Requirements](#requirements) and [What the installer puts where](#what-the-installer-puts-where).

![Today in Palaver: the next meeting, what needs you, and the latest meetings](docs/images/today.png)

## Why Palaver

- **Private.** Speech recognition, speaker detection and the notes all run
  on your Mac, with local models. Nothing goes to a cloud unless you choose
  a cloud service for a feature yourself.
- **Automatic.** A Teams call or a Slack huddle starts a recording, and the
  end of the call stops it. No bot joins your meeting, and nobody has to
  invite anything.
- **Notes you can use.** Soon after the call, the meeting has its
  transcript, a summary, the topics in order, decisions and next steps with
  owners.
- **It knows who spoke.** Each voice gets a lane. Name a voice once and
  Palaver recognizes it in your next meetings.
- **Organized for you.** Meetings are sorted into projects (a customer, an
  initiative, a topic), people are grouped by organization, and everything
  is searchable.

Palaver was called meeting-transcribe until October 2026; its settings move
to the new folders at the first start.

## What you get

![A meeting: who spoke when, the summary, decisions and next steps](docs/images/meeting.png)

- **Today.** Your start page: the call being recorded, the next meeting in
  your calendar with what led up to it, what needs you (an unnamed voice, a
  project to confirm), and the latest meetings.
- **Automatic recording.** Teams calls and Slack huddles, each with its own
  switch. Palaver notices a call when Teams or Slack uses the microphone,
  so it needs no access to your Teams or Slack account. Muting yourself
  does not end the recording.
- **Record by hand.** "Start Recording" in the window or "Start recording
  now" in the menu bar records anything else: a meeting in the room, a
  phone call on speaker, a call in another app.
- **Live transcript.** Palaver can transcribe during the call (recommended
  with 24 GB of memory or more): open a meeting while it records and the
  transcript builds up, about a minute behind. After the call a more accurate
  model (Cohere Transcribe) writes the final transcript, in about a minute
  for an hour-long call. With realtime transcription on (recommended for an
  M2 Pro, M3 or newer with 16 GB or more), the other side's words show up a
  few seconds after they are said.
- **Live assistant.** While a call is recorded, its page offers "Catch me
  up" (the last 5, 10 or 15 minutes in a few bullets), "Next steps so far"
  (next steps and decisions up to now) and a box for a question about what
  was said ("What was the number they mentioned?"), answered from the live
  transcript with short quotes and their times. It uses the model you chose
  for the notes in Settings → Language Model (a cloud model or Claude keeps
  the Mac free during the call) and runs only when you click, never on its
  own. A meeting kept on this Mac never goes to the cloud: there it uses the
  local model, and asks you first. The answers stay with the call and are
  not part of the notes.
- **Notes.** Title, a one-line summary, the topics in the order they came
  up, decisions, and next steps with owners. Written by a local language
  model (Gemma 4 12B) in the meeting's language, German or English. Your own
  notes from the Notes tab (text and screenshots) go into them too.
- **Note templates.** A 1:1, a customer call, an interview, a workshop or a
  stand-up gets the sections it needs ("Interview": candidate, strengths,
  concerns, recommendation). Picked from the calendar title or the series,
  changed with "Template: … ▾" above the notes; your own in Settings → Note
  Templates.
- **Transcript.** Without filler words and stutters. Click a line to hear
  it, fix a word by hand, or cut a recording in two where one call ran into
  the next.
- **Who spoke when.** One lane per speaker. Type a name, or take a
  suggestion: an invitee from the calendar, a voice Palaver knows, or a name
  the conversation reveals ("Hi Timo"). With the calendar and a few
  meetings, many voices name themselves, and Palaver says why it thinks so.
  When one lane holds two people, click the speaker of a line and say who
  it really was; Palaver goes on to that speaker's next line.
- **Calendar.** Palaver matches a recording to the event in the macOS
  Calendar app (any account added there, such as Microsoft 365 or Google):
  the meeting gets the event's title and invitees. Read-only, on this Mac.
  Turn off a calendar that holds no meetings, like a personal one, in
  Settings → Calendar: Palaver then never suggests, prepares or links its
  events.
  A Teams call that no event matches (an invite from outside the company)
  takes its title from the call window, and the people shown there as hints
  for the voices (with the Accessibility permission the mute already uses;
  never the chat). Link a recording to a recurring event by hand once, or
  have the same call title twice, and Palaver remembers the series: the next
  recordings join it by themselves, and keep its name if the calendar loses
  the event (⋯ → Stop Linking This Series undoes it).
- **Series.** Put a meeting into a series of your own (⋯ → Add to Series…,
  a new one by typing its name), move it to another or take it out. A
  series' page (its chip under the date, or ⌘K) lists its meetings, newest
  first: rename it, give it a project ("Contoso"), merge two series of the
  same meeting, or delete it (the meetings stay). It remembers the note
  template you chose for it. The search knows `series:` and `project:`.
- **Projects.** Meetings join the project they clearly belong to: the same
  people, title words or customer. Otherwise the notes model suggests one.
  Rename, merge and correct projects; a meeting you take out stays out.
- **People.** Everyone you meet, with their organization from their email
  domain: "Timo Strauß (KLOUD)".
- **Search.** Across all notes and transcripts, by words and by meaning
  (⌘K for search and commands, ⌘F in a meeting).
- **Glossary.** Names and terms the transcription gets wrong, differently
  each time. Palaver suggests fixes, and you accept or reject them.
- **Coach.** How you talked in a meeting compared with what is usual for
  you: talk share, monologues, pace, filler words, questions and
  interruptions. Optional quiet nudges during a call, as notifications
  without sound. Only your own speech is analyzed.
- **Review.** Step through finished meetings one by one: confirm the
  project, name the speakers, check the notes.
- **Share a meeting.** Export a meeting as a .zip and send it to a
  colleague, who imports it into their Palaver. The zip also holds the
  meeting as Markdown (`meeting.md`), readable without Palaver.
- **Markdown.** Save as Markdown in a meeting's ⋯ menu puts its notes and
  transcript in one .md file in Downloads. Settings → Storage → Markdown
  folder keeps every meeting as a Markdown file in a folder of your choice
  (an Obsidian vault, say), rewritten when the meeting changes.
- **Follow-ups.** Under a meeting's decisions and next steps, Draft Recap
  Email opens a new message in your mail app: addressed to the calendar
  event's invitees, written from the notes (summary, decisions, next steps
  and whose they are), in the meeting's language. Palaver never sends mail
  and has no access to your mail account; you edit and send the draft.
  "Add my next steps to Todoist" (or to a Notion to-do database) puts your
  own next steps there, with their due day when the step names one and the
  meeting they came from; the others' only when you include them. Nothing
  happens by itself: each is a button you press, each step goes once, and a
  meeting kept on this Mac sends no tasks. Set Todoist (its token stays in
  the Keychain) and the Notion database up in Settings → Follow-ups.
- **Dark mode.** The window follows your Mac's appearance.

![Notes in dark mode: decisions, next steps and the topics](docs/images/notes-dark.png)

![The transcript with speaker names and organizations](docs/images/transcript.png)

![Projects with their meetings and people](docs/images/projects.png)

## Requirements

- macOS 15 or later on Apple Silicon (M1 or later)
- About 0.2 GB of disk for the app, plus the models you choose
  in the setup assistant (speech and speaker models 1.1 GB, the notes model Gemma 4 12B 8.3 GB,
  search 0.45 GB: about 9.9 GB in all)
- For notes written on your Mac: enough memory for the notes model. It needs
  about 10 GB while it writes, up to 12 GB for a long meeting. The setup
  assistant says what your Mac can run and recommends the rest.

Nothing else: no Python, Homebrew, Hugging Face account or Notion.

## What the installer puts where

Options: `--autostart` starts Palaver at login, and `--cli` adds the
`palaver` command to `~/.local/bin`. The installer writes only into your home folder and changes no shell or
`PATH` setting:

| What | Where | Size | Downloaded |
|---|---|---|---|
| The app: the native Mac app, its window's server, pipeline, language model and speech engine, and the `palaver` command (no Python since 0.6) | `~/Applications/Palaver.app` | 53 MB download, 120 MB on disk | every release |
| The models, with your OK in the setup assistant | `~/Library/Application Support/palaver/models/` and `~/.cache/huggingface` | about 9.3 GB: speech and speakers 0.5, Gemma 4 12B 8.3, search 0.45 | once |

Sizes as Settings → Storage shows them (1 GB = 1024 MB); Finder counts
1000 MB to the GB and shows the models as about 10 GB. Palaver downloads
only the files it loads, at a fixed version of each model, so a new upload
of a model on Hugging Face is never downloaded next to the old one (for a
model downloaded with this version or later; an older download stays as it is).

Earlier versions downloaded models that are no longer used, and they stay
until you delete them in Settings → Storage: Qwen3 30B A3B (16 GB, the
second notes model; deleted at start unless config.toml still names it),
Parakeet MLX (2.3 GB) and Whisper (1.5 GB), the transcription models
before the speech engine, and a pyannote copy. With Gemma 4 12B that was up
to about 29 GB. Older versions of Hugging Face's download library could also
keep a download cache of up to 10 GB in `~/.cache/huggingface/xet`; Palaver
no longer lets it (it may belong to other apps too: delete it only if you
know no other app uses it). The Hugging Face cache is shared: models other
apps downloaded there are not Palaver's and don't show in Storage.

## First start

Open Palaver (`~/Applications/Palaver.app`). It lives in the menu bar; "Open
Meetings" (⌘M) opens its window.

1. **Setup assistant.** It looks at your Mac (chip, memory, free disk) and
   recommends the settings for it. It downloads the models it needs with
   your OK and shows the progress. An optional test recording checks that
   the microphone and the Mac's sound come through.
2. **Permissions.** macOS asks for **Microphone** and **System Audio
   Recording** under Palaver's name. Palaver does not need Screen Recording.
   You can also connect the **Calendar** (in the setup assistant or Settings
   → Calendar) for meeting titles and invitees.
3. **Your name.** It is how you show up in transcripts: lines from your
   microphone carry it.

`palaver doctor` (with `--cli`) checks the setup, permissions, models and
disk, and says how to fix what is missing.

## Using Palaver

**Recording.** Join a Teams call or a Slack huddle; the menu bar icon shows
🔴 while Palaver records. It stops a few seconds after the call ends. To
record anything else, click "Start Recording" in the window or "Start
recording now" in the menu bar menu. The menu has a switch each for Teams
calls and Slack huddles; with both off, automatic recording is paused.

The menu bar icon says what Palaver is doing: the icon alone while it waits,
🔴 while it records, ⏳ while it transcribes, ⏸ while automatic recording
is paused, ↑ when an update is ready.

**Speakers or headphones.** Both work, and you can switch during a call.
Palaver records your microphone and the Mac's sound as separate tracks and
removes the other side's voices from your microphone track, so they are not
transcribed twice.

**After the call.** The transcript comes first, the notes a little later.
A notification says when they are ready. Open the meeting from Today or
Meetings, name any voice Palaver did not know, and check the notes.

**Before a call.** The next meetings from your calendar are listed under
"Coming up". "Prepare" shows the meetings that led up to it, with their
summary and next steps. You can pick its project and write notes there in
advance.

**A meeting's ⋯ menu** has Export…, Save as Markdown, Keep on This Mac, Delete Audio… and
Move to Trash, among others. Most changes can be undone.

**Meetings from before Palaver (Notion AI meeting notes).** Claude can bring
them in, so they are searched, sorted into projects and asked about like
your recordings:

1. Set up Palaver's MCP server in Claude (`palaver mcp --install`, see
   [Optional: cloud services](#optional-cloud-services)), and connect
   Claude's Notion connector.
2. Ask Claude, e.g. "Import my Notion AI meeting notes from October into
   Palaver."
3. Claude reads each note with its Notion connector and hands it to
   Palaver's `import_meeting` tool: title, start, attendees, Notion's
   summary and the transcript. Or have Claude save them as JSON and run
   `palaver import notes.json`.

Each note becomes a meeting marked "Imported", with a link to the Notion
page. Notion's summary is its notes (no model rewrites them unless you ask),
the attendees are its people, and the projects' rules sort it. It has no
audio and no speaker names: the transcript is one "Unknown speakers" lane,
its times estimated. A note imported before, or a call Palaver recorded
itself, is not imported again. Imported meetings stay out of Review and
"Needs you"; `is:imported` in the search finds them.

This needs an active Claude subscription with the Notion connector. Why
through Claude: Notion's public API gives AI meeting notes only to
integrations in the same workspace, on a plan with AI meeting notes, and
only for meetings that integration's user attended, and an integration of
Palaver's own would have to be shared with every note page. Claude's Notion
connector reads them with your own access, so Palaver needs no Notion access
for this. It is a first step: a more general import (other sources, without
Claude) may come later.

## Privacy

- **On your Mac by default.** Recording, transcription, speaker detection,
  notes, projects and search all run locally. Recordings are in
  `~/Meetings/Recordings`, settings in `~/.config/palaver`.
- **What goes over the network:** the model downloads you agree to in the
  setup assistant, and the update check: one anonymous request for the
  latest release's `manifest.json` at start, every hour and when you open
  the window. Turn it off in Settings → Updates. Unless you turn off
  "Share anonymous usage numbers" (Settings → Updates or the setup
  assistant; on by default), also one small request once a day and after each update,
  while the update check is on: a random install id (made on this Mac; "New
  ID" replaces it), the Palaver version and the macOS version, nothing else.
  Settings shows it exactly as sent. The totals are on a public page linked
  there (the Worker in `stats/` keeps the id only as a salted hash and deletes
  daily rows after 90 days).
- **Cloud is opt-in, per feature.** Settings → Language Model and Settings →
  Transcription can use a cloud service instead of the local model (see
  below). Nothing goes to the cloud until you choose it, and nothing falls
  back to another service by itself. Settings shows what each feature sends
  where and lists every call to a cloud service.
- **Keep on This Mac.** A meeting marked so in its ⋯ menu is never sent to a
  cloud model or service, and Claude cannot read it through MCP.
- **Voices.** Voice samples are biometric data. They are stored only on this
  Mac, in `~/.config/palaver/voices/`, one file per person, and never
  uploaded. `palaver voices forget "Name"` deletes someone's voice. Your
  own voice, from your microphone in your ten latest calls, is kept in
  `~/.config/palaver/own-voice.json`: it tells you apart from the others
  when a call over a speaker or a meeting around the table is all on the
  microphone. Deleting the file removes it.
- **API keys** for cloud services live in the macOS login Keychain, never in
  a file.
- **Problem reports** are a zip on your Desktop that you send yourself;
  nothing is uploaded.

Recording other people may need their consent where you live. Tell the
people in your meetings that you take notes with Palaver.

## Optional: cloud services

You don't need any of these. Each one is off until you set it up.

- **Language model** (Settings → Language Model): write notes and sort
  projects with the Anthropic API, an OpenAI-compatible endpoint (OpenAI,
  your Azure OpenAI tenant, a company or self-hosted gateway) or the Claude
  Code CLI, chosen per feature. A meeting too long for the model is refused
  with a message, never cut short.
- **Transcription** (Settings → Transcription): AssemblyAI, Soniox (both on
  EU servers by default), Mistral Voxtral or an OpenAI-compatible endpoint.
  Only the Mac's sound (the other side) goes out, after the call; your
  microphone and who spoke when stay on this Mac. If the service fails, the
  meeting is transcribed on this Mac and a notification says so. What the
  service keeps is deleted there once the words are back. Settings shows the
  estimated cost this month.
- **Notion:** each meeting's transcript can be uploaded to a Notion page or
  database after the call (see [Advanced settings](#advanced-settings)).
  Settings → Notion names the workspace and the page or database uploads go
  to; an uploaded meeting links its Notion page ("In Notion", and Open in
  Notion in its ⋯ menu), and Upload to Notion (Again) there uploads it by
  hand. Changing the target leaves meetings uploaded before where they are.
- **Todoist and a Notion to-do database** (Settings → Follow-ups): a
  meeting's next steps, only when you press its button (see Follow-ups
  above). Each task carries the step, whose it is when it isn't yours, its
  due day and the meeting's title and date (and a link to its Notion page
  when it was uploaded there); nothing else of the meeting.
- **Claude (MCP):** `palaver mcp --install` lets Claude Code read your
  meetings, notes, projects, series and people (`--install --desktop` for
  Claude Desktop). It only reads, except `import_meeting`, which adds
  meetings from before Palaver when you ask (see
  [Using Palaver](#using-palaver)). The server is called "palaver" (it was "meetings" before
  0.6.6; the app renames that entry). Settings → Claude Access shows what
  Claude read.

## Storage, updates, uninstall

**Storage.** A meeting is about 350 MB of audio per hour plus its transcript
and notes. Settings → Storage shows what the meetings and the models take,
deletes the audio of transcribed meetings after 7, 14, 30 or 90 days (never,
by default), and deletes a notes model no longer chosen and the old
transcription models (Parakeet MLX, Whisper, pyannote) once a meeting went
through the speech engine. Delete Audio… in a
meeting's ⋯ menu deletes one meeting's audio: its transcript, notes and
speakers stay, but it can't be played or transcribed again.

**Updates.** Palaver looks for a new release at start, every hour and when
you open its window. "Check for Updates…" in the menu bar menu looks now. A
new release is announced once with a notification; until it is installed,
the menu bar shows ↑, the window shows "Update to (version)", and Settings
says what's new. Palaver downloads only what changed, checks it, and
installs at the next moment nothing records, transcribes or writes notes;
then it restarts. A failed update keeps the version you have and says why.
Running the install command again updates too.

**Uninstall.** Settings → Updates → Uninstall Palaver… asks first, then
removes the app, the login item and the `palaver` command; the
models only when ticked; your recordings, settings and voices only when
ticked. Or in a terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/kenodressel/palaver/master/install.sh | sh -s -- --uninstall [--models]
```

which keeps recordings, settings and data. Models downloaded from Hugging
Face stay in `~/.cache/huggingface`.

## Command line

With `--cli`, the `palaver` command does from a terminal what the app does,
and a little more:

```bash
palaver doctor                 # check the setup, say what to fix
palaver list                   # every recording and its state
palaver daemon status          # what the app does right now
palaver run <folder>           # transcribe, write notes (and upload) a recording
palaver voices                 # whose voices are stored
palaver voices forget "Valerie"  # delete someone's voice
palaver export <meeting>       # a meeting as a .zip for a colleague
palaver import <zip>           # a meeting a colleague exported
palaver import notes.json      # meeting notes from before Palaver (e.g. Notion's, saved by Claude)
palaver report create -m "…"   # a problem report on the Desktop
palaver mcp --install          # let Claude Code read your meetings
palaver --help                 # everything else
```

Recording and naming speakers are the app's: start a recording from the
menu bar icon, name speakers in the Meetings window. `palaver record` and
`palaver rename` of earlier versions say so.

## Advanced settings

Almost everything is in the window's Settings. A few things live in
`~/.config/palaver/config.toml` (optional; without it the defaults apply):

```toml
[user]
name = "Timo"

[recording]
output_dir = "~/Meetings/Recordings"  # where recordings go
slack = true                          # record Slack huddles (until changed in Settings)
grace_period_seconds = 5              # stop this long after the call ends
max_session_hours = 4                 # stop a recording after this long

[calendar]
enabled = true

[notion]
parent_page_id = "<your-parent-page-id>"  # with a token, meetings upload here
auto_sync = true                          # false: upload by hand (⋯ → Upload to Notion, or palaver sync <folder>)
```

For Notion, create an internal integration at notion.so/profile/integrations,
share a parent page with it, and put its token in `[notion] token = "…"` or
the `NOTION_TOKEN` environment variable. To file meetings as rows of a Notion
database, share the database with the integration and set `mode =
"database"` and `database_id`. Columns are matched by type and name, and only
those that exist are filled: the title, a date (`Date`/`Datum`), numbers for
duration (`Duration`/`Dauer`) and speakers (`Speakers`/`Teilnehmer`), and a
select `Source` (set to "Teams").

## Troubleshooting

**Something went wrong.** "Report a Problem…" (in the menu bar menu, ⌘K,
Settings, a meeting's ⋯ menu, or an error message) writes one zip to the
Desktop, `Palaver report <date>.zip`, and shows it in Finder: what you
wrote, versions, this Mac's setup, the settings without secrets, the logs,
and the chosen meeting (its audio only when ticked). Nothing is uploaded;
send it to whoever helps you.

**Nothing records when a call starts.** Check that "Record Teams calls
automatically" or "Record Slack huddles automatically" is on (Settings →
Recording, or the menu bar menu) and that automatic recording isn't paused.
`palaver doctor` checks the permissions.

**macOS asks for the permissions again after an update.** macOS remembers
them by the app's signature. Releases are signed with the same certificate
every time, so this should be rare; when the signature changed, Palaver asks
right after its restart, while it is idle, not in the middle of the next
call.

**Notes are missing or late.** Notes wait for enough free memory (about 14
GB for Gemma 4 12B). Settings → Memory shows what each part of Palaver uses.
"Rewrite notes" on the meeting writes them again.

**A name is spelled wrong in every meeting.** Add it to the Glossary, or
accept the Glossary's suggestion. The fix applies everywhere the transcript
is shown, searched or summarized.

**Two calls ended up in one recording.** Hover over the transcript line
where the second call starts and press ✂. "Join with the one before/after"
puts a split call back together.

## Contributing

Palaver is a native Mac app written in Swift (`native/`) — the menu bar app,
the Meetings window's server, the pipeline that records, transcribes and names
speakers, the language model that writes the notes, and the `palaver`
command — with the window's page in plain HTML, CSS and JavaScript (`web/`).
The repository's Python is developer tooling only: the end-to-end tests
(Playwright) and the release build. To build it from source, run the tests or
make a release, see [CONTRIBUTING.md](CONTRIBUTING.md).
Third-party licenses are in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
