# tools/rig/checks/check_assistant_switch.py
"""A switch of the model, the permission mode or ultracode is said on the
conversation, in a row of the panel's own, once it took effect: at once with
no claude up, and as the claude that is up answers that it has changed over,
the turn under way with it. Refused, that is what it says, and the mode's
key goes back to the mode it is in. The same value picked again says
nothing, and going through the modes leaves one row."""

import json
import os

from rig import REPO

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
RIG = {"group": "assistant-switch", "config": {"assistant": {"command": TEE}, "appearance": {"fontScale": 1.1}}, "timeout": 180}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
CODE = "Assistant.code"
NOTES = """(function(l) { const o = []; for (let i = 0; i < l.count; i++) if (l.get(i).role === 'note') o.push([l.get(i).tag, l.get(i).body]);
    return o; })(Assistant.code.log)"""


def _orders(rig):
    """What claude was asked to change, in order."""
    try:
        with open(os.path.join(rig.run_dir, "claude-stdin.log")) as f:
            said = [json.loads(line) for line in f if line.strip()]
    except OSError:
        return []
    return [{k: v for k, v in m["request"].items()} for m in said if m.get("type") == "control_request"
            and m["request"].get("subtype") in ("set_model", "set_permission_mode", "apply_flag_settings")]


def _open(rig):
    rig.probe("(function(c) { c.clear(); c.pickModel = ''; c.mode = 'manual'; c.ultracode = false; })(%s)" % CODE)
    rig.ipc("assistant", "code")
    rig.wait_probe(PANE + "?.tab ?? ''", "code")
    rig.settle(0.6)


def _tidy(rig):
    rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); })(%s)" % CODE)
    rig.wait_probe("%s.idle" % CODE, True, 15)
    rig.probe("(function(c) { c.clear(); c.pickModel = ''; c.mode = 'manual'; c.ultracode = false; Assistant.save(); })(%s)" % CODE)
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.panes.length", 0)


def _pick(rig, menu, label):
    """One of a menu's rows, from its key."""
    rig.probe("%s.toggleMenu(%s)" % (PANE, json.dumps(menu)))
    rig.wait_probe(PANE + ".menu", menu)
    done = rig.probe("""(function(p) { const m = root.find(p, 'objectName', 'bankMenu');
        const at = m.items.findIndex(i => i.label === %s && !i.head); if (at < 0) return false; m.picked(at); return true; })(%s)""" % (json.dumps(label), PANE))
    assert done, "no %s on the %s menu" % (label, menu)


def check_a_switch_is_said(rig):
    mark = rig.mark()
    try:
        _open(rig)
        n = len(_orders(rig))
        assert rig.probe("%s.send('hello')" % CODE) is True
        rig.wait_probe("%s.idle && %s.log.count === 2" % (CODE, CODE), True, 15)
        # no claude up: at once, and the next one is started with it
        _pick(rig, "model", "opus")
        assert rig.probe(NOTES) == [["set-model", "switched to model opus"]], rig.probe(NOTES)
        _pick(rig, "model", "opus")
        _pick(rig, "model", "sonnet")
        assert rig.probe(NOTES) == [["set-model", "switched to model sonnet"]], "one row for a switch gone on from: %r" % rig.probe(NOTES)
        _pick(rig, "mode", "auto")
        _pick(rig, "mode", "edits")
        rig.probe("%s.ultra(true)" % PANE)
        want = [["set-model", "switched to model sonnet"], ["set-mode", "switched to edits mode"], ["set-ultra", "ultracode on"]]
        assert rig.probe(NOTES) == want, rig.probe(NOTES)
        rig.settle(0.4)
        rig.shot("switch-notes")
        assert len(_orders(rig)) == n, "asked of a claude that is not up: %r" % _orders(rig)[n:]
        # kept with the conversation
        kept = [[r["tag"], r["body"]] for r in rig.probe("%s.dump().log" % CODE) if r["role"] == "note"]
        assert kept == want, kept
        assert rig.probe("%s.send('hello again')" % CODE) is True
        rig.wait_probe("%s.idle" % CODE, True, 15)
        args = rig.claude_calls()[-1]["args"]
        assert args[args.index("--model") + 1] == "sonnet" and args[args.index("--permission-mode") + 1] == "acceptEdits", args
        assert rig.probe(NOTES) == want, rig.probe(NOTES)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_a_turn_under_way_changes_over(rig):
    """Asked of the claude that is up, and said once it answers: under the
    message being answered, with nothing of the turn lost."""
    mark = rig.mark()
    try:
        _open(rig)
        n = len(_orders(rig))
        assert rig.probe("%s.send('slow one')" % CODE) is True
        rig.wait_probe("%s.status" % CODE, "THINKING", 10)
        # (in one breath: not said before claude has answered)
        assert rig.probe("(%s.setModel('haiku'), %s)" % (CODE, NOTES)) == [], "said before it took effect"
        rig.wait_probe(NOTES, [["set-model", "switched to model haiku"]], 5)
        rig.probe("%s.setMode('plan')" % CODE)
        rig.probe("%s.setUltracode(true)" % CODE)
        want = [["set-model", "switched to model haiku"], ["set-mode", "switched to plan mode"], ["set-ultra", "ultracode on"]]
        rig.wait_probe(NOTES, want, 5)
        assert _orders(rig)[n:] == [{"subtype": "set_model", "model": "haiku"}, {"subtype": "set_permission_mode", "mode": "plan"},
                                    {"subtype": "apply_flag_settings", "settings": {"ultracode": True}}], _orders(rig)[n:]
        # the mode it is in, picked again: asked of claude, which may have
        # left it, and nothing said
        rig.probe("%s.setMode('plan')" % CODE)
        rig.wait_for(lambda: len(_orders(rig)) == n + 4 or None, 5, what="the mode asked for again")
        assert _orders(rig)[-1] == {"subtype": "set_permission_mode", "mode": "plan"}, _orders(rig)[-1]
        rig.wait_probe("%s.idle" % CODE, True, 15)
        rows = rig.probe("(function(l) { const o = []; for (let i = 0; i < l.count; i++) o.push(l.get(i).role); return [o, l.get(l.count - 1).body]; })(%s.log)" % CODE)
        assert rows == [["you", "note", "note", "note", "claude"], "Slow reply to: slow one"], rows
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_a_switch_refused_is_no_switch(rig):
    mark = rig.mark()
    try:
        _open(rig)
        assert rig.probe("%s.send('slow, and refuses')" % CODE) is True
        rig.wait_probe("%s.status" % CODE, "THINKING", 10)
        rig.probe("%s.setMode('auto')" % CODE)
        rig.wait_probe(NOTES, [["", "not switched to auto mode: not to be had here"]], 5)
        assert rig.probe("%s.mode" % CODE) == "manual", "the key says a mode it is not in"
        rig.probe("%s.setModel('opus')" % CODE)
        rig.wait_for(lambda: len(rig.probe(NOTES)) == 2 or None, 5, what="the model refused")
        assert rig.probe(NOTES)[1] == ["", "not switched to model opus in this turn (not to be had here): it has the next one"], rig.probe(NOTES)
        rig.wait_probe("%s.idle" % CODE, True, 15)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _tidy(rig)


def check_a_switch_outlives_the_shell(rig):
    """Switched in a turn that goes on over a restart, it is on the
    conversation once, from the job's own journal."""
    try:
        _open(rig)
        assert rig.probe("%s.send('slow over a restart')" % CODE) is True
        rig.wait_probe("%s.status" % CODE, "THINKING", 10)
        rig.probe("%s.setMode('auto')" % CODE)
        rig.wait_probe(NOTES, [["set-mode", "switched to auto mode"]], 5)
        rig.restart_shell("KILL", sync=False)
        rig.wait_probe("Assistant.loaded && %s.idle && %s.log.count === 3" % (CODE, CODE), True, 25)
        assert rig.probe(NOTES) == [["set-mode", "switched to auto mode"]], rig.probe(NOTES)
        assert rig.probe("[%s.mode, %s.log.get(2).body]" % (CODE, CODE)) == ["auto", "Slow reply to: slow over a restart"]
    finally:
        _tidy(rig)
