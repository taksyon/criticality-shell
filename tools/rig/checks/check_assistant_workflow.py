# tools/rig/checks/check_assistant_workflow.py
"""The assistant's line for a workflow at work: under the status line, a
rod of how far it has got (by the phases of its script) and about how
long it has left (AssistantPane `workflows`, Assistant.workflowStep).

Through the probe, with the fake claude's `workflow` turn (the shape the
CLI 2.1.347 sends: task_progress with the whole workflow_progress list)
and with messages handed to the channel by hand, at times of the check's
choosing (`stamp`), for estimates in minutes. Shares the rig of
check_assistant_sure.py (the same options)."""

import json
import os
import re
import subprocess
import time

from rig import REPO, tool

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
RIG = {"group": "assistant-sure", "config": {"assistant": {"command": TEE}}, "timeout": 240}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
WINDOW = '(Assistant.panes.find(p => p.place === "window") ?? null)'


def item(name, top=PANE):
    """A probe expression for the item on show under a pane with that
    objectName (null when there is none, or it is hidden)."""
    return "root.find(%s, \"objectName\", %s)" % (top, json.dumps(name))


# what a check reads: the bar, its first line, and the code tab's workflows
BAR = """(function(p, c) {
    const bar = root.find(p, "objectName", "workflowBar");
    const left = root.find(p, "objectName", "workflowLeft");
    const name = root.find(p, "objectName", "workflowName");
    const tokens = root.find(p, "objectName", "workflowTokens");
    const first = c.agents.find(a => a.kind === "workflow" && a.status === "run");
    return {bar: bar !== null, words: left ? left.text : null, name: name ? name.text : null,
            tokens: tokens ? tokens.text : null, spent: first ? first.tokens : null, says: first ? p.workflowTokens(first) : null,
            fits: tokens && left ? tokens.x + tokens.width <= left.x && root.find(p, "objectName", "workflowRod") !== null
                                   && root.find(p, "objectName", "workflowRod").x + root.find(p, "objectName", "workflowRod").width <= tokens.x : null,
            rod: root.find(p, "objectName", "workflowRod") !== null, sweep: root.find(p, "objectName", "workflowSweep") !== null,
            more: bar ? root.find(bar, "text", "+1 MORE · AGENTS") !== null : false,
            flows: c.agents.filter(a => a.kind === "workflow").map(a => ({id: a.id, status: a.status, share: a.share, left: a.left, leftAt: a.leftAt,
                   now: Assistant.workflowLeft(a, Date.now()), phase: a.phase, phases: a.phases, units: a.units, done: a.unitsDone,
                   running: a.unitsRunning, title: a.phaseTitle})),
            agents: c.agentsRunning, lingering: c.lingering, busy: c.busy};
})(%s, Assistant.code)"""


def bar(rig, top=PANE):
    return rig.probe(BAR % top)


def now_ms():
    return int(time.time() * 1000)


def plate_on_code(rig):
    rig.probe("Assistant.code.clear()")
    rig.ipc("assistant", "code")
    rig.wait_probe(PANE + "?.tab ?? ''", "code")
    rig.settle(0.6)


def tidy(rig):
    rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); })(Assistant.code)")
    rig.wait_probe("Assistant.code.lingering || Assistant.code.busy", False, 15)
    rig.probe("(Assistant.code.clear(), Assistant.deskWork = true)")
    rig.ipc("assistant-window", "close")
    rig.wait_probe("Assistant.windowOpen", False)
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.panes.length", 0)


def keep_shot(rig, name, region=None):
    """A picture of the screen (or of a region of it, x, y, w, h), kept in
    the results' shots/ when RIG_KEEP_SHOTS=1 is set."""
    path = os.path.join(rig.shots_dir, name + ".png")
    os.makedirs(rig.shots_dir, exist_ok=True)
    where = ["-o", "HEADLESS-1"] if region is None else ["-g", "%d,%d %dx%d" % tuple(round(v) for v in region)]
    r = subprocess.run([tool("grim")] + where + [path], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True, timeout=60)
    assert r.returncode == 0, r.stdout
    assert os.path.getsize(path) > 500, "the screenshot %s is empty" % path
    if os.environ.get("RIG_KEEP_SHOTS") != "1":
        os.remove(path)
    return path


# ---- the messages of a workflow, as the CLI sends them ---------------


def phase(i, title):
    return {"type": "workflow_phase", "index": i, "title": title}


def agent(i, ph, title, state="start", started=True, took=None):
    a = {"type": "workflow_agent", "index": i, "label": "%s:%d" % (title, i), "state": state, "queuedAt": 1, "model": "claude-haiku-5-5"}
    if ph:
        a.update({"phaseIndex": ph, "phaseTitle": title})
    if started:
        a.update({"startedAt": 2, "agentId": "a%d" % i, "attempt": 1})
    if took is not None:
        a.update({"durationMs": took, "tokens": 1000, "toolCalls": 1})
    return a


def started(task, name):
    return {"type": "system", "subtype": "task_started", "task_id": task, "tool_use_id": "tu-" + task, "task_type": "local_workflow",
            "workflow_name": name, "description": "the " + name + " workflow"}


def progress(task, items, **extra):
    m = {"type": "system", "subtype": "task_progress", "task_id": task, "usage": {"total_tokens": 0, "tool_uses": 0, "duration_ms": 0},
         "workflow_progress": items}
    m.update(extra)
    return m


def tell(rig, message, at):
    """The code tab takes a message of the CLI's as written at `at` (epoch ms)."""
    rig.probe("(function(c) { c.stamp = %d; try { c.task(%s); } finally { c.stamp = 0; } })(Assistant.code)" % (at, json.dumps(message)))


# ---- the checks --------------------------------------------------------


def check_workflow_progress_is_worked_out(rig):
    """The share done goes by phases, never back; an estimate waits for an
    agent through and five seconds gone, counts down between steps, and
    goes half way to a new one; the words say it in minutes."""
    KEYS = ("phases", "phase", "title", "units", "done", "running", "share")

    def got(items, keys=None):
        g = rig.probe("Assistant.workflowProgress(%s)" % json.dumps(items))
        return g if keys is None else {k: g[k] for k in keys}

    p2 = [phase(1, "ask"), phase(2, "check")]
    assert got([])["share"] == -1
    assert got(p2, KEYS) == {"phases": 2, "phase": 0, "title": "", "units": 0, "done": 0, "running": 0, "share": 0}
    first = got(p2 + [agent(1, 1, "ask"), agent(2, 1, "ask", started=False)])
    assert {k: first[k] for k in KEYS} == {"phases": 2, "phase": 1, "title": "ask", "units": 2, "done": 0, "running": 1, "share": 0}, first
    assert (first["seen"], first["open"], first["alone"], first["missing"]) == (2, 2, True, 0), first
    assert got(p2 + [agent(1, 1, "ask", "done", took=700), agent(2, 1, "ask")])["share"] == 0.25
    both = p2 + [agent(1, 1, "ask", "done", took=700), agent(2, 1, "ask", "done", took=800)]
    assert got(both)["share"] == 0.5
    assert got(both + [agent(3, 2, "check")])["share"] == 0.5
    last = got(both + [agent(3, 2, "check", "done", took=500)])
    assert last["share"] == 1 and last["done"] == 3 and last["title"] == "check", last
    # any state but start and progress is through (a failed agent, say)
    assert got(p2 + [agent(1, 1, "ask", "error"), agent(2, 1, "ask")])["share"] == 0.25
    # no phases: not to be told, though the agents are counted
    bare = got([agent(1, 0, "x", "done", took=5), agent(2, 0, "x"), agent(3, 0, "x", started=False)], KEYS)
    assert bare == {"phases": 0, "phase": 0, "title": "", "units": 3, "done": 1, "running": 1, "share": -1}, bare
    assert got(p2 + [agent(1, 0, "x")])["share"] == -1
    # agents of several phases at work at once (each item found, then
    # fixed, then checked): a phase before the latest is whole only once
    # all its agents are through, and one whose phase before is still at
    # work is counted out of at least as many as that has
    p3 = [phase(1, "find"), phase(2, "fix"), phase(3, "verify")]
    finds = [agent(i, 1, "find", "done", took=1) for i in range(1, 6)]
    pipe = got(p3 + [agent(1, 1, "find", "done", took=1)] + [agent(i, 1, "find") for i in range(2, 6)] + [agent(6, 2, "fix")])
    assert abs(pipe["share"] - 0.2 / 3) < 1e-9 and pipe["phase"] == 2 and not pipe["alone"], pipe
    mixed = got(p3 + finds + [agent(6, 2, "fix", "done", took=1)] + [agent(i, 2, "fix") for i in range(7, 11)] + [agent(11, 3, "verify", "done", took=1)])
    assert abs(mixed["share"] - (1 + 0.2 + 0.2) / 3) < 1e-9, mixed
    # numbers the list skips: agents left out of it
    assert got(p2 + [agent(4, 1, "ask"), agent(5, 1, "ask")])["missing"] == 3

    t0 = now_ms() - 600000
    step = "Assistant.workflowStep(%s, %s, %d, %d)"
    row = {"started": t0, "share": 0.5, "left": -1, "leftAt": 0}
    # never back: an agent called in the phase at work lowers done of called
    s = rig.probe(step % (json.dumps(row), json.dumps(p2 + [agent(1, 1, "ask", "done", took=1), agent(2, 1, "ask")]), 0, t0 + 60000))
    assert s["share"] == 0.5 and s["unitsDone"] == 1 and s["units"] == 2, s
    # a list cut short tells nothing: as the CLI says, or as its numbers skip
    assert rig.probe(step % (json.dumps(row), json.dumps(both), 3, t0 + 60000))["share"] == -1
    cut = rig.probe(step % (json.dumps(row), json.dumps(p2 + [agent(3, 1, "ask", "done", took=1), agent(4, 1, "ask")]), 0, t0 + 60000))
    assert cut["share"] == -1 and cut["omitted"] == 2, cut
    # a phase calling its agents one at a time: no estimate (how many more
    # will come is anyone's guess); one that has had two at work is not
    one = dict(row, share=-1, phase=1, crowd=1)
    serial = rig.probe(step % (json.dumps(one), json.dumps(p2 + [agent(1, 1, "ask", "done", took=1), agent(2, 1, "ask")]), 0, t0 + 60000))
    assert serial["serial"] is True and serial["left"] == -1 and serial["share"] == 0.25, serial
    wide = rig.probe(step % (json.dumps(dict(one, crowd=2)), json.dumps(p2 + [agent(1, 1, "ask", "done", took=1), agent(2, 1, "ask")]), 0,
                             t0 + 60000))
    assert wide["serial"] is False and wide["left"] > 0, wide

    def eta(a, share, done, t, phases=2, serial=False):
        g = json.dumps({"done": done, "phases": phases, "serial": serial})
        return rig.probe("Assistant.workflowEta(%s, %s, %s, %d)" % (json.dumps(a), share, g, t))
    a = {"started": t0, "share": 0, "left": -1, "leftAt": 0}
    assert eta(a, 0.5, 1, t0 + 3000) == {"left": -1, "leftAt": 0}, "an estimate before five seconds"
    assert eta(a, 0.5, 0, t0 + 60000) == {"left": -1, "leftAt": 0}, "an estimate with no agent through"
    assert eta(a, -1, 1, t0 + 60000) == {"left": -1, "leftAt": 0}
    assert eta(a, 0.5, 1, t0 + 60000, serial=True) == {"left": -1, "leftAt": 0}, "an estimate one agent at a time"
    # not before a whole phase's share is done (or a quarter, with fewer
    # than four phases)
    assert eta(a, 0.1, 1, t0 + 60000, phases=5) == {"left": -1, "leftAt": 0}, "an estimate a tenth of the way"
    assert eta(a, 0.2, 1, t0 + 60000, phases=5)["left"] == 240000
    assert eta(a, 0.2, 1, t0 + 60000, phases=1) == {"left": -1, "leftAt": 0}
    first = eta(a, 0.5, 1, t0 + 60000)
    assert first == {"left": 60000, "leftAt": t0 + 60000}, first
    a = dict(a, share=0.5, **first)
    # nothing more done: it counts down as it stands
    assert eta(a, 0.5, 1, t0 + 70000) == first
    assert rig.probe("Assistant.workflowLeft(%s, %d)" % (json.dumps(a), t0 + 70000)) == 50000
    # more done: half way from what is left of the old one (40 s) to the
    # new one (80 s gone, a quarter to go: 26.7 s)
    again = eta(a, 0.75, 2, t0 + 80000)
    assert abs(again["left"] - 33333.3) < 1 and again["leftAt"] == t0 + 80000, again
    # run out, it stays at 0, never below; the next step makes it again
    # as it comes (half way from 0 would be short twice over)
    assert rig.probe("Assistant.workflowLeft(%s, %d)" % (json.dumps(a), t0 + 600000)) == 0
    redo = eta(a, 0.75, 2, t0 + 600000)
    assert abs(redo["left"] - 200000) < 1 and redo["leftAt"] == t0 + 600000, redo
    assert eta(a, 0.5, 2, t0 + 600000) == {"left": 600000, "leftAt": t0 + 600000}

    try:
        plate_on_code(rig)
        t = now_ms()

        def words(**a):
            row = {"share": 0.5, "left": -1, "leftAt": t, "units": 2, "unitsDone": 1, "started": t - 134000}
            row.update(a)
            return rig.probe("%s.workflowWords(%s, %d)" % (PANE, json.dumps(row), t))
        assert words() == "ESTIMATING"
        assert words(left=30000) == "UNDER A MINUTE LEFT"
        assert words(left=1000) == "UNDER A MINUTE LEFT"
        assert words(left=0) == "PAST ITS ESTIMATE"
        assert words(left=-1, serial=True, units=3) == "1/3 AGENTS DONE"
        assert words(left=240000) == "ABOUT 4 MIN LEFT"
        assert words(left=3900000) == "ABOUT 1 H 05 MIN LEFT"
        assert words(share=-1, units=3) == "1/3 AGENTS DONE"
        assert words(share=-1, units=-1) == "RUNNING 2:14"
    finally:
        tidy(rig)


def check_bar_follows_a_workflow(rig):
    """The fake CLI's workflow (three phases, five agents, twelve seconds):
    a line under the status line while it runs, its rod filling, ESTIMATING
    and then a time that shrinks; gone once the workflow is done."""
    mark = rig.mark()
    try:
        plate_on_code(rig)
        assert bar(rig)["bar"] is False
        assert rig.probe("Assistant.code.send('workflow 12 go')") is True
        rig.wait_for(lambda: bar(rig)["bar"], 10, what="the workflow's line")
        seen = []
        shot = False
        end = time.monotonic() + 30
        while time.monotonic() < end:
            b = bar(rig)
            flows = [f for f in b["flows"] if f["status"] == "run"]
            if not flows:
                break
            seen.append((b, flows[0]))
            if not shot and b["words"] == "UNDER A MINUTE LEFT":
                shot = True
                at = rig.probe("(function(p) { const a = p.mapToItem(null, 0, 0); return [a.x, a.y, p.width, p.height]; })(%s)" % PANE)
                keep_shot(rig, "workflow-plate-fake", at)
                foot = rig.probe("(function(i) { const a = i.mapToItem(null, 0, 0); return [a.x, a.y, i.width, i.height]; })(%s)" % item("workflowBar"))
                keep_shot(rig, "workflow-plate-fake-close", (foot[0] - 8, foot[1] - 40, foot[2] + 16, foot[3] + 120))
            time.sleep(0.15)
        assert seen, "no line seen"
        words = [b["words"] for b, f in seen if f["share"] >= 0]
        # (a sweep only until the first list of its phases has come)
        assert all(b["bar"] and (b["rod"], b["sweep"]) == ((True, False) if f["share"] >= 0 else (False, True)) for b, f in seen), seen
        assert sum(1 for _, f in seen if f["share"] < 0) <= 3, [f["share"] for _, f in seen]
        assert all(b["name"] == "look-build-check" for b, _ in seen), seen[-1]
        assert "ESTIMATING" in words and "UNDER A MINUTE LEFT" in words, words
        assert words.index("ESTIMATING") < words.index("UNDER A MINUTE LEFT"), words
        # (its last estimate, of a few seconds, may run out a moment before
        # the end comes)
        assert words[-1] in ("UNDER A MINUTE LEFT", "PAST ITS ESTIMATE"), words
        shares = [f["share"] for _, f in seen]
        assert shares == sorted(shares) and shares[-1] >= 2 / 3, shares
        assert max(f["phases"] for _, f in seen) == 3 and max(f["units"] for _, f in seen) == 5, seen[-1]
        # the tokens it has spent so far stand between the rod and the
        # time, counting up as its agents come through
        assert all(b["tokens"] == b["says"] for b, _ in seen if b["spent"] is not None and b["spent"] >= 0), [(b["tokens"], b["says"], b["spent"]) for b, _ in seen]
        figures = [b["tokens"] for b, _ in seen if b["tokens"]]
        assert figures and figures[-1].endswith("K TOK") and float(figures[-1].split("K")[0]) >= 20, figures
        spent = [b["spent"] for b, _ in seen if b["spent"] is not None and b["spent"] >= 0]
        assert spent == sorted(spent) and spent[-1] > spent[0], spent
        assert all(b["fits"] for b, _ in seen if b["tokens"] and b["rod"]), "the tokens lie over the rod or the time"
        says = [rig.probe("%s.workflowTokens({tokens: %s})" % (PANE, n)) for n in ("-1", "640", "41234", "99960", "412345", "1239000")]
        assert says == ["", "640 TOK", "41.2K TOK", "100K TOK", "412K TOK", "1.24M TOK"], says
        # estimates made one after another (a new one at each step done)
        # come down as the work does
        made = []
        for _, f in seen:
            if f["left"] >= 0 and (not made or made[-1] != (f["left"], f["leftAt"])):
                made.append((f["left"], f["leftAt"]))
        assert len(made) >= 2 and made[-1][0] < made[0][0], made
        assert all(f["now"] <= f["left"] for _, f in seen if f["left"] >= 0)
        # done: the line goes, the row says it is all done
        rig.wait_probe("Assistant.code.agents.some(a => a.kind === 'workflow' && a.status === 'done')", True, 10)
        b = bar(rig)
        assert b["bar"] is False and b["words"] is None, b
        done = b["flows"][0]
        assert done["share"] == 1 and done["left"] == -1 and done["units"] == 5 and done["done"] == 5, done
        rig.wait_probe("Assistant.code.lingering || Assistant.code.busy", False, 15)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        tidy(rig)


def check_bar_says_minutes_and_counts_down(rig):
    """Workflows told by hand, at times of the check's choosing: a time in
    minutes that comes down as phases go by; ESTIMATING before an agent
    is through; a sweep and a count of agents for one with no phases;
    three lines at most, then +1 MORE. On the plate and in the window."""
    mark = rig.mark()
    try:
        plate_on_code(rig)
        t0 = now_ms() - 240000
        tell(rig, started("w-a", "survey"), t0)
        tell(rig, progress("w-a", [phase(1, "look"), phase(2, "write"), agent(1, 1, "look")]), t0 + 1000)
        b = rig.wait_for(lambda: (lambda b: b if b["bar"] else None)(bar(rig)), 5, what="the line")
        assert b["words"] == "ESTIMATING" and b["rod"] and not b["sweep"], b
        assert b["name"] == "survey", b
        # half done in four minutes: about four minutes left
        tell(rig, progress("w-a", [phase(1, "look"), phase(2, "write"), agent(1, 1, "look", "done", took=239000)]), now_ms())
        rig.wait_for(lambda: bar(rig)["words"] == "ABOUT 4 MIN LEFT", 5, what="ABOUT 4 MIN LEFT")
        # the next phase begun, nothing more done: the estimate stands
        p = [phase(1, "look"), phase(2, "write"), agent(1, 1, "look", "done", took=239000)]
        tell(rig, progress("w-a", p + [agent(2, 2, "write"), agent(3, 2, "write")]), now_ms())
        b = bar(rig)
        assert b["words"] == "ABOUT 4 MIN LEFT" and b["name"] == "survey", b
        # three quarters: half way to 1:20 left
        tell(rig, progress("w-a", p + [agent(2, 2, "write", "done", took=1000), agent(3, 2, "write")]), now_ms())
        rig.wait_for(lambda: bar(rig)["words"] == "ABOUT 3 MIN LEFT", 5, what="ABOUT 3 MIN LEFT")

        # a second, with no agent through yet; a third with no phases; a fourth
        t = now_ms()
        tell(rig, started("w-b", "review"), t - 20000)
        tell(rig, progress("w-b", [phase(1, "read"), phase(2, "judge"), agent(1, 1, "read"), agent(2, 1, "read")]), t - 19000)
        tell(rig, started("w-c", "sweep"), t - 30000)
        tell(rig, progress("w-c", [agent(1, 0, "x", "done", took=9000), agent(2, 0, "x"), agent(3, 0, "x", started=False)]), t - 5000)
        tell(rig, started("w-d", "extra"), t)
        b = rig.wait_for(lambda: (lambda b: b if b["more"] else None)(bar(rig)), 5, what="+1 MORE")
        rows = rig.probe("""(function(bar) {
            const out = [];
            function walk(i) {
                if (i.objectName === "workflowRow") {
                    const left = root.find(i, "objectName", "workflowLeft");
                    out.push({words: left.text, rod: root.find(i, "objectName", "workflowRod") !== null,
                              sweep: root.find(i, "objectName", "workflowSweep") !== null});
                }
                for (let k = 0; k < i.children.length; k++)
                    walk(i.children[k]);
            }
            walk(bar);
            return out;
        })(%s)""" % item("workflowBar"))
        assert [r["words"] for r in rows] == ["ABOUT 3 MIN LEFT", "ESTIMATING", "1/3 AGENTS DONE"], rows
        assert [(r["rod"], r["sweep"]) for r in rows] == [(True, False), (True, False), (False, True)], rows
        rig.settle(0.4)
        at = rig.probe("(function(p) { const a = p.mapToItem(null, 0, 0); return [a.x, a.y, p.width, p.height]; })(%s)" % PANE)
        keep_shot(rig, "workflow-plate", at)
        foot = rig.probe("(function(i) { const a = i.mapToItem(null, 0, 0); return [a.x, a.y, i.width, i.height]; })(%s)" % item("workflowBar"))
        keep_shot(rig, "workflow-plate-close", (foot[0] - 8, foot[1] - 40, foot[2] + 16, foot[3] + 120))

        # the window shows the same (its right column, which would have
        # them, folded away)
        rig.probe("Assistant.deskWork = false")
        rig.ipc("assistant-window", "code")
        rig.wait_probe("Assistant.windowOpen", True)
        win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Assistant"], 15, what="the window")[0]
        rig.wait_probe(WINDOW + "?.shown ?? false", True)
        rig.wait_for(lambda: bar(rig, WINDOW)["more"], 10, what="the window's lines")
        rig.settle(0.6)
        win = [w for w in rig.windows() if w["title"] == "Assistant"][0]
        keep_shot(rig, "workflow-window", win["rect"])
        foot = rig.probe("(function(i) { const a = i.mapToItem(null, 0, 0); return [a.x, a.y, i.width, i.height]; })(%s)" % item("workflowBar", WINDOW))
        x, y = win["rect"][:2]
        keep_shot(rig, "workflow-window-close", (x + foot[0] - 8, y + foot[1] - 40, foot[2] + 16, foot[3] + 120))
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)

        # over, one way and another: their lines go
        tell(rig, {"type": "system", "subtype": "task_updated", "task_id": "w-d", "patch": {"status": "killed"}}, now_ms())
        rig.wait_for(lambda: not bar(rig)["more"], 5, what="+1 MORE gone")
        tell(rig, {"type": "system", "subtype": "task_notification", "task_id": "w-a", "status": "completed"}, now_ms())
        tell(rig, {"type": "system", "subtype": "task_notification", "task_id": "w-b", "status": "failed"}, now_ms())
        tell(rig, {"type": "system", "subtype": "task_updated", "task_id": "w-c", "patch": {"status": "completed"}}, now_ms())
        rig.wait_for(lambda: not bar(rig)["bar"], 5, what="the lines gone")
        flows = {f["id"]: f for f in bar(rig)["flows"]}
        assert {k: f["status"] for k, f in flows.items()} == {"w-a": "done", "w-b": "failed", "w-c": "done", "w-d": "stopped"}, flows
        assert all(f["left"] == -1 for f in flows.values()) and flows["w-a"]["share"] == 1, flows
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        tidy(rig)


# the tip on the first workflow's name: [up, its words]
TIP = """(function(p) {
    const n = root.find(p, "objectName", "workflowName");
    const t = n ? [...n.resources].find(r => r.objectName === "workflowTip") : null;
    return t ? [t.visible, t.text] : null;
})(%s)"""


def check_stage_is_in_the_names_tip(rig):
    """The line names the workflow alone; the stage it is in comes in a tip
    with the pointer on the name, follows the workflow on to the next
    stage, and goes with the pointer. The agents' plate says it too. On the
    plate and in the window, down to a small one."""
    mark = rig.mark()
    try:
        plate_on_code(rig)
        t = now_ms()
        p = [phase(1, "look"), phase(2, "write"), agent(1, 1, "look", "done", took=239000)]
        for top, name in ((PANE, "plate"), (WINDOW, "window")):
            if top is WINDOW:
                rig.probe("Assistant.code.clear()")
                rig.probe("Assistant.deskWork = false")
                rig.ipc("assistant", "close")
                rig.ipc("assistant-window", "code")
                rig.wait_for(lambda: rig.probe(WINDOW + "?.shown ?? false") or None, 15, what="the window's pane")
                rig.settle(1)
            tell(rig, started("w-s-" + name, "survey"), t - 60000)
            tell(rig, progress("w-s-" + name, p[:2] + [agent(1, 1, "look")]), t - 50000)
            b = rig.wait_for(lambda: (lambda b: b if b["bar"] else None)(bar(rig, top)), 5, what="the line")
            assert b["name"] == "survey", b
            assert rig.probe(TIP % top)[0] is False, "the tip is up with no pointer on the name"
            at = rig.probe("(function(i) { const a = i.mapToItem(null, 0, 0); return [a.x, a.y, i.width, i.height]; })(%s)" % item("workflowName", top))
            off = [0, 0]
            if top is WINDOW:
                w = [w for w in rig.windows() if w["title"] == "Assistant"][0]
                off = w["rect"][:2]
            rig.move(round(off[0] + at[0] + 12), round(off[1] + at[1] + at[3] / 2))
            rig.wait_for(lambda: rig.probe(TIP % top) == [True, "Stage 1 of 2: look"] or None, 5, what="the tip: %r" % rig.probe(TIP % top))
            keep_shot(rig, "workflow-stage-" + name)
            tell(rig, progress("w-s-" + name, p + [agent(2, 2, "write")]), now_ms())
            rig.wait_for(lambda: rig.probe(TIP % top) == [True, "Stage 2 of 2: write"] or None, 5, what="the next stage in the tip")
            assert bar(rig, top)["name"] == "survey"
            rig.move(round(off[0] + at[0] + 12), round(off[1] + at[1] - 200))
            rig.wait_for(lambda: rig.probe(TIP % top)[0] is False or None, 5, what="the tip gone")
        # the window at its smallest: the name still stands there, whole
        rig.swaymsg('[title="^Assistant$"] floating enable, resize set 380 620')
        rig.settle(1)
        n = rig.probe("(function(n, l) { return [n.width, n.implicitWidth, n.truncated, n.x + n.width < l.x]; })(%s, %s)" % (item("workflowName", WINDOW), item("workflowLeft", WINDOW)))
        assert n[0] >= n[1] > 0 and n[2] is False and n[3] is True, "the name in a small window: %s" % n
        rig.probe(WINDOW + ".toggleAgents()")
        said = rig.wait_for(lambda: rig.probe("(root.find(%s, 'objectName', 'agentPlate')?.children ?? []).length" % WINDOW) or None, 5, what="the agents' plate")
        assert said and rig.probe("""(function walk(i) { if (!i || !i.visible) return false; if (String(i.text ?? '').includes('stage 2 of 2: write')) return true;
            for (const k of (i.children || [])) if (walk(k)) return true; return i.contentItem && i.contentItem !== i ? walk(i.contentItem) : false; })(%s)""" % WINDOW)
        # nothing said of its stages yet, and a title with no count
        words = [rig.probe("%s.workflowStage(%s)" % (WINDOW, json.dumps(a))) for a in ({"phases": 0}, {"phases": 0, "phaseTitle": "x"}, {"phases": 3, "phase": 0})]
        assert words == ["No stage said yet", "Stage: x", "Stage 1 of 3"], words
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(function(p) { if (p) p.agentsOut = false; })(%s)" % WINDOW)
        tidy(rig)


def check_line_counts_down_between_messages(rig):
    """With no word from the CLI, the line's time still comes down (the
    pane's own second's tick): ABOUT 1 MIN LEFT to UNDER A MINUTE LEFT, and
    that to PAST ITS ESTIMATE once it has run out; the next step makes it
    again. A list whose numbers skip gets the sweep. The tick stops with
    no workflow's line up."""
    mark = rig.mark()
    try:
        plate_on_code(rig)
        p = [phase(1, "a"), phase(2, "b"), agent(1, 1, "a", "done", took=60000)]
        # half done 63 s in: 63 s left
        t = now_ms()
        tell(rig, started("w-x", "count"), t - 63000)
        tell(rig, progress("w-x", p), t)
        b = rig.wait_for(lambda: (lambda b: b if b["bar"] else None)(bar(rig)), 5, what="the line")
        assert b["words"] == "ABOUT 1 MIN LEFT", b
        made = (b["flows"][0]["left"], b["flows"][0]["leftAt"])
        rig.wait_for(lambda: bar(rig)["words"] == "UNDER A MINUTE LEFT", 8, what="UNDER A MINUTE LEFT, with no message")
        f = bar(rig)["flows"][0]
        assert (f["left"], f["leftAt"]) == made, (f, made)
        tell(rig, {"type": "system", "subtype": "task_notification", "task_id": "w-x", "status": "completed"}, now_ms())
        rig.wait_for(lambda: not bar(rig)["bar"], 5, what="the line gone")

        # 5 s left: past its estimate once that has gone, then a step
        t = now_ms()
        tell(rig, started("w-y", "overrun"), t - 9000)
        tell(rig, progress("w-y", p), t - 2000)
        rig.wait_for(lambda: bar(rig)["words"] == "UNDER A MINUTE LEFT", 5, what="the line")
        rig.wait_for(lambda: bar(rig)["words"] == "PAST ITS ESTIMATE", 9, what="PAST ITS ESTIMATE, with no message")
        tell(rig, progress("w-y", p + [agent(2, 2, "b")]), now_ms())
        b = bar(rig)
        f = [f for f in b["flows"] if f["status"] == "run"][0]
        assert b["words"] == "UNDER A MINUTE LEFT" and f["left"] > 10000, b
        tell(rig, {"type": "system", "subtype": "task_notification", "task_id": "w-y", "status": "completed"}, now_ms())

        # numbers that skip (three agents left out of the list): a sweep
        t = now_ms()
        tell(rig, started("w-z", "long"), t - 60000)
        tell(rig, progress("w-z", [phase(1, "a"), agent(4, 1, "a", "done", took=1), agent(5, 1, "a")]), t)
        b = rig.wait_for(lambda: (lambda b: b if b["bar"] else None)(bar(rig)), 5, what="the line")
        assert b["sweep"] and not b["rod"] and b["words"] == "1/2 AGENTS DONE", b
        tell(rig, {"type": "system", "subtype": "task_notification", "task_id": "w-z", "status": "completed"}, now_ms())
        rig.wait_for(lambda: not bar(rig)["bar"], 5, what="the line gone")

        # an agent at work, no workflow, the agents list not on show: no tick
        tell(rig, {"type": "system", "subtype": "task_started", "task_id": "g-1", "tool_use_id": "tu-g-1", "task_type": "local_agent",
                   "subagent_type": "general-purpose", "description": "an agent"}, now_ms())
        rig.wait_probe("Assistant.code.agentsRunning", 1)
        assert rig.probe(PANE + ".sheet") != "agents"
        was = rig.probe(PANE + ".now")
        time.sleep(2.2)
        assert rig.probe(PANE + ".now") == was, "the pane's clock ticks with no workflow's line up"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        tidy(rig)


def check_unknown_progress_sweeps(rig):
    """A workflow with no phases declared: a sweep and how many agents are
    through, no time; gone when it is done."""
    try:
        plate_on_code(rig)
        assert rig.probe("Assistant.code.send('workflow 6 bare go')") is True
        rig.wait_for(lambda: bar(rig)["bar"], 10, what="the workflow's line")
        b = rig.wait_for(lambda: (lambda b: b if b["words"] and b["words"].endswith("AGENTS DONE") else None)(bar(rig)), 10, what="a count")
        assert b["sweep"] and not b["rod"], b
        assert re.fullmatch(r"\d/\d AGENTS DONE", b["words"]), b
        assert b["flows"][0]["share"] == -1 and b["flows"][0]["left"] == -1, b
        rig.wait_probe("Assistant.code.agents.some(a => a.kind === 'workflow' && a.status === 'done')", True, 15)
        assert bar(rig)["bar"] is False
    finally:
        tidy(rig)


def check_bar_goes_when_the_workflow_does(rig):
    """Failed, stopped, or the CLI gone half way with no word on it: the
    line goes each time."""
    try:
        plate_on_code(rig)
        for prompt, how, want in (("workflow 6 fail go", None, "failed"), ("workflow 30 go", "stop", "stopped"),
                                  ("workflow 6 quit go", "plain", "ended")):
            rig.probe("Assistant.code.clear()")
            if how == "plain":
                # (the rig's plain fake claude: behind claude-tee, whose tee
                # waits on the stdin the shell holds open, a claude that
                # leaves is not seen to go)
                rig.write_config({"assistant": {"command": "claude"}})
                rig.wait_probe("Config.assistant.command", "claude")
            assert rig.probe("Assistant.code.send(%s)" % json.dumps(prompt)) is True
            rig.wait_for(lambda: bar(rig)["bar"], 10, what="the line of " + prompt)
            if how == "stop":
                rig.wait_probe("Assistant.code.lingering", True, 10)
                rig.probe("Assistant.code.stop()")
            rig.wait_for(lambda: [f["status"] for f in bar(rig)["flows"]] == [want], 20, what="%s: %s" % (prompt, want))
            b = bar(rig)
            assert b["bar"] is False and b["flows"][0]["left"] == -1, (prompt, b)
            rig.wait_probe("Assistant.code.lingering || Assistant.code.busy", False, 15)
    finally:
        rig.write_config({"assistant": {"command": TEE}})
        rig.wait_probe("Config.assistant.command", TEE)
        tidy(rig)


def check_an_agent_has_no_bar(rig):
    """An agent that is not a workflow, at work after the reply: no line."""
    try:
        plate_on_code(rig)
        assert rig.probe("Assistant.code.send('agents 3 go')") is True
        rig.wait_for(lambda: (lambda b: b["lingering"] and b["agents"] == 1)(bar(rig)), 15, what="the agent at work")
        b = bar(rig)
        assert b["bar"] is False and b["flows"] == [], b
        assert rig.probe("Assistant.code.workflowsRunning.length") == 0
        rig.wait_probe("Assistant.code.lingering", False, 15)
    finally:
        tidy(rig)
