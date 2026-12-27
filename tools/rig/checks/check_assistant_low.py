# tools/rig/checks/check_assistant_low.py
"""The assistant in a low window (tiled with another over or under it):
what stands round the conversation draws in (AssistantPane `low`), so
that more than half of the height is still for reading with workflows at
work. The tabs go up into the header where they fit, and keep a row of
their own in a narrow window, and the keys over the box go behind one;
every key is still on show, inside the window and clear of the others. A window of an ordinary height is laid
out as it was. The pictures (in the results dir's shots/) are each size."""

import json

RIG = {
    "size": (1800, 1125),
    "config": {"appearance": {"fontScale": 1.1}, "editor": {"bench": True}},
    "sway_config": ['for_window [title="^Assistant$"] floating enable, border none', "floating_maximum_size -1 x -1",
                    "floating_minimum_size 100 x 100"],
    "group": "assistant-low",
    "timeout": 240,
}

WINDOW = '(Assistant.panes.find(p => p.place === "window") ?? null)'
HEAD = ["chatKey", "codeKey", "benchKey", "historyKey", "newKey", "headMoreKey"]
BANK = ["attachKey", "commandKey", "agentKey", "modelKey", "modeKey", "dictateKey"]
# the parts on show, each a box in the pane's space, and how the pane is laid out
LAID = """(function(p, names) {
    const out = {};
    for (const n of names) {
        const it = root.find(p, 'objectName', n);
        if (!it) continue;
        const a = it.mapToItem(p, 0, 0);
        out[n] = {x: a.x, y: a.y, w: it.width, h: it.height};
    }
    let rows = 0;
    (function walk(i) { if (!i || !i.visible) return; if (i.objectName === 'workflowRow') rows++;
        for (const k of (i.children || [])) walk(k); })(p);
    return {low: p.low, w: p.width, h: p.height, parts: out, rows: rows,
            more: root.find(p, 'text', '+1 MORE · AGENTS') !== null};
})(%s, %s)""" % (WINDOW, json.dumps(HEAD + BANK + ["bankMenuKey", "sendKey", "messageBox", "headTitle", "usage5h", "talkView", "workflowBar"]))


def flow(rig, task):
    """A workflow at work on the code tab, as the CLI tells of one."""
    said = [{"type": "system", "subtype": "task_started", "task_id": task, "tool_use_id": "tu-" + task,
             "task_type": "local_workflow", "workflow_name": task, "description": task},
            {"type": "system", "subtype": "task_progress", "task_id": task,
             "usage": {"total_tokens": 0, "tool_uses": 0, "duration_ms": 0},
             "workflow_progress": [{"type": "workflow_phase", "index": 1, "title": "look"},
                                   {"type": "workflow_agent", "index": 1, "label": "look:1", "state": "start", "queuedAt": 1,
                                    "startedAt": 2, "agentId": "a1", "attempt": 1, "phaseIndex": 1, "phaseTitle": "look"}]}]
    for m in said:
        rig.probe("Assistant.code.task(%s)" % json.dumps(m))


def sized(rig, w, h):
    """The window w x h, settled: how its pane is laid out."""
    rig.swaymsg('[title="^Assistant$"] resize set %d %d' % (w, h))
    rig.wait_for(lambda: [x for x in rig.windows() if x["title"] == "Assistant" and x["rect"][2:] == [w, h]
                          or x["title"] == "Assistant" and tuple(x["rect"][2:]) == (w, h)] or None, 10, what="the window %d x %d" % (w, h))
    rig.wait_for(lambda: abs(rig.probe(WINDOW + ".height") - h) < 60 or None, 5, what="the pane %d high" % h)
    rig.settle(0.8)
    rig.shot("low-%dx%d" % (w, h))
    return rig.probe(LAID)


def overlap(a, b):
    return a["x"] + a["w"] > b["x"] + 0.5 and b["x"] + b["w"] > a["x"] + 0.5 and \
        a["y"] + a["h"] > b["y"] + 0.5 and b["y"] + b["h"] > a["y"] + 0.5


def holds(what, laid):
    """Every key on show, inside the pane, and nothing over anything."""
    parts = laid["parts"]
    # (a low one's bank is behind one key: check_assistant_bank_menu)
    missing = [k for k in HEAD + ["sendKey"] + (["bankMenuKey"] if laid["low"] else BANK) if k not in parts]
    assert not missing, "%s: not on show: %r" % (what, missing)
    for n, b in parts.items():
        assert b["w"] > 0 and b["h"] > 0 and b["x"] >= -0.5 and b["x"] + b["w"] <= laid["w"] + 0.5, "%s: %s %r" % (what, n, b)
        assert b["y"] >= -1.5 and b["y"] + b["h"] <= laid["h"] + 0.5, "%s: %s %r" % (what, n, b)
    names = [n for n in parts if n != "headTitle"]
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            assert not overlap(parts[a], parts[b]), "%s: %s is over %s: %r" % (what, a, b, parts)


def check_low_window_keeps_room_to_read(rig):
    """875 x 510 with two workflows at work: over half of the pane is the
    conversation, the tabs are in the header, one workflow has a line and
    the other is counted; 440 x 510: the tabs under the header, shorter;
    640 x 900: as it always was. Low and back again leaves it the same."""
    mark = rig.mark()
    try:
        rig.probe("(Assistant.used5h = 0.42, Assistant.used7d = 0.18, Assistant.resets5h = 0, Assistant.resets7d = 0)")
        rig.ipc("assistant-window", "code")
        rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
        for t in ("survey", "review"):
            flow(rig, t)
        tall = sized(rig, 640, 900)
        holds("tall", tall)
        assert not tall["low"] and "headTitle" in tall["parts"] and tall["rows"] == 2, tall
        assert tall["parts"]["chatKey"]["h"] == rig.probe("Tokens.s(38)"), tall

        low = sized(rig, 875, 510)
        holds("low", low)
        p = low["parts"]
        assert low["low"] and "headTitle" not in p and low["rows"] == 1 and low["more"], low
        assert abs((p["chatKey"]["y"] + p["chatKey"]["h"] / 2) - (p["headMoreKey"]["y"] + p["headMoreKey"]["h"] / 2)) <= 1, p
        share = p["talkView"]["h"] / low["h"]
        print("low 875x510: %d of %d px to read (%d%%)" % (p["talkView"]["h"], low["h"], share * 100))
        assert share > 0.7, "only %d%% of a low window is for reading: %r" % (share * 100, low)

        # at a larger text size too: the code tab's name goes short for it
        rig.probe("Config.appearance.fontScale = 1.28")
        large = sized(rig, 875, 510)
        holds("low, large text", large)
        q = large["parts"]
        assert "headTitle" not in q and abs((q["chatKey"]["y"] + q["chatKey"]["h"] / 2) - (q["headMoreKey"]["y"] + q["headMoreKey"]["h"] / 2)) <= 1, q
        print("low 875x510, text x1.28: %d of %d px to read (%d%%)" % (q["talkView"]["h"], large["h"], q["talkView"]["h"] / large["h"] * 100))
        rig.probe("Config.appearance.fontScale = 1.1")

        narrow = sized(rig, 440, 510)
        holds("narrow", narrow)
        n = narrow["parts"]
        assert narrow["low"] and "headTitle" in n and n["chatKey"]["y"] >= n["headMoreKey"]["y"] + n["headMoreKey"]["h"], narrow
        assert n["chatKey"]["h"] < tall["parts"]["chatKey"]["h"], narrow
        share = n["talkView"]["h"] / narrow["h"]
        print("low 440x510: %d of %d px to read (%d%%)" % (n["talkView"]["h"], narrow["h"], share * 100))
        assert share > 0.6, "only %d%% of a low, narrow window is for reading: %r" % (share * 100, narrow)

        again = sized(rig, 640, 900)
        assert again == tall, "not as it was: %r, then %r" % (tall, again)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); })(Assistant.code)")
        rig.probe("(Assistant.code.clear(), Config.appearance.fontScale = 1.1)")
        rig.probe("(Assistant.used5h = -1, Assistant.used7d = -1)")
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False, 10)
