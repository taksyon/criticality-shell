# tools/rig/checks/check_editor_long.py
"""A long file in the editor does not hold the shell while it is coloured
(plugin/src/codehighlighter.h): the shell answers all the while a file of
300 KB opens (it once stood still for as many seconds as the layout took to
be told of each line), the colours it ends with in slices are the ones a
pass all at once gives, on several languages, also with edits made while
most of the file is still to be coloured and with a string opened at the
top of a coloured one; and what is in view at the end of a long file has
its colours before the middle does."""

import os
import time

RIG = {"group": "editor-long", "timeout": 300, "config": {"editor": {"vim": False}}}

BUF = "Procedures.pane.buffer"
REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))


def _python(lines):
    out = []
    for i in range(lines // 6):
        out.append('def step_%d(a, b):  # the %dth of them' % (i, i))
        out.append('    """What it does, on two')
        out.append('    lines: %d(not a call)."""' % i)
        out.append('    text = "a string with a # in it" + str(a * %d + b)' % i)
        out.append("    return helper(text, [a, b, %d]) if a else None" % i)
        out.append("")
    return "\n".join(out) + "\n"


def _folder(rig):
    folder = os.path.join(rig.home, "long")
    os.makedirs(folder, exist_ok=True)
    return folder


def _write(folder, name, text):
    path = os.path.join(folder, name)
    with open(path, "w") as f:
        f.write(text)
    return path


def _open(rig, path):
    rig.ipc("editor", "open", path)
    rig.wait_probe("Procedures.pane?.buffer?.path ?? ''", path, 20)
    rig.wait_probe("%s.doc.status" % BUF, "ready", 20)


def _shut(rig):
    rig.probe("(Procedures.pane?.buffers.forEach(b => b.doc.discardRecovery()), true)")
    rig.ipc("editor", "close")


def _coloured(rig, timeout=60):
    rig.wait_probe("%s.doc.highlighting && !%s.doc.colouring" % (BUF, BUF), True, timeout)


def _both(rig):
    """The colours as they stand, and as one pass over the whole text gives them."""
    _coloured(rig)
    sliced = rig.probe("%s.doc.coloursDigest()" % BUF)
    once = rig.probe("(d => { d.recolour(true); return d.coloursDigest(); })(%s.doc)" % BUF)
    return sliced, once


def _answers(rig, done, what):
    """The longest the shell took to answer a probe until `done` says of one's
    answer that it is over, and how long that was."""
    longest = 0.0
    start = time.monotonic()
    while True:
        at = time.monotonic()
        got = rig.probe("((b, d) => [b?.path ?? '', d?.status ?? '', d?.highlighting ?? false, d?.colouring ?? false, d ? [1, %d, %d].filter(n => d.formatsOf(n).length > 0).length : 0])(Procedures.pane?.buffer, Procedures.pane?.buffer?.doc)" % what)
        longest = max(longest, time.monotonic() - at)
        if done(got):
            return longest, time.monotonic() - start
        assert time.monotonic() - start < 120, "it never came: %r" % got


def check_a_long_file_does_not_hold_the_shell(rig):
    folder = _folder(rig)
    text = _python(9000)
    kb = len(text) // 1024
    lines = len(text.splitlines())
    # (lines of code, not blank ones: the middle and the last)
    what = (lines // 2 - lines // 2 % 6 + 3, lines - 2)
    path = _write(folder, "long.py", text)
    # (the editor up first: its own start is not what is timed)
    _open(rig, _write(folder, "short.py", "x = 1\n"))
    try:
        # the longest the shell took to answer anything, from the file asked
        # for until it stands coloured
        start = time.monotonic()
        rig.ipc("editor", "open", path)
        called = time.monotonic() - start
        longest, whole = _answers(rig, lambda g: g[:3] == [path, "ready", True] and not g[3] and g[4] == 3, what)
        longest = max(longest, called)
        assert longest < 2.0, "the shell took %.1f s to answer while %d KB opened" % (longest, kb)
        # Its colours taken off and put on again, as a change of scheme
        # makes them anew: the whole text coloured with its layout already
        # made. All at once that was the layout told of each of 9,000 lines,
        # the shell standing still for as many seconds as that took.
        rig.probe("(%s.doc.highlight = false, true)" % BUF)
        off, _ = _answers(rig, lambda g: not g[2] and not g[3] and g[4] == 0, what)
        assert off < 2.0, "the shell took %.1f s to answer while the colours came off %d KB" % (off, kb)
        rig.probe("(%s.doc.highlight = true, true)" % BUF)
        on, again = _answers(rig, lambda g: g[2] and not g[3] and g[4] == 3, what)
        assert on < 2.0, "the shell took %.1f s to answer while %d KB was coloured again" % (on, kb)
        times = rig.probe("%s.doc.colourTimes()" % BUF)
        assert times["goes"] > 3, "a file of %d KB was coloured in %d goes" % (kb, times["goes"])
        assert times["longestMs"] < 250, "one go of the colouring held the thread %.0f ms" % times["longestMs"]
        return "%d KB: coloured %.0f ms after it was asked for, the shell never longer than %.0f ms in answering; coloured again in %.0f ms, never longer than %.0f ms (%d goes, the longest %.0f ms)" % (
            kb, (called + whole) * 1e3, longest * 1e3, again * 1e3, on * 1e3, times["goes"], times["longestMs"])
    finally:
        _shut(rig)


def check_colours_in_slices_are_the_colours_at_once(rig):
    folder = _folder(rig)
    said = []
    try:
        for name, src in (("codedocument.cpp", "plugin/src/codedocument.cpp"), ("EditorPane.qml", "modules/editor/EditorPane.qml"),
                          ("manual.md", "docs/manual.md"), ("rig.py", "tools/rig/rig.py"), ("VimKeys.js", "modules/editor/VimKeys.js"),
                          ("package.nix", "nix/package.nix"), ("restart.sh", "hypr/restart.sh")):
            with open(os.path.join(REPO, src)) as f:
                # (under what the editor colours at all, editor.highlightBytes)
                text = f.read()[:400000]
            _open(rig, _write(folder, name, text))
            sliced, once = _both(rig)
            assert sliced and sliced == once, "%s: its colours in slices are not those of one pass (%s, %s)" % (name, sliced, once)
            lines = len(text.splitlines())
            assert rig.probe("[1, %d, %d].some(n => %s.doc.formatsOf(n).length > 0)" % (lines // 2, lines - 2, BUF)), "%s has no colours" % name
            said.append("%s %d KB" % (name, len(text) // 1024))
        return "the same colours either way: " + ", ".join(said)
    finally:
        _shut(rig)


def check_edits_while_the_rest_is_pending(rig):
    folder = _folder(rig)
    text = _python(6000)
    path = _write(folder, "edited.py", text)
    try:
        _open(rig, path)
        _coloured(rig)
        size = len(text)
        # everything to be coloured again, and before a slice of it has run:
        # a string opened at the top, lines put in the middle, a line joined
        # to the next, a word at the end
        pending = rig.probe("""((d, e) => {
            d.recolour(false);
            const was = d.colouring;
            e.insert(0, '\\x22\\x22\\x22opened\\n');
            e.insert(%d, '\\n# put in\\ndef more(a):\\n    return a\\n');
            e.remove(%d, %d);
            e.insert(e.length, 'last = call(1)  # the end\\n');
            return [was, d.colouring];
        })(%s.doc, %s.edit)""" % (size // 2, size // 3, size // 3 + 200, BUF, BUF))
        assert pending == [True, True], "the text was not waiting for its colours as it was edited: %r" % pending
        sliced, once = _both(rig)
        assert sliced == once, "edited while its colours were on their way, the text is not coloured as one pass colours it"
        # all of it a string now, to the one further down: closed again at
        # the top with every line coloured, the lines under it follow
        lines = rig.probe("%s.doc.lineCount" % BUF)
        string = rig.probe("%s.doc.formatsOf(%d).map(f => f.colour)" % (BUF, 9))
        rig.probe("((d, e) => { e.insert(0, '\\x22\\x22\\x22\\n'); return true; })(%s.doc, %s.edit)" % (BUF, BUF))
        sliced, once = _both(rig)
        assert sliced == once, "a string closed over a coloured file left lines in the wrong colours"
        after = rig.probe("%s.doc.formatsOf(%d).map(f => f.colour)" % (BUF, 10))
        assert after != string, "the lines under a string closed at the top kept the string's colour: %r" % after
        # and taken out again, the string is back over them
        rig.probe("((d, e) => { e.remove(0, 4); return true; })(%s.doc, %s.edit)" % (BUF, BUF))
        sliced, once = _both(rig)
        assert sliced == once, "a string opened over a coloured file left lines in the wrong colours"
        assert rig.probe("%s.doc.formatsOf(%d).map(f => f.colour)" % (BUF, 9)) == string
        return "%d lines: edited with all of them waiting, then a string closed and opened at the top" % lines
    finally:
        _shut(rig)


def _ink(rig):
    """How many pixels of the text on show are in a syntax colour: far from
    grey (the text's own colour and the comments' are greys)."""
    x, y, w, h = rig.probe("(f => { const p = f.mapToItem(null, 0, 0); return [p.x, p.y, f.width, f.height]; })(%s.flick)" % BUF)
    r = rig.wait_for(lambda: next((v for v in rig.windows() if v["title"].startswith("Procedures")), None), 10, what="the editor's window")["rect"]
    # (clear of the gutter and its line numbers, and of the cursor's line at the foot)
    image = rig.image((round(r[0] + x + 80), round(r[1] + y), round(w - 120), round(h - 40)))
    return image.count_if(lambda p: max(p) - min(p) > 70)


def _inks(rig, places):
    out = []
    for at in places:
        rig.probe("((b) => { b.edit.cursorPosition = Math.floor(b.edit.length * %f); b.ensureVisible(); return true; })(%s)" % (at, BUF))
        time.sleep(0.4)
        out.append(_ink(rig))
    return out


def check_colours_put_on_in_an_edit_are_drawn(rig):
    """What the slices colour is drawn in its colours, read off the screen:
    colours taken off are drawn plain, and put on again with a key typed
    while most of the file waits, the text is drawn as one pass colours it.
    The blocks had their formats (every other check here reads those and
    passed) and went on being drawn as they were: the TextEdit was never
    told of them. A file opened on a slow moment showed colours only as far
    as the first milliseconds had reached."""
    folder = _folder(rig)
    text = _python(1500)
    path = _write(folder, "drawn.py", text)
    places = (0.2, 0.35, 0.5, 0.65, 0.8, 0.95)
    try:
        _open(rig, path)
        _coloured(rig)
        rig.probe("((b) => { b.edit.cursorPosition = 0; b.ensureVisible(); b.doc.highlight = false; return true; })(%s)" % BUF)
        rig.wait_probe("!%s.doc.colouring && !%s.doc.highlighting" % (BUF, BUF), True, 20)
        time.sleep(0.3)
        plain = _inks(rig, places)
        # on again, and a space typed at the top before a slice has run
        rig.probe("((b) => { b.edit.cursorPosition = 0; b.ensureVisible(); return true; })(%s)" % BUF)
        pending = rig.probe("((d, e) => { d.highlight = true; const was = d.colouring; e.insert(0, ' '); return was; })(%s.doc, %s.edit)" % (BUF, BUF))
        assert pending, "the text was not waiting for its colours as the key came"
        _coloured(rig)
        drawn = _inks(rig, places)
        # the same places with the colours put on all at once, which is drawn whole
        rig.probe("(%s.doc.recolour(true), true)" % BUF)
        whole = _inks(rig, places)
        assert all(b > a * 2 + 2000 for a, b in zip(plain, whole)), "the text coloured at once shows no more colour than with its colours off: %r, %r" % (plain, whole)
        for at, a, b in zip(places, drawn, whole):
            assert abs(a - b) <= b * 0.05, "at %d%% of the file the text has its colours and is not drawn in them: %d coloured pixels, %d once coloured anew (plain %r, drawn %r, anew %r)" % (at * 100, a, b, plain, drawn, whole)
        return "a key typed with %d lines waiting: drawn in their colours at %d places down the file" % (len(text.splitlines()), len(places))
    finally:
        _shut(rig)


def check_colours_put_on_out_of_sight_are_drawn_when_seen(rig):
    """The slices tell the TextEdit of the blocks they colour out of sight
    only now and then (every word to it costs a frame of the whole text):
    gone to while the rest of the file still waits, those blocks are drawn
    in their colours, as they are once all of it is done."""
    folder = _folder(rig)
    text = _python(21000)
    lines = len(text.splitlines())
    path = _write(folder, "seen.py", text)
    try:
        _open(rig, path)
        _coloured(rig)
        rig.probe("((b) => { b.edit.cursorPosition = 0; b.ensureVisible(); b.doc.highlight = false; return true; })(%s)" % BUF)
        rig.wait_probe("!%s.doc.colouring && !%s.doc.highlighting" % (BUF, BUF), True, 60)
        rig.probe("(%s.doc.highlight = true, true)" % BUF)
        # a fifth of it coloured, by slices, with the view at the top
        rig.wait_probe("%s.doc.formatsOf(%d).length > 0" % (BUF, lines // 5), True, 60)
        early = _inks(rig, (0.1,))[0]
        waiting = rig.probe("%s.doc.colouring" % BUF)
        _coloured(rig)
        late = _inks(rig, (0.1,))[0]
        assert late > 2000, "a tenth of the way down shows no colour at the end: %d" % late
        if not waiting:
            return "the file was coloured before the view got there: nothing to tell apart"
        assert abs(early - late) <= late * 0.05, "a tenth of the way down, coloured out of sight, was drawn with %d coloured pixels while the rest waited, %d at the end" % (early, late)
        return "%d KB: what was coloured out of sight is drawn in its colours when gone to" % (len(text) // 1024)
    finally:
        _shut(rig)


def check_the_view_is_coloured_first(rig):
    folder = _folder(rig)
    text = _python(21000)
    lines = len(text.splitlines())
    path = _write(folder, "view.py", text)
    try:
        _open(rig, path)
        _coloured(rig)
        # at the end of the file, its colours taken off
        rig.probe("((b) => { b.doc.highlight = false; b.edit.cursorPosition = b.edit.length; b.ensureVisible(); return true; })(%s)" % BUF)
        rig.wait_probe("!%s.doc.colouring && %s.doc.formatsOf(%d).length === 0 && %s.doc.formatsOf(%d).length === 0" % (BUF, BUF, lines - 3, BUF, lines // 2), True, 60)
        assert rig.probe("%s.flick.contentY > 1000" % BUF), "the view did not go to the end of the file"
        # and put back: the end has them while the middle still waits
        rig.probe("(%s.doc.highlight = true, true)" % BUF)
        seen = []
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            got = rig.probe("[%s.doc.formatsOf(%d).length > 0, %s.doc.formatsOf(%d).length > 0, %s.doc.colouring]" % (BUF, lines - 3, BUF, lines // 2, BUF))
            if not seen or seen[-1] != got:
                seen.append(got)
            if not got[2]:
                break
        assert [True, False, True] in seen, "the end of the file, in view, was not coloured before its middle: %r" % seen
        assert seen[-1] == [True, True, False], "the file did not end up coloured: %r" % seen
        return "%d KB with the view at its end: the end coloured while the middle waited" % (len(text) // 1024)
    finally:
        _shut(rig)
