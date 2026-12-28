# tools/rig/checks/check_assistant_commands.py
"""Slash commands typed to the assistant: one that can be used on the tab is
in the glass's green as it is typed, one only a terminal's Claude Code has in
its red, and any other word, a path too, as the rest of the message. /model
and /effort are the panel's own: alone they put their menu up, with a name
they pick it, and nothing of them goes to Claude."""

import json
import os

from rig import REPO

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
RIG = {"group": "assistant-commands", "config": {"assistant": {"command": TEE}, "appearance": {"fontScale": 1.1}}, "timeout": 180}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
INK = PANE + ".entry.ink"


def _open(rig, tab="code"):
    rig.probe("(function(c) { c.clear(); c.pickModel = ''; c.effort = ''; c.ultracode = false; })(Assistant.%s)" % tab)
    rig.ipc("assistant", tab)
    rig.wait_probe(PANE + "?.tab ?? ''", tab)
    rig.settle(0.8)
    at = rig.wait_for(lambda: rig.spot("objectName", "messageBox", top=PANE), 5, what="the box to type in")
    rig.click(round(at[0]), round(at[1]))
    rig.settle(0.2)
    rig.probe(PANE + ".entry.clear()")


def _type(rig, words):
    rig.probe(PANE + ".entry.clear()")
    rig.type(words)
    rig.wait_probe(PANE + ".draft()", words, 5)


def _notes(rig, tab="code"):
    return rig.probe("(function(l) { const o = []; for (let i = 0; i < l.count; i++) o.push(l.get(i).role + ': ' + l.get(i).body); return o; })(Assistant.%s.log)" % tab)


def check_a_command_is_lit_as_it_is_known(rig):
    mark = rig.mark()
    green, red = rig.probe("[String(Colours.displayUranium), String(Colours.displayAccent)]")
    try:
        _open(rig)
        rig.probe("(Assistant.code.commands = [], Assistant.commandsHeard = ['compact', 'my-skill', 'plug:do'], true)")
        for words, want in [("/model", [[0, 6, green]]), ("/mode", []), ("/model opus", [[0, 6, green]]), ("/compact now", [[0, 8, green]]),
                            ("/my-skill", [[0, 9, green]]), ("/plug:do it", [[0, 8, green]]), ("  /btw why", [[2, 4, green]]),
                            ("/vim", [[0, 4, red]]), ("/resume it", [[0, 7, red]]),
                            ("/home/rig", []), ("/nothing", []), ("/models", []), ("use /model", []), ("hello", [])]:
            _type(rig, words)
            got = rig.probe(INK + ".inked()")
            assert got == want, "%r: %r, not %r" % (words, got, want)
        # shot, one of each
        for words, name in [("/model opus", "command-here"), ("/resume the last one", "command-terminal")]:
            _type(rig, words)
            rig.settle(0.3)
            rig.shot(name)
        # going back in it, and the words cleared
        _type(rig, "/model")
        rig.key("BackSpace")
        rig.wait_probe(INK + ".inked()", [], 3)
        rig.key("ctrl+z")
        # the other tab has the panel's own only
        rig.ipc("assistant", "chat")
        rig.wait_probe(PANE + ".tab", "chat")
        rig.settle(0.5)
        for words, want in [("/compact", red), ("/btw", green), ("/effort", green)]:
            rig.probe("(%s.entry.text = %s, true)" % (PANE, json.dumps(words)))
            got = rig.probe(INK + ".inked()")
            assert got == [[0, len(words), want]], "%r on the chat tab: %r" % (words, got)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(%s?.entry.clear(), Assistant.commandsHeard = [], true)" % PANE)
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0)


def check_model_and_effort_are_run_here(rig):
    mark = rig.mark()
    n = len(rig.claude_calls())
    try:
        _open(rig)
        _type(rig, "/model")
        rig.key("Return")
        rig.wait_probe("[%s.menu, %s.draft()]" % (PANE, PANE), ["model", ""], 5)
        # the menu has the keys: down one, and taken
        rig.key("Down")
        rig.key("Return")
        rig.wait_probe(PANE + ".menu", "", 5)
        first = rig.probe("Assistant.code.pickModel")
        assert first in ("fable", "opus"), first
        _type(rig, "/model haiku")
        rig.key("Return")
        rig.wait_probe("[Assistant.code.pickModel, %s.draft()]" % PANE, ["haiku", ""], 5)
        _type(rig, "/effort high")
        rig.key("Return")
        rig.wait_probe("[Assistant.code.effort, %s.draft()]" % PANE, ["high", ""], 5)
        assert _notes(rig) == ["note: switched to model haiku"], _notes(rig)
        # one there is not: said, and the words left to put right
        _type(rig, "/model gpt")
        rig.key("Return")
        rig.wait_for(lambda: len(_notes(rig)) == 2 or None, 5, what="the word on a model there is not")
        assert _notes(rig)[1] == "note: no model gpt here: default, fable, opus, sonnet, haiku", _notes(rig)
        assert rig.probe("[Assistant.code.pickModel, %s.draft()]" % PANE) == ["haiku", "/model gpt"]
        _type(rig, "/model default")
        rig.key("Return")
        rig.wait_probe("Assistant.code.pickModel", "", 5)
        assert len(rig.claude_calls()) == n and rig.probe("Assistant.code.idle"), "claude was run for the panel's own command"
        # any other goes to Claude, as it did
        _type(rig, "/compact")
        rig.key("Return")
        rig.wait_for(lambda: "you: /compact" in _notes(rig) or None, 5, what="/compact sent")
        rig.wait_probe("Assistant.code.idle", True, 15)
        # and what it named then is kept for the next shell
        assert rig.probe("Assistant.commandsHeard") == ["compact", "review"]
        rig.settle(0.5)
        rig.restart_shell()
        rig.wait_probe("Assistant.loaded && Assistant.commandsHeard.length === 2", True, 15)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(function(c) { if (c.busy) c.stop(); c.clear(); c.pickModel = ''; c.effort = ''; Assistant.save(); })(Assistant.code)")
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.panes.length", 0)
