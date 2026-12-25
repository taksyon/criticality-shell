# tools/rig/checks/check_assistant_focus.py
"""The assistant's focus mode (assistant.focus, the FOCUS MODE key on a
code tab's header menu, behind the more key): each stretch of tool rows is one summary row made from the
calls ("Read 2 files, ran 1 command, edited 1 file"), opened on a click to
the calls themselves; failed calls and Claude's words always show, and
turning it off draws every row again from a log that never changed."""

RIG = {"group": "assistant-focus"}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
# the visible items (every ancestor visible too) of an objectName under
# the pane: [text or "" ...]
SEEN = ("(function(top, name) { const out = []; (function walk(i) { if (!i || !i.visible) return;"
        " if (i.objectName === name) out.push(typeof i.text === 'string' ? i.text : '');"
        " for (const k of (i.children || [])) walk(k); })(top); return out; })(%s, %%r)" % PANE)

ROWS = [
    ("you", "look round", "", ""),
    ("tool", "/a.qml", "Read", "ok"),
    ("tool", "/b.qml", "Read", "ok"),
    ("tool", "/a.qml", "Read", "ok"),
    ("tool", "ls", "Bash", "ok"),
    ("tool", "/a.qml", "Edit", "ok"),
    ("claude", "Done the first part.", "", ""),
    ("tool", "false", "Bash", "err"),
    ("tool", "true", "Bash", "ok"),
    ("claude", "All done.", "", ""),
]


def seen(rig, name):
    return rig.probe(SEEN % name)


def focus_key(rig):
    """The header's more key pressed: the FOCUS MODE key on its plate."""
    rig.click(*rig.spot("objectName", "headMoreKey"))
    rig.wait_for(lambda: seen(rig, "headMenu") or None, 5, what="the header's menu down")
    return seen(rig, "focusKey")


def log_rows(rig):
    return rig.probe("(function(l) { const o = []; for (let i = 0; i < l.count; i++) { const r = l.get(i); o.push([r.role, r.body, r.tag, r.outcome]); } return o; })(Assistant.code.log)")


def check_focus_folds_a_stretch_and_gives_it_back(rig):
    rig.probe("Config.assistant.focus = false")
    rig.probe("Assistant.code.clear()")
    for n, (role, body, tag, outcome) in enumerate(ROWS):
        rig.probe("Assistant.code.add(%r, %r, %r, %r, 't%d')" % (role, body, tag, outcome, n))
    before = log_rows(rig)
    rig.ipc("assistant", "open")
    rig.wait_for(lambda: rig.probe(PANE + " !== null"), 10, what="the plate's pane")
    rig.probe(PANE + ".tab = 'code'")
    rig.wait_probe(PANE + ".tab", "code")
    try:
        rig.wait_for(lambda: len(seen(rig, "toolRow")) == 7, 10, what="every tool row, focus off")
        assert seen(rig, "toolFold") == [], "a summary row with focus off"
        # the key, on a code tab: lit, and kept in shell.json
        assert seen(rig, "focusKey") == [], "a FOCUS key on show with the header's menu up"
        assert focus_key(rig) == ["FOCUS MODE"], "no FOCUS key on the code tab's header menu"
        rig.click(*rig.spot("objectName", "focusKey"))
        rig.wait_probe("Config.assistant.focus", True)
        # (pressed, it puts its menu up)
        rig.wait_for(lambda: seen(rig, "headMenu") == [], 5, what="the header's menu up again")
        rig.wait_for(lambda: rig.read_config().get("assistant", {}).get("focus") is True, 10, what="assistant.focus in shell.json")
        said = rig.wait_for(lambda: seen(rig, "toolFoldSaid") or None, 10, what="the summary rows")
        assert said == ["Read 2 files, ran 1 command, edited 1 file", "Ran 2 commands"], said
        # folded: only the failed call stands as a row; Claude's words stay
        assert len(seen(rig, "toolRow")) == 1, seen(rig, "toolRow")
        # opened: the first stretch's five calls as they always are
        rig.probe(PANE + ".toggleStretch(1)")
        rig.wait_for(lambda: len(seen(rig, "toolRow")) == 6, 10, what="the stretch opened")
        rig.shot("assistant-focus-open")
        rig.probe(PANE + ".toggleStretch(1)")
        rig.wait_for(lambda: len(seen(rig, "toolRow")) == 1, 10, what="the stretch folded again")
        # off: every row again, the log as it was
        focus_key(rig)
        rig.click(*rig.spot("objectName", "focusKey"))
        rig.wait_probe("Config.assistant.focus", False)
        rig.wait_for(lambda: len(seen(rig, "toolRow")) == 7, 10, what="every tool row again")
        assert seen(rig, "toolFold") == []
        assert log_rows(rig) == before, "the log changed"
        # the chat tab runs no tools: no key there
        rig.probe(PANE + ".tab = 'chat'")
        rig.wait_probe(PANE + ".tab", "chat")
        assert focus_key(rig) == [], "a FOCUS key on chat"
        assert seen(rig, "popKey") == ["INTO A WINDOW"], seen(rig, "popKey")
    finally:
        rig.probe(PANE + " && (" + PANE + ".headOpen = false)")
        rig.probe("Config.assistant.focus = false")
        rig.probe("Assistant.code.clear()")
        rig.ipc("assistant", "close")
