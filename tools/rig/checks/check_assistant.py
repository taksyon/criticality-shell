# tools/rig/checks/check_assistant.py
"""The assistant: the plate and the window, with the fake claude.

What is asserted is the shell's own state (the conversation of
services/Assistant.qml, the panes of modules/assistant, the two files in
$XDG_RUNTIME_DIR), what the fake claude was sent, the fake Hyprland's
dispatch log and sway's windows.

Two things stand in for what the rig does not have:
- The fake Hyprland does not see sway's windows, so a check adds the
  assistant's window to it by hand (`hypr_window`), with the shell's pid,
  as Hyprland would list it. It has no way to close one either, so a
  window that is done with is given another title (`forget`).
- `claude` is checks/assistant/claude-tee: the rig's fake claude, with
  every line the shell writes to it kept in claude-stdin.log.
"""

import contextlib
import json
import os

from rig import REPO, on_rig

TEE = os.path.join(REPO, "tools", "rig", "checks", "assistant", "claude-tee")
CONFIG = {"assistant": {"command": TEE}}
# sway tiles a new window; the assistant's is a floating one on Hyprland,
# and floating it keeps the size it asks for
SWAY = ['for_window [title="^Assistant$"] floating enable, border none']

# (the config and the window rule give this file a rig of its own; the
# classic-syntax check asks for a second one with @on_rig)
RIG = {"config": CONFIG, "sway_config": SWAY, "timeout": 240}

WINDOW_FILE = "criticality-assistant-window"
PLATE_FILE = "criticality-assistant-plate"
# what the shell keeps of the window (services/WindowKeep.qml)
KEEPER = "Windows.keeper('assistant')"

PANE = '(Assistant.panes.find(p => p.place === "%s") ?? null)'
# a pane as a check reads it
PANE_STATE = "(function(p) { return p ? {tab: p.tab, shown: p.shown, draft: p.draft(), inView: p.inView} : null; })(" + PANE + ")"
ROWS = """(function(c) {
    const rows = [];
    for (let i = 0; i < c.log.count; i++)
        rows.push([c.log.get(i).role, c.log.get(i).body]);
    return rows;
})(Assistant.%s)"""
CLEAR = """(function() {
    Assistant.chat.clear();
    Assistant.code.clear();
    Assistant.handover = null;
    Windows.forget("assistant");
    Assistant.lastTab = "chat";
    Assistant.save();
})()"""
EMPTY_PLATE = """(function(p) {
    p.takeDraft();
    p.drafts = ({});
    p.sheet = "";
    p.locked = false;
})(""" + (PANE % "plate") + ")"


# ---- helpers ---------------------------------------------------------


def pane(rig, place):
    """{tab, shown, draft, inView} of the pane on show there, or None."""
    return rig.probe(PANE_STATE % place)


def wait_pane(rig, place, timeout=10, **want):
    """Wait until the pane there is on show with these values."""
    def ok():
        p = pane(rig, place)
        assert p and p["shown"] and all(p[k] == v for k, v in want.items()), p
        return p
    return rig.wait_for(ok, timeout, what="the %s pane with %s" % (place, want))


def rows(rig, key):
    """The conversation of a tab: [[role, body], ...]."""
    return rig.probe(ROWS % key)


def sway_window(rig):
    """The assistant's window as sway has it, or None."""
    found = [w for w in rig.windows() if w["title"] == "Assistant"]
    return found[0] if found else None


def spot(rig, place, key, value):
    """Where on the screen the middle of an item of a pane is, or None."""
    at = rig.spot(key, value, top=PANE % place)
    if at is None:
        return None
    if place == "window":
        x, y = sway_window(rig)["rect"][:2]
        return (x + at[0], y + at[1])
    return (at[0], at[1])


def click_item(rig, place, key, value):
    at = rig.wait_for(lambda: spot(rig, place, key, value), 10, what="%s %r on the %s" % (key, value, place))
    rig.click(round(at[0]), round(at[1]))


def keyboard_to(rig, place):
    """Click a quiet spot of the pane: under sway that hands it the keys."""
    state = rig.probe("(function(p) { const a = p.mapToItem(null, p.width / 2, p.height / 2); return [a.x, a.y]; })(" + (PANE % place) + ")")
    x, y = state
    if place == "window":
        wx, wy = sway_window(rig)["rect"][:2]
        x, y = x + wx, y + wy
    rig.click(round(x), round(y))
    rig.settle(0.2)


def other_tab(rig, tab):
    """Ctrl+Tab on the plate, until it is on that tab."""
    rig.key_until("ctrl+Tab", lambda: (pane(rig, "plate") or {}).get("tab") == tab, what="the plate on the %s tab after Ctrl+Tab" % tab)


def typed(rig, place, text):
    """Type into a pane and wait until its box has the words."""
    before = pane(rig, place)["draft"]
    rig.type(text)
    rig.wait_for(lambda: pane(rig, place)["draft"] == before + text, 10, what="%r typed on the %s" % (text, place))


def stdin_lines(rig):
    """What the shell has written to claude, as parsed JSON lines."""
    out = []
    try:
        with open(os.path.join(rig.run_dir, "claude-stdin.log")) as f:
            for line in f:
                if line.strip():
                    out.append(json.loads(line))
    except OSError:
        pass
    return out


def answers(rig, since=0):
    """The answers given to tool requests: ["allow", "deny", ...]."""
    found = [m["response"]["response"]["behavior"] for m in stdin_lines(rig) if m.get("type") == "control_response"]
    return found[since:]


def runtime_json(rig, name):
    try:
        with open(os.path.join(rig.run_dir, name)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def hypr_window(rig, workspace):
    """List the assistant's window in the fake Hyprland, on that workspace,
    and wait until the shell has found it. Returns its address."""
    address = rig.ctl("client", workspace, "org.quickshell", "Assistant", rig.shell_pid())
    assert address.startswith("0x"), address
    rig._assistant_windows = getattr(rig, "_assistant_windows", []) + [address]
    rig.wait_probe("Assistant.windowToplevel?.address ?? ''", address[2:], 10)
    return address


def forget(rig):
    """The fake Hyprland can't close a window: give the ones added another
    title, which is how the shell stops taking them for its own."""
    for address in getattr(rig, "_assistant_windows", []):
        rig.ctl("focus", address)
        rig.ctl("title", "gone")
    rig._assistant_windows = []


def hypr_client(rig, address):
    return [c for c in json.loads(rig.hyprctl("clients", "-j")) if c["address"] == address][0]


def tidy(rig):
    """Nothing of the assistant open, nothing said, nothing typed."""
    rig.ipc("assistant-window", "close")
    rig.wait_probe("Assistant.windowOpen", False)
    rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
    forget(rig)
    rig.probe(CLEAR)
    # (a pane is only reachable while it is on show)
    rig.ipc("assistant", "chat")
    wait_pane(rig, "plate", tab="chat")
    rig.probe(EMPTY_PLATE)
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.plateOut === null && Assistant.panes.length === 0", True)
    rig.ctl("workspace", 2)
    rig.wait_probe("Hyprland.focusedWorkspace?.id", 2)


@contextlib.contextmanager
def scene(rig):
    """A check's frame: a clean assistant before and after, and no error
    lines from the shell in between."""
    tidy(rig)
    mark = rig.mark()
    try:
        yield
        errors = rig.log_errors(since=mark)
        assert not errors, errors
    finally:
        if rig.shell_pid():
            tidy(rig)


def open_plate(rig, tab):
    rig.ipc("assistant", tab)
    wait_pane(rig, "plate", tab=tab)
    assert rig.probe("Assistant.plateOut") == {"screen": "HEADLESS-1", "tab": tab, "locked": False, "engaged": True}
    # (the plate drives out)
    rig.settle(0.6)
    keyboard_to(rig, "plate")


def open_window(rig, tab, workspace=2):
    """The window up on that tab, listed by the fake Hyprland on that
    workspace and holding the keyboard there. Returns its address."""
    rig.ipc("assistant-window", tab)
    rig.wait_probe("Assistant.windowOpen", True)
    rig.wait_for(lambda: sway_window(rig), 15, what="the assistant's window")
    wait_pane(rig, "window", tab=tab)
    address = hypr_window(rig, workspace)
    rig.wait_probe(KEEPER + ".place?.ws ?? ''", str(workspace), 10)
    return address


# ---- the plate ---------------------------------------------------------


def check_put_away_is_named(rig):
    """A conversation put away (NEW) is listed by its first message at
    once, then by the few words the naming turn sends back: one turn of
    assistant.nameModel, no tools, no session kept. One that fails keeps
    its first message; nameModel "" asks for no name at all."""
    first = "Assistant.chat.archive[0]"
    with scene(rig):
        rig.probe("Assistant.chat.archive = []")
        asked = len(rig.claude_calls())
        # ("slowname": the fake takes four seconds to name it)
        rig.probe("Assistant.chat.add('you', 'slowname why is the fan loud\\nsince this morning')")
        rig.probe("Assistant.chat.add('claude', 'Dust, most likely.')")
        rig.probe("Assistant.chat.reset()")
        got = rig.probe("[%s.title, %s.named]" % (first, first))
        assert got == ["slowname why is the fan loud", False], got
        rig.wait_probe(first + ".named", True, 15)
        assert rig.probe(first + ".title") == "Fake name: slowname why is the fan loud", rig.probe(first + ".title")
        call = rig.claude_calls()[asked:][-1]
        args = call["args"]
        assert args[args.index("--model") + 1] == "haiku" and args[args.index("--tools") + 1] == "", args
        assert "--no-session-persistence" in args and "--strict-mcp-config" in args, args
        assert "User: slowname why is the fan loud\nsince this morning" in call["text"] and "Claude: Dust, most likely." in call["text"], call["text"]
        # kept: the name is in the saved archive
        rig.wait_for(lambda: (rig.read_state("assistant-archive.json") or {}).get("chat", [{}])[0].get("title") == "Fake name: slowname why is the fan loud", 10, what="the name saved")
        # a naming that fails: the first message stays
        mark = rig.mark()
        rig.probe("Assistant.chat.add('you', 'fail to name this one')")
        rig.probe("Assistant.chat.reset()")
        rig.wait_for(lambda: any("naming a conversation: exit 1" in l for l in rig.log(mark).splitlines()), 15, what="the failed naming")
        got = rig.probe("[%s.title, %s.named]" % (first, first))
        assert got == ["fail to name this one", False], got
        # nameModel "": no naming turn
        rig.write_config({"assistant": {"nameModel": ""}})
        rig.wait_probe("Config.assistant.nameModel", "", 5)
        try:
            n = len(rig.claude_calls())
            rig.probe("Assistant.chat.add('you', 'no name wanted')")
            rig.probe("Assistant.chat.reset()")
            rig.settle(1.5)
            assert len(rig.claude_calls()) == n, rig.claude_calls()[n:]
            got = rig.probe("[%s.title, %s.named]" % (first, first))
            assert got == ["no name wanted", False], got
        finally:
            rig.write_config({"assistant": {"nameModel": "haiku"}})
            rig.wait_probe("Config.assistant.nameModel", "haiku", 5)
            rig.probe("(Assistant.chat.archive = [], Assistant.saveArchive())")


def check_plate_send_and_reply(rig):
    """Typed on the plate and sent with Enter, the reply lands on the conversation."""
    with scene(rig):
        asked = len(rig.claude_calls())
        rig.ipc("assistant", "open")
        wait_pane(rig, "plate", tab="chat")
        assert rig.probe("Assistant.plateOut.tab") == "chat"
        rig.settle(0.6)
        keyboard_to(rig, "plate")
        typed(rig, "plate", "hello plate")
        assert rows(rig, "chat") == [], "nothing is sent before Enter"
        rig.key("Return")
        said = rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not rig.probe("Assistant.chat.busy") and rows(rig, "chat"), 20, what="the reply")
        assert said[0] == ["you", "hello plate"], said
        assert said[1][0] == "claude" and said[1][1].startswith("Reply to **hello plate**"), said
        assert "print('hello from the rig')" in said[1][1], said
        calls = rig.claude_calls()[asked:]
        assert [c["text"] for c in calls] == ["hello plate"], calls
        # the CLAUDE tab only talks: no tools, none of the machine's set-up
        args = calls[0]["args"]
        assert args[args.index("--tools") + 1] == "" and "--strict-mcp-config" in args and "--permission-prompt-tool" not in args, args
        assert pane(rig, "plate")["draft"] == "", "the box is emptied by sending"
        # read as it came, the plate being out on its tab
        rig.wait_probe("Assistant.chat.unseen", False, 5)
        assert rig.probe("Assistant.unseen") is False
        # kept with the state
        kept = rig.wait_for(lambda: rig.read_state("assistant.json")["chat"]["log"], 10, what="the conversation in assistant.json")
        assert [r["body"] for r in kept][0] == "hello plate", kept
        # each message with the time it was said
        assert all(r.get("at", 0) > 1e12 for r in kept), kept
        # Escape on an empty box puts the plate away
        rig.key("Escape")
        rig.wait_probe("Assistant.plateOut", None, 5)
        assert runtime_json(rig, PLATE_FILE) == {}


def item(place, name):
    """A probe expression for the item of a pane with that objectName."""
    return "root.find(%s, \"objectName\", %s)" % (PANE % place, json.dumps(name))


def shut_plate(rig):
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.plateOut === null && Assistant.panes.length === 0", True)


def check_opens_on_the_tab_last_on_show(rig):
    """Asked for no tab, the plate and the window open on the tab last on show, after a restart too."""
    with scene(rig):
        open_plate(rig, "code")
        rig.wait_probe("Assistant.lastTab", "code")
        shut_plate(rig)
        rig.ipc("assistant", "open")
        wait_pane(rig, "plate", tab="code")
        shut_plate(rig)
        # the window follows the plate's last tab
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        wait_pane(rig, "window", tab="code")
        # and the plate the window's
        rig.ipc("assistant-window", "chat")
        wait_pane(rig, "window", tab="chat")
        rig.wait_probe("Assistant.lastTab", "chat")
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.ipc("assistant", "open")
        wait_pane(rig, "plate", tab="chat")
        # a plate that is out stays on its tab when opened again
        rig.ipc("assistant", "code")
        wait_pane(rig, "plate", tab="code")
        rig.ipc("assistant", "open")
        rig.settle(0.3)
        assert pane(rig, "plate")["tab"] == "code"
        shut_plate(rig)
        rig.wait_for(lambda: rig.read_state("assistant.json").get("tab") == "code", 10, what="the tab in assistant.json")
        rig.restart_shell("TERM")
        rig.settle(1.5)
        assert rig.probe("[Assistant.lastTab, Assistant.panes.length]") == ["code", 0]
        rig.ipc("assistant", "open")
        wait_pane(rig, "plate", tab="code")


def check_attachment_renamed_by_a_click(rig):
    """A click on an attachment's name, a new one typed and Enter: it goes to Claude under that name."""
    with scene(rig):
        asked = len(rig.claude_calls())
        path = os.path.join(rig.run_dir, "notes.txt")
        with open(path, "w") as f:
            f.write("three rods out\n")
        open_plate(rig, "chat")
        rig.probe("Assistant.chat.attach(%s)" % json.dumps(path))
        rig.wait_probe("Assistant.chat.attachments.map(a => a.name)", ["notes.txt"], 10)
        click_item(rig, "plate", "objectName", "chipName")
        rig.wait_probe(item("plate", "chipName") + ".editing", True)
        # (the name is selected, its ending is not)
        rig.type("plan")
        rig.key("Return")
        rig.wait_probe("Assistant.chat.attachments.map(a => [a.name, a.named === true])", [["plan.txt", True]], 5)
        # Escape keeps the old one
        click_item(rig, "plate", "objectName", "chipName")
        rig.wait_probe(item("plate", "chipName") + ".editing", True)
        rig.type("other")
        rig.key("Escape")
        rig.wait_probe("Assistant.chat.attachments.length === 1 && !" + item("plate", "chipName") + ".editing", True, 5)
        assert rig.probe("Assistant.chat.attachments.map(a => a.name)") == ["plan.txt"]
        assert pane(rig, "plate")["shown"], "Escape in the name put the plate away"
        # the keys are back in the box (typed: between two keys of wtype's
        # the rig's surface has no keyboard, so `typing` says nothing here)
        typed(rig, "plate", "read it")
        rig.key("Return")
        rig.wait_for(lambda: len(rig.claude_calls()) > asked, 20, what="the message sent")
        sent = [m for m in stdin_lines(rig) if m.get("type") == "user"][-1]["message"]["content"]
        assert any(b.get("type") == "text" and b["text"].startswith("File plan.txt:") and "three rods out" in b["text"] for b in sent), sent
        rig.wait_for(lambda: not rig.probe("Assistant.chat.busy"), 20, what="the reply")


def check_dropped_file_is_attached(rig):
    """What the pane does with a drop: a file is attached, words are typed, anything else refused."""
    with scene(rig):
        path = os.path.join(rig.run_dir, "dropped file.txt")
        with open(path, "w") as f:
            f.write("dropped\n")
        open_plate(rig, "chat")
        zone = item("plate", "dropZone")
        assert rig.probe("%s.files(%s)" % (zone, json.dumps(["file://" + path.replace(" ", "%20"), "https://example.org/a.png", "file://localhost/tmp/x"]))) == [path, "/tmp/x"]
        assert rig.probe("%s.take(%s, '')" % (zone, json.dumps(["file://" + path.replace(" ", "%20")]))) is True
        rig.wait_probe("Assistant.chat.attachments.map(a => a.name)", ["dropped file.txt"], 10)
        assert rig.probe("%s.take([], 'some words')" % zone) is True
        assert pane(rig, "plate")["draft"] == "some words"
        assert rig.probe("%s.take(['https://example.org/a.png'], '  ')" % zone) is False
        assert rig.probe("Assistant.chat.attachments.length") == 1
        rig.probe("Assistant.chat.detach(0)")


def check_words_on_the_pane_can_be_selected(rig):
    """A drag over the status line selects its words; a plain click on them leaves the keys in the box."""
    with scene(rig):
        open_plate(rig, "chat")
        status = "root.find(%s, \"text\", \"READY\")" % (PANE % "plate")
        at = rig.wait_for(lambda: rig.probe("(function(t) { if (!t) return null; const a = t.mapToItem(null, 0, t.height / 2); return [a.x, a.y, t.contentWidth]; })(%s)" % status), 10, what="the status line")
        x, y, w = at
        picked = "(function(t) { for (const c of t.children) if (c.selectedText !== undefined) return c.selectedText; return null; })(%s)" % status
        assert rig.probe(picked) == ""
        rig.drag((round(x + 1), round(y)), (round(x + w + 20), round(y)))
        rig.wait_probe(picked, "READY", 5)
        # a click that selects nothing: the box has the keys again
        rig.click(round(x + w / 2), round(y))
        rig.wait_probe("(%s).typing" % (PANE % "plate"), True, 5)
        assert rig.probe(picked) == ""
        typed(rig, "plate", "still typing")


# where some words of the last reply are on the screen (the paragraph or
# list that has them): [x of their start, x of their end, y of their
# line's middle]
WORDS_AT = """(function(p, words) {
    const col = root.find(p, 'objectName', 'talkColumn');
    let last = null, t = null;
    for (const d of Array.from(col.children).filter(d => d.visible && d.role !== undefined).sort((a, b) => a.index - b.index))
        if (d.role === 'claude')
            last = d;
    (function walk(item) {
        if (t || !item.visible)
            return;
        if (item.objectName === 'replyProse' && item.getText(0, item.length).includes(words))
            t = item;
        for (const c of item.children)
            walk(c);
    })(last);
    const i = t.getText(0, t.length).indexOf(words);
    const a = t.positionToRectangle(i), b = t.positionToRectangle(i + words.length);
    const from = t.mapToItem(null, a.x, a.y + a.height / 2), to = t.mapToItem(null, b.x, b.y + b.height / 2);
    return [from.x, to.x, from.y];
})(%s, %%s)""" % (PANE % "plate")
# (the probe finds only what is on show)
REPLY_MENU = "(function(m) { return m ? [m.x, m.y, m.width, m.height] : null; })(root.find(%s, 'objectName', 'replyMenu'))" % (PANE % "plate")


def select_words(rig, words):
    """Drag over these words of the last reply; the reply menu comes up by them. Returns where it is."""
    x0, x1, y = rig.probe(WORDS_AT % json.dumps(words))
    rig.drag((round(x0), round(y)), (round(x1), round(y)))
    return rig.wait_for(lambda: rig.probe(REPLY_MENU), 5, what="the reply menu by %r" % words)


def check_selected_words_bring_up_the_reply_menu(rig):
    """Words selected in a reply bring up a plate of keys by them: REPLY quotes them into the box under what is written there, the cursor under the quote, once for each part answered; PASS ON takes them to the pass-on sheet as a part of the reply. A selection let go of takes the menu away."""
    key = lambda name: rig.probe("root.spot(root.find(%s, 'objectName', %s))" % (PANE % "plate", json.dumps(name)))
    with scene(rig):
        open_plate(rig, "chat")
        assert rig.probe("Assistant.chat.send('hello')") is True
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not rig.probe("Assistant.chat.busy"), 20, what="the reply")
        rig.settle(0.5)
        assert rig.probe(REPLY_MENU) is None
        # while the button is held on the words there is no menu yet,
        # however long the drag rests
        x0, x1, y = rig.probe(WORDS_AT % json.dumps("Reply to"))
        rig.pointer.move(round(x0), round(y))
        rig.pointer.press()
        rig.pointer.glide(round(x1), round(y))
        rig.settle(0.7)
        held = rig.probe("(function(p) { return [p.dragging, p.chosenEdit !== null && p.chosenEdit.selectedText]; })(%s)" % (PANE % "plate"))
        assert held == [True, "Reply to"] and rig.probe(REPLY_MENU) is None, (held, rig.probe(REPLY_MENU))
        rig.pointer.release()
        box = rig.wait_for(lambda: rig.probe(REPLY_MENU), 5, what="the reply menu once the button is let go")
        # over the words, clear of them
        base = rig.probe("(function(p) { const b = root.find(p, 'objectName', 'replyMenu').parent.mapToItem(null, 0, 0); return [b.x, b.y]; })(%s)" % (PANE % "plate"))
        assert base[1] + box[1] + box[3] <= y or base[1] + box[1] >= y, "the menu lies over the words: %r, the words at %r" % (box, (x0, x1, y))
        rig.click(*key("replyKey"))
        rig.wait_for(lambda: pane(rig, "plate")["draft"] == "> Reply to\n\n", 5, what="the quote in the box (%r)" % pane(rig, "plate")["draft"])
        rig.wait_probe(REPLY_MENU, None, 5)
        # the keys are in the box, under the quote
        typed(rig, "plate", "first answer")
        # a second part of the same reply: a quote of its own
        select_words(rig, "two")
        rig.click(*key("replyKey"))
        want = "> Reply to\n\nfirst answer\n\n> two\n\n"
        rig.wait_for(lambda: pane(rig, "plate")["draft"] == want, 5, what="the second quote (%r)" % pane(rig, "plate")["draft"])
        typed(rig, "plate", "second answer")
        # passed on: the words alone, as a part of the reply
        # (both items of the list: the break between them a line's)
        select_words(rig, "one")
        x_one, _, y_one = rig.probe(WORDS_AT % json.dumps("one"))
        _, x_two, y_two = rig.probe(WORDS_AT % json.dumps("two"))
        rig.click(round(x_one + 2), round(y_one))
        rig.wait_probe(REPLY_MENU, None, 5)
        rig.drag((round(x_one), round(y_one)), (round(x_two), round(y_two)))
        rig.wait_for(lambda: rig.probe(REPLY_MENU), 5, what="the reply menu by the list")
        rig.click(*key("chosenPassKey"))
        rig.wait_probe("(function(p) { return [p.sheet, p.passing && p.passing.text, p.passing && p.passing.part]; })(%s)" % (PANE % "plate"), ["pass", "one\ntwo", True], 5)
        rig.probe("(function(p) { p.sheet = ''; p.passing = null; })(%s)" % (PANE % "plate"))
        # a click that selects nothing lets go of the words, and the menu goes
        select_words(rig, "one")
        rig.click(round(x0 + 2), round(y))
        rig.wait_probe(REPLY_MENU, None, 5)
        assert pane(rig, "plate")["draft"] == want + "second answer"


def check_fonts_follow_the_config(rig):
    """assistant.*Font and *FontSize set the faces and sizes of the pane; "" and 0 are the shell's own."""
    with scene(rig):
        open_plate(rig, "chat")
        p = PANE % "plate"
        own = "[%s.messageFace, %s.messagePx, %s.codePx, %s.commandPx, %s.summaryPx]" % (p, p, p, p, p)
        assert rig.probe(own) == rig.probe("[Tokens.font.mono, Tokens.font.body, Tokens.font.small, Tokens.font.small, Tokens.font.tiny]")
        try:
            rig.probe("(function() { Config.assistant.messageFont = 'DejaVu Serif'; Config.assistant.messageFontSize = 20; Config.assistant.codeFontSize = 9; })()")
            rig.wait_probe("[%s.messageFace, %s.messagePx, %s.codePx]" % (p, p, p), ["DejaVu Serif", rig.probe("Tokens.font.px(20)"), rig.probe("Tokens.font.px(9)")], 5)
        finally:
            rig.probe("(function() { Config.assistant.messageFont = ''; Config.assistant.messageFontSize = 0; Config.assistant.codeFontSize = 0; })()")


def check_conversation_is_a_column(rig):
    """The conversation is set as a column of text: assistant.margin left either side of it, and no wider than assistant.measure, in the middle of what the plate has. 0 and 0 fill the plate, less the sliver its scroll mark runs in."""
    with scene(rig):
        rig.probe("Assistant.chat.add('you', 'a line of the conversation')")
        open_plate(rig, "chat")
        # (a row's words, where they are in the view)
        col = ("(function(v) { const d = Array.from(v.contentItem.children).find(d => d.visible && d.role !== undefined);"
               " const b = root.find(d, 'objectName', 'talkRow'); return [b.mapToItem(v, 0, 0).x, b.width, v.width]; })"
               "(root.find(%s, 'objectName', 'talkView'))" % (PANE % "plate"))
        was = rig.probe("[Config.assistant.margin, Config.assistant.measure]")
        assert was == [24, 760], was
        gutter = rig.probe("Tokens.s(24)")
        x, width, room = rig.probe(col)
        assert room < rig.probe("Tokens.s(760)"), "the rig's plate is wider than the measure: %s" % room
        assert (x, width) == (gutter, room - 2 * gutter), (x, width, room, gutter)
        try:
            # a measure narrower than the plate: that wide, in the middle
            rig.probe("Config.assistant.measure = 300")
            narrow = rig.probe("Tokens.s(300)")
            rig.wait_for(lambda: rig.probe(col)[1] == narrow, 5, what="the column at its measure")
            x, width, room = rig.probe(col)
            assert abs(x - (room - width) / 2) <= 1 and x > gutter, (x, width, room)
            # neither: edge to edge
            rig.probe("(function() { Config.assistant.margin = 0; Config.assistant.measure = 0; })()")
            # (but for the sliver the scroll mark runs in, at the far edge)
            sliver = rig.probe("Tokens.s(8)")
            rig.wait_for(lambda: rig.probe(col)[:2] == [0, rig.probe(col)[2] - sliver], 5, what="the column from edge to edge")
        finally:
            rig.probe("(function() { Config.assistant.margin = 24; Config.assistant.measure = 760; })()")
        rig.wait_for(lambda: rig.probe(col)[:2] == [gutter, room - 2 * gutter], 5, what="the column back")


# what each of a conversation's tool rows shows, in order: what is said
# beside its name, the command beside it or under it (and how wide that
# is in the row), whether it is cut, and where its key is
TOOL_ROWS = """(function(p) {
    const col = root.find(p, 'objectName', 'talkColumn'), out = [];
    for (const d of Array.from(col.children).filter(d => d.visible && d.role !== undefined).sort((a, b) => a.index - b.index)) {
        if (d.role !== 'tool')
            continue;
        const why = root.find(d, 'objectName', 'toolWhy'), under = root.find(d, 'objectName', 'toolUnder');
        const beside = root.find(d, 'objectName', 'toolBeside'), more = root.find(d, 'objectName', 'toolMore');
        out.push({why: why ? why.text : null, whyPx: why ? why.font.pixelSize : 0, under: under ? under.text : null,
                  underPx: under ? under.font.pixelSize : 0, cut: under ? under.truncated : null, lines: under ? under.lineCount : 0,
                  share: under ? under.width / d.width : 0, beside: beside ? beside.text : null, more: more ? root.spot(more) : null});
    }
    return {rows: out, sizes: [p.messagePx, p.commandPx]};
})(%s)""" % (PANE % "plate")
# and the keys at its end: [x, width] in the row, where its words stop, and
# where to point at the row and to press its copy key
TOOL_KEYS = """(function(p) {
    const col = root.find(p, 'objectName', 'talkColumn'), out = [];
    for (const d of Array.from(col.children).filter(d => d.visible && d.role === 'tool').sort((a, b) => a.index - b.index)) {
        const b = root.find(d, 'objectName', 'talkRow'), named = n => root.find(b, 'objectName', n);
        const at = n => named(n) ? [named(n).mapToItem(b, 0, 0).x, named(n).width] : null;
        const ends = ['toolName', 'toolWhy', 'toolUnder', 'toolBeside'].map(at).filter(a => a).map(a => a[0] + a[1]);
        const m = b.mapToItem(null, 30, 8), c = named('toolCopy') ? root.spot(named('toolCopy')) : null;
        out.push({copy: at('toolCopy'), more: at('toolMore'), wordsEnd: Math.max(...ends), end: b.width,
                  at: [Math.round(m.x), Math.round(m.y)], press: c ? c.map(Math.round) : null});
    }
    return out;
})(%s)""" % (PANE % "plate")
# the conversation's view: how far down it is, how tall what it shows is,
# and its own height
TALK_VIEW = "(function(v) { return [Math.round(v.contentY), Math.round(v.contentHeight), Math.round(v.height)]; })(root.find(%s, 'objectName', 'talkView'))" % (PANE % "plate")


def check_tool_row_says_what_it_is_for(rig):
    """A command Claude runs with a word on what it is for (Bash's description) has that at the conversation's size, and the command under it in the smaller print, two lines of it at the most; the key at the row's end lays the whole command out, line for line, and folds it back, and the conversation stays where it is as the row grows. A tool with nothing said is its command alone, beside its name, or under it when the name is a long one."""
    import fake_claude
    from check_assistant_header import pasted
    long = fake_claude.LONG_COMMAND
    raw = json.dumps(fake_claude.LONG_INPUT, separators=(",", ":"))
    what = "Print three names, then count the lines of every page"
    with scene(rig):
        open_plate(rig, "code")
        assert rig.probe("Assistant.code.send('explain yourself')") is True
        rig.wait_probe("Assistant.code.log.count > 0 && !Assistant.code.busy && Assistant.code.log.get(Assistant.code.log.count - 1).body", "Explained: explain yourself", 15)
        rig.settle(0.4)
        rows = rig.probe("(function(l) { const out = []; for (let i = 0; i < l.count; i++) if (l.get(i).role === 'tool') out.push([l.get(i).why, l.get(i).body, l.get(i).outcome]); return out; })(Assistant.code.log)")
        assert rows == [[what, long, "ok"], ["", "true", "ok"], ["", raw, "ok"]], rows
        t = rig.probe(TOOL_ROWS)
        said, bare, named = t["rows"]
        assert said["why"] == what and bare["beside"] == "true" and bare["under"] is None and bare["more"] is None, t
        assert said["whyPx"] == t["sizes"][0] and said["underPx"] == t["sizes"][1] and said["whyPx"] > said["underPx"], t
        # two lines of the command, run together, and a key for the rest
        # (no more of it is laid out than two lines can hold)
        assert len(said["under"]) > 150 and " ".join(long.split()).startswith(said["under"].rstrip()) and said["cut"] is True and said["lines"] == 2 and said["more"], t
        # a long name leaves no room beside it: what it was called with
        # is under it, the row's width
        assert named["why"] is None and named["beside"] is None and len(named["under"]) > 150 and raw.startswith(named["under"].rstrip()) and named["share"] > 0.8, t
        assert named["cut"] is True and named["lines"] == 2 and named["more"], t
        # the conversation is taller than its plate, and at its end
        y, tall, high = rig.probe(TALK_VIEW)
        # (from where the view puts its first row, a guess while that row
        # is not made: it changes with the rows that are, and nothing on
        # show moves with it)
        top = rig.probe("Math.round(root.find(%s, 'objectName', 'talkView').originY)" % (PANE % "plate"))
        assert tall > high + 100 and abs(y - (top + tall - high)) <= 1, (y, tall, high, top)
        rig.click(*said["more"])
        rig.wait_for(lambda: rig.probe(TOOL_ROWS)["rows"][0]["cut"] is False, 5, what="the whole command")
        rig.settle(0.4)
        said = rig.probe(TOOL_ROWS)["rows"][0]
        assert said["under"] == long and said["lines"] >= len(long.splitlines()) and said["more"], said
        # it grew down the page: the view did not go after its new end
        grown = rig.probe(TALK_VIEW)
        assert grown[0] == y and grown[1] > tall + 50, "the view moved as the row unfolded: %r, from %r" % (grown, (y, tall, high))
        rig.click(*said["more"])
        rig.wait_for(lambda: rig.probe(TOOL_ROWS)["rows"][0]["lines"] == 2, 5, what="the command folded back")
        rig.wait_for(lambda: rig.probe(TALK_VIEW) == [y, tall, high], 5, what="the view as it was (%r, and it is %r)" % ((y, tall, high), rig.probe(TALK_VIEW)))
        # the long name's, whole: still under the name
        rig.click(*rig.probe(TOOL_ROWS)["rows"][2]["more"])
        rig.wait_for(lambda: rig.probe(TOOL_ROWS)["rows"][2]["cut"] is False, 5, what="the whole of what the tool was called with")
        named = rig.probe(TOOL_ROWS)["rows"][2]
        assert named["beside"] is None and named["under"] == raw and named["lines"] > 2 and named["share"] > 0.8, named
        rig.click(*named["more"])
        rig.wait_for(lambda: rig.probe(TOOL_ROWS)["rows"][2]["lines"] == 2, 5, what="it folded back")
        # the pointer on a row: its copy key, clear of the words and of the
        # other key, takes all of what was run, however much is on show
        for i, words in ((0, long), (1, "true"), (2, raw)):
            row = rig.probe(TOOL_KEYS)[i]
            assert row["copy"] is None, "a copy key with no pointer on the row: %r" % row
            rig.move(*row["at"])
            row = rig.wait_for(lambda: (lambda r: r if r["copy"] else None)(rig.probe(TOOL_KEYS)[i]), 5, what="the copy key of row %d" % i)
            if i == 0:
                rig.shot("tool-copy")
            left, right = row["copy"][0], row["copy"][0] + row["copy"][1]
            assert row["wordsEnd"] <= left and right <= (row["more"][0] if row["more"] else row["end"] + 0.5), row
            rig.click(*row["press"])
            rig.wait_for(lambda: pasted(rig) == words or None, 5, what="all of it on the clipboard, not %r" % pasted(rig))
            rig.move(600, 400)
            rig.wait_for(lambda: rig.probe(TOOL_KEYS)[i]["copy"] is None, 5, what="the key gone with the pointer")
        # kept with the conversation
        kept = [r for r in rig.probe("Assistant.code.dump().log") if r["role"] == "tool"]
        assert [r.get("why") for r in kept] == [what, "", ""], kept
        rig.move(600, 400)


# who each of the conversation's rows of words says it is from (as it is
# read, and the colour of a word in it that has one of its own)
WHO = """(function(p) {
    const out = [];
    for (const d of Array.from(root.find(p, 'objectName', 'talkColumn').children).filter(d => d.visible && d.role !== undefined).sort((a, b) => a.index - b.index)) {
        const who = d.role === 'you' || d.role === 'claude' ? root.find(d, 'objectName', 'who') : null;
        if (who)
            out.push([who.text.replace(/<[^>]*>/g, ''), (/color="([^"]*)"/.exec(who.text) ?? ['', ''])[1], String(who.color)]);
    }
    return out;
})(%s)""" % (PANE % "plate")


def check_word_along_the_way_is_shown(rig):
    """Word on how a turn is going (the CLI sends it as a thinking block that carries the words, in a message that marks it) is a row of the conversation where it was said, between the tools, marked as an update, and said again it is a row again; thinking proper is no row, with words or without. It is kept with the conversation."""
    half = "Half way: the first is done and the second is going."
    with scene(rig):
        open_plate(rig, "code")
        assert rig.probe("Assistant.code.send('meanwhile go')") is True
        rig.wait_probe("Assistant.code.log.count > 0 && !Assistant.code.busy && Assistant.code.log.get(Assistant.code.log.count - 1).body", "Both done: meanwhile go", 15)
        rig.settle(0.4)
        said = rig.probe("(function(l) { const out = []; for (let i = 0; i < l.count; i++) out.push([l.get(i).role, l.get(i).role === 'tool' ? '' : l.get(i).tag, l.get(i).role === 'tool' ? '' : l.get(i).body]); return out; })(Assistant.code.log)")
        assert said == [["you", "", "meanwhile go"], ["tool", "", ""], ["claude", "update", half], ["tool", "", ""], ["claude", "update", half],
                        ["claude", "", "Both done: meanwhile go"]], said
        # UPDATE in a colour of its own: not the name's, nor that of YOU
        you, claude, update = rig.probe("[Colours.coolant, Colours.peach, Colours.cyan].map(String)")
        assert len({you, claude, update}) == 3, (you, claude, update)
        assert rig.probe(WHO) == [["YOU", "", you], ["CLAUDE · UPDATE", update, claude], ["CLAUDE · UPDATE", update, claude], ["CLAUDE", "", claude]], rig.probe(WHO)
        # kept with the conversation, marked as it was
        kept = [[r["role"], r.get("tag", "")] for r in rig.probe("Assistant.code.dump().log") if r["role"] == "claude"]
        assert kept == [["claude", "update"], ["claude", "update"], ["claude", ""]], kept


# the header's readouts of the plan's use (the five hours, the whole
# week, a model's own weekly limit): what each reads and the colour it is
# in, by name (None: not shown)
USAGE = """(function(p) {
    const hue = c => ['coolant', 'uranium', 'hazard', 'accent', 'engraving'].find(n => Qt.colorEqual(c, Colours[n])) || String(c);
    const read = n => { const t = root.find(p, 'objectName', n); return t && t.visible ? [t.text, hue(t.color)] : null; };
    return [read('usage5h'), read('usage7d'), read('usageOwn')];
})(%s)""" % (PANE % "plate")


# no use known, and no model's name for a scope, kept or in memory (the
# state file keeps the names: a check that taught one would leave it to
# the next)
USAGE_RESET = ("(function() { Assistant.used5h = -1; Assistant.used7d = -1; Assistant.resets5h = 0; Assistant.resets7d = 0; Assistant.since5h = 0; Assistant.since7d = 0;"
               " Assistant.usedOwn = -1; Assistant.resetsOwn = 0; Assistant.sinceOwn = 0; Assistant.ownName = ''; Assistant.scopeNames = {}; Assistant.save(); })()")


def check_usage_is_read_by_its_pace(rig):
    """The header reads how much of the week's allowance is used whether or not the plan has a five hours' limit: the whole week's, as the plan's page shows it, and beside it a weekly limit of a model's own (the fullest of the other windows and the scopes) while it is fuller, named after the model once a request on it counts toward it; each readout in the colour of whether it will last at this pace: teal, green, amber, red. A limit an event leaves out keeps its last word until its time is up; one whose time is up is not shown; one set back with its window still running is paced from then. A window that has only just started over is not called by its first few per cent, and one with no time told is dim until it is nearly out."""
    import time
    day = 86400

    def told(windows, want, scopes=None, claimed=None):
        now = time.time()
        for w in list(windows.values()) + list((scopes or {}).values()):
            if "left" in w:
                w["resets_at" if "utilization" in w and scopes and w in scopes.values() else "resetsAt"] = int(now + w.pop("left"))
        if claimed and "left" in claimed:
            claimed["resets_at"] = int(now + claimed.pop("left"))
        said = {"status": "allowed", "unifiedWindows": windows, "usageScopes": {"claimed": claimed or {}, "others": scopes or {}}} if scopes is not None or claimed else windows
        assert rig.probe("Assistant.code.send(%s)" % json.dumps("quota " + json.dumps(said))) is True
        rig.wait_probe("Assistant.code.log.count > 0 && !Assistant.code.busy && Assistant.code.log.get(Assistant.code.log.count - 1).body", "Counted.", 15)
        rig.wait_for(lambda: rig.probe(USAGE) == want, 5, what="%r for %r (it reads %r)" % (want, said, rig.probe(USAGE)))

    with scene(rig):
        open_plate(rig, "code")
        rig.probe(USAGE_RESET)
        # a tenth used with a day to go: no way to run out. No five hours
        told({"seven_day": {"utilization": 0.1, "left": day}}, [None, ["7D 10%", "coolant"], None])
        # at an even pace it lasts; the five hours nearly over, hardly used
        five = ["5H 20%", "coolant"]
        told({"seven_day": {"utilization": 0.4, "left": 3.5 * day}, "five_hour": {"utilization": 0.2, "left": 1800}}, [five, ["7D 40%", "uranium"], None])
        # the whole week's, and beside it the fuller limit of its own, a
        # little ahead of its time; the five hours left out of this event
        # keeps its last word. (The week's figure rises: one set back in
        # the same second as the last event, its time to start over the
        # same, is an allowance given again, paced from then.)
        told({"seven_day": {"utilization": 0.45, "left": 3.5 * day}, "seven_day_overage_included": {"utilization": 0.55, "left": 3.5 * day}},
             [five, ["7D 45%", "uranium"], ["LIMIT 55%", "hazard"]])
        # three quarters gone with more than half the week to go; the five
        # hours' time is up, and nothing is known of the next
        told({"five_hour": {"utilization": 0.2, "left": -300}, "seven_day": {"utilization": 0.51, "left": 4.3 * day},
              "seven_day_overage_included": {"utilization": 0.76, "left": 4.3 * day}}, [None, ["7D 51%", "accent"], ["LIMIT 76%", "accent"]])
        # an event with the fuller limit among its scopes only (one that
        # starts over at another time is no limit of the week's)
        told({"seven_day": {"utilization": 0.51, "left": 4.3 * day}}, [None, ["7D 51%", "accent"], ["LIMIT 76%", "accent"]],
             scopes={"0a1b": {"usage_scope": "0a1b", "utilization": 0.76, "left": 4.3 * day}, "ffff": {"usage_scope": "ffff", "utilization": 0.99, "left": 1000}})
        # a request that counted toward it names it after its model (the
        # fake CLI runs on Opus), and the name holds when later events
        # list it among the others; as the real CLI lists them, by id
        # (rising: a figure set back is paced from then)
        told({"seven_day": {"utilization": 0.51, "left": 4.3 * day}}, [None, ["7D 51%", "accent"], ["OPUS 78%", "accent"]],
             claimed={"usage_scope": "264d", "utilization": 0.78, "left": 4.3 * day})
        told({"seven_day": {"utilization": 0.51, "left": 4.3 * day}}, [None, ["7D 51%", "accent"], ["OPUS 80%", "accent"]],
             scopes={"264d": {"utilization": 0.8, "left": 4.3 * day}})
        tip = rig.probe("root.find(%s, 'objectName', 'usageOwn').tip" % (PANE % "plate"))
        assert tip.startswith("80% of OPUS's own weekly allowance is used.") and "(7D)" in tip, tip
        # just started over: three per cent in the first hours is no pace;
        # no limit of its own fuller than the week's, none shown
        told({"seven_day": {"utilization": 0.03, "left": 6.9 * day}}, [None, ["7D 3%", "coolant"], None])
        # set back half way through its week (the time it starts over the
        # same): what is used since is paced from then, not from Monday
        when = int(time.time() + 3.5 * day)
        told({"seven_day": {"utilization": 0.62, "resetsAt": when}}, [None, ["7D 62%", "accent"], None])
        told({"seven_day": {"utilization": 0.12, "resetsAt": when}}, [None, ["7D 12%", "hazard"], None])
        # the tip says when it starts over and what the pace comes to
        tip = rig.probe("(function(u) { return u.tip(0.4, Date.now() / 1000 + 3.5 * 86400, 7 * 86400, 0, \"the week's\"); })(root.find(%s, 'objectName', 'usage7d').parent.its)" % (PANE % "plate"))
        assert tip.startswith("40% of the week's allowance is used. It starts over in 3d 1") and "comes to 80% by then: it should last." in tip, tip
        # its time is up: last week's figure is not this week's
        told({"seven_day": {"utilization": 0.95, "left": -300}}, [None, None, None])
        # no time told: dim, and red only when nearly out
        told({"seven_day": {"utilization": 0.5}}, [None, ["7D 50%", "engraving"], None])
        told({"seven_day": {"utilization": 0.95}}, [None, ["7D 95%", "accent"], None])
        rig.probe(USAGE_RESET)


def check_usage_is_asked_for_at_rest(rig):
    """With nothing said to Claude, the plate coming out has the plan's use on it: the CLI is asked (get_usage, no turn), and a model's own limit is there by its name with nothing of it used yet. An event that leaves it out, or tells it by an id alone, leaves it standing; and it is asked again only once its word is old."""
    import datetime
    import time
    when = int(time.time() + 3.5 * 86400)
    iso = datetime.datetime.fromtimestamp(when, datetime.timezone.utc).isoformat()
    told = {"rate_limits_available": True, "rate_limits": {
        "five_hour": None, "seven_day": {"utilization": 41, "resets_at": iso}, "seven_day_opus": None,
        "limits": [{"kind": "weekly_all", "group": "weekly", "percent": 41, "resets_at": iso, "scope": None},
                   {"kind": "weekly_scoped", "group": "weekly", "percent": 0, "resets_at": iso, "scope": {"model": {"display_name": "Fable", "id": None}, "surface": None}}]}}
    path = os.path.join(rig.run_dir, "claude-usage.json")

    def asked():
        return len([x for x in stdin_lines(rig) if x.get("request", {}).get("subtype") == "get_usage"])

    with scene(rig):
        try:
            with open(path, "w") as f:
                json.dump(told, f)
            rig.probe(USAGE_RESET)
            rig.probe("(Assistant.usedAt = 0, Assistant.usageAsked = 0)")
            turns, before = len(rig.claude_calls()), asked()
            open_plate(rig, "code")
            want = [None, ["7D 41%", "uranium"], ["FABLE 0%", "coolant"]]
            rig.wait_for(lambda: rig.probe(USAGE) == want, 10, what="%r with nothing said (it reads %r)" % (want, rig.probe(USAGE)))
            assert len(rig.claude_calls()) == turns, "a turn was spent on it"
            assert asked() == before + 1, asked() - before
            # events of requests that did not count toward it
            for more, fable in (({}, "FABLE 0%"), ({"others": {"f4b1": {"utilization": 0.02, "resets_at": when}}}, "FABLE 2%")):
                info = {"status": "allowed", "unifiedWindows": {"seven_day": {"utilization": 0.42, "resetsAt": when}}, "usageScopes": more}
                assert rig.probe("Assistant.code.send(%s)" % json.dumps("quota " + json.dumps(info))) is True
                rig.wait_for(lambda: rig.probe(USAGE)[1:] == [["7D 42%", "uranium"], [fable, "coolant"]], 10, what="%s beside the week's (it reads %r)" % (fable, rig.probe(USAGE)))
                rig.wait_probe("Assistant.code.busy", False, 10)
            # out again at once: its word is fresh
            shut_plate(rig)
            open_plate(rig, "code")
            rig.settle(1)
            assert asked() == before + 1, "asked again within the minute"
            shut_plate(rig)
            rig.probe("(Assistant.usedAt -= 120000, Assistant.usageAsked -= 120000)")
            open_plate(rig, "code")
            rig.wait_for(lambda: asked() == before + 2, 10, what="the second question")
            rig.wait_for(lambda: rig.probe(USAGE)[1] == ["7D 41%", "uranium"], 10, what="its answer")
        finally:
            with contextlib.suppress(OSError):
                os.remove(path)
            rig.probe("(function() { Assistant.ownNames = []; })()")
            rig.probe(USAGE_RESET)


def check_own_limit_keeps_its_model_name(rig):
    """A model's own weekly limit reads that model's name (FABLE 95%), and LIMIT only while nothing names it: a scope a request on Fable claimed keeps its name in the state file, so after a restart, with the next events from Opus listing it only by its id, it still reads FABLE; a window kept for a model (seven_day_sonnet) is named at once."""
    import time
    when = int(time.time() + 4 * 86400)

    def told(scopes, want, windows=None):
        info = {"status": "allowed", "unifiedWindows": dict({"seven_day": {"utilization": 0.5, "resetsAt": when}}, **(windows or {})), "usageScopes": scopes}
        assert rig.probe("Assistant.code.send(%s)" % json.dumps("quota " + json.dumps(info))) is True
        rig.wait_probe("!Assistant.code.busy && Assistant.code.log.count > 0 && Assistant.code.log.get(Assistant.code.log.count - 1).body", "Counted.", 15)
        rig.wait_for(lambda: (rig.probe(USAGE)[2] or [None])[0] == want, 5, what="%r (it reads %r)" % (want, rig.probe(USAGE)))

    with scene(rig):
        rig.probe(USAGE_RESET)
        open_plate(rig, "code")
        try:
            rig.probe("Assistant.code.pickModel = 'fable'")
            # listed among the others before any request has claimed it
            told({"others": {"f4b1": {"utilization": 0.9, "resets_at": when}}}, "LIMIT 90%")
            # a request on Fable claims it, and the name is kept
            told({"claimed": {"usage_scope": "f4b1", "utilization": 0.94, "resets_at": when}}, "FABLE 94%")
            rig.wait_for(lambda: (rig.read_state("assistant.json") or {}).get("scopes") == {"f4b1": "FABLE"}, 10,
                         what="the scope's name in assistant.json (%r)" % ((rig.read_state("assistant.json") or {}).get("scopes"),))
            rig.probe("(function() { Assistant.code.pickModel = ''; Assistant.code.clear(); Assistant.save(); })()")
            shut_plate(rig)
            rig.restart_shell("TERM")
            rig.wait_probe("Assistant.loaded", True, 15)
            assert rig.probe("Assistant.scopeNames") == {"f4b1": "FABLE"}, rig.probe("Assistant.scopeNames")
            open_plate(rig, "code")
            # back on Opus, the scope comes only by its id
            told({"others": {"f4b1": {"utilization": 0.95, "resets_at": when}}}, "FABLE 95%")
            tip = rig.probe("root.find(%s, 'objectName', 'usageOwn').tip" % (PANE % "plate"))
            assert tip.startswith("95% of FABLE's own weekly allowance is used."), tip
            # a window that names its model, fuller still
            told({}, "SONNET 97%", windows={"seven_day_sonnet": {"utilization": 0.97, "resetsAt": when}})
        finally:
            if rig.shell_pid():
                rig.probe("Assistant.code.pickModel = ''")
                rig.probe(USAGE_RESET)


def check_message_queued_behind_a_slow_turn(rig):
    """A message sent while a turn runs waits for it, then gets its own reply."""
    with scene(rig):
        asked = len(rig.claude_calls())
        written = len(stdin_lines(rig))
        open_plate(rig, "chat")
        typed(rig, "plate", "slow first")
        rig.key("Return")
        rig.wait_probe("Assistant.chat.busy", True, 10)
        rig.wait_for(lambda: len(rig.claude_calls()) == asked + 1, 10, what="the first prompt at claude")
        typed(rig, "plate", "second in line")
        rig.key("Return")
        rig.wait_probe("Assistant.chat.queue.length", 1, 5)
        # it waits: handed to the CLI that is still on the first, not on
        # the conversation yet, and no second claude started for it
        assert rig.probe("Assistant.chat.busy") is True
        assert rows(rig, "chat") == [["you", "slow first"]], rows(rig, "chat")
        assert pane(rig, "plate")["draft"] == ""
        sent = rig.wait_for(lambda: len(stdin_lines(rig)) == written + 2 and stdin_lines(rig)[written:], 5, what="both messages on claude's stdin")
        assert [m["message"]["content"][-1]["text"] for m in sent] == ["slow first", "second in line"], sent
        assert len(rig.claude_calls()) == asked + 1, rig.claude_calls()[asked:]
        # delivered after: the slow reply first, then the queued message and its reply
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and not rig.probe("Assistant.chat.busy"), 40, what="both replies")
        said = rows(rig, "chat")
        assert [r[0] for r in said] == ["you", "claude", "you", "claude"], said
        assert said[1][1] == "Slow reply to: slow first", said
        assert said[2][1] == "second in line", said
        assert said[3][1].startswith("Reply to **second in line**"), said
        assert [c["text"] for c in rig.claude_calls()[asked:]] == ["slow first", "second in line"]
        assert rig.probe("Assistant.chat.queue.length + Assistant.chat.later.length") == 0


def check_tool_permission_prompt(rig):
    """LEAVE TO USE shows for a tool request; Enter allows, Escape refuses, ALWAYS stops the asking."""
    with scene(rig):
        asked = len(rig.claude_calls())
        given = len(answers(rig))
        open_plate(rig, "code")

        def ask(words):
            typed(rig, "plate", words)
            rig.key("Return")

        def prompt():
            rig.wait_probe("Assistant.code.ask?.id ?? ''", "r1", 15)
            q = rig.probe("Assistant.code.ask")
            assert q["tool"] == "Bash" and q["summary"] == "echo hi" and q["input"] == {"command": "echo hi"}, q
            assert rig.probe("[Assistant.asking, Assistant.wanted, Assistant.code.status, Assistant.code.busy]") == [True, "code", "WAITING FOR LEAVE", True]
            # on the plate: the question, what it is for, and the three keys
            for key, value in (("text", "LEAVE TO USE Bash"), ("text", "echo hi"), ("text", "ALLOW ↵"), ("text", "ALWAYS"), ("text", "REFUSE ESC")):
                assert rig.wait_for(lambda: spot(rig, "plate", key, value), 5, what="%r on the plate" % value)

        def done(n):
            rig.wait_for(lambda: len(rows(rig, "code")) == n and not rig.probe("Assistant.code.busy"), 20, what="the turn to end")
            assert rig.probe("Assistant.code.ask") is None and rig.probe("Assistant.asking") is False
            assert spot(rig, "plate", "text", "LEAVE TO USE Bash") is None, "the question is still on the plate"
            assert rows(rig, "code")[-1] == ["claude", "Ran it: hi"], rows(rig, "code")

        # Enter on an empty box: ALLOW
        ask("ask to run something")
        prompt()
        # the CLAUDE CODE tab is given the permission prompt over stdio
        args = rig.claude_calls()[asked]["args"]
        assert args[args.index("--permission-prompt-tool") + 1] == "stdio" and "--tools" not in args, args
        rig.key("Return")
        rig.wait_for(lambda: answers(rig, given) == ["allow"], 10, what="the allow at claude")
        done(2)

        # Escape: REFUSE, and the plate stays out
        ask("ask once more")
        prompt()
        rig.key("Escape")
        rig.wait_for(lambda: answers(rig, given) == ["allow", "deny"], 10, what="the deny at claude")
        done(4)
        assert rig.probe("Assistant.plateOut?.tab") == "code", "Escape on a question put the plate away"

        # ALWAYS, by its key: that one goes, and the next is not asked about
        ask("ask a third time")
        prompt()
        assert rig.probe("Assistant.code.always") == []
        click_item(rig, "plate", "text", "ALWAYS")
        rig.wait_for(lambda: answers(rig, given) == ["allow", "deny", "allow"], 10, what="the allow at claude")
        done(6)
        assert rig.probe("Assistant.code.always") == ["Bash"]
        keyboard_to(rig, "plate")
        ask("ask a fourth time")
        rig.wait_for(lambda: answers(rig, given) == ["allow", "deny", "allow", "allow"], 15, what="the allow given without asking")
        done(8)
        assert [c["text"] for c in rig.claude_calls()[asked:]] == ["ask to run something", "ask once more", "ask a third time", "ask a fourth time"]


def check_tabs_keep_their_own_drafts(rig):
    """What is typed on CLAUDE and on CLAUDE CODE stays with its tab."""
    with scene(rig):
        asked = len(rig.claude_calls())
        open_plate(rig, "chat")
        typed(rig, "plate", "words for chat")
        # Ctrl+Tab goes to the other tab (key_until: a key sent with
        # wtype was once seen not to arrive, on a busy machine)
        other_tab(rig, "code")
        assert wait_pane(rig, "plate", tab="code")["draft"] == ""
        rig.wait_probe("Assistant.plateOut.tab", "code", 5)
        typed(rig, "plate", "words for code")
        other_tab(rig, "chat")
        assert wait_pane(rig, "plate", tab="chat")["draft"] == "words for chat"
        # by the tab's own key
        click_item(rig, "plate", "text", "CLAUDE CODE")
        assert wait_pane(rig, "plate", tab="code")["draft"] == "words for code"
        # and from outside
        rig.ipc("assistant", "chat")
        assert wait_pane(rig, "plate", tab="chat")["draft"] == "words for chat"
        # sending one leaves the other
        keyboard_to(rig, "plate")
        rig.key("Return")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not rig.probe("Assistant.chat.busy"), 20, what="the reply")
        assert [c["text"] for c in rig.claude_calls()[asked:]] == ["words for chat"]
        assert rows(rig, "code") == []
        assert pane(rig, "plate")["draft"] == ""
        other_tab(rig, "code")
        assert wait_pane(rig, "plate", tab="code")["draft"] == "words for code"
        # Escape clears what is typed first, and only then puts the plate away
        rig.key("Escape")
        rig.wait_for(lambda: pane(rig, "plate")["draft"] == "", 5, what="the box cleared")
        assert rig.probe("Assistant.plateOut?.tab") == "code"


# ---- the window ----------------------------------------------------------


def check_pop_out_and_dock(rig):
    """The header key sends the plate's tab and draft to the window, and the window's sends them back."""
    with scene(rig):
        open_plate(rig, "code")
        typed(rig, "plate", "carried words")
        click_item(rig, "plate", "objectName", "headMoreKey")
        click_item(rig, "plate", "objectName", "popKey")
        rig.wait_probe("Assistant.windowOpen", True, 10)
        win = rig.wait_for(lambda: sway_window(rig), 15, what="the assistant's window")
        assert win["pid"] == rig.shell_pid() and win["app_id"] == "org.quickshell", win
        there = wait_pane(rig, "window", tab="code", draft="carried words")
        assert there["draft"] == "carried words", there
        # the plate went away, and its box is empty
        rig.wait_probe("Assistant.plateOut", None, 5)
        assert pane(rig, "plate") is None
        assert rig.probe("[Assistant.windowTab, Assistant.handover]") == ["code", None]
        hypr_window(rig, 2)
        assert runtime_json(rig, WINDOW_FILE)["open"] is True and runtime_json(rig, WINDOW_FILE)["tab"] == "code"
        # more typed in the window, then docked
        keyboard_to(rig, "window")
        typed(rig, "window", " and more")
        click_item(rig, "window", "objectName", "headMoreKey")
        click_item(rig, "window", "objectName", "popKey")
        back = wait_pane(rig, "plate", tab="code", draft="carried words and more")
        assert back["draft"] == "carried words and more", back
        rig.wait_probe("Assistant.windowOpen", False, 5)
        rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
        assert rig.probe("[Assistant.plateOut.tab, Assistant.handover]") == ["code", None]
        assert pane(rig, "window") is None
        assert runtime_json(rig, WINDOW_FILE) == {}
        # nothing was sent on the way
        assert rows(rig, "code") == [] and rows(rig, "chat") == []


def check_dock_takes_the_keyboard_once_the_window_is_gone(rig):
    """Sent back onto the plate, the plate is out at once with what was
    typed, and takes the focus grab only when Hyprland has let the window
    go: a window that shuts under a grab, the last on its workspace, ends
    it there as a click elsewhere does, which put the plate away. It does
    not wait for good on a Hyprland that never says so."""
    held = "[root.frame('').grabbing, Assistant.docking]"
    for said in (True, False):
        with scene(rig):
            open_window(rig, "code")
            typed(rig, "window", "carried back")
            # (in one breath: read a moment later, the wait may be over)
            now = rig.probe("(%s.popRequested(), [Assistant.plateOut?.tab, Assistant.windowOpen].concat(%s))" % (PANE % "window", held))
            assert now == ["code", False, False, True], "the plate, the window, the grab and the wait: %r" % now
            wait_pane(rig, "plate", tab="code", draft="carried back")
            if said:
                for address in rig._assistant_windows:
                    rig.ctl("shut", address)
                rig._assistant_windows = []
            rig.wait_probe(held, [True, False], 5)
            wait_pane(rig, "plate", tab="code", draft="carried back")


def check_every_tabs_draft_goes_along(rig):
    """Sent to the window and back, the assistant takes the words not sent
    on the tabs not on show along too, each after what is typed on its tab
    in the other place, and leaves none behind."""
    with scene(rig):
        open_plate(rig, "chat")
        typed(rig, "plate", "for chat")
        other_tab(rig, "code")
        wait_pane(rig, "plate", tab="code")
        typed(rig, "plate", "for code")
        click_item(rig, "plate", "objectName", "headMoreKey")
        click_item(rig, "plate", "objectName", "popKey")
        wait_pane(rig, "window", tab="code", draft="for code")
        turn = "(p => { p.tab = '%s'; return true; })(" + PANE % "window" + ")"
        rig.probe(turn % "chat")
        wait_pane(rig, "window", tab="chat", draft="for chat")
        # something typed on the plate meanwhile, on the other tab
        rig.ipc("assistant", "chat")
        keep = wait_pane(rig, "plate", tab="chat")
        assert keep["draft"] == "", "the plate kept what it handed over: %r" % keep
        keyboard_to(rig, "plate")
        typed(rig, "plate", "here")
        rig.probe(turn % "code")
        wait_pane(rig, "window", tab="code", draft="for code")
        rig.probe("%s.popRequested()" % (PANE % "window"))
        wait_pane(rig, "plate", tab="code", draft="for code")
        rig.wait_probe("Assistant.windowOpen", False, 5)
        other_tab(rig, "chat")
        wait_pane(rig, "plate", tab="chat", draft="here for chat")


def check_window_ipc(rig):
    """`assistant-window` open, chat, code, toggle and close."""
    with scene(rig):
        fns = [f.replace("function ", "").split("(")[0].strip() for f in rig.ipc_show()["assistant-window"]]
        assert sorted(fns) == ["chat", "close", "code", "open", "toggle"], fns

        def state():
            return rig.probe("[Assistant.windowOpen, Assistant.windowTab]")

        assert state()[0] is False and sway_window(rig) is None
        # open: on the tab it had
        tab = state()[1]
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        win = rig.wait_for(lambda: sway_window(rig), 15, what="the assistant's window")
        assert win["rect"][2] >= 360 and win["rect"][3] >= 340, win
        wait_pane(rig, "window", tab=tab)
        hypr_window(rig, 2)
        rig.wait_for(lambda: runtime_json(rig, WINDOW_FILE).get("open") is True, 5, what="the window kept in its file")
        # the plate is not brought out by it
        assert rig.probe("Assistant.plateOut") is None
        # code and chat turn it
        rig.ipc("assistant-window", "code")
        wait_pane(rig, "window", tab="code")
        assert state() == [True, "code"]
        rig.wait_for(lambda: runtime_json(rig, WINDOW_FILE)["tab"] == "code", 5, what="the tab kept in its file")
        rig.ipc("assistant-window", "chat")
        wait_pane(rig, "window", tab="chat")
        assert state() == [True, "chat"]
        # open on one that is open leaves it up
        rig.ipc("assistant-window", "open")
        rig.settle(0.5)
        assert state() == [True, "chat"] and sway_window(rig)
        # toggle shuts it (it is on this workspace), and opens it again
        rig.ipc("assistant-window", "toggle")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
        assert runtime_json(rig, WINDOW_FILE) == {}
        forget(rig)
        rig.ipc("assistant-window", "toggle")
        rig.wait_probe("Assistant.windowOpen", True)
        rig.wait_for(lambda: sway_window(rig), 15, what="the assistant's window again")
        assert state() == [True, "chat"], "the tab is kept while it is shut"
        # chat on a shut window opens it; close shuts it
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
        rig.ipc("assistant-window", "code")
        rig.wait_probe("Assistant.windowOpen", True)
        wait_pane(rig, "window", tab="code")
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
        assert runtime_json(rig, WINDOW_FILE) == {}


def check_window_editor_beside_the_conversation(rig):
    """The window's EDITOR key lays the editor (the one there is) beside
    the conversation, as the plate's brings out the bench; `editor bench`
    goes to the window while it is where the assistant is; the last host
    opened holds the editor and the other shows where it went."""
    held = "Procedures.seat !== null && Procedures.seat === Procedures.assistantSeat"
    with scene(rig):
        address = open_window(rig, "chat")
        click_item(rig, "window", "objectName", "benchKey")
        rig.wait_probe("Assistant.windowBench", True, 5)
        rig.wait_probe(held, True, 15)
        rig.wait_probe("Procedures.pane !== null && Procedures.pane.visible && Procedures.pane.width > 100", True, 15)
        # the phone's width it first floats at: the editor under the
        # conversation, the two not over each other
        geo = rig.probe("""(function(s) { const b = s.parent; const p = b.parent.children.find(c => c.place === "window");
            return {bx: b.x, by: b.y, bw: b.width, bh: b.height, py: p.y, ph: p.height}; })(Procedures.assistantSeat)""")
        assert geo["by"] >= geo["py"] + geo["ph"] and geo["bh"] > 100 and geo["bw"] > 100, geo
        # the plate out, the keyboard in another window: `editor bench` is
        # the plate's, and the window's bay says where the editor went
        rig.ipc("assistant", "chat")
        wait_pane(rig, "plate", tab="chat")
        other = [c["address"] for c in json.loads(rig.hyprctl("clients", "-j")) if c["address"] != address and c["workspace"]["id"] == 2][0]
        rig.ctl("focus", other)
        rig.wait_probe("Assistant.windowToplevel?.activated ?? true", False, 5)
        assert rig.ipc("editor", "bench", "") == ""
        rig.wait_probe("Procedures.seat?.objectName ?? ''", "bench:HEADLESS-1", 15)
        assert rig.probe("Procedures.assistantSeat.elsewhere") == "ON THE BENCH"
        assert rig.probe("Assistant.windowBench") is True
        # the keyboard in the assistant's window: the request is the
        # window's, even with the plate out (in, then out and the editor
        # taken back from the bench, which then says where it went)
        rig.ctl("focus", address)
        rig.wait_probe("Assistant.windowToplevel?.activated ?? false", True, 5)
        assert rig.ipc("editor", "bench", "") == ""
        rig.wait_probe("Assistant.windowBench", False, 5)
        assert rig.ipc("editor", "bench", "") == ""
        rig.wait_probe(held, True, 15)
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.plateOut", None, 5)
        # no plate out: `editor bench ""` is the window's, in and out
        assert rig.ipc("editor", "bench", "") == ""
        rig.wait_probe("Assistant.windowBench", False, 5)
        rig.wait_probe("Procedures.seat", None, 10)
        assert rig.ipc("editor", "bench", "") == ""
        rig.wait_probe(held, True, 15)
        # its key puts it away again; the editor is parked, not lost
        click_item(rig, "window", "objectName", "benchKey")
        rig.wait_probe("Assistant.windowBench", False, 5)
        rig.wait_probe("Procedures.seat", None, 10)
        assert rig.probe("Procedures.pane !== null") is True
        # a window put up again opens without it
        click_item(rig, "window", "objectName", "benchKey")
        rig.wait_probe(held, True, 15)
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.wait_probe("Assistant.windowBench", False, 5)
        rig.wait_probe("Procedures.seat", None, 10)


def front_steps(rig, address):
    """The keyboard and the top of the z order (Hypr.frontRequest)."""
    if rig.lua:
        w = '"address:%s"' % address
        return ["hl.dispatch(hl.dsp.focus({ window = %s }))" % w, 'hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = %s }))' % w]
    return ["focuswindow address:%s" % address, "alterzorder top,address:%s" % address]


def bring(rig, address, workspace):
    """The dispatches that bring the window to a workspace and put it in front."""
    if rig.lua:
        w = '"address:%s"' % address
        return ['function() hl.dispatch(hl.dsp.window.move({ window = %s, workspace = "%s", follow = false })); %s end' % (w, workspace, "; ".join(front_steps(rig, address)))]
    return ["movetoworkspacesilent %s,address:%s" % (workspace, address)] + front_steps(rig, address)


def check_window_follows_to_the_workspace(rig):
    """Asked for from another workspace, the window comes to it; asked for where it is, it gets the keyboard."""
    with scene(rig):
        address = open_window(rig, "chat", 2)
        # on its own workspace: in front with the keyboard, nothing moved
        n = len(rig.dispatches())
        rig.ipc("assistant-window", "open")
        sent = rig.wait_for(lambda: rig.dispatches(n), 5, what="a dispatch")
        assert sent == ["function() %s end" % "; ".join(front_steps(rig, address))], sent
        # from workspace 3: brought there, not you sent to it
        rig.ctl("workspace", 3)
        rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)
        n = len(rig.dispatches())
        rig.ipc("assistant-window", "open")
        sent = rig.wait_for(lambda: rig.dispatches(n), 5, what="a dispatch")
        rig.settle(0.5)
        assert rig.dispatches(n) == bring(rig, address, 3), rig.dispatches(n)
        assert rig.ctl("where", address) == "3"
        rig.wait_probe("Assistant.windowToplevel?.workspace?.name", "3", 5)
        assert rig.probe("Hyprland.focusedWorkspace?.id") == 3
        rig.wait_probe(KEEPER + ".place?.ws", "3", 5)
        # a toggle from yet another workspace brings it too, rather than shutting it
        rig.ctl("workspace", 5)
        rig.wait_probe("Hyprland.focusedWorkspace?.id", 5)
        n = len(rig.dispatches())
        rig.ipc("assistant-window", "toggle")
        rig.wait_for(lambda: rig.dispatches(n), 5, what="a dispatch")
        rig.settle(0.5)
        assert rig.dispatches(n) == bring(rig, address, 5), rig.dispatches(n)
        assert rig.probe("Assistant.windowOpen") is True and rig.ctl("where", address) == "5"
        # turning the tab from elsewhere brings it as well
        rig.ctl("workspace", 1)
        rig.wait_probe("Hyprland.focusedWorkspace?.id", 1)
        n = len(rig.dispatches())
        rig.ipc("assistant-window", "code")
        rig.wait_for(lambda: rig.dispatches(n), 5, what="a dispatch")
        rig.settle(0.5)
        assert rig.dispatches(n) == bring(rig, address, 1), rig.dispatches(n)
        wait_pane(rig, "window", tab="code")
        # and the toggle where it is shuts it, with no dispatch
        rig.wait_probe("Assistant.windowToplevel?.workspace?.name", "1", 5)
        n = len(rig.dispatches())
        rig.ipc("assistant-window", "toggle")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.settle(0.5)
        assert rig.dispatches(n) == [], rig.dispatches(n)


def check_unseen_reply_on_another_workspace(rig):
    """A reply that lands in a window on another workspace is a new message until you are back."""
    with scene(rig):
        address = open_window(rig, "chat", 2)
        rig.ctl("focus", address)
        rig.wait_probe("Assistant.windowInView", True, 5)
        keyboard_to(rig, "window")
        # looked at as it comes: not new
        typed(rig, "window", "first question")
        rig.key("Return")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2 and not rig.probe("Assistant.chat.busy"), 20, what="the reply")
        rig.wait_probe("Assistant.chat.unseen", False, 5)
        # gone to workspace 3 while the next one is written
        typed(rig, "window", "slow question")
        rig.key("Return")
        rig.wait_probe("Assistant.chat.busy", True, 10)
        rig.ctl("workspace", 3)
        rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)
        rig.wait_probe("Assistant.windowInView", False, 5)
        assert rig.probe("Assistant.unseen") is False, "new before it has come"
        rig.wait_for(lambda: len(rows(rig, "chat")) == 4 and not rig.probe("Assistant.chat.busy"), 20, what="the slow reply")
        assert rows(rig, "chat")[-1] == ["claude", "Slow reply to: slow question"]
        rig.wait_probe("Assistant.chat.unseen", True, 5)
        assert rig.probe("[Assistant.unseen, Assistant.wanted, Assistant.code.unseen]") == [True, "chat", False]
        # it stays new while you are away
        rig.settle(1.0)
        assert rig.probe("Assistant.chat.unseen") is True
        assert rig.probe("Assistant.windowOpen") is True and pane(rig, "window")["inView"] is False
        # back on its workspace: read
        rig.ctl("workspace", 2)
        rig.wait_probe("Hyprland.focusedWorkspace?.id", 2)
        rig.wait_probe("Assistant.windowInView", True, 5)
        rig.wait_probe("Assistant.chat.unseen", False, 5)
        assert rig.probe("[Assistant.unseen, Assistant.wanted]") == [False, ""]


def check_a_notification_leaves_the_window_where_it_is(rig):
    """A click on "Claude replied" with the window on another workspace
    brings the plate out on that tab and moves nothing; with the window in
    front of you it is the window that turns to the tab, and no plate."""
    def clicked(summary):
        note = "Notifs.list.find(e => e.notification?.summary === '%s')?.notification" % summary
        rig.wait_for(lambda: rig.probe("!!(%s)" % note) or None, 15, what="the notification " + summary)
        n = len(rig.dispatches())
        rig.probe("(%s).actions.find(a => a.identifier === 'default').invoke()" % note)
        return n

    with scene(rig):
        open_window(rig, "code", 2)
        rig.ctl("workspace", 3)
        rig.wait_probe("Assistant.windowInView", False, 5)
        assert rig.probe("Assistant.chat.send('a question')") is True
        n = clicked("Claude replied")
        wait_pane(rig, "plate", tab="chat")
        rig.settle(0.5)
        assert rig.dispatches(n) == [], "the window was moved: %r" % rig.dispatches(n)
        assert rig.probe("[Assistant.windowOpen, Assistant.windowTab, Assistant.windowInView]") == [True, "code", False]
        rig.wait_probe("Assistant.chat.unseen", False, 5)
        rig.ipc("assistant", "close")
        rig.wait_probe("Assistant.plateOut", None, 5)
        # on the workspace in view
        rig.ctl("workspace", 2)
        rig.wait_probe("Assistant.windowInView", True, 5)
        assert rig.probe("Assistant.chat.send('another question')") is True
        clicked("Claude replied")
        wait_pane(rig, "window", tab="chat")
        rig.settle(0.3)
        assert rig.probe("Assistant.plateOut") is None and pane(rig, "plate") is None


# ---- a restart -------------------------------------------------------------


def come_back_rule(rig, since=0):
    """The rule the shell made in the fake Hyprland to put its window back
    as it maps, or None; only one made by an eval after the first `since`
    (a check before may have left one)."""
    made = json.loads(rig.ctl("rule"))
    return made["rule"] if any("hl.window_rule(" in e for e in made["evals"][since:]) else None


def come_back_evals(rig):
    return len(json.loads(rig.ctl("rule"))["evals"])


def restart_and_restore(rig, how, late=False):
    """Leave the plate out on CLAUDE CODE and the window up in a place, stop
    the shell with SIGTERM, start it, and see both come back. `how`:
    "pinned" (floating at a place, pinned, left on workspace 2), "floating"
    (at a place on workspace 2), "here" (at a place on workspace 3) or
    "tiled" (among the tiles of workspace 5). The new shell comes up on
    workspace 3.
    With a Lua config the window maps where it was (a window rule the shell
    makes just before it puts the window up): Hyprland lists it there, and
    nothing is sent after. The eval that makes the rule is slowed down, so
    a window put up before Hyprland has the rule would show first. With the
    classic syntax it maps floating where a new window does, and is sent
    back.
    `late` (Lua): the eval is so slow that the window is put up without the
    rule, listed and sent back while the eval is still on its way: the rule
    it makes after must be turned off still."""
    home = {"tiled": 5, "here": 3}.get(how, 2)
    old = open_window(rig, "chat", home)
    if how == "pinned":
        rig.ctl("place", old, 300, 200, 700, 600)
        rig.ctl("pin", old, "on")
        want = {"x": 300, "y": 200, "w": 700, "h": 600, "ws": "2", "wsId": 2, "floating": True, "pinned": True, "fw": 700, "fh": 600}
    elif how in ("floating", "here"):
        rig.ctl("place", old, 140, 90, 640, 520)
        # (a place is only asked for now and then: the keyboard taken and
        # given to another window asks for it)
        rig.ctl("focus", old)
        rig.ctl("workspace", 2 if how == "here" else 3)
        rig.ctl("workspace", 3)
        rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)
        want = {"x": 140, "y": 90, "w": 640, "h": 520, "ws": str(home), "wsId": home, "floating": True, "pinned": False, "fw": 640, "fh": 520}
    else:
        rig.ctl("place", old, 140, 90, 640, 520)
        # (a place is only asked for now and then: have the shell know
        # the size it floats at before it is tiled)
        rig.ctl("pin", old, "on")
        rig.wait_for(lambda: runtime_json(rig, WINDOW_FILE).get("fw") == 640 and runtime_json(rig, WINDOW_FILE).get("pinned") is True, 10, what="its floating size kept")
        rig.ctl("float", old, "off")
        want = {"x": 140, "y": 90, "w": 640, "h": 520, "ws": "5", "wsId": 5, "floating": False, "pinned": False, "fw": 640, "fh": 520}
    # (another window has the keyboard by then: workspace 3 is gone to last)
    # (nothing is typed, and no editor beside the conversation)
    want.update({"focus": False, "given": True, "open": True, "tab": "chat", "bench": False, "pane": {"editing": False, "drafts": {}}})
    rig.wait_for(lambda: runtime_json(rig, WINDOW_FILE) == want, 10, what="the window's place in its file, last %s" % runtime_json(rig, WINDOW_FILE))
    # the plate out as well, on the other tab
    rig.ipc("assistant", "code")
    wait_pane(rig, "plate", tab="code")
    plate = {"screen": "HEADLESS-1", "tab": "code", "locked": False, "engaged": True}
    rig.wait_for(lambda: runtime_json(rig, PLATE_FILE) == plate, 5, what="the plate in its file")
    rig.ctl("workspace", 3)
    rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)

    old_pid = rig.shell_pid()
    n = len(rig.dispatches())
    rig.stop_shell("TERM")
    # what it left is still there for the next one
    assert runtime_json(rig, WINDOW_FILE) == want, runtime_json(rig, WINDOW_FILE)
    assert runtime_json(rig, PLATE_FILE) == plate, runtime_json(rig, PLATE_FILE)
    # (the shell waits a second at most for the rule; slower than that, it
    # puts the window up without it). Late, the eval is also held until the
    # check has seen the window sent back, however slow the machine is
    rig.ctl("evaldelay", 2.5 if late else 0.5)
    if late:
        rig.ctl("evalhold")
    try:
        restarted(rig, how, late, old_pid, n, want, plate)
    finally:
        rig.ctl("evalgo")
        rig.ctl("evaldelay", 0)


def restarted(rig, how, late, old_pid, n, want, plate):
    """restart_and_restore from the start of the new shell on."""
    home = {"tiled": 5, "here": 3}.get(how, 2)
    mark = rig.mark()
    since = come_back_evals(rig)
    pid = rig.start_shell(wait=False)
    assert pid != old_pid
    # the window, and the rule as it was the moment it showed: watched from
    # the start, as the shell puts it up before it answers IPC
    seen = {}

    def shown():
        w = sway_window(rig)
        if w and "rule" not in seen:
            seen["rule"] = come_back_rule(rig, since)
        return w

    win = rig.wait_for(shown, 15, what="the assistant's window after the restart")
    rig.wait_ready()

    # the plate: out again, on its tab
    wait_pane(rig, "plate", tab="code")
    assert rig.probe("Assistant.plateOut") == plate
    # the window: up again on its own tab, at the size it floats at
    rig.wait_probe("Assistant.windowOpen", True)
    assert rig.probe("Assistant.windowTab") == "chat"
    assert win["pid"] == pid, win
    assert (win["rect"][2], win["rect"][3]) == (want["fw"], want["fh"]), win
    wait_pane(rig, "window", tab="chat")
    assert rig.probe("Assistant.windowToplevel") is None, "the old shell's window is taken for this one's"
    rule = seen["rule"]
    if late:
        # put up without it: the eval is not done yet
        assert rule is None, rule
    elif rig.lua:
        # the rule is on before the window maps, for the shell's own window
        # of that title alone
        assert rule and rule["enabled"] and rule["class"] == "^(org\\.quickshell)$" and rule["title"] == "^(Assistant)$", rule
        made = {k: rule[k] for k in ("workspace", "floating", "at", "pinned")}
        if how == "pinned":
            # pinned shows on every workspace: it is put on none
            assert made == {"workspace": None, "floating": True, "at": [300, 200], "pinned": True}, rule
        elif how == "floating":
            assert made == {"workspace": "2 silent", "floating": True, "at": [140, 90], "pinned": False}, rule
        elif how == "here":
            # (Hyprland lets be a rule's workspace that is the one in front
            # of you, so it is not silent there)
            assert made == {"workspace": "3 silent", "floating": True, "at": [140, 90], "pinned": False}, rule
        else:
            assert made == {"workspace": "5 silent", "floating": False, "at": None, "pinned": False}, rule
        # nor does it take the keyboard, which it had not
        assert rule["unfocused"] is True, rule
        # another program's window of that title, mapped meanwhile, comes
        # up as it would have
        other = rig.ctl("client", 3, "foot", "Assistant", 4242)
        rig._assistant_windows = getattr(rig, "_assistant_windows", []) + [other]
        foreign = hypr_client(rig, other)
        assert (foreign["workspace"]["id"], foreign["floating"], foreign["pinned"], foreign["at"]) == (3, True, False, [60, 20]), foreign
    else:
        assert rule is None, rule
    # Hyprland lists it: with the rule where it was; with the classic
    # syntax where a new window comes up (here, floating), and the shell
    # sends it back to its place
    new = hypr_window(rig, 3)
    w = '"address:%s"' % new
    a = "address:%s" % new
    if late:
        # listed where a new window comes up, and sent back, all while the
        # eval is on its way
        rig.wait_probe(KEEPER + ".was", None, 10)
        assert come_back_rule(rig, since) is None, "the eval done too soon for the check"
        lua = ['hl.dispatch(hl.dsp.window.move({ window = %s, workspace = "5", follow = false }))' % w, 'hl.dispatch(hl.dsp.window.float({ window = %s, action = "disable" }))' % w]
        # (but for a window a stand-in is still seeing back: hypr/standins/)
        lua.insert(0, 'if _G.criticalityStandIns and _G.criticalityStandIns.has("%s") then return end' % new)
        expected = ["function() %s end" % "; ".join(lua)]
        rig.wait_for(lambda: [d for d in rig.dispatches(n) if new in d], 10, what="the dispatch that puts it back")
        rig.ctl("evalgo")
        # the rule the eval makes at last is turned off at once
        rig.wait_for(lambda: come_back_rule(rig, since), 5, what="the late rule")
        rig.wait_for(lambda: not come_back_rule(rig, since)["enabled"], 5, what="the late rule off")
    elif rig.lua:
        client = hypr_client(rig, new)
        if how == "tiled":
            assert (client["floating"], client["pinned"], client["workspace"]["id"]) == (False, False, 5), client
        else:
            at = [300, 200] if how == "pinned" else [140, 90]
            assert (client["at"], client["floating"], client["pinned"], client["workspace"]["id"]) == (at, True, how == "pinned", 2 if how == "floating" else 3), client
        expected = []
        rig.wait_probe(KEEPER + ".was", None, 10)
        rig.wait_for(lambda: not come_back_rule(rig, since)["enabled"], 5, what="the rule off once the window is listed")
    else:
        if how == "pinned":
            # pinned shows on every workspace: it is not moved to one
            expected = ["movewindowpixel exact 300 200,%s" % a, "pin %s" % a]
        elif how == "floating":
            expected = ["movetoworkspacesilent 2,%s" % a, "movewindowpixel exact 140 90,%s" % a]
        elif how == "here":
            expected = ["movewindowpixel exact 140 90,%s" % a]
        else:
            expected = ["movetoworkspacesilent 5,%s" % a, "settiled %s" % a]
        rig.wait_for(lambda: [d for d in rig.dispatches(n) if new in d], 10, what="the dispatch that puts it back")
    rig.settle(1.0)
    # (which window is over which is put back apart: check_windows_back)
    sent = [d for d in rig.dispatches(n) if new in d and "zorder" not in d]
    assert sent == expected, sent
    # and that is where the fake Hyprland now has it
    client = hypr_client(rig, new)
    if how == "pinned":
        assert (client["at"], client["floating"], client["pinned"], client["workspace"]["id"]) == ([300, 200], True, True, 3), client
        place = {"x": 300, "y": 200, "ws": "3", "floating": True, "pinned": True}
    elif how in ("floating", "here"):
        assert (client["at"], client["floating"], client["pinned"], client["workspace"]["id"]) == ([140, 90], True, False, home), client
        place = {"x": 140, "y": 90, "ws": str(home), "floating": True, "pinned": False}
    else:
        assert (client["floating"], client["pinned"], client["workspace"]["id"]) == (False, False, 5), client
        # (among the tiles it still knows the size it floats at)
        place = {"ws": "5", "floating": False, "pinned": False, "fw": 640, "fh": 520}
    # the shell knows, and keeps it for the next restart
    rig.wait_for(lambda: all(runtime_json(rig, WINDOW_FILE).get(k) == v for k, v in place.items()), 10, what="the place it was put back to, in its file")
    assert rig.probe(KEEPER + ".was") is None
    kept = runtime_json(rig, WINDOW_FILE)
    assert kept["open"] is True and kept["tab"] == "chat", kept
    assert rig.probe("Assistant.windowInView") is (how in ("pinned", "here"))
    errors = rig.log_errors(since=mark)
    assert not errors, errors


def check_restart_restores_a_pinned_window(rig):
    """After SIGTERM and a start, the plate is out on its tab and the pinned window is back at its place (Lua)."""
    assert rig.lua
    with scene(rig):
        restart_and_restore(rig, "pinned")


def check_restart_restores_a_tiled_window_elsewhere(rig):
    """After SIGTERM and a start, a window tiled on another workspace goes back there (Lua)."""
    assert rig.lua
    with scene(rig):
        restart_and_restore(rig, "tiled")


def check_restart_restores_a_floating_window_elsewhere(rig):
    """After SIGTERM and a start, a window floating on another workspace goes back to its place there (Lua)."""
    assert rig.lua
    with scene(rig):
        restart_and_restore(rig, "floating")


def check_restart_restores_a_floating_window_here(rig):
    """After SIGTERM and a start, a window floating on the workspace in front of you goes back to its place (Lua)."""
    assert rig.lua
    with scene(rig):
        restart_and_restore(rig, "here")


def check_restart_restores_a_window_when_the_rule_is_late(rig):
    """After SIGTERM and a start, with an eval slower than the shell waits for: the window is put up without the rule and sent back, and the rule the eval makes after is turned off, so it can't send a window opened later away (Lua)."""
    assert rig.lua
    with scene(rig):
        restart_and_restore(rig, "tiled", late=True)


def check_restart_restores_a_shut_assistant_shut(rig):
    """With the plate away and the window shut, a restart brings neither out."""
    with scene(rig):
        open_window(rig, "code", 2)
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.wait_for(lambda: runtime_json(rig, WINDOW_FILE) == {}, 5, what="an empty window file")
        assert runtime_json(rig, PLATE_FILE) in ({}, None)
        rig.restart_shell("TERM")
        rig.settle(1.5)
        assert rig.probe("[Assistant.windowOpen, Assistant.plateOut, Assistant.panes.length]") == [False, None, 0]
        assert sway_window(rig) is None
        # the tab last on show is kept with the conversations: a shut
        # window opens on it after a restart too
        assert rig.probe("[Assistant.lastTab, Assistant.windowTab]") == ["code", "code"]


def _list_window(rig):
    """The restarted shell's window in the fake Hyprland, the ones of the
    shell before it gone from there."""
    rig.wait_for(lambda: sway_window(rig), 25, what="the assistant's window back")
    for address in getattr(rig, "_assistant_windows", []):
        rig.ctl("shut", address)
    rig._assistant_windows = []
    return hypr_window(rig, 2)


def check_restart_restores_what_was_typed(rig):
    """The words typed on each tab of the window and not sent are each in
    their tab's box after a restart, by SIGTERM the moment after a key and
    by a kill; the box has the keys to go on with them, and nothing is sent
    till you send it."""
    with scene(rig):
        asked = len(rig.claude_calls())
        open_window(rig, "code")
        keyboard_to(rig, "window")
        typed(rig, "window", "words for code")
        rig.ipc("assistant-window", "chat")
        wait_pane(rig, "window", tab="chat")
        rig.settle(0.8)
        keyboard_to(rig, "window")
        typed(rig, "window", "half a question")
        rig.restart_shell("TERM")
        _list_window(rig)
        assert wait_pane(rig, "window", 15, tab="chat", draft="half a question")
        rig.settle(1)
        rig.restart_shell("KILL")
        _list_window(rig)
        assert wait_pane(rig, "window", 15, tab="chat", draft="half a question")
        rig.ipc("assistant-window", "code")
        assert wait_pane(rig, "window", tab="code", draft="words for code")
        rig.settle(1.5)
        assert rows(rig, "chat") == [] and rows(rig, "code") == []
        assert len(rig.claude_calls()) == asked, "sent by itself: %s" % rig.claude_calls()[asked:]
        # gone on with, and sent by you
        rig.ipc("assistant-window", "chat")
        wait_pane(rig, "window", tab="chat")
        rig.wait_probe((PANE % "window") + ".draft()", "half a question", 5)
        keyboard_to(rig, "window")
        typed(rig, "window", " more")
        rig.key("Return")
        rig.wait_for(lambda: len(rows(rig, "chat")) == 2, 20, what="the reply")
        assert [c["text"] for c in rig.claude_calls()[asked:]] == ["half a question more"]
        # sent, it is no draft
        rig.wait_probe("Assistant.chat.busy", False, 20)
        rig.settle(0.8)
        rig.restart_shell("TERM")
        _list_window(rig)
        assert wait_pane(rig, "window", 15, tab="chat", draft="")
        rig.probe("((p, d) => { p.takeDraft(); for (const k of Object.keys(d)) delete d[k]; })(%s, %s.drafts)" % (PANE % "window", PANE % "window"))


def check_restart_says_a_draft_was_too_long(rig):
    """More typed than is kept (256 KiB) does not go in the window's file,
    and a toast says so when the window is back."""
    with scene(rig):
        open_window(rig, "chat")
        rig.probe("(%s.takes({ drafts: { chat: 'long '.repeat(60000) } }), 1)" % (PANE % "window"))
        rig.settle(0.8)
        assert len(json.dumps(runtime_json(rig, WINDOW_FILE))) < 5000
        rig.restart_shell("TERM")
        _list_window(rig)
        wait_pane(rig, "window", 15, tab="chat", draft="")
        rig.wait_probe("Toasts.toasts.map(t => t.title)", ["Draft not kept"], 5)
        rig.ipc("toast", "clear")


def check_restart_restores_the_editor_beside_the_conversation(rig):
    """The window left open with the editor beside the conversation is back
    with it, a file open in it and an edit of that moment unsaved, with no
    question whether to keep it; the keys are where they were, in the box
    or in the editor. Closed and opened again the window is without it."""
    path = os.path.join(rig.home, "beside.txt")
    with open(path, "w") as f:
        f.write("one\ntwo\n")
    held = "Procedures.seat !== null && Procedures.seat === Procedures.assistantSeat"
    buf = "(b => [b?.path, b?.edit.text.split('\\n')[0], b?.doc.modified, b?.doc.recovered])(Procedures.pane?.buffer)"
    with scene(rig):
        try:
            open_window(rig, "chat")
            click_item(rig, "window", "objectName", "benchKey")
            rig.wait_probe(held, True, 15)
            rig.wait_probe("Procedures.pane !== null && Procedures.paneReady", True, 15)
            # (over IPC it would open in the editor's own window)
            rig.probe("(Procedures.pane.open(%s, -1, 0), 1)" % json.dumps(path))
            rig.wait_probe("(b => [b?.path, b?.doc.status])(Procedures.pane.buffer)", [path, "ready"], 15)
            assert rig.probe("[Assistant.windowBench, %s]" % held) == [True, True]
            for engaged, text in ((True, "in the editor "), (False, "in the box ")):
                if engaged:
                    wx, wy = sway_window(rig)["rect"][:2]
                    x, y = rig.probe("root.spot(Procedures.seat)")
                    rig.click(round(wx + x), round(wy + y))
                else:
                    keyboard_to(rig, "window")
                keys = "[%s.editorEngaged, Procedures.pane?.buffer?.edit.activeFocus ?? false]" % (KEEPER + ".window")
                rig.wait_probe(keys, [engaged, engaged], 5)
                rig.probe("(Procedures.pane.buffer.edit.insert(0, %s), 1)" % json.dumps(text))
                first = rig.probe(buf)[1]
                assert first.startswith(text)
                rig.restart_shell("TERM")
                _list_window(rig)
                rig.wait_probe("Assistant.windowBench", True, 10)
                rig.wait_probe(held, True, 15)
                rig.wait_probe(buf, [path, first, True, False], 15)
                rig.settle(1.2)
                rig.wait_probe(keys, [engaged, engaged], 5)
                # typed on where it was
                rig.type("on")
                rig.settle(0.5)
                assert ("on" in rig.probe((PANE % "window") + ".draft()")) is not engaged
                rig.probe("(%s.takeDraft(), 1)" % (PANE % "window"))
            rig.ipc("assistant-window", "close")
            rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
            forget(rig)
            open_window(rig, "chat")
            rig.settle(0.5)
            assert rig.probe("Assistant.windowBench") is False
        finally:
            rig.probe("(Procedures.pane && [...Procedures.pane.buffers].forEach(() => Procedures.pane.closeBuffer(0, true)), 1)")


def check_turned_off_while_open_still_comes_back(rig):
    """The assistant turned off with its window open: the window goes, but its file stays as it was, so a shell started with the assistant on again puts the window back."""
    with scene(rig):
        try:
            open_window(rig, "code", 2)
            rig.wait_for(lambda: (runtime_json(rig, WINDOW_FILE) or {}).get("ws") == "2", 10, what="the window's place in its file")
            before = runtime_json(rig, WINDOW_FILE)
            assert before["open"] is True and before["tab"] == "code", before
            rig.write_config({"assistant": {"enabled": False}})
            rig.wait_probe("ShellApps.find('assistant').isOpen", False, 10)
            rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
            rig.settle(0.8)
            assert rig.probe("Assistant.windowOpen") is True
            assert runtime_json(rig, WINDOW_FILE) == before, runtime_json(rig, WINDOW_FILE)
            rig.stop_shell("TERM")
            assert runtime_json(rig, WINDOW_FILE) == before, runtime_json(rig, WINDOW_FILE)
            rig.write_config({"assistant": {"enabled": True}})
            rig.start_shell()
            rig.wait_probe("Assistant.windowOpen", True, 10)
            assert rig.probe("Assistant.windowTab") == "code"
            rig.wait_for(lambda: sway_window(rig), 15, what="the assistant's window after the restart")
        finally:
            rig.write_config({"assistant": {"enabled": True}})
            if not rig.shell_pid():
                rig.start_shell()
            rig.wait_probe("Config.assistant.enabled", True, 10)


def check_window_size_is_its_keepers(rig):
    """The window opens at the size its keeper has for it (taken once from where it was kept with the conversations), and one opened and shut untouched keeps none."""
    with scene(rig):
        size = "[%s.openW, %s.openH]" % (KEEPER, KEEPER)
        file_ = lambda: (rig.read_state("windows.json") or {}).get("assistant")
        assert rig.probe(size) == [0, 0] and file_() is None, (rig.probe(size), file_())
        # untouched: it keeps none
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        first = rig.wait_for(lambda: sway_window(rig), 15, what="the assistant's window")["rect"][2:]
        rig.settle(1.0)
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
        rig.settle(0.4)
        assert rig.probe(size) == [0, 0] and file_() is None, (rig.probe(size), file_())
        # a size kept with the conversations, as it was once: taken as the
        # shell starts, written down, opened at
        # (wider: the first size is a phone's, near the smallest width)
        want = [first[0] + 90, first[1] - 70]
        rig.stop_shell("TERM")
        old = rig.read_state("assistant.json") or {}
        rig.write_state("assistant.json", dict(old, window={"w": want[0], "h": want[1]}))
        rig.start_shell()
        rig.wait_probe(size, want, 10)
        rig.wait_for(lambda: file_() == want, 5, what="the size in windows.json")
        # (only where none is kept)
        rig.probe("Windows.seed('assistant', 500, 500)")
        assert rig.probe(size) == want
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        rig.wait_for(lambda: sway_window(rig) and list(sway_window(rig)["rect"][2:]) == want, 15, what="the window at %r (it is %r)" % (want, sway_window(rig)))
        rig.settle(0.8)
        rig.ipc("assistant-window", "close")
        rig.wait_probe("Assistant.windowOpen", False)
        rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")
        assert rig.probe(size) == want and file_() == want
        # the conversations' file holds no size once it is written again
        rig.probe("Assistant.save()")
        rig.wait_for(lambda: "window" not in (rig.read_state("assistant.json") or {"window": 0}), 5, what="assistant.json without a size")


# an iPhone 16 Pro Max's screen, in points: the window's first size in a
# session, in the screen's logical px at every UI scale
PHONE = (440, 956)
# what tells one login session from the next (services/Login.qml)
SESSION_FILE = "criticality-windows-session"


def phone_size(rig):
    """The size the window first floats at: a phone's, fitted in its
    shape into what the bar and the frame leave of the screen (sway's
    workspace, which is the screen less their zones)."""
    w, h = PHONE
    room = rig.usable_area()[2:]
    k = min(1.0, room[0] / w, room[1] / h)
    return (int(w * k + 0.5), int(h * k + 0.5))


def write_runtime(rig, name, text):
    """A file of the shell's in $XDG_RUNTIME_DIR, or none (text None)."""
    path = os.path.join(rig.run_dir, name)
    if text is None:
        try:
            os.remove(path)
        except FileNotFoundError:
            pass
    else:
        with open(path, "w") as f:
            f.write(text)


def new_session(rig, sizes):
    """The shell started as a new login session would start it (a new
    $XDG_RUNTIME_DIR: no session file, and none of the files the shells
    before kept there), with these sizes in windows.json from the
    session before."""
    rig.stop_shell("TERM")
    rig.write_state("windows.json", sizes)
    kept = [f for f in os.listdir(rig.run_dir) if f.startswith("criticality-window")]
    for name in {SESSION_FILE, WINDOW_FILE, PLATE_FILE, *kept}:
        write_runtime(rig, name, None)
    rig.start_shell()


def sway_size(rig, want, what):
    return rig.wait_for(lambda: sway_window(rig) and tuple(sway_window(rig)["rect"][2:]) == tuple(want), 15,
                        what="the window at %r %s (it is %r)" % (tuple(want), what, sway_window(rig)))


def shut_window(rig):
    rig.ipc("assistant-window", "close")
    rig.wait_probe("Assistant.windowOpen", False)
    rig.wait_for(lambda: sway_window(rig) is None, 10, what="the window to go")


def check_window_first_floats_at_a_phone_size(rig):
    """The first time in a login session the window floats (it opens
    floating), it is an iPhone 16 Pro Max's screen, 440 x 956, whatever
    size the session before left for it in windows.json. From then on it
    opens at the size you last gave it: kept through a tile on Hyprland,
    and through a restart of the shell. Another app's window keeps its
    size from one session to the next, and nothing is dispatched to
    size the window."""
    with scene(rig):
        size = "[%s.openW, %s.openH]" % (KEEPER, KEEPER)
        storage = "[Windows.keeper('storage').openW, Windows.keeper('storage').openH]"
        file_ = lambda key: (rig.read_state("windows.json") or {}).get(key)
        phone = phone_size(rig)
        assert phone == PHONE, "this screen fits a phone at ui 1: %r" % (phone,)
        # the session before left a size for it, and one for the storage window
        new_session(rig, {"assistant": [700, 600], "storage": [900, 640]})
        assert rig.probe(storage) == [900, 640], rig.probe(storage)
        assert rig.probe(size) == [0, 0], "a new session took the size of the one before: %r" % (rig.probe(size),)
        rig.wait_for(lambda: file_("assistant") is None and file_("storage") == [900, 640], 5, what="windows.json without the assistant's size (%r)" % (rig.read_state("windows.json"),))
        n = len(rig.dispatches())
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        sway_size(rig, phone, "as it first floats")
        # Hyprland lists it at the size it asked for
        address = hypr_window(rig, 2)
        x, y = hypr_client(rig, address)["at"]
        rig.ctl("place", address, x, y, *phone)
        # (the fake lists a window at a size of its own and is told the
        # real one after: on a slow machine the shell has asked where the
        # window is by then, and Hyprland says nothing of a size, so it is
        # asked again)
        rig.probe("Windows.ask()")
        rig.wait_probe(KEEPER + ".place?.fw ?? 0", phone[0], 5)
        rig.settle(1.0)
        # resized by you
        give = (520, 900)
        rig.swaymsg('[title="^Assistant$"] resize set %d %d' % give)
        rig.ctl("place", address, x, y, *give)
        sway_size(rig, give, "resized")
        rig.wait_probe("[%s.place?.fw ?? 0, %s.place?.fh ?? 0]" % (KEEPER, KEEPER), list(give), 5)
        # tiled: among the tiles it has another size, and keeps the one
        # it floated at
        rig.ctl("float", address, "off")
        rig.swaymsg('[title="^Assistant$"] floating disable')
        rig.wait_probe(KEEPER + ".place?.floating", False, 5)
        rig.wait_for(lambda: tuple(sway_window(rig)["rect"][2:]) != give, 5, what="the window tiled")
        rig.wait_probe(KEEPER + ".yours()", list(give), 5)
        # floated again where it is: Hyprland puts it back at the size it
        # last floated at by itself, and the shell sends nothing to size
        # it and keeps that size as yours
        rig.ctl("float", address, "on")
        rig.swaymsg('[title="^Assistant$"] floating enable')
        rig.wait_probe(KEEPER + ".place?.floating", True, 5)
        rig.settle(1.0)
        assert rig.probe("[%s.place.fw, %s.place.fh]" % (KEEPER, KEEPER)) == list(give), rig.probe(KEEPER + ".place")
        assert rig.probe(KEEPER + ".yours()") == list(give), rig.probe(KEEPER + ".yours()")
        assert not [d for d in rig.dispatches(n) if "resize" in d], rig.dispatches(n)
        # and tiled once more
        rig.ctl("float", address, "off")
        rig.swaymsg('[title="^Assistant$"] floating disable')
        rig.wait_probe(KEEPER + ".place?.floating", False, 5)
        rig.wait_probe(KEEPER + ".yours()", list(give), 5)
        # shut while tiled, it floats again at the size you gave it
        shut_window(rig)
        forget(rig)
        rig.wait_probe(size, list(give), 5)
        rig.wait_for(lambda: file_("assistant") == list(give), 5, what="the size in windows.json (%r)" % (rig.read_state("windows.json"),))
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        sway_size(rig, give, "floating again")
        shut_window(rig)
        # the shell started again in the same session: the same size
        rig.restart_shell()
        rig.wait_probe(size, list(give), 10)
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        sway_size(rig, give, "after a restart of the shell")
        shut_window(rig)
        # (the shell sized it by asking, never by a dispatch)
        assert not [d for d in rig.dispatches(n) if "resize" in d], rig.dispatches(n)
        # the next session: a phone again, and the storage window's size
        # as it was
        new_session(rig, {"assistant": list(give), "storage": [900, 640]})
        assert rig.probe(size) == [0, 0] and rig.probe(storage) == [900, 640], (rig.probe(size), rig.probe(storage))
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        sway_size(rig, phone, "in the next session")
        shut_window(rig)
        rig.probe("Windows.forget('storage')")
        rig.wait_for(lambda: file_("storage") is None, 5, what="the storage window's size gone")
        # at another UI scale (the plates grown past fontScale 1.1) it is
        # a phone's size still: logical px, not the shell's own
        try:
            rig.write_config({"appearance": {"fontScale": 1.2}})
            rig.wait_probe("Tokens.ui", 1.1, 15)
            assert phone_size(rig) == PHONE, "this screen fits a phone at ui 1.1: %r" % (phone_size(rig),)
            assert rig.probe(size) == [0, 0], rig.probe(size)
            rig.ipc("assistant-window", "open")
            rig.wait_probe("Assistant.windowOpen", True)
            sway_size(rig, PHONE, "at ui 1.1")
            shut_window(rig)
        finally:
            rig.write_config({"appearance": {"fontScale": 1}})
            rig.wait_probe("Tokens.ui", 1, 15)


def check_window_left_open_in_a_session_before_stays_shut(rig):
    """Left open by a shell under another Hyprland whose $XDG_RUNTIME_DIR
    is still there (a Hyprland that crashed while another login kept the
    directory), the window does not come back; opened, it is a phone's
    size and not the size kept for the session before."""
    with scene(rig):
        size = "[%s.openW, %s.openH]" % (KEEPER, KEEPER)
        file_ = lambda key: (rig.read_state("windows.json") or {}).get(key)
        phone = phone_size(rig)
        rig.stop_shell("TERM")
        rig.write_state("windows.json", {"assistant": [700, 600]})
        write_runtime(rig, SESSION_FILE, "another-hyprland\n")
        was = {"open": True, "tab": "chat", "x": 140, "y": 90, "w": 700, "h": 600, "ws": "3", "wsId": 3,
               "floating": True, "pinned": False, "fw": 700, "fh": 600}
        write_runtime(rig, WINDOW_FILE, json.dumps(was))
        rig.start_shell()
        assert rig.probe("Windows.newSession") is True
        rig.settle(1.5)
        assert rig.probe("Assistant.windowOpen") is False and sway_window(rig) is None
        assert runtime_json(rig, WINDOW_FILE) == {}, runtime_json(rig, WINDOW_FILE)
        assert rig.probe(size) == [0, 0], rig.probe(size)
        rig.ipc("assistant-window", "open")
        rig.wait_probe("Assistant.windowOpen", True)
        sway_size(rig, phone, "after a session before")
        shut_window(rig)
        assert rig.probe(size) == [0, 0], rig.probe(size)
        rig.wait_for(lambda: file_("assistant") is None, 5, what="windows.json without the assistant's size (%r)" % (rig.read_state("windows.json"),))


def check_window_size_holds_onto_the_first_build_with_a_session_file(rig):
    """A shell that finds no session file but a window's kept file in
    $XDG_RUNTIME_DIR follows one of the same login session (a build from
    before the session file): the size you gave the assistant's window
    holds, and the file is written for the next."""
    with scene(rig):
        size = "[%s.openW, %s.openH]" % (KEEPER, KEEPER)
        rig.stop_shell("TERM")
        rig.write_state("windows.json", {"assistant": [700, 600]})
        write_runtime(rig, SESSION_FILE, None)
        write_runtime(rig, WINDOW_FILE, "{}")
        rig.start_shell()
        assert rig.probe("Windows.newSession") is False
        assert rig.probe(size) == [700, 600], rig.probe(size)
        assert (rig.read_state("windows.json") or {}).get("assistant") == [700, 600], rig.read_state("windows.json")
        with open(os.path.join(rig.run_dir, SESSION_FILE)) as f:
            assert f.read().strip() == rig.probe("Login.instance")
        rig.probe("Windows.forget('assistant')")


@on_rig(size=(1440, 900))
def check_window_first_size_fits_a_short_screen(short):
    """On a screen too short for a phone's height the first size is held
    to what the bar and the frame leave, in a phone's shape."""
    with scene(short):
        room = short.usable_area()[2:]
        assert room[1] < PHONE[1], room
        want = phone_size(short)
        assert want[1] == room[1] and abs(want[0] / want[1] - PHONE[0] / PHONE[1]) < 0.005, (want, room)
        short.ipc("assistant-window", "open")
        short.wait_probe("Assistant.windowOpen", True)
        sway_size(short, want, "held to the screen")
        shut_window(short)
        assert short.probe("[%s.openW, %s.openH]" % (KEEPER, KEEPER)) == [0, 0]


@on_rig(lua=False)
def check_restart_restores_with_the_classic_syntax(classic):
    """The same restarts on a Hyprland with the classic config syntax: no rule, the window sent back by one hyprctl --batch."""
    assert classic.lua is False and classic.probe("Hyprland.usingLua") is False
    with scene(classic):
        restart_and_restore(classic, "pinned")
    with scene(classic):
        restart_and_restore(classic, "floating")
    with scene(classic):
        restart_and_restore(classic, "here")
    with scene(classic):
        restart_and_restore(classic, "tiled")
