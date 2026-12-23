# tools/rig/checks/check_assistant_sure.py
"""The assistant's "are you sure?": with agents at work, the stop key,
Ctrl+C and ultracode turned off ask first (AssistantPane `confirming`).
On the plate only, through the probe and the keyboard, with the fake
claude: its `agents 30 ...` leaves an agent at work after the reply."""

import json
import os

from rig import REPO

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
RIG = {"group": "assistant-sure", "config": {"assistant": {"command": TEE}}, "timeout": 240}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
# what a check reads off the plate and the code tab
STATE = """(function(p, c) {
    return {confirming: p ? p.confirming : null, agents: c.agentsRunning, lingering: c.lingering, ultracode: c.ultracode,
            notes: (function() { const n = []; for (let i = 0; i < c.log.count; i++) if (c.log.get(i).role === "note") n.push(c.log.get(i).body); return n; })()};
})(""" + PANE + ", Assistant.code)"


def state(rig):
    return rig.probe(STATE)


def stdin_lines(rig):
    """What the shell has written to claude, as parsed JSON lines."""
    try:
        with open(os.path.join(rig.run_dir, "claude-stdin.log")) as f:
            return [json.loads(line) for line in f if line.strip()]
    except OSError:
        return []


def flags_sent(rig):
    """The ultracode values sent to a turn under way, in order."""
    return [m["request"]["settings"]["ultracode"] for m in stdin_lines(rig)
            if m.get("type") == "control_request" and m["request"].get("subtype") == "apply_flag_settings"]


def plate_with_an_agent(rig):
    """The plate out on the code tab, holding the keyboard, with an agent
    at work after the reply."""
    rig.probe("Assistant.code.clear()")
    rig.ipc("assistant", "code")
    rig.wait_probe(PANE + "?.tab ?? ''", "code")
    rig.settle(0.6)
    at = rig.probe("(function(p) { const a = p.mapToItem(null, p.width / 2, p.height / 2); return [a.x, a.y]; })(" + PANE + ")")
    rig.click(round(at[0]), round(at[1]))
    rig.settle(0.2)
    assert rig.probe("Assistant.code.send('agents 30 go')") is True
    rig.wait_for(lambda: state(rig)["lingering"] and state(rig)["agents"] == 1, 15, what="the reply, with the agent still at work")


def tidy(rig):
    rig.probe("(function(c) { if (c.lingering || c.busy) c.stop(); })(Assistant.code)")
    rig.wait_probe("Assistant.code.lingering || Assistant.code.busy", False, 15)
    rig.probe("(Assistant.code.clear(), Assistant.code.ultracode = false)")
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.panes.length", 0)


def check_stop_asks_first(rig):
    """The stop key and Ctrl+C ask while an agent is at work; Escape (or
    KEEP WORKING) leaves it be; a second Ctrl+C, or STOP, stops it."""
    mark = rig.mark()
    try:
        plate_with_an_agent(rig)
        # the stop key: asked, nothing stopped
        rig.probe(PANE + ".stopAsked(false)")
        rig.wait_probe(PANE + ".confirming", "stop")
        assert rig.spot("objectName", "sureBar", top=PANE) is not None
        rig.settle(0.3)
        s = state(rig)
        assert s["agents"] == 1 and s["lingering"], s
        # Escape: no
        rig.key("Escape")
        rig.wait_probe(PANE + ".confirming", "")
        assert rig.spot("objectName", "sureBar", top=PANE) is None
        assert state(rig)["agents"] == 1
        assert rig.probe("Assistant.plateOut") is not None, "the Escape that answered also put the plate away"
        # Ctrl+C asks, and a second one is the yes
        rig.key("ctrl+c")
        rig.wait_probe(PANE + ".confirming", "stop")
        assert state(rig)["agents"] == 1
        rig.key("ctrl+c")
        rig.wait_for(lambda: not state(rig)["lingering"], 10, what="the agent stopped")
        s = state(rig)
        assert s["confirming"] == "" and "agents stopped" in s["notes"], s
        # with nothing at work, the stop key asks nothing
        rig.probe(PANE + ".stopAsked(false)")
        assert rig.probe(PANE + ".confirming") == ""
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        tidy(rig)


def check_ultracode_off_asks_first(rig):
    """Ultracode turned off under an agent at work asks; the no leaves it
    on, TURN IT OFF sends it to the turn. Turned on, nothing is asked."""
    mark = rig.mark()
    try:
        plate_with_an_agent(rig)
        rig.probe("Assistant.code.setUltracode(true)")
        rig.wait_for(lambda: flags_sent(rig)[-1:] == [True], 5, what="ultracode on, sent")
        assert rig.probe(PANE + ".confirming") == ""
        rig.probe(PANE + ".ultra(false)")
        rig.wait_probe(PANE + ".confirming", "ultra")
        rig.settle(0.3)
        assert state(rig)["ultracode"] is True and flags_sent(rig) == [True], flags_sent(rig)
        rig.probe(PANE + ".confirmed(false)")
        assert state(rig)["ultracode"] is True and rig.probe(PANE + ".confirming") == ""
        # asked again, and the yes: the key of the bar
        rig.probe(PANE + ".ultra(false)")
        rig.wait_probe(PANE + ".confirming", "ultra")
        at = rig.wait_for(lambda: rig.spot("objectName", "sureYes", top=PANE), 5, what="the bar's yes")
        rig.click(round(at[0]), round(at[1]))
        rig.wait_for(lambda: flags_sent(rig) == [True, False], 5, what="ultracode off, sent")
        s = state(rig)
        assert s["ultracode"] is False and s["confirming"] == "" and s["agents"] == 1, s
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        tidy(rig)


def check_question_goes_with_the_agents(rig):
    """Asked, and the agent finishes: the question goes by itself."""
    try:
        plate_with_an_agent(rig)
        rig.probe(PANE + ".stopAsked(false)")
        rig.wait_probe(PANE + ".confirming", "stop")
        # (the fake's agent, done early: as its report would say)
        rig.probe("Assistant.code.agents = Assistant.code.agents.map(a => Object.assign({}, a, {status: 'done'}))")
        rig.wait_probe(PANE + ".confirming", "")
    finally:
        tidy(rig)
