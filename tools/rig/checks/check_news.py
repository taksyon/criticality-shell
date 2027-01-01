# tools/rig/checks/check_news.py
"""What is new (assets/NEWS.md, services/News.qml, the handover plate):
the file keeps to its form (every entry a date, an id of its own, a heading
that fits the checklist, something to try; the newest first), and the shell
reads the same entries out of it as this does. A machine that was never
shown any is shown none and remembers the newest; after a rebuild (a
restart of the shell that finds entries above the one it remembers) the
handover plate comes by itself and lists them, without taking the keyboard
until the pointer is on it; TRY puts an entry's lines on the checklist
under its heading, once; put away, the newest is remembered, and the next
restart brings nothing. `handover news` lists them as text, `handover
tryOut` puts them on the checklist, and with handover.news off nothing
comes by itself."""

import datetime
import os
import re

from rig import REPO, static

RIG = {"group": "news", "timeout": 240, "config": {"bar": {"side": "top"}, "appearance": {"fontScale": 1.35}}}

NEWS = os.path.join(REPO, "assets", "NEWS.md")
HEAD = re.compile(r"^## (\d{4}-\d\d-\d\d) ([a-z0-9][a-z0-9-]*): (\S.*)$")
P = "root.panel('handover', '')"
# the entries on the plate: [heading, what it is about, TRY's legend, where TRY is,
# how many lines to try are drawn (none)]
ENTRIES = """(function(p) { const out = []; (function w(i) { if (!i || i.visible === false) return;
    if (i.objectName === 'handoverEntry') {
        const got = {about: '', tries: 0}; (function f(k) {
            if (k.objectName === 'handoverEntryTitle') got.title = k.text;
            if (k.objectName === 'handoverEntryAbout') got.about = k.text;
            if (k.objectName === 'handoverEntryTry') got.tries++;
            if (k.objectName === 'handoverTry') got.key = k;
            for (const c of (k.children || [])) f(c); })(i);
        const a = got.key.mapToItem(null, got.key.width / 2, got.key.height / 2);
        out.push([got.title, got.about, got.key.text, [a.x, a.y], got.tries]);
        return;
    }
    for (const k of (i.children || [])) w(k);
})(p.hitbox); return out; })(%s)""" % P


def parse(text):
    """The file as the shell reads it (News.parse): [{id, date, title,
    about, tries}], and what is wrong with its form."""
    out, wrong, at, line = [], [], None, -1
    for n, raw in enumerate(text.split("\n"), 1):
        head = HEAD.match(raw)
        if head:
            at = {"id": head.group(2), "date": head.group(1), "title": head.group(3).strip(), "about": "", "tries": []}
            out.append(at)
            line = -1
            continue
        if raw.startswith("## "):
            wrong.append("line %d: a heading that is no entry (## YYYY-MM-DD an-id: Its heading): %s" % (n, raw))
        if at is None or raw.startswith("#"):
            continue
        said = raw.strip()
        if raw.startswith("- "):
            at["tries"].append(said[2:].strip())
            line = len(at["tries"]) - 1
        elif said == "":
            line = -1
        elif line >= 0 and raw.startswith("  "):
            at["tries"][line] += " " + said
        elif not at["tries"]:
            at["about"] += ("" if at["about"] == "" else " ") + said
        else:
            wrong.append("line %d: words after the lines to try that belong to none of them (carry a line over by two spaces): %s" % (n, raw))
    return out, wrong


def _entries():
    with open(NEWS, encoding="utf-8") as f:
        return parse(f.read())


@static
def check_news_file_keeps_its_form():
    """assets/NEWS.md parses: every entry has a real date, an id no other
    has, a heading of 80 characters at most, what it is about and at least
    one thing to try; the newest first."""
    entries, wrong = _entries()
    assert len(entries) >= 3, "only %d entries read from assets/NEWS.md" % len(entries)
    seen = {}
    for i, e in enumerate(entries):
        where = "%s (%s)" % (e["id"], e["date"])
        try:
            datetime.date.fromisoformat(e["date"])
        except ValueError:
            wrong.append("%s: no such day" % where)
        if e["id"] in seen:
            wrong.append("%s: its id is also that of the entry of %s" % (where, seen[e["id"]]))
        seen[e["id"]] = e["date"]
        if len(e["title"]) > 80:
            wrong.append("%s: its heading is %d characters, over the 80 a checklist heading holds" % (where, len(e["title"])))
        if not e["about"]:
            wrong.append("%s: nothing on what it is about" % where)
        if not e["tries"]:
            wrong.append("%s: nothing to try (a line that starts with '- ')" % where)
        if any(len(t) > 2000 for t in e["tries"]):
            wrong.append("%s: a line to try over the 2,000 characters a checklist item holds" % where)
        if i > 0 and e["date"] > entries[i - 1]["date"]:
            wrong.append("%s: newer than the entry above it (%s): the newest goes first" % (where, entries[i - 1]["date"]))
    assert not wrong, "assets/NEWS.md:\n  " + "\n  ".join(wrong)


@static
def check_the_form_check_sees_what_is_wrong():
    """The parser on a file that breaks each rule."""
    entries, wrong = parse("# News\n\n## 2026-12-31 one: First\n\nAbout it.\n\n- try this\n  and that\n\nstray words\n\n## no date here\n\n## 2026-12-30 Two: Capital\n")
    assert [e["id"] for e in entries] == ["one"], entries
    assert entries[0]["tries"] == ["try this and that"] and entries[0]["about"] == "About it.", entries
    assert len(wrong) == 3 and "stray words" in wrong[0] and "no date here" in wrong[1] and "Two: Capital" in wrong[2], wrong


def _seen(rig, seen):
    """The shell again, as after a rebuild, having shown the entry `seen`
    last (None: no news.json at all)."""
    rig.stop_shell("TERM")
    if seen is None:
        path = os.path.join(rig.state_dir, "news.json")
        if os.path.exists(path):
            os.remove(path)
    else:
        rig.write_state("news.json", {"seen": seen})
    rig.start_shell()
    rig.wait_probe("News.loaded && Handover.loaded && Checklist.loaded", True, 10)


def _out(rig, out=True):
    rig.wait_probe("Handover.out", out, 15)
    rig.wait_plate("handover", out)


def check_the_shell_reads_the_same_entries(rig):
    entries, wrong = _entries()
    assert not wrong, wrong
    got = rig.probe("News.entries")
    assert got == entries, "News.parse and this check read assets/NEWS.md apart:\n%r\n%r" % (got[:2], entries[:2])
    assert rig.probe("News.trouble") == ""


def check_never_shown_any_shows_none(rig):
    """No news.json: nothing is new, and the newest is written down."""
    entries, _ = _entries()
    _seen(rig, None)
    rig.settle(4)
    assert rig.probe("[News.fresh.length, News.pending, News.seen, Handover.out]") == [0, False, entries[0]["id"], False]
    rig.wait_for(lambda: rig.read_state("news.json", {}).get("seen") == entries[0]["id"], 5, what="news.json to name the newest")
    assert rig.ipc("handover", "news").startswith("nothing new since " + entries[0]["id"])


def check_after_a_rebuild_the_plate_lists_what_is_new(rig):
    entries, _ = _entries()
    new, mark = entries[:2], entries[2]
    mark_log = rig.mark()
    rig.ipc("checklist", "clearAll")
    _seen(rig, mark["id"])
    assert rig.probe("Login.restarted") is True
    try:
        # by itself, and without the keyboard
        _out(rig)
        assert rig.probe("[Handover.cause, Handover.quiet, News.pending]") == ["news", True, True]
        assert rig.probe("root.frame('').wantsKeyboard") is False, "the plate took the keyboard under whoever was typing"
        rig.at_rest(lambda: rig.probe(ENTRIES), what="the plate out")
        shown = rig.probe(ENTRIES)
        assert [[e[0], e[1], e[2], e[4]] for e in shown] == [[e["title"], e["about"], "TRY", 0] for e in new], shown
        assert "New since the last build" in rig.probe("root.find(%s.hitbox, 'objectName', 'handoverNewsTitle').text" % P)
        said = rig.ipc("handover", "news")
        assert said.startswith("new since the build before:\n%s %s: %s" % (new[0]["date"], new[0]["id"], new[0]["title"])) and mark["id"] + ":" not in said, said
        # whole on the screen
        box = rig.probe("(function(h) { const a = h.mapToItem(null, 0, 0); return [a.x, a.y, h.width, h.height]; })(%s.hitbox)" % P)
        assert box[1] >= 0 and box[1] + box[3] <= rig.size[1] and box[0] >= 0 and box[0] + box[2] <= rig.size[0], box
        rig.shot("news")
        # the pointer on it: it has the keyboard
        rig.move(int(box[0] + box[2] / 2), int(box[1] + 8))
        rig.wait_probe("root.frame('').wantsKeyboard", True, 5)
        # TRY on the second entry: its lines on the checklist, under its heading, once
        x, y = shown[1][3]
        rig.click(int(x), int(y))
        want = [[t, new[1]["title"], False] for t in new[1]["tries"]]
        rig.wait_for(lambda: rig.probe("Checklist.items.map(i => [i.text, i.group, i.done])") == want, 5, what="the entry's lines on the checklist")
        rig.wait_for(lambda: rig.probe(ENTRIES)[1][2] == "ON LIST", 5, what="the key to say so")
        assert rig.ipc("handover", "tryOut", new[1]["id"]) == "on the checklist already"
        # the rest by the call: the first entry's lines too, and no line twice
        n = len(new[0]["tries"])
        assert rig.ipc("handover", "tryOut", "all") == "%d %s on the checklist" % (n, "line" if n == 1 else "lines")
        assert rig.probe("Checklist.total") == len(new[0]["tries"]) + len(new[1]["tries"])
        assert rig.ipc("handover", "tryOut", "no-such-entry") == "no entry no-such-entry"
        assert rig.read_state("news.json")["seen"] == mark["id"], "the newest written down while the plate is still out"
        # put away: shown, and written down
        rig.ipc("handover", "close")
        _out(rig, False)
        rig.wait_for(lambda: rig.read_state("news.json")["seen"] == entries[0]["id"], 5, what="news.json to name the newest")
        assert rig.probe("[News.pending, News.fresh.length]") == [False, 2]
        assert not rig.log_errors(since=mark_log), rig.log_errors(since=mark_log)
        # the next restart: nothing new, nothing comes; asked for, the latest
        rig.restart_shell()
        rig.wait_probe("News.loaded && Handover.loaded", True, 10)
        rig.settle(4)
        assert rig.probe("[Handover.out, News.fresh.length]") == [False, 0], "the plate came again with nothing new"
        rig.ipc("handover", "open")
        _out(rig)
        assert "Nothing new" in rig.probe("root.find(%s.hitbox, 'objectName', 'handoverNewsTitle').text" % P)
        assert len(rig.probe(ENTRIES)) == min(5, len(entries))
        rig.ipc("handover", "close")
        _out(rig, False)
    finally:
        rig.ipc("handover", "close")
        rig.ipc("checklist", "clearAll")


def check_switched_off_it_stays_in(rig):
    """handover.news off: what is new waits, and is listed when asked."""
    entries, _ = _entries()
    rig.write_config({"handover": {"news": False}})
    try:
        _seen(rig, entries[1]["id"])
        rig.settle(4)
        assert rig.probe("[Handover.out, News.pending, News.fresh.length]") == [False, True, 1]
        rig.ipc("handover", "open")
        _out(rig)
        assert rig.probe("root.frame('').wantsKeyboard") is True, "asked for, it has the keyboard"
        assert [e[0] for e in rig.probe(ENTRIES)] == [entries[0]["title"]]
        rig.ipc("handover", "close")
        _out(rig, False)
    finally:
        rig.write_config({"handover": {"news": True}})
        _seen(rig, entries[0]["id"])
