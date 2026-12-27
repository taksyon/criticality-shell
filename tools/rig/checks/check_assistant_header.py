# tools/rig/checks/check_assistant_header.py
"""The assistant's header, agents and last reply, at a font scale of 1.1:
the lock key left of ASSISTANT and only the more key on the right; under
it the tabs, between square keys as tall as they are: the editor's, the past
conversations and a new one; the rest of the header's keys (FOCUS MODE, the other place) on a
small plate of keys dropped from the more key, reached by the keys too
(Escape puts it up, never the plate); the AGENTS key's plate over the
conversation, which stays on show (a second press, a click away or Escape
puts it down; an agent's eye key goes to its call); and under the last
reply, a little room and its COPY and RETRY keys, none of it over
anything else. The pictures it takes (in the results dir's shots/) are
each of these on a 540 px plate and the narrowest one."""

import subprocess

from rig import RigError, Skip, tool

RIG = {
    "size": (1800, 1125),
    "config": {"assistant": {"width": 540}, "appearance": {"fontScale": 1.1}},
    "group": "assistant-header",
    "timeout": 240,
}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
WINDOW = '(Assistant.panes.find(p => p.place === "window") ?? null)'
VIEW = "root.find(%s, 'objectName', 'talkView')" % PANE
# an item of a pane by objectName, on show (every ancestor too): its box
# in the pane's space, or None
BOX = """(function(p, name) {
    const it = root.find(p, 'objectName', name);
    if (!it) return null;
    const a = it.mapToItem(p, 0, 0);
    return {x: a.x, y: a.y, w: it.width, h: it.height,
            text: typeof it.text === 'string' ? it.text : '',
            painted: it.contentWidth !== undefined ? Math.min(it.contentWidth, it.width) : it.width};
})(%s, %%r)"""
# every item of that objectName on show under the pane: [text ...]
SEEN = ("(function(top, name) { const out = []; (function walk(i) { if (!i || !i.visible) return;"
        " if (i.objectName === name) out.push(typeof i.text === 'string' ? i.text : '');"
        " for (const k of (i.children || [])) walk(k);"
        " if (i.contentItem && i.contentItem !== i && !Array.prototype.includes.call(i.children || [], i.contentItem)) walk(i.contentItem);"
        " })(top); return out; })(%s, %%r)")


def box(rig, name, pane=PANE):
    return rig.probe(BOX % pane % name)


def seen(rig, name, pane=PANE):
    return rig.probe(SEEN % pane % name)


def overlap(a, b):
    """Whether two boxes share any of their area (a pixel's rounding apart)."""
    return a["x"] + a["w"] > b["x"] + 0.5 and b["x"] + b["w"] > a["x"] + 0.5 and \
        a["y"] + a["h"] > b["y"] + 0.5 and b["y"] + b["h"] > a["y"] + 0.5


def click(rig, name, pane=PANE):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=pane), 5, what="%s on show" % name)
    rig.click(round(at[0]), round(at[1]))


def opened(rig, tab):
    """The plate out on a tab, holding the keyboard (a click on it)."""
    rig.ipc("assistant", tab)
    rig.wait_probe(PANE + "?.tab ?? ''", tab)
    rig.wait_probe(PANE + ".shown", True)
    rig.settle(0.6)
    # (the empty middle of the tab row's foot: no key there)
    at = rig.probe("(function(p) { const a = p.mapToItem(null, p.width / 2, p.height / 2); return [a.x, a.y]; })(" + PANE + ")")
    rig.click(round(at[0]), round(at[1]))
    rig.settle(0.2)


def shut(rig):
    # (each only where the pane has it: what failed is said, not this)
    rig.probe("(function(p) { if (p) { for (const k of ['headOpen', 'agentsOut']) if (k in p) p[k] = false; p.sheet = ''; } })(%s)" % PANE)
    rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); })(Assistant.code)")
    rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); })(Assistant.chat)")
    rig.wait_probe("Assistant.code.busy || Assistant.code.lingering || Assistant.chat.busy", False, 15)
    rig.probe("(Assistant.code.clear(), Assistant.chat.clear(), Config.assistant.focus = false, Config.assistant.width = 540)")
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.panes.length", 0)


# the row of tabs, left to right
ROW = ["benchKey", "chatKey", "codeKey", "historyKey", "newKey"]


def header_parts(rig, pane=PANE):
    """The header's parts on show: {name: box}."""
    names = ["lockKey", "headTitle", "usage5h", "usage7d", "usageOwn", "headMoreKey", "focusKey", "popKey"] + ROW
    return {n: b for n in names for b in [box(rig, n, pane)] if b is not None}


def row_holds(what, parts, width):
    """The editor, CLAUDE, the code tabs, the past conversations and a new
    one, left to right on one line, edge to edge; the three that are not
    tabs square, as tall as the tabs."""
    row = [parts.get(n) for n in ROW]
    assert None not in row, "%s: not all of the row on show: %r" % (what, parts)
    assert row[0]["x"] >= -0.5 and row[-1]["x"] + row[-1]["w"] <= width + 0.5, "%s: the row past the pane's edge: %r" % (what, row)
    for a, b in zip(row, row[1:]):
        assert a["x"] + a["w"] < b["x"], "%s: the row out of order: %r" % (what, row)
        assert a["y"] == b["y"] and a["h"] == b["h"], "%s: the row's keys not level: %r" % (what, row)
    for n in ("benchKey", "historyKey", "newKey"):
        assert parts[n]["w"] == parts[n]["h"] and parts[n]["text"] == "", "%s: %s is not a square glyph: %r" % (what, n, parts[n])


def header_holds(what, parts, width):
    """Lock, title, then the more key alone on the right, and the row of
    tabs under them; none over another and all inside the pane."""
    assert "focusKey" not in parts and "popKey" not in parts, "%s: a menu key in the header: %r" % (what, parts)
    for n in ("headMoreKey", "headTitle"):
        assert n in parts, "%s: no %s on show: %r" % (what, n, parts)
    t = dict(parts["headTitle"], w=parts["headTitle"]["painted"])
    assert t["w"] > 0, "%s: the title is not on show: %r" % (what, t)
    if "lockKey" in parts:
        k = parts["lockKey"]
        assert k["x"] + k["w"] <= t["x"] + 0.5, "%s: the lock is not left of ASSISTANT: %r %r" % (what, k, t)
    m = parts["headMoreKey"]
    row_holds(what, parts, width)
    assert parts["chatKey"]["y"] >= m["y"] + m["h"], "%s: the tabs are not under the header: %r" % (what, parts)
    assert m["x"] + m["w"] <= width + 0.5, "%s: the more key past the pane's edge: %r" % (what, m)
    shown = [dict(b, w=b["painted"] if n == "headTitle" else b["w"], name=n) for n, b in parts.items()]
    for i, a in enumerate(shown):
        for b in shown[i + 1:]:
            assert not overlap(a, b), "%s: %s is over %s: %r %r" % (what, a["name"], b["name"], a, b)


def check_header_has_the_lock_left_and_the_more_key_right(rig):
    """On the plate, at 540 px and at the narrowest, on both tabs: the
    lock left of ASSISTANT, the more key on the right, the row of tabs under
    them, nothing over anything (the plan's use on show too); in the window, no
    lock and the title where it was."""
    try:
        rig.probe("(Assistant.used5h = 0.42, Assistant.used7d = 0.18, Assistant.resets5h = 0, Assistant.resets7d = 0)")
        for tab in ("code", "chat"):
            opened(rig, tab)
            for width in (540, 320):
                rig.probe("Config.assistant.width = %d" % width)
                rig.wait_for(lambda: abs(rig.probe(PANE + ".width") - (width - rig.probe("Tokens.s(0)"))) < 80 or None, 5,
                             what="the plate %d wide" % width)
                rig.settle(0.6)
                rig.shot("header-%s-%d" % (tab, width))
                parts = header_parts(rig)
                assert "lockKey" in parts and "usage5h" in parts, "no lock or use on the plate: %r" % parts
                header_holds("%s tab, %d px" % (tab, width), parts, rig.probe(PANE + ".width"))
            rig.probe("Config.assistant.width = 540")
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0)
        # the window: a window stays where it is put, so no lock
        rig.ipc("assistant-window", "open")
        rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
        # (one as narrow as the plate: a wide one is a desk, with no header)
        rig.swaymsg('[title="^Assistant$"] floating enable, resize set 640 900')
        rig.wait_probe(WINDOW + ".desk", False, 5)
        rig.settle(0.6)
        parts = header_parts(rig, WINDOW)
        assert "lockKey" not in parts, "a lock in the window: %r" % parts
        assert abs(parts["headTitle"]["x"] - rig.probe("Tokens.s(12)")) < 1, parts["headTitle"]
        header_holds("the window", parts, rig.probe(WINDOW + ".width"))
    finally:
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False, 10)
        rig.probe("(Assistant.used5h = -1, Assistant.used7d = -1)")
        shut(rig)


def check_row_of_tabs_between_square_keys(rig):
    """[editor] CLAUDE, CLAUDE CODE [past] [new]: the three square, as tall
    as the tabs, with a glyph that fills them, at text sizes 1.1 and 1.35 on
    the usual plate and the narrowest. The clock lists the past
    conversations and puts them away, the new key puts this one away (grey
    with nothing said), and each says what it is under the pointer."""
    glyph = "(function(k) { const g = root.find(k, 'objectName', 'keyGlyph'); return [g.text, g.contentHeight / k.height]; })(root.find(%s, 'objectName', %r))"
    # the words of the tips up now
    tips = ("(function(p) { const out = []; (function walk(i) { for (const r of Array.from(i.data ?? [])) if (r && r.want !== undefined && r.opened) out.push(r.text);"
            " for (const k of i.children ?? []) walk(k); })(p); return out; })(%s)" % PANE)
    size = rig.probe("Config.appearance.fontScale")
    try:
        for tab in ("code", "chat"):
            opened(rig, tab)
            for scale, width in ((1.1, 540), (1.35, 540), (1.35, 320), (1.1, 320)):
                rig.probe("(Config.appearance.fontScale = %s, Config.assistant.width = %d)" % (scale, width))
                rig.wait_for(lambda: abs(rig.probe(PANE + ".width - Tokens.s(%d)" % width)) < 2 or None, 5, what="the plate %d wide" % width)
                rig.settle(0.6)
                rig.shot("row-%s-%d-%s" % (tab, width, scale))
                what = "%s tab, %d px, text x%s" % (tab, width, scale)
                parts = header_parts(rig)
                header_holds(what, parts, rig.probe(PANE + ".width"))
                assert parts["chatKey"]["h"] == rig.probe("Tokens.s(38)"), "%s: %r" % (what, parts["chatKey"])
                for n, g in (("benchKey", "edit_note"), ("historyKey", "history"), ("newKey", "add_comment")):
                    is_, share = rig.probe(glyph % (PANE, n))
                    assert is_ == g and share > 0.6, "%s: %s's glyph is %s, %.2f of the key" % (what, n, is_, share)
            rig.probe("(Config.appearance.fontScale = %s, Config.assistant.width = 540)" % size)
            rig.settle(0.6)
        # nothing said yet: the new key is grey, and still says what it is
        new = "root.find(%s, 'objectName', 'newKey')" % PANE
        assert rig.probe(new + ".enabled") is False
        for n, words in (("newKey", "New conversation"), ("historyKey", "Past conversations"), ("benchKey", "text editor")):
            at = rig.spot("objectName", n, top=PANE)
            rig.move(round(at[0]), round(at[1]))
            rig.wait_for(lambda: [t for t in rig.probe(tips) if words in t] or None, 5, what="the tip of %s (%r)" % (n, rig.probe(tips)))
        click(rig, "historyKey")
        rig.wait_probe(PANE + ".sheet", "history", 5)
        rig.settle(0.4)
        rig.shot("row-history")
        click(rig, "historyKey")
        rig.wait_probe(PANE + ".sheet", "", 5)
        rig.probe("Assistant.chat.add('you', 'hello', '', '', '')")
        rig.wait_probe(new + ".enabled", True, 5)
        click(rig, "newKey")
        rig.wait_probe("Assistant.chat.log.count", 0, 5)
    finally:
        rig.probe("Config.appearance.fontScale = %s" % size)
        shut(rig)


def check_header_menu_by_mouse_and_keys(rig):
    """The more key drops a plate with FOCUS MODE (a code tab's) and the
    key to the window, under the header and inside the pane; the more key
    again, a click away or Escape puts it up and the plate stays out. From
    the box, Down and Up go from key to key, Enter presses the one ringed,
    Ctrl+O brings it down; Ctrl+H and Ctrl+N work as before."""
    try:
        opened(rig, "code")
        # the more key down and up again
        click(rig, "headMoreKey")
        rig.wait_probe(PANE + ".headOpen", True, 5)
        rig.settle(0.4)
        rig.shot("header-menu-code")
        assert seen(rig, "focusKey") == ["FOCUS MODE"] and seen(rig, "popKey") == ["INTO A WINDOW"], \
            (seen(rig, "focusKey"), seen(rig, "popKey"))
        plate, head = box(rig, "headMenu"), box(rig, "headMoreKey")
        pw = rig.probe(PANE + ".width")
        assert plate["y"] >= head["y"] + head["h"] and plate["x"] >= 0 and plate["x"] + plate["w"] <= pw + 0.5, (plate, head, pw)
        f, p = box(rig, "focusKey"), box(rig, "popKey")
        assert not overlap(f, p) and f["h"] >= rig.probe("Tokens.s(26)") - 0.5, (f, p)
        for k in (f, p):
            assert plate["x"] <= k["x"] and k["x"] + k["w"] <= plate["x"] + plate["w"] and \
                plate["y"] <= k["y"] and k["y"] + k["h"] <= plate["y"] + plate["h"], "a key off its plate: %r %r" % (k, plate)
        click(rig, "headMoreKey")
        rig.wait_probe(PANE + ".headOpen", False, 5)
        # a click away (the tab row) puts it up, and changes nothing there
        click(rig, "headMoreKey")
        rig.wait_probe(PANE + ".headOpen", True, 5)
        tab = rig.probe(PANE + ".tab")
        click(rig, "chatKey")
        rig.wait_probe(PANE + ".headOpen", False, 5)
        assert rig.probe(PANE + ".tab") == tab, "the click away went through to the tab row"
        # the keys: Ctrl+O down, the ring on FOCUS MODE, Down to the
        # other key and Up back, Enter presses it (and puts it up)
        ring = "(root.find(%s, 'objectName', 'headMenuRing')?.on?.objectName ?? '')" % PANE
        rig.key("ctrl+o")
        rig.wait_probe(PANE + ".headOpen", True, 5)
        rig.wait_probe(ring, "focusKey", 5)
        rig.key("Down")
        rig.wait_probe(ring, "popKey", 5)
        rig.key("Up")
        rig.wait_probe(ring, "focusKey", 5)
        rig.key("Return")
        rig.wait_probe("Config.assistant.focus", True, 5)
        rig.wait_probe(PANE + ".headOpen", False, 5)
        # Escape: the menu up, the plate still out, nothing typed lost
        rig.type("kept")
        rig.wait_probe(PANE + ".draft()", "kept", 5)
        rig.key("ctrl+o")
        rig.wait_probe(PANE + ".headOpen", True, 5)
        rig.key("Escape")
        rig.wait_probe(PANE + ".headOpen", False, 5)
        rig.settle(0.3)
        assert rig.probe("Assistant.plateOut !== null") and rig.probe(PANE + ".draft()") == "kept"
        rig.probe(PANE + ".takeDraft()")
        # the chat tab's: the window's key alone
        click(rig, "chatKey")
        rig.wait_probe(PANE + ".tab", "chat", 5)
        click(rig, "headMoreKey")
        rig.wait_probe(PANE + ".headOpen", True, 5)
        rig.settle(0.3)
        rig.shot("header-menu-chat")
        assert seen(rig, "focusKey") == [] and seen(rig, "popKey") == ["INTO A WINDOW"]
        rig.key("Escape")
        rig.wait_probe(PANE + ".headOpen", False, 5)
        # the header's shortcuts, as before
        rig.key("ctrl+h")
        rig.wait_probe(PANE + ".sheet", "history", 5)
        rig.key("ctrl+h")
        rig.wait_probe(PANE + ".sheet", "", 5)
    finally:
        shut(rig)


def tool_row_at_top(rig):
    """The index of the row at the top of the conversation's view."""
    return rig.probe("(function(v) { return v.indexAt(v.width / 2, v.contentY + 2); })(%s)" % VIEW)


def check_agents_key_raises_a_plate_over_the_conversation(rig):
    """The AGENTS key: a plate over the conversation with the agent, its
    state and time; the conversation still on show under it (no list in
    its place); the key again, a click away and Escape put it down; an
    agent's eye key brings the call that set it going into view."""
    try:
        opened(rig, "code")
        assert rig.probe("Assistant.code.send('agents 30 go')") is True
        rig.wait_for(lambda: rig.probe("Assistant.code.lingering && Assistant.code.agentsRunning === 1") or None, 15,
                     what="the reply, with the agent at work")
        # rows enough after it that the call is out of sight
        rig.probe("(function(c) { for (let i = 0; i < 30; i++) c.add('claude', 'Filler ' + i + ': the rods are lowered a notch.'); })(Assistant.code)")
        rig.probe(VIEW + ".positionViewAtEnd()")
        rig.settle(0.4)
        click(rig, "agentKey")
        rig.wait_probe(PANE + ".agentsOut", True, 5)
        rig.settle(0.5)
        rig.shot("agents-plate")
        assert rig.probe(PANE + ".sheet") == "", "a list in the conversation's place"
        assert rig.probe(VIEW + " !== null"), "the conversation is not on show under the agents' plate"
        said = rig.probe("(function(p) { const t = []; (function walk(i) { if (!i || !i.visible) return; if (typeof i.text === 'string' && i.text) t.push(i.text);"
                         " for (const k of i.children || []) walk(k); if (i.contentItem && i.contentItem !== i) walk(i.contentItem); })(p); return t; })"
                         "(root.find(%s, 'objectName', 'agentPlate'))" % PANE)
        assert "look into it" in said and any(s.startswith("RUNNING") for s in said) and "AT WORK" in said, said
        plate, key, lst = box(rig, "agentPlate"), box(rig, "agentKey"), box(rig, "talkView")
        assert plate["y"] + plate["h"] <= key["y"] + 0.5, "the plate over its key: %r %r" % (plate, key)
        assert plate["y"] >= lst["y"] - 0.5 and plate["x"] >= 0 and plate["x"] + plate["w"] <= rig.probe(PANE + ".width") + 0.5, (plate, lst)
        # the key again
        click(rig, "agentKey")
        rig.wait_probe(PANE + ".agentsOut", False, 5)
        # a click away (the header's title)
        click(rig, "agentKey")
        rig.wait_probe(PANE + ".agentsOut", True, 5)
        click(rig, "headTitle")
        rig.wait_probe(PANE + ".agentsOut", False, 5)
        # Escape: down, the plate still out
        click(rig, "agentKey")
        rig.wait_probe(PANE + ".agentsOut", True, 5)
        rig.key("Escape")
        rig.wait_probe(PANE + ".agentsOut", False, 5)
        assert rig.probe("Assistant.plateOut !== null")
        # the eye: the call at the top of the view, the plate down
        call = rig.probe("(function(l) { for (let i = 0; i < l.count; i++) if (l.get(i).ref === 'agent-1' && l.get(i).role === 'tool') return i; return -1; })(Assistant.code.log)")
        assert call >= 0
        assert tool_row_at_top(rig) != call
        click(rig, "agentKey")
        rig.wait_probe(PANE + ".agentsOut", True, 5)
        rig.settle(0.3)
        click(rig, "sheetAct")
        rig.wait_probe(PANE + ".agentsOut", False, 5)
        rig.wait_for(lambda: tool_row_at_top(rig) == call or None, 5, what="the agent's call at the top (%r)" % tool_row_at_top(rig))
    finally:
        shut(rig)


def check_agent_eye_opens_a_folded_stretch(rig):
    """Focus mode on, the agent's call folded inside a stretch of tool
    rows (a row of no height): the eye key opens that stretch, so the call
    itself is on show in the view, not the rows after it."""
    try:
        rig.probe("Config.assistant.focus = true")
        rig.probe("Assistant.code.clear()")
        rows = [("you", "look round", "", "", ""), ("tool", "ls", "Bash", "ok", "c1"), ("tool", "pwd", "Bash", "ok", "c2"),
                ("tool", "look into it", "Agent", "ok", "agent-x"), ("tool", "true", "Bash", "ok", "c3")]
        rows += [("claude", "Filler %d: the rods are lowered a notch." % i, "", "", "") for i in range(30)]
        for role, body, tag, outcome, ref in rows:
            rig.probe("Assistant.code.add(%r, %r, %r, %r, %r)" % (role, body, tag, outcome, ref))
        opened(rig, "code")
        rig.wait_for(lambda: rig.probe(PANE + ".stretches.of[3]") == 1 or None, 5, what="the calls folded into a stretch")
        rig.probe(VIEW + ".positionViewAtEnd()")
        rig.settle(0.4)
        assert rig.probe(PANE + ".openAgent('agent-x')") is True
        rig.settle(0.5)
        rig.shot("agent-eye-folded")
        on = """(function(v) {
            for (const d of v.contentItem.children)
                if (d.index === 3 && d.visible && !d.pooled && d.height > 0)
                    return d.y < v.contentY + v.height && d.y + d.height > v.contentY;
            return false;
        })(%s)""" % VIEW
        rig.wait_for(lambda: rig.probe(on) or None, 5,
                     what="the agent's call on show (top row %r, contentY %r)" % (tool_row_at_top(rig), rig.probe(VIEW + ".contentY")))
    finally:
        shut(rig)


def pasted(rig):
    paste = tool("wl-paste")
    r = subprocess.run([paste, "--no-newline"], env=rig.env(), stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=5)
    return r.stdout if r.returncode == 0 else None


def check_last_reply_has_copy_and_retry(rig):
    """Under the last reply, once it is in: room, then COPY and RETRY,
    clear of the reply and of the END tag, none while a reply comes.
    COPY puts Claude's messages since your last one on the clipboard
    (not its UPDATE rows); RETRY sends your last
    message again and a second reply comes."""
    # (what COPY put on the clipboard is read back: without wl-paste the
    # check would pass with COPY never looked at)
    try:
        tool("wl-paste")
    except RigError as e:
        raise Skip("COPY cannot be read back: %s" % e)
    try:
        opened(rig, "chat")
        assert rig.probe("Assistant.chat.send('slow first')") is True
        rig.wait_probe("Assistant.chat.busy", True, 5)
        rig.settle(0.5)
        assert seen(rig, "replyActs") == [], "the reply's keys while it comes"
        rig.wait_probe("Assistant.chat.busy", False, 15)
        rig.wait_for(lambda: seen(rig, "replyActs") or None, 5, what="the reply's keys")
        rig.probe(VIEW + ".positionViewAtEnd()")
        rig.settle(0.5)
        rig.shot("reply-keys")
        geo = rig.probe("""(function(v) {
            const col = v.contentItem;
            const rows = Array.from(col.children).filter(d => d.visible && d.role === 'claude');
            const last = rows.sort((a, b) => b.index - a.index)[0];
            const f = root.find(v, 'objectName', 'talkEnd');
            const k = [root.find(f, 'objectName', 'replyCopyKey'), root.find(f, 'objectName', 'replyRetryKey')];
            const tag = root.find(f, 'objectName', 'talkEndTag');
            const at = i => { const a = i.mapToItem(col, 0, 0); return {x: a.x, y: a.y, w: i.width, h: i.height}; };
            return {last: at(last), keys: k.map(at), tag: at(tag), s: Tokens.s(10)};
        })(%s)""" % VIEW)
        last, keys, tag = geo["last"], geo["keys"], geo["tag"]
        for k in keys:
            assert k["y"] >= last["y"] + last["h"] + geo["s"] - 0.5, "a key too close under the reply: %r %r" % (k, last)
            assert not overlap(k, tag), "a key over the END tag: %r %r" % (k, tag)
        assert not overlap(keys[0], keys[1]), keys
        # COPY: every CLAUDE message since your last one, a blank line
        # between, and not an UPDATE row
        rig.probe("(Assistant.chat.add('claude', 'Working on it.', 'update'), Assistant.chat.add('claude', 'One more thing.'))")
        rig.settle(0.3)
        want = "Slow reply to: slow first\n\nOne more thing."
        click(rig, "replyCopyKey")
        rig.wait_for(lambda: (pasted(rig) or "") == want or None, 5, what="the reply on the clipboard (%r)" % pasted(rig))
        # RETRY: the same words again, and another reply
        n = rig.probe("Assistant.chat.log.count")
        click(rig, "replyRetryKey")
        rig.wait_for(lambda: rig.probe("Assistant.chat.log.count") >= n + 2 and not rig.probe("Assistant.chat.busy") or None, 15,
                     what="the second reply")
        said = rig.probe("(function(l) { const o = []; for (let i = 0; i < l.count; i++) if (l.get(i).role === 'you') o.push(l.get(i).body); return o; })(Assistant.chat.log)")
        assert said == ["slow first", "slow first"], said
        calls = [c.get("text") for c in rig.claude_calls()]
        assert calls.count("slow first") == 2, calls
        # at the narrowest plate, still clear of each other
        rig.probe("Config.assistant.width = 320")
        rig.settle(0.6)
        rig.probe(VIEW + ".positionViewAtEnd()")
        rig.settle(0.4)
        rig.shot("reply-keys-narrow")
        a, b = box(rig, "replyCopyKey"), box(rig, "replyRetryKey")
        assert a and b and not overlap(a, b) and b["x"] + b["w"] <= rig.probe(PANE + ".width"), (a, b)
    finally:
        shut(rig)
