"""Today, the start page (UI spec, phase 2): the call being recorded, the
next meeting with its prep, what needs the user (answered in place, or all
in order in the review), the latest meetings; the strip and dot of a meeting
that needs something; the ⌘K palette, by keyboard."""

from datetime import datetime, timedelta

import re

import pytest

from playwright.sync_api import expect  # noqa: E402

from .helpers import cmd, expect_toast, goto, hash_of, heading, list_item, open_meeting, undo_in_toast  # noqa: E402
from .recordings import A, B, C, LIVE, live_part  # noqa: E402

pytestmark = pytest.mark.e2e


def _today(page):
    return page.locator("#main .today")


def _card(page, text):
    return page.locator("#main .need-card", has_text=text)


def _sheet(page, mid):
    """Today's sheet for a meeting: everything it needs, drafted, committed together by Looks good."""
    return page.locator(f'#main .need-card[data-meeting="{mid}"]')


def _count(page):
    return page.locator('.views [data-view="today"] .nav-count')


def _upcoming(page, minutes=25):
    """The calendar's next meeting (the E2E server has no calendar)."""
    start = datetime.now().astimezone() + timedelta(minutes=minutes, seconds=20)
    event = {"key": "next-1", "title": "1:1 with Lea", "start": start.isoformat(),
             "end": (start + timedelta(minutes=30)).isoformat(), "series": False, "projects": []}
    prep = {**event, "attendees": [{"name": "Lea", "organizer": True, "response": "accepted"}],
            "suggestions": [], "context": [], "all_projects": []}
    page.route("**/api/upcoming", lambda route: route.fulfill(json=[event]))
    page.route("**/api/upcoming/next-1", lambda route: route.fulfill(json=prep))
    page.route("**/api/upcoming/next-1/my-notes", lambda route: route.fulfill(
        json={"paragraphs": [], "images": {}, "revision": ""}))


def test_the_window_opens_on_today(page, shared_server):
    _upcoming(page)
    goto(page, shared_server)
    expect(heading(page)).to_have_text("Today")
    assert hash_of(page) == "#/today"
    today = page.locator('.views [data-view="today"]')
    expect(today).to_have_attribute("aria-current", "page")
    assert page.locator(".views [data-view]").first.get_attribute("data-view") == "today"
    assert page.evaluate("window.palaver.command('back')") is False
    assert page.evaluate("window.palaver.command('trash')") is False  # no meeting here

    live = page.locator("#main .live-now")  # the call being recorded, large
    expect(live).to_contain_text("Hi Timo, wir starten mit dem Budget.")
    expect(live.locator(".live-speakers .person-token")).to_have_text(["Timo", "Speaker 1", "Speaker 2"])

    nxt = page.locator("#main .next-meeting")
    expect(nxt).to_contain_text("1:1 with Lea")
    expect(nxt).to_contain_text("In 25 min")

    expect(_count(page)).to_have_text("1")  # one meeting waits: its sheet asks all it needs at once
    expect(page.locator("#main .needs h2")).to_have_text("Needs you")
    sheet = _sheet(page, A)
    expect(sheet.get_by_role("button", name="✓ Carla")).to_be_visible()  # the guess, drafted
    expect(sheet.get_by_role("combobox", name="Name for Speaker 2")).to_be_visible()

    recent = page.locator("#main .recent .item[data-id]")
    expect(recent.first).to_have_attribute("data-id", C)  # the newest finished: the live call is large above
    expect(page.locator(f'#main .recent .item[data-id="{LIVE}"]')).to_have_count(0)
    expect(page.locator("#review-entry")).to_have_count(0)  # "Review all in order" took its place

    nxt.get_by_role("button", name="Prepare").click()
    expect(heading(page)).to_have_text("1:1 with Lea")
    assert hash_of(page) == "#/upcoming/next-1"


def test_a_meeting_opens_from_today_under_meetings(page, shared_server):
    goto(page, shared_server)
    page.locator(f'#main .recent .item[data-id="{B}"]').click()
    expect(heading(page)).to_have_text("Design review")
    expect(page.locator('.views [data-view="meetings"]')).to_have_attribute("aria-current", "page")
    expect(list_item(page, B)).to_have_attribute("aria-current", "true")
    page.locator('.views [data-view="today"]').click()
    expect(heading(page)).to_have_text("Today")
    page.locator("#main .live-now").get_by_role("button", name="Open").click()
    expect(heading(page)).to_contain_text("Meeting at")
    assert hash_of(page) == f"#/{LIVE}"


def test_needs_you_is_answered_in_place_with_undo(page, app_server):
    goto(page, app_server)
    sheet = _sheet(page, A)
    expect(sheet).to_contain_text("Team standup")
    sheet.get_by_role("button", name="Bob", exact=True).click()  # the name the notes found
    expect(sheet.get_by_role("button", name="✓ Bob")).to_be_visible()  # a draft: nothing saved yet
    assert {s["label"]: s["name"] for s in app_server.api(f"/api/meetings/{A}")["speakers"]}["SPEAKER_01"] is None
    sheet.get_by_role("button", name="Looks good").click()
    expect(sheet).to_have_count(0)  # it leaves
    expect_toast(page, "“Team standup” reviewed")
    after = app_server.api(f"/api/meetings/{A}")
    who = {s["label"]: s for s in after["speakers"]}
    assert (who["SPEAKER_01"]["name"], who["SPEAKER_02"]["name"]) == ("Bob", "Carla")
    assert who["SPEAKER_02"]["named_by"] == "you" and after["reviewed"]
    expect(page.locator("#main .needs")).to_contain_text("Nothing waits on you.")

    undo_in_toast(page)
    expect(_sheet(page, A)).to_be_visible()  # back in its place
    after = app_server.api(f"/api/meetings/{A}")
    assert {s["label"]: s["name"] for s in after["speakers"]}["SPEAKER_01"] is None and not after["reviewed"]


def test_a_name_typed_in_the_sheet_is_saved_with_it(page, app_server):
    goto(page, app_server)
    sheet = _sheet(page, A)
    sheet.get_by_role("combobox", name="Name for Speaker 2").fill("Bert")
    sheet.get_by_role("button", name="✓ Carla").click()  # not Carla after all: left without a name
    expect(sheet.get_by_role("button", name="× Carla")).to_be_visible()
    sheet.get_by_role("button", name="Looks good").click()
    expect_toast(page, "“Team standup” reviewed")
    who = {s["label"]: s for s in app_server.api(f"/api/meetings/{A}")["speakers"]}
    assert who["SPEAKER_01"]["name"] == "Bert" and not who["SPEAKER_02"]["name"]


def test_a_meeting_that_needs_something_has_a_chip_and_a_dot(page, shared_server):
    open_meeting(page, shared_server, A)
    chip = page.locator("#main .toolbar .needs-chip")
    expect(chip).to_have_text("2 to check")
    expect(chip).to_have_attribute("title", re.compile(r"1 voice without a name.*a name to confirm"))
    expect(list_item(page, A).locator(".needs-dot")).to_have_count(1)


def test_the_chip_asks_in_place_and_goes_once_all_is_answered(page, app_server):
    """The meeting's chip opens Today's card for it in a dialog; Not now closes it, Looks good answers what is left."""
    open_meeting(page, app_server, A)
    chip = page.locator("#main .toolbar .needs-chip")
    chip.click()
    sheet = page.get_by_role("dialog")
    expect(sheet.get_by_role("combobox", name="Name for Speaker 2")).to_be_visible()
    sheet.get_by_role("button", name="Not now").click()
    expect(sheet).to_have_count(0)
    chip.click()
    sheet.get_by_role("button", name="Bob", exact=True).click()  # the name the notes found, as the draft
    sheet.get_by_role("button", name="Looks good").click()  # with Carla, the guess already drafted
    expect(sheet).to_have_count(0)
    expect(page.locator("#main .toolbar .needs-chip")).to_be_hidden()
    names = {s["label"]: s["name"] for s in app_server.api(f"/api/meetings/{A}")["speakers"]}
    assert names["SPEAKER_01"] == "Bob" and names["SPEAKER_02"] == "Carla"


def _palette(page):
    return page.locator(".palette")


def _options(page):
    return _palette(page).get_by_role("option")


def test_the_palette_by_keyboard(page, shared_server):
    open_meeting(page, shared_server, A)
    list_item(page, B).click()
    expect(heading(page)).to_have_text("Design review")
    cmd(page, "k")
    box = page.get_by_role("combobox", name="Search or run a command")
    expect(box).to_be_focused()
    # Before typing: the places opened lately, then what can be done with this meeting.
    expect(_palette(page).locator(".palette-group").first).to_have_text("Recent")
    expect(_options(page).first).to_contain_text("Design review")
    expect(_options(page).nth(1)).to_contain_text("Team standup")
    trash = _options(page).filter(has_text="Move to Trash")
    expect(trash.locator("kbd")).to_have_text("⌘⌫")
    cmd(page, "k")  # ⌘K again closes it
    expect(_palette(page)).to_have_count(0)

    cmd(page, "k")
    page.keyboard.type("standup")
    expect(_options(page).first).to_contain_text("Team standup")
    expect(_options(page).first).to_have_attribute("aria-selected", "true")
    page.keyboard.press("Enter")
    expect(_palette(page)).to_have_count(0)
    expect(heading(page)).to_have_text("Team standup")

    cmd(page, "k")
    page.keyboard.type("split")
    expect(_options(page).first).to_contain_text("Split At…")
    page.keyboard.press("Enter")
    expect(page.locator("#main .cut-bar")).to_be_visible()  # the command ran on the open meeting

    cmd(page, "k")
    page.keyboard.type("dana")
    expect(_options(page).first).to_contain_text("Dana")
    page.keyboard.press("ArrowDown")
    page.keyboard.press("ArrowUp")
    expect(_options(page).first).to_have_attribute("aria-selected", "true")
    page.keyboard.press("Enter")
    expect(heading(page)).to_have_text("People")
    assert hash_of(page).startswith("#/people/Dana")

    cmd(page, "k")
    page.keyboard.type("design")
    page.keyboard.press("Escape")
    expect(_palette(page)).to_have_count(0)
    expect(heading(page)).to_have_text("People")


def test_the_palette_opens_a_settings_pane(page, shared_server):
    goto(page, shared_server, "#/today")
    cmd(page, "k")
    page.keyboard.type("disk")
    expect(_options(page).first).to_contain_text("Storage")
    page.keyboard.press("Enter")
    expect(page).to_have_url(re.compile("#/settings/storage$"))
    expect(page.locator("#storage-section")).to_be_visible()


def test_the_palette_opens_while_typing_in_a_field(page, shared_server):
    goto(page, shared_server, f"#/{B}")
    page.locator("#search").click()
    cmd(page, "k")
    expect(page.get_by_role("combobox", name="Search or run a command")).to_be_focused()
    page.keyboard.press("Escape")
    expect(page.locator("#search")).to_be_focused()  # focus goes back where it was


def test_the_ribbon_splits_where_pointed(page, shared_server):
    open_meeting(page, shared_server, B, tab="Timeline")
    expect(page.locator("#main .ribbon")).to_be_visible()
    # No "Continued from" / "Continues in" tabs on its edge (the user found them not worth the room).
    expect(page.locator("#main .ribbon .continues")).to_have_count(0)
    expect(page.locator("#main .ribbon")).not_to_contain_text("Continues in")

    track = page.locator("#main .ribbon .track").first
    box = track.bounding_box()
    page.keyboard.down("Alt")  # ⌥ shows the cut line, so a plain click on the ribbon plays from there
    page.mouse.move(box["x"] + box["width"] * 0.49, box["y"] + box["height"] / 2)
    cut = page.locator("#main .ribbon .ribbon-cut")
    expect(cut).to_be_visible()
    expect(cut.get_by_role("button")).to_have_text("Split at 0:20")  # the line starting nearest the pointer
    page.mouse.move(box["x"] + box["width"] * 0.9, box["y"] + box["height"] / 2)
    expect(cut.get_by_role("button")).to_have_text("Split at 0:38")  # it follows
    page.mouse.move(box["x"] + box["width"] * 0.49, box["y"] + box["height"] / 2)
    cut.get_by_role("button").click()
    page.keyboard.up("Alt")
    expect(page.locator("#main .cut-bar")).to_contain_text("This line (0:20) and everything after it")
    page.locator("#main .cut-bar").get_by_role("button", name="Cancel").click()


def test_a_poll_keeps_today_as_it_is_and_the_focus_where_it_was(page, shared_server):
    goto(page, shared_server)
    expect(page.locator("#main .live-now")).to_contain_text("Hi Timo")  # Today has all it shows
    page.wait_for_load_state("networkidle")
    button = _sheet(page, A).get_by_role("button", name="Looks good")
    button.focus()
    page.evaluate("""document.activeElement.__mark = 1;
      for (const el of document.querySelectorAll('#main .live-now, #main .need-card, #main .recent .item')) el.__mark = 1""")
    page.evaluate("window.palaver.poll()")
    page.wait_for_timeout(500)
    assert page.evaluate("document.activeElement.__mark === 1")  # the same button, still focused
    # Nothing changed: nothing rebuilt, so no card fades in again.
    assert page.evaluate("""[...document.querySelectorAll('#main .live-now, #main .need-card, #main .recent .item')]
      .every((el) => el.__mark === 1)""")


def test_recents_dots_come_with_the_needs_not_with_the_next_poll(page, shared_server):
    """What needs the user follows the list (a fresh server takes a while for it): once it is in, Recent shows its
    dots, and the next poll rebuilds nothing."""
    held, let_go = [], []
    page.route("**/api/needs", lambda route: route.continue_() if let_go else held.append(route))
    goto(page, shared_server)
    recent = page.locator(f'#main .recent .item[data-id="{A}"]')
    expect(recent).to_be_visible()
    page.wait_for_function("window.__requests > 0")  # the needs, asked for
    expect(recent.locator(".needs-dot")).to_have_count(0)
    let_go.append(True)
    for route in held:
        route.continue_()
    expect(recent.locator(".needs-dot")).to_have_count(1)
    expect(page.locator("#main .need-card").first).to_be_visible()
    page.evaluate("for (const el of document.querySelectorAll('#main .recent .item')) el.__mark = 1")
    page.evaluate("window.palaver.poll()")
    page.wait_for_timeout(500)
    assert page.evaluate("[...document.querySelectorAll('#main .recent .item')].every((el) => el.__mark === 1)")


def test_the_call_being_recorded_is_still_live_after_a_minute(app_server):
    """A module's server is there for all of its tests, a minute and more on a loaded Mac: its call stays one being
    recorded, as the recorder keeps writing to its .part file (one untouched for a minute is a recording that ended,
    and Today's "Live now" went)."""
    import os
    import time

    part = live_part(app_server.root / LIVE)
    long_ago = time.time() - 120
    os.utime(part, (long_ago, long_ago))
    deadline = time.monotonic() + 3 * app_server.PART_EVERY_S
    while part.stat().st_mtime < time.time() - 60 and time.monotonic() < deadline:
        time.sleep(0.2)
    assert part.stat().st_mtime > time.time() - 60, "nobody writes to the call's .part file"
    live = next(m for m in app_server.api("/api/meetings") if m["id"] == LIVE)
    assert live["status"] == "recording" and not live["finishing"]


def test_a_poll_leaves_a_name_typed_in_the_sheet(page, app_server):
    goto(page, app_server)
    field = _sheet(page, A).get_by_role("combobox", name="Name for Speaker 2")
    field.fill("Ber")
    page.evaluate("window.palaver.poll()")
    page.wait_for_timeout(500)
    expect(field).to_have_value("Ber")
    expect(field).to_be_focused()


def test_an_undo_refreshes_the_meeting_it_touched(page, app_server):
    goto(page, app_server)
    _sheet(page, A).get_by_role("button", name="Looks good").click()  # Carla, as guessed
    expect_toast(page, "“Team standup” reviewed")
    open_meeting(page, app_server, A, tab="Timeline")
    carla = page.locator('#main .lane-group[data-label="SPEAKER_02"]')
    expect(carla.locator(".inferred-row")).to_have_count(0)  # confirmed
    page.evaluate("document.activeElement?.blur()")
    cmd(page, "z")
    expect(carla.locator(".inferred-row")).to_contain_text("by elimination")  # a guess again, without a reload


def test_meetings_without_a_meeting_open(page, shared_server):
    goto(page, shared_server, "#/meetings")
    expect(page.locator("#list .item[data-id]")).to_have_count(4)
    expect(page.locator("#list .item[aria-current=true]")).to_have_count(0)  # nothing opened by itself
    expect(page.locator("#main .empty")).to_contain_text("Pick a meeting on the left.")
    expect(page.locator("#main .empty .btn")).to_have_text("Open the newest: Design review, part two")
    assert hash_of(page) == "#/meetings"


def test_the_needs_dot_is_said_too(page, shared_server):
    goto(page, shared_server, f"#/{B}")
    expect(list_item(page, A).locator(".needs-dot")).to_have_count(1)
    expect(list_item(page, A)).to_contain_text("Needs you: 1 voice without a name, a name to confirm")


def test_a_reviewed_meeting_shows_what_is_new_since(page, app_server):
    app_server.api(f"/api/meetings/{A}/reviewed", {"done": True})  # left: Speaker 2, Carla
    goto(page, app_server)
    expect(page.locator("#main .needs")).to_contain_text("Nothing waits on you.")
    expect(_count(page)).to_be_hidden()
    expect(_sheet(page, A)).to_have_count(0)
    expect(list_item(page, A)).not_to_contain_text("to name")  # Speaker 2 was seen and left at the review


def test_dont_know_takes_a_voice_off_the_to_dos_until_undone(page, app_server):
    goto(page, app_server)
    expect(list_item(page, A)).to_contain_text("1 to name")
    sheet = _sheet(page, A)
    sheet.get_by_role("button", name="Don't know").click()
    expect(sheet.get_by_role("button", name="✓ Don't know")).to_be_visible()
    sheet.get_by_role("button", name="Looks good").click()
    expect(sheet).to_have_count(0)  # it leaves
    expect_toast(page, "“Team standup” reviewed")
    expect(list_item(page, A)).not_to_contain_text("to name")
    who = {s["label"]: s for s in app_server.api(f"/api/meetings/{A}")["speakers"]}
    assert (who["SPEAKER_01"]["name"], who["SPEAKER_01"]["unknown"]) == (None, True)  # still a lane without a name
    undo_in_toast(page)
    expect(_sheet(page, A)).to_be_visible()  # back in its place
    expect(list_item(page, A)).to_contain_text("1 to name")
