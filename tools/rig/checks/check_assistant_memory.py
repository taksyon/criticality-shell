# tools/rig/checks/check_assistant_memory.py
"""What the assistant costs the shell in memory, step by step: a
measurement, printed after its PASS. It fails only where a step cannot be
brought about. A shell's start is worth 20 MB more or less by itself, so
only what differs by more than that between two starts says anything; the
pane is measured in one shell, ten at a time."""

import json
import os
import struct
import time
import zlib

RIG = {"group": "assistant-memory", "fresh": True, "timeout": 300, "config": {"assistant": {"enabled": False}}}

TABS = ["chat", "code", "codeb", "codec", "coded"]


def memory(rig):
    """(PSS, private) of the shell in MB, once it has let go of what it
    can and has settled."""
    rig.probe("gc()")
    time.sleep(3)
    rig.probe("gc()")
    got = {}
    with open("/proc/%d/smaps_rollup" % rig.shell_pid()) as f:
        for line in f:
            parts = line.split()
            if len(parts) > 1 and parts[1].isdigit():
                got[parts[0]] = int(parts[1]) / 1024
    return got["Pss:"], got["Private_Clean:"] + got["Private_Dirty:"]


def picture(path, seed):
    """A picture of 1600 by 1000 that no two of are the same."""
    w, h = 1600, 1000
    row = bytes((x * seed + y) % 256 for y in range(1) for x in range(w * 3))
    raw = b"".join(b"\0" + row[(y * seed) % 97:] + row[:(y * seed) % 97] for y in range(h))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 1)) + chunk(b"IEND", b""))


def conversation(n):
    """300 rows as a working day leaves them: questions, tools, replies."""
    out = []
    for i in range(300):
        at = 1790000000000 + i * 1000
        if i % 10 == 0:
            out.append({"role": "you", "body": "Question %d of tab %d: why is it so?" % (i, n), "tag": "", "outcome": "", "at": at, "why": ""})
        elif i % 10 == 9:
            out.append({"role": "claude", "body": "**Answer %d.**\n\n%s\n\n```python\nprint(%d)\n```\n\n- one\n- two" % (i, "A line of what was found out. " * 20, i), "tag": "", "outcome": "", "at": at, "why": ""})
        else:
            out.append({"role": "tool", "body": "make step-%d && echo done" % i, "tag": "Bash", "outcome": "ok", "at": at, "why": "Step %d" % i})
    return out


def show(rig, tab):
    rig.ipc("assistant", "open")
    rig.probe("ShellState.assistantWanted(%s)" % json.dumps(tab))
    rig.wait_probe("Assistant.plateOut?.tab ?? ''", tab, 10)
    rig.settle(1.0)


def shut(rig):
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.plateOut === null", True, 10)
    rig.settle(1.0)


def check_assistant_memory(rig):
    """The shell's PSS and private memory with the assistant off; on and
    never opened; its plate opened and shut; five tabs of 300 rows, before
    and after each was on the plate; ten pictures shown; and what a pane
    that is not shown takes (each screen's plate has one)."""
    said = []

    def note(what):
        pss, own = memory(rig)
        said.append((what, pss, own))
        return own

    rig.wait_probe("Assistant.loaded", True, 20)
    note("off")
    rig.stop_shell("TERM")
    rig.write_config({"assistant": {"enabled": True}})
    rig.start_shell(sync=False)
    rig.wait_probe("Assistant.loaded", True, 20)
    before = note("on, never opened")
    # (ten of them, for one alone is lost in the noise)
    rig.probe("""(function() {
        for (let i = 0; i < 10; i++)
            root.make("import QtQuick; import qs.modules.assistant; AssistantPane { width: 480; height: 860; visible: false }");
    })()""")
    pane = (note("with ten more panes, not shown") - before) / 10
    rig.stop_shell("TERM")
    rig.start_shell(sync=False)
    rig.wait_probe("Assistant.loaded", True, 20)
    show(rig, "chat")
    shut(rig)
    note("plate opened and shut")

    rig.stop_shell("TERM")
    state = {"tabs": TABS, "tab": "chat"}
    for n, key in enumerate(TABS):
        state[key] = {"session": "", "dir": "", "first": 0, "log": conversation(n), "prefs": {}}
    rig.write_state("assistant.json", state)
    rig.start_shell(sync=False)
    rig.wait_probe("Assistant.loaded", True, 20)
    assert rig.probe("Assistant.channels.filter(c => c.opened).map(c => c.log.count)") == [300] * 5
    note("five tabs of 300 rows")
    for key in TABS:
        show(rig, key)
    shut(rig)
    note("each shown, and shut")

    pics = []
    for n in range(10):
        path = os.path.join(rig.home, "shown-%d.png" % n)
        picture(path, n + 3)
        pics.append(path)
    # (on one message, so that all of them are in sight)
    rig.probe("Assistant.chat.add('you', 'look', '', '', '', -1, '', JSON.stringify(%s.map(p => ({path: p, name: 'p.png'}))))" % json.dumps(pics))
    show(rig, "chat")
    rig.settle(2.0)
    note("ten pictures on show")
    shut(rig)
    note("and shut")
    return "PSS/private MB: %s; a pane that is not shown: %.1f MB private" % ("; ".join("%s %.0f/%.0f" % s for s in said), pane)
