# tools/rig/checks/check_assistant_suggest.py
"""What Claude Code thinks you may say next (assistant.suggestions): asked
of the CLI (--prompt-suggestions), kept from the message it sends after a
reply, shown dim in the empty box and put there by Tab; the CLI is let go
once it has come, or after a moment when none does; the next message takes
it away; and switched off, none is asked for."""

from check_assistant import CONFIG, PANE, SWAY, keyboard_to, pane, rows, scene, wait_pane

RIG = {"config": CONFIG, "sway_config": SWAY, "timeout": 180, "group": "assistant-suggest"}

WORDS = "run the checks again"
PLATE = PANE % "plate"
GHOST = "root.find(%s, 'objectName', 'suggestion')" % PLATE


def _asked(rig, text):
    rig.ipc("assistant", "ask", text)
    rig.wait_for(lambda: len(rows(rig, "chat")) >= 2 and not rig.probe("Assistant.chat.busy"), 20, what="the reply")


def check_a_suggestion_is_shown_and_taken_with_tab(rig):
    with scene(rig):
        calls = len(rig.claude_calls())
        rig.ipc("assistant", "open")
        wait_pane(rig, "plate", tab="chat")
        _asked(rig, "hello")
        assert "--prompt-suggestions" in rig.claude_calls()[calls]["args"], rig.claude_calls()[calls]["args"]
        rig.wait_probe("Assistant.chat.suggestion", WORDS, 10)
        # the CLI is let go once it has said it
        rig.wait_probe("Assistant.chat.hoping || Assistant.chat.proc.running", False, 10)
        rig.settle(0.4)
        assert rig.probe("[%s.visible, %s.text]" % (GHOST, GHOST)) == [True, WORDS]
        assert pane(rig, "plate")["draft"] == ""
        keyboard_to(rig, "plate")
        rig.key("Tab")
        rig.wait_for(lambda: pane(rig, "plate")["draft"] == WORDS, 5, what="the suggestion in the box after Tab")
        # (root.find sees only what is shown)
        assert rig.probe("%s === null" % GHOST), "the suggestion still stands behind what is typed"
        # sent, it is gone; and a reply with none after it leaves none
        rig.probe("(%s.takeDraft(), true)" % PLATE)
        rig.ipc("assistant", "ask", "mum this time")
        rig.wait_probe("Assistant.chat.suggestion", "", 5)
        rig.wait_for(lambda: len(rows(rig, "chat")) >= 4 and not rig.probe("Assistant.chat.busy"), 20, what="the second reply")
        # kept a moment for a suggestion that does not come, then let go
        rig.wait_probe("Assistant.chat.hoping || Assistant.chat.proc.running", False, 12)
        assert rig.probe("Assistant.chat.suggestion") == ""
        assert rig.probe("%s === null" % GHOST)


def check_switched_off_none_is_asked_for(rig):
    with scene(rig):
        try:
            rig.write_config({"assistant": {"suggestions": False}})
            rig.wait_probe("Config.assistant.suggestions", False, 5)
            calls = len(rig.claude_calls())
            _asked(rig, "hello")
            assert "--prompt-suggestions" not in rig.claude_calls()[calls]["args"]
            rig.settle(1)
            assert rig.probe("[Assistant.chat.suggestion, Assistant.chat.hoping]") == ["", False]
        finally:
            rig.write_config({"assistant": {"suggestions": True}})
