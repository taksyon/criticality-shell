# tools/rig/checks/check_windows_back.py
"""The windows left open come back after a restart of the shell
(windows.comeBack): every app's, where it was and showing what it showed,
after a stop and after a kill; one shut stays shut; the assistant's alone
with the setting off; none in a new login session, nor once the shell has
gone down twice as they came; the keyboard, the workspace in front and the
order of the floating windows as they were; and nothing secret, and nothing
done again, on the way.

The rig's windows are sway's, and the fake Hyprland lists only those it is
told of (Desk): where a window would be mapped is what the shell's rules
and dispatches make of it there."""

import contextlib
import glob
import json
import os
import re
import time

from check_pdf import make_pdf
from rig import RigError, on_rig, static

RIG = {"group": "windows-back", "timeout": 300, "split": 3, "env": {
    "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}}

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
# every app of services/ShellApps.qml whose window comes back
BACK = ["files", "editor", "reader", "diff", "pdf", "assistant", "settings", "grapher", "calendar", "shiftlog", "alarms",
        "processes", "netmon", "units", "storage", "journal", "hardware", "gitconsole", "displays", "network", "bluetooth",
        "plant", "sysmon"]
TITLES = {"files": "Fuel handling", "editor": "Procedures", "reader": "Document control", "assistant": "Assistant",
          "settings": "Shell settings", "calendar": "Shift calendar", "shiftlog": "Shift Log", "processes": "Processes",
          "units": "Units", "storage": "Spent fuel pool", "journal": "Sequence of events", "pdf": "Records room"}
FALLS = "criticality-windows-falls"
ORDER = "criticality-windows-order"
SESSION_FILE = "criticality-windows-session"


def _keeper(key):
    return "Windows.keeper(%s)" % json.dumps(key)


def _pane(key):
    return _keeper(key) + ".window.shows"


def _file(key):
    return "criticality-assistant-window" if key == "assistant" else "criticality-window-" + key


def _path(rig, name):
    return os.path.join(rig.run_dir, name)


def _text(rig, name):
    try:
        with open(_path(rig, name)) as f:
            return f.read()
    except FileNotFoundError:
        return None


def _kept(rig, key):
    try:
        return json.loads(_text(rig, _file(key)) or "null")
    except ValueError:
        return None


def _open_keys(rig):
    return rig.probe("ShellApps.all.filter(a => a.title !== '' && a.isOpen).map(a => a.key)")


def _up(rig, keys, timeout=25):
    """Those windows, and no others, open and on the screen."""
    want = sorted(keys)
    try:
        rig.wait_for(lambda: sorted(_open_keys(rig)) == want and len(rig.windows()) == len(want), timeout)
    except RigError:
        raise AssertionError("open: %s, on the screen: %s, expected %s" % (sorted(_open_keys(rig)), sorted(w["title"] for w in rig.windows()), want))


def _open(rig, *keys):
    for k in keys:
        rig.probe("(Windows.summon(%s, false), 1)" % json.dumps(k))
        rig.wait_probe("!!%s?.window" % _keeper(k), True, 15)


def _shut_all(rig):
    if not rig.shell_pid():
        rig.start_shell()
    # (the last ones up: a queue still being put up would open more)
    rig.wait_probe("Windows.queue.length", 0, 15)
    rig.probe("(ShellApps.all.filter(a => a.title !== '' && a.isOpen).forEach(a => a.close()), 1)")
    rig.wait_for(lambda: not rig.windows(), 15, what="every window shut")


@contextlib.contextmanager
def _scene(rig, allow=()):
    """Nothing open before and after, and no error line in between. (A shell
    the check before this one killed is no fall of this one's.)"""
    _shut_all(rig)
    rig.probe("(Windows.fell(0), 1)")
    mark = rig.mark()
    try:
        yield
        errors = rig.log_errors(since=mark, allow=allow)
        assert not errors, errors
    finally:
        rig.write_config({"windows": {"comeBack": True}})
        _shut_all(rig)
        rig.wait_probe("Config.windows.comeBack", True)


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb" if isinstance(text, bytes) else "w") as f:
        f.write(text)
    return path


class Desk:
    """The shell's windows as the fake Hyprland lists them: `look` lists
    each that sway has and the fake has not, as a new window (mapped by the
    shell's rule for it, and with the keyboard unless that says no), and
    drops the ones that went."""

    def __init__(self, rig):
        self.rig = rig
        self.at = {}

    def look(self, workspace=None):
        on = {w["title"]: w["pid"] for w in self.rig.windows()}
        for title, (address, pid) in list(self.at.items()):
            if on.get(title) != pid:
                self.rig.ctl("shut", address)
                del self.at[title]
        for title, pid in on.items():
            if title not in self.at:
                ws = self.rig.probe("Hyprland.focusedWorkspace?.id ?? 2") if workspace is None else workspace
                self.at[title] = (self.rig.ctl("client", ws, "org.quickshell", title, pid, "new"), pid)
        return self.at

    def address(self, key):
        return self.at[TITLES[key]][0]

    def client(self, key):
        return next(c for c in json.loads(self.rig.hyprctl("clients", "-j")) if c["address"] == self.address(key))

    def shut(self):
        for address, _pid in self.at.values():
            self.rig.ctl("shut", address)
        self.at = {}


def _placed(rig, key, **want):
    """The place in the app's kept file."""
    def there():
        k = _kept(rig, key) or {}
        return all(k.get(n) == v for n, v in want.items())
    try:
        rig.wait_for(there, 12)
    except RigError:
        raise AssertionError("%s kept at %s, not at %s" % (key, _kept(rig, key), want))


def _back(rig, desk, keys, timeout=25):
    """Those windows up again, listed one after another as they map, and
    each back in its place."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        desk.look()
        if sorted(desk.at) == sorted(TITLES[k] for k in keys) and rig.probe("Windows.coming.length") == 0:
            return
        time.sleep(0.05)
    raise AssertionError("listed: %s, of %s" % (sorted(desk.at), sorted(keys)))


def _made(rig, since=0):
    """The shell's coming-back rules, and the evals that made any."""
    made = json.loads(rig.ctl("rule"))
    return made["rules"], [e for e in made["evals"][since:] if "hl.window_rule(" in e]


def _evals(rig):
    return len(json.loads(rig.ctl("rule"))["evals"])


# ---- every one ------------------------------------------------------------------


def check_every_window_comes_back(rig):
    """Every app of the shell's with a window and a title left open is open
    again after a restart, with no error; the ones shut stay shut, after a
    kill too; and with nothing open nothing comes."""
    with _scene(rig):
        assert rig.probe("ShellApps.all.filter(a => a.comesBack).map(a => a.key)") == BACK
        _open(rig, *BACK)
        _up(rig, BACK)
        old = rig.shell_pid()
        assert rig.restart_shell() != old
        _up(rig, BACK, 40)
        assert rig.probe("ShellApps.all.filter(a => a.comesBack).every(a => %s)" % "Windows.keeper(a.key).cameBack") is True
        # two left, the rest shut by hand
        left = ["units", "journal"]
        rig.probe("(ShellApps.all.filter(a => a.title !== '' && a.isOpen && !%s.includes(a.key)).forEach(a => a.close()), 1)" % json.dumps(left))
        _up(rig, left)
        rig.wait_for(lambda: all((_kept(rig, k) == {}) == (k not in left) for k in BACK), 5, what="the shut ones' files empty")
        rig.restart_shell("KILL")
        _up(rig, left)
        rig.settle(1.5)
        _up(rig, left)
        _shut_all(rig)
        rig.restart_shell()
        rig.settle(2)
        assert rig.windows() == [], rig.windows()


@static
def check_every_app_with_a_window_was_thought_of():
    """An app new in services/ShellApps.qml with a window of its own and a
    title comes back by itself: it is in this file's list, or it says
    `comesBack: false` there."""
    with open(os.path.join(REPO, "services", "ShellApps.qml")) as f:
        apps = re.findall(r'\n        ShellApp \{\n(.*?)\n        \}', f.read(), re.S)
    found = []
    for a in apps:
        key = re.search(r'\bkey: "([^"]+)"', a)
        if key and re.search(r'^            title: ', a, re.M) and re.search(r'^            window: ', a, re.M) and "comesBack: false" not in a:
            found.append(key.group(1))
    assert found == BACK, [k for k in found if k not in BACK] + [k for k in BACK if k not in found]


# ---- what they showed -----------------------------------------------------------


def _git(top, *args):
    import subprocess
    subprocess.run(["git", "-C", top, "-c", "user.name=Rig Operator", "-c", "user.email=rig@example.invalid"] + list(args), check=True,
                   capture_output=True, env={"PATH": os.environ.get("PATH", ""), "HOME": top, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"})


def _ground(rig):
    """What the windows are to show, in the rig's home."""
    d = os.path.join(rig.home, "back")
    g = {
        "dir": d,
        "pdf": _write(d + "/plant.pdf", make_pdf([(612, 792, ["Page %d" % (n + 1)]) for n in range(6)])),
        "md": _write(d + "/plant.md", "# Plant\n\n" + "\n\n".join("Paragraph %d of the plant's notes." % n for n in range(300))),
        "a": _write(d + "/a.txt", "".join("line %d\n" % n for n in range(400))),
        "b": _write(d + "/b.txt", "".join("line %d%s\n" % (n, " turned" if n % 7 == 0 else "") for n in range(400))),
        "pool": d + "/pool",
        "repo": d + "/reactor",
    }
    _write(d + "/pool/rods/one.bin", "x" * 40000)
    _write(d + "/pool/water/two.bin", "y" * 9000)
    if not os.path.isdir(g["repo"]):
        _write(g["repo"] + "/core.txt", "rods in\n")
        _git(g["repo"], "init", "-q", "-b", "main")
        _git(g["repo"], "add", "--", ".")
        _git(g["repo"], "commit", "-q", "-m", "first light")
        _write(g["repo"] + "/core.txt", "rods out\n")
    return g


def _show(rig, g):
    """Each window on something of its own. Returns {key: [(expression,
    value)]}: what must hold after the restart as it does before."""
    js = json.dumps
    today = rig.probe("Agenda.todayKey")
    day = rig.probe("ShiftLog.shift(Agenda.todayKey, 9)")
    order = rig.probe("(ShiftLog.addOrder('Back check: relief valve', 'high', 'as found'), ShiftLog.orders.find(o => o.title.startsWith('Back check')).id)")
    want = {}

    def set_(key, do, *holds):
        _open(rig, key)
        for d in [do] if isinstance(do, str) else do:
            rig.probe("(%s, 1)" % d)
        for expr, value in holds:
            rig.wait_probe(expr, value, 20)
        want[key] = list(holds)

    p = {k: _pane(k) for k in BACK}
    set_("files", ["%s.go(%s, true, %s)" % ("%s.panes[0]" % p["files"], js(g["dir"]), js(g["b"])),
                   "%s.panes[1].go(%s, true, '')" % (p["files"], js(g["pool"])), "%s.activeSide = 1" % p["files"]],
         (p["files"] + ".panes.map(x => x.path)", [g["dir"], g["pool"]]), (p["files"] + ".panes[0].currentPath", g["b"]), (p["files"] + ".activeSide", 1))
    set_("reader", ["Reader.show(%s)" % js(g["md"])], ("Reader.path", g["md"]), ("Reader.editing", False))
    set_("diff", ["ChannelCheck.show(%s, %s, '')" % (js(g["a"]), js(g["b"])), "ChannelCheck.unified = true"],
         ("[ChannelCheck.left, ChannelCheck.right, ChannelCheck.unified]", [g["a"], g["b"], True]))
    set_("pdf", ["PdfReader.show(%s)" % js(g["pdf"])], ("PdfReader.path", g["pdf"]), ("PdfReader.phase", "ready"))
    set_("settings", [p["settings"] + ".go('appearance')", p["settings"] + ".details = false"], ("(x => [x.here.id, x.details])(%s)" % p["settings"], ["appearance", False]))
    set_("calendar", ["%s.pick(%s)" % (p["calendar"], js(day)), "%s.begin('')" % p["calendar"], "%s.takes(Object.assign(%s.leaves(), { form: { id: 'new', day: %s, title: 'Outage, week 2', time: '08:30', repeat: 'weekly', remind: 60 } }))" % (p["calendar"], p["calendar"], js(day))],
         (p["calendar"] + ".selKey", day), ("(f => [f.id, f.title, f.time, f.repeat, f.remind])(%s.leaves().form)" % p["calendar"], ["new", "Outage, week 2", "08:30", "weekly", 60]))
    set_("shiftlog", ["ShiftLog.show(ShiftLog.shift(%s, -3), 'orders')" % js(today), "%s.beginOrder(ShiftLog.orders.find(o => o.id === %s))" % (p["shiftlog"], js(order)),
                      "%s.draftText = 'half a description'" % p["shiftlog"]],
         ("ShiftLog.page", rig.probe("ShiftLog.shift(%s, -3)" % js(today))), ("ShiftLog.leaf", "orders"),
         ("[%s.changing, %s.draftText]" % (p["shiftlog"], p["shiftlog"]), [order, "half a description"]))
    set_("alarms", ["%s.takes({ book: 2, query: 'nothing such', worst: 'E' })" % p["alarms"]],
         ("[%s.book, %s.query]" % (p["alarms"], p["alarms"]), [2, "nothing such"]))
    set_("processes", ["%s.tree = true" % p["processes"], "%s.sortBy = 'name'" % p["processes"], "%s.takes(Object.assign(%s.leaves(), { query: 'quick' }))" % (p["processes"], p["processes"])],
         ("(x => [x.tree, x.sortBy, x.query])(%s)" % p["processes"], [True, "name", "quick"]))
    set_("netmon", ["%s.takes({ tab: 'ports', sort: 'name', query: 'ssh', marked: true, local: true })" % p["netmon"]],
         ("(x => [x.tab, x.sortBy, x.query, x.markedOnly, x.local])(%s)" % p["netmon"], ["ports", "name", "ssh", True, True]))
    set_("units", ["Units.pick('dbus.service', false)", "%s.takes({ query: 'dbus', failed: false, manager: 'system' })" % p["units"]],
         ("[Units.picked, Units.pickedUser]", ["dbus.service", False]), ("(x => [x.query, x.manager])(%s.leaves())" % p["units"], ["dbus", "system"]))
    set_("storage", ["Storage.go(%s)" % js(g["pool"])],
         ("Storage.path", g["pool"]), ("(Storage.current?.children ?? []).map(c => c.name ?? c.path?.split('/').pop()).sort().slice(0, 2).length", 2), ("Storage.scanning ?? false", False))
    set_("journal", ["Journal.lines.unit = 'dbus.service'", "Journal.lines.priority = 4", "%s.takes({ query: 'rod' })" % p["journal"]],
         ("(x => [x.unit, x.priority, x.text])(Journal.lines)", ["dbus.service", 4, "rod"]))
    set_("gitconsole", ["GitConsole.show(%s)" % js(g["repo"])], ("GitConsole.repo", g["repo"]))
    rig.probe("(GitConsole.trustHeld ? GitConsole.held && GitConsole.trustHeld() : 0, 1)")
    rig.wait_probe("(GitConsole.files ?? []).length > 0", True, 15)
    rig.probe("(GitConsole.choose('core.txt', 'unstaged'), %s.takes({ page: 'changes', branch: '', message: 'Rods: out' }), 1)" % p["gitconsole"])
    want["gitconsole"] += [("[GitConsole.chosenPath, GitConsole.chosenArea]", ["core.txt", "unstaged"]), (p["gitconsole"] + ".leaves().message", "Rods: out")]
    set_("sysmon", ["Sysmon.go('memory')"], ("Sysmon.tab", "memory"))
    set_("bluetooth", ["%s.showUnnamed = true" % p["bluetooth"]], (p["bluetooth"] + ".showUnnamed", True))
    # how far down each is, last: a window opened makes the rest narrower
    # here, and a page wrapped to another width stands elsewhere
    rig.settle(1)
    rig.probe("(%s.takes({ read: 0.5, edit: 0 }), 1)" % p["reader"])
    rig.probe("(%s.takes({ down: 0.4, along: 0 }), 1)" % p["diff"])
    rig.probe("(%s.takes({ page: 4, into: 0.25, fit: 'free', zoomed: 1.5 }), 1)" % p["pdf"])
    want["reader"].append(("Math.abs(%s.leaves().read - 0.5) < 0.03" % p["reader"], True))
    rig.probe("(%s.takes(Object.assign(%s.leaves(), { down: 0.3 })), 1)" % (p["settings"], p["settings"]))
    want["settings"].append(("Math.abs(%s.leaves().down - 0.3) < 0.03" % p["settings"], True))
    want["diff"].append(("Math.abs(%s.leaves().down - 0.4) < 0.03" % p["diff"], True))
    want["pdf"] += [(p["pdf"] + ".topAt.page", 4), ("Math.abs(%s.topAt.into - 0.25) < 0.05" % p["pdf"], True), ("[%s.fit, %s.zoomed]" % (p["pdf"], p["pdf"]), ["free", 1.5])]
    rig.wait_probe(p["pdf"] + ".wanted", None, 5)
    rig.settle(1.5)
    return want


def _shows(rig, want, when):
    wrong = []
    for key, holds in want.items():
        for expr, value in holds:
            try:
                rig.wait_probe(expr, value, 15)
            except RigError:
                wrong.append("%s: %s is %r, not %r" % (key, expr, rig.probe(expr), value))
    assert not wrong, when + ":\n" + "\n".join(wrong)


def _come_back_showing(rig, sig):
    g = _ground(rig)
    with _scene(rig):
        want = _show(rig, g)
        _shows(rig, want, "before the restart")
        # (one that had been scanned is not read again: this would show)
        extra = _write(g["pool"] + "/late/three.bin", "z" * 9000)
        try:
            rig.settle(1)
            rig.restart_shell(sig)
            _up(rig, want, 40)
            _shows(rig, want, "after the restart")
            assert rig.probe("[Storage.scanning, Storage.current.children.length]") == [False, 2], "the storage window scanned as it came back"
        finally:
            os.remove(extra)
            os.rmdir(os.path.dirname(extra))
            # (nothing half written keeps the next check's windows)
            rig.probe("(%s.window && (%s.changing = ''), ShiftLog.orders.filter(o => o.title.startsWith('Back check')).forEach(o => ShiftLog.removeOrder(o.id)), 1)" % (_keeper("shiftlog"), _pane("shiftlog")))


def check_windows_come_back_showing_what_they_showed(rig):
    """The folders, files, pages, filters, picks and half-written words of
    every window that has any are there again after a restart, and a
    directory's sizes with no new scan."""
    _come_back_showing(rig, "TERM")


def check_windows_come_back_after_a_kill(rig):
    """The same after a kill, which leaves the shell no moment to say what
    is open: what it kept as it went is enough."""
    _come_back_showing(rig, "KILL")


def check_a_draft_in_the_reader_comes_back(rig):
    """What was typed in the document reader and not saved is there again,
    still unsaved; the file is not touched."""
    path = _write(os.path.join(rig.home, "back", "draft.md"), "# Draft\n")
    with _scene(rig):
        _open(rig, "reader")
        rig.probe("(Reader.show(%s), Reader.edit(true), 1)" % json.dumps(path))
        rig.wait_probe("Reader.text", "# Draft\n")
        rig.probe("(Reader.draft = '# Draft\\nmore', 1)")
        rig.settle(0.6)
        rig.restart_shell("KILL")
        _up(rig, ["reader"])
        rig.wait_probe("[Reader.path, Reader.editing, Reader.draft, Reader.dirty, Reader.text]", [path, True, "# Draft\nmore", True, "# Draft\n"], 10)
        with open(path) as f:
            assert f.read() == "# Draft\n"
        rig.probe("(Reader.revert(), 1)")


def _editor(rig, sig):
    """An unsaved edit and the file it is in, over a restart."""
    path = _write(os.path.join(rig.home, "back", "rods.txt"), "one\ntwo\n")
    buf = "Procedures.pane.buffer"
    with _scene(rig):
        # (its files come back with its window, not only by editor.restore)
        rig.write_config({"editor": {"restore": False}})
        rig.wait_probe("Config.editor.restore", False)
        try:
            assert rig.ipc("editor", "open", path) == ""
            rig.wait_probe("%s?.path ?? ''" % buf.replace(".pane.", ".pane?."), path, 15)
            rig.wait_probe(buf + ".doc.status", "ready")
            rig.probe("(%s.edit.insert(0, 'over '), 1)" % buf)
            # (its recovery copy is written two seconds after a change)
            rig.settle(3)
            rig.restart_shell(sig)
            _up(rig, ["editor"])
            rig.wait_probe("(b => [b?.path, b?.edit.text.split('\\n')[0], b?.doc.recovered])(Procedures.pane?.buffer)", [path, "over one", False], 15)
            with open(path) as f:
                assert f.read() == "one\ntwo\n"
        finally:
            rig.probe("(Procedures.pane && Procedures.pane.closeBuffer(0, true), 1)")
            rig.write_config({"editor": {"restore": True}})
            rig.wait_probe("Config.editor.restore", True)


def check_the_editor_comes_back_with_an_unsaved_edit(rig):
    """The editor left open is back with its file and an edit not saved, as
    it was and with no question whether to keep it, editor.restore off
    too; opened by you it asks as ever (check_editor_process)."""
    _editor(rig, "TERM")
    _editor(rig, "KILL")


def check_what_is_gone_is_left_out(rig):
    """What a window showed is gone when the shell is back: the window
    opens as it does with nothing to show, with no error."""
    import shutil
    g = _ground(rig)
    d = os.path.join(rig.home, "gone")
    shutil.copytree(g["dir"], d)
    at = {k: v.replace(g["dir"], d) for k, v in g.items()}
    js = json.dumps
    with _scene(rig):
        _open(rig, "files", "reader", "diff", "pdf", "storage", "gitconsole", "units", "plant", "processes")
        rig.probe("(%s.panes[0].go(%s, true, ''), 1)" % (_pane("files"), js(at["pool"])))
        rig.probe("(Reader.show(%s), ChannelCheck.show(%s, %s, ''), PdfReader.show(%s), Storage.go(%s), GitConsole.show(%s), Processes.pick(4194303), 1)" % (js(at["md"]), js(at["a"]), js(at["b"]), js(at["pdf"]), js(at["pool"]), js(at["repo"])))
        rig.wait_probe("[Reader.path, ChannelCheck.right, PdfReader.phase, Storage.path, GitConsole.repo]", [at["md"], at["b"], "ready", at["pool"], at["repo"]], 15)
        rig.wait_probe("Storage.scanning", False, 10)
        keys = _open_keys(rig)
        rig.settle(1)
        rig.stop_shell()
        shutil.rmtree(d)
        rig.start_shell()
        _up(rig, keys, 40)
        rig.settle(2)
        now = rig.probe("[Reader.path, ChannelCheck.left, ChannelCheck.right, PdfReader.path, GitConsole.repo, Storage.scanning, Storage.current]")
        assert now == ["", "", "", "", "", False, None], now
        rig.wait_probe("%s.panes[0].path" % _pane("files"), rig.home, 5)
        # (and no toast about it)
        assert rig.probe("Toasts.toasts.map(t => t.title)") == []


def check_nothing_secret_is_kept(rig):
    """A password typed in the network settings and a feed's address typed
    in the calendar are in none of the files the windows are kept in."""
    with _scene(rig):
        _open(rig, *[k for k in BACK if k not in ("editor", "assistant")])
        rig.probe("(%s.beginImport(), 1)" % _pane("calendar"))
        word = "sesame-4471"
        # (every field of the two windows, as nothing else here types)
        n = rig.probe("""(() => { let n = 0; const seen = new Set();
            const walk = it => { if (!it || seen.has(it)) return; seen.add(it);
                if (typeof it.echoMode === 'number' || typeof it.cursorPosition === 'number') { if (it.readOnly !== true) { it.text = '%s'; n++; } }
                for (const c of it.children ?? []) walk(c); if (it.contentItem) walk(it.contentItem); };
            for (const k of ['calendar', 'network']) walk(Windows.keeper(k).window.shows);
            const net = Windows.keeper('network').window.shows; net.edits = { '802-11-wireless-security.psk': '%s' }; return n; })()""" % (word, word))
        assert n > 0, "no field was typed in"
        rig.settle(1)
        texts = {f: _text(rig, os.path.basename(f)) for f in glob.glob(rig.run_dir + "/criticality-window*")}
        assert len(texts) > 20
        rig.stop_shell()
        texts.update({f + " (stopped)": _text(rig, os.path.basename(f)) for f in list(texts)})
        held = [os.path.basename(f) for f, t in texts.items() if word in (t or "")]
        assert not held, held
        rig.start_shell()


# ---- where they were -------------------------------------------------------------


def _scatter(rig, desk):
    """Units floating on 2, the journal a tile on 5, the processes pinned,
    storage floating on 3 with the keyboard, and 3 in front."""
    _open(rig, "units", "journal", "processes", "storage")
    desk.look(3)
    rig.settle(0.5)
    rig.wait_probe("%s.toplevel !== null" % _keeper("storage"), True)
    for key, ws, place in (("units", 2, (140, 90, 640, 520)), ("journal", 5, (300, 200, 700, 600)), ("processes", 3, (900, 400, 500, 420)), ("storage", 3, (60, 700, 800, 480))):
        a = desk.address(key)
        rig.ctl("place", a, *place)
        if ws != 3:
            rig.ctl("workspace", ws)
            rig.wait_probe("Hyprland.focusedWorkspace?.id", ws)
            rig.probe("(Windows.summon(%s, false), 1)" % json.dumps(key))
            rig.wait_for(lambda: rig.ctl("where", a) == str(ws), 8, what="%s on %d" % (key, ws))
            _placed(rig, key, ws=str(ws), fw=place[2])
        rig.ctl("focus", a)
    rig.ctl("float", desk.address("journal"), "off")
    rig.ctl("pin", desk.address("processes"), "on")
    rig.ctl("workspace", 3)
    rig.ctl("focus", desk.address("storage"))
    _placed(rig, "units", x=140, y=90, w=640, h=520, ws="2", floating=True, pinned=False, focus=False)
    _placed(rig, "journal", ws="5", floating=False, fw=700, fh=600, focus=False)
    _placed(rig, "processes", x=900, y=400, w=500, h=420, floating=True, pinned=True, focus=False)
    _placed(rig, "storage", x=60, y=700, w=800, h=480, ws="3", floating=True, pinned=False, focus=True)


SCATTERED = ["units", "journal", "processes", "storage"]


def _there(rig, desk):
    """All as _scatter left them."""
    def got(k):
        c = desk.client(k)
        return (c["workspace"]["name"], c["floating"], c["pinned"], c["at"] if c["floating"] else None)

    want = {"units": ("2", True, False, [140, 90]), "journal": ("5", False, False, None),
            "processes": ("3", True, True, [900, 400]), "storage": ("3", True, False, [60, 700])}
    now = {}

    def same():
        now.update({k: got(k) for k in SCATTERED})
        return now == want
    try:
        rig.wait_for(same, 6)
    except RigError:
        raise AssertionError("placed %s, not %s" % (now, want))


def _focus_and_workspace(rig, address, ws):
    def got():
        c = [c["address"] for c in json.loads(rig.hyprctl("clients", "-j")) if c["focusHistoryID"] == 0]
        return c + [json.loads(rig.hyprctl("activeworkspace", "-j"))["id"]]
    try:
        rig.wait_for(lambda: got() == [address, ws], 5)
    except RigError:
        raise AssertionError("the keyboard and the workspace: %s, not %s" % (got(), [address, ws]))


def _places(rig, classic=False):
    with _scene(rig):
        desk = Desk(rig)
        try:
            _scatter(rig, desk)
            sizes = {w["title"]: w for w in rig.windows()}
            rig.stop_shell()
            desk.shut()
            rig.ctl("workspace", 3)
            since, sent = _evals(rig), len(rig.dispatches())
            rig.start_shell()
            _back(rig, desk, SCATTERED)
            assert sizes.keys() == {w["title"] for w in rig.windows()}
            _there(rig, desk)
            _focus_and_workspace(rig, desk.address("storage"), 3)
            rules, evals = _made(rig, since)
            if classic:
                assert evals == [], evals
            else:
                # one eval for all of them, before any is mapped; nothing
                # is left for the shell to send after, and each rule is
                # off again
                assert len(evals) == 1 and evals[0].count("] = hl.window_rule(") == 4, evals
                moved = [d for d in rig.dispatches(sent) if re.search(r"window\.(move|float|pin|resize)", d)]
                assert moved == [], moved
                rig.wait_for(lambda: not any(r["enabled"] for r in _made(rig)[0].values()), 5, what="the rules turned off")
        finally:
            desk.shut()


def check_places_and_keyboard(rig):
    """Windows on several workspaces, floating, tiled and pinned, map where
    they were by one eval's rules, with nothing sent after; the one that had
    the keyboard has it, and the workspace in front stays."""
    _places(rig)


@on_rig(lua=False)
def check_places_with_the_classic_syntax(classic):
    """The same on a Hyprland with the classic config syntax, where they
    are sent back."""
    _places(classic, classic=True)


def check_the_keyboard_stays_with_another_programs_window(rig):
    """The keyboard was in another program's window: none that comes back
    takes it, by the rule; nor where Hyprland was too slow to make the rules
    (or knows none), when it is given back; and the workspace in front stays."""
    for late in (False, True):
        with _scene(rig):
            desk = Desk(rig)
            other = rig.ctl("client", 3, "foot", "a terminal", 999999)
            try:
                rig.ctl("workspace", 3)
                rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)
                _open(rig, "units", "journal")
                desk.look()
                # (one opened by you takes the keyboard a moment later)
                rig.settle(0.5)
                for k in ("units", "journal"):
                    rig.ctl("focus", desk.address(k))
                    _placed(rig, k, ws="3", focus=True)
                rig.ctl("focus", other)
                _placed(rig, "units", focus=False)
                _placed(rig, "journal", focus=False)
                rig.stop_shell()
                desk.shut()
                rig.ctl("focus", other)
                if late:
                    rig.ctl("evaldelay", 0.1)
                    rig.ctl("evalhold")
                rig.start_shell()
                _back(rig, desk, ["units", "journal"])
                _focus_and_workspace(rig, other, 3)
                if not late:
                    rules = _made(rig)[0]
                    assert [rules[k]["unfocused"] for k in ("units", "journal")] == [True, True], rules
                if late:
                    rig.ctl("evalgo")
                    # (the rules made after all are off again)
                    rig.wait_for(lambda: _made(rig)[1] and not any(r["enabled"] for r in _made(rig)[0].values()), 8, what="the late rules turned off")
            finally:
                rig.ctl("evalgo")
                rig.ctl("evaldelay", 0)
                rig.ctl("shut", other)
                desk.shut()


def check_floating_windows_keep_their_order(rig):
    """Which floating window is over which is as it was, another program's
    among them; one that was not there before stays on top."""
    with _scene(rig):
        desk = Desk(rig)
        other = rig.ctl("client", 3, "foot", "a terminal", 999999)
        more = None
        try:
            rig.ctl("workspace", 3)
            rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)
            keys = ["units", "journal", "processes"]
            _open(rig, *keys)
            desk.look()
            rig.settle(0.5)
            for a in (desk.address("processes"), desk.address("units"), other, desk.address("journal")):
                rig.ctl("focus", a)
            name = lambda a: next((k for k in keys if TITLES[k] in desk.at and desk.address(k) == a), a)
            order = lambda: [name(a) for a in json.loads(rig.ctl("stack")) if name(a) in keys + [other, more]]
            assert order() == ["processes", "units", other, "journal"], order()
            rig.wait_for(lambda: [n for n in json.loads(_text(rig, ORDER) or "[]") if n in keys + [other]] == ["processes", "units", other, "journal"], 12,
                         what="the order kept, last %s" % _text(rig, ORDER))
            # (Hyprland's socket let go of before it hangs up, which the
            # log would have as an error each time)
            assert "Socket error" not in rig.log(), [l for l in rig.log().splitlines() if "Socket error" in l][:3]
            rig.stop_shell()
            desk.shut()
            more = rig.ctl("client", 3, "foot", "a new one", 999998)
            rig.start_shell()
            _back(rig, desk, keys)
            try:
                rig.wait_for(lambda: order() == ["processes", "units", other, "journal", more], 6)
            except RigError:
                raise AssertionError("stacked %s" % order())
        finally:
            rig.ctl("shut", other)
            if more:
                rig.ctl("shut", more)
            desk.shut()


# ---- behind their stand-ins (hypr/standins/) -----------------------------------------


def _said(rig, since, what):
    """What the shell told the stand-ins by the function `what`."""
    sent = json.loads(rig.ctl("evals"))[since:]
    return [a for e in sent for a in re.findall(r"_G\.criticalityStandIns\.%s\((.*?)\) end" % what, e)]


def check_the_stand_ins_are_told(rig):
    """The stand-ins hear which windows are coming, each after its own rule
    and that after the rule for every window of the shell's; that no other
    is; and, once each window has drawn itself, that it has. With nothing
    left open they hear that none is coming."""
    with _scene(rig):
        desk = Desk(rig)
        try:
            _open(rig, "units", "journal")
            desk.look()
            _placed(rig, "units", floating=True)
            _placed(rig, "journal", floating=True)
            rig.stop_shell()
            desk.shut()
            since, made = len(json.loads(rig.ctl("evals"))), _evals(rig)
            rig.start_shell()
            _back(rig, desk, ["units", "journal"])
            one = _made(rig, made)[1]
            assert len(one) == 1, one
            at = [one[0].index(s) for s in ("_G.criticalityTiles =", '_G.criticalityComeBack["units"] = ', 'expect("Units", { tells = true })',
                                            '_G.criticalityComeBack["journal"] = ', 'expect("Sequence of events", { tells = true })',
                                            'only({ "Units", "Sequence of events" })')]
            assert at == sorted(at), one[0]
            want = sorted(json.dumps(desk.address(k)) for k in ("units", "journal"))
            rig.wait_for(lambda: sorted(_said(rig, since, "settled")) == want, 8, what="both windows said to have drawn themselves")
            _shut_all(rig)
            desk.shut()
            rig.stop_shell()
            since = len(json.loads(rig.ctl("evals")))
            rig.start_shell()
            rig.wait_for(lambda: _said(rig, since, "only") == ["{  }"], 8, what="none said to be coming")
            assert _said(rig, since, "settled") == []
        finally:
            desk.shut()


def check_a_window_behind_its_stand_in_is_let_be(rig):
    """While a stand-in is up the shell gives the keyboard to nobody, puts
    no window over another, and keeps the place the window had, not the one
    it is seen at meanwhile; once it has gone the window's place is kept as
    before."""
    with _scene(rig):
        desk = Desk(rig)
        other = rig.ctl("client", 3, "foot", "a terminal", 999999)
        behind = None
        try:
            rig.ctl("workspace", 3)
            rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)
            _open(rig, "units", "journal")
            desk.look()
            rig.settle(0.5)
            for key, place in (("units", (140, 90, 640, 520)), ("journal", (300, 200, 700, 600))):
                rig.ctl("place", desk.address(key), *place)
                rig.ctl("focus", desk.address(key))
            rig.ctl("focus", other)
            _placed(rig, "units", x=140, y=90, focus=False)
            _placed(rig, "journal", x=300, y=200, focus=False)
            rig.wait_for(lambda: json.loads(_text(rig, ORDER) or "[]")[-3:] == ["units", "journal", other], 12, what="the order kept")
            rig.stop_shell()
            desk.shut()
            behind = rig.ctl("client", 3, "org.quickshell", "Units\u2060", 999998)
            rig.ctl("focus", behind)
            # (the rules held up, so that a new window takes the keyboard)
            rig.ctl("evaldelay", 0.1)
            rig.ctl("evalhold")
            sent = len(rig.dispatches())
            rig.start_shell()
            _back(rig, desk, ["units", "journal"])
            rig.ctl("place", desk.address("units"), 500, 400)
            rig.ctl("focus", other)
            rig.settle(2)
            assert (_kept(rig, "units")["x"], _kept(rig, "units")["y"]) == (140, 90), _kept(rig, "units")
            hands = [d for d in rig.dispatches(sent) if re.search(r"dsp\.focus|zorder", d)]
            assert hands == [], hands
            rig.ctl("shut", behind)
            behind = None
            _placed(rig, "units", x=500, y=400)
        finally:
            rig.ctl("evalgo")
            rig.ctl("evaldelay", 0)
            for a in (other, behind):
                if a:
                    rig.ctl("shut", a)
            desk.shut()


def check_a_window_that_came_back_does_not_call(rig):
    """Hyprland marks a window that comes back without the keyboard as
    calling for you: the shell shows no mark for it, on the bar or the fuel
    map, till you have been to it; another program's window calls as ever,
    and so does this one from then on."""
    marked = "Hyprland.workspaces.values.filter(w => w.urgent).map(w => w.id).sort()"
    calling = "Hyprland.workspaces.values.filter(w => Hypr.callsFrom(w)).map(w => w.id).sort()"
    with _scene(rig):
        desk = Desk(rig)
        other = rig.ctl("client", 4, "foot", "a terminal", 999999)
        try:
            rig.ctl("workspace", 3)
            rig.wait_probe("Hyprland.focusedWorkspace?.id", 3)
            _open(rig, "units")
            desk.look()
            rig.ctl("workspace", 1)
            rig.ctl("focus", other)
            _placed(rig, "units", wsId=3, focus=False)
            rig.stop_shell()
            desk.shut()
            rig.start_shell()
            _back(rig, desk, ["units"])
            assert desk.client("units")["workspace"]["id"] == 3
            rig.ctl("urgent", desk.address("units"))
            rig.wait_probe(marked, [3])
            assert rig.probe(calling) == [], rig.probe(calling)
            rig.ctl("urgent", 5)
            rig.wait_probe(calling, [5])
            rig.wait_probe(marked, [3, 5])
            rig.ctl("workspace", 5)
            rig.wait_probe(marked, [3])
            # been to, it is a window like any other
            rig.ctl("focus", desk.address("units"))
            rig.wait_probe("Hypr.hushed.length", 0)
            rig.ctl("focus", other)
            rig.wait_probe(marked, [])
            rig.ctl("urgent", desk.address("units"))
            rig.wait_probe(calling, [3])
        finally:
            rig.ctl("shut", other)
            desk.shut()
            rig.ctl("workspace", 1)


# ---- when they do not --------------------------------------------------------------


def check_setting_off_brings_only_the_assistant(rig):
    """windows.comeBack off: only the assistant's window comes back, and
    nothing is kept of the others, one open as it is turned off too."""
    with _scene(rig):
        _open(rig, "units", "assistant")
        rig.wait_for(lambda: (_kept(rig, "units") or {}).get("open"), 5, what="the units window kept")
        rig.write_config({"windows": {"comeBack": False}})
        rig.wait_probe("Config.windows.comeBack", False)
        rig.wait_for(lambda: _kept(rig, "units") == {}, 5, what="nothing kept of the units window")
        _open(rig, "journal")
        rig.settle(1)
        rig.restart_shell()
        _up(rig, ["assistant"])
        rig.settle(1.5)
        _up(rig, ["assistant"])
        assert not any((_kept(rig, k) or {}).get("open") for k in BACK if k != "assistant")
        # turned on with a window open: that one is kept from there
        _open(rig, "units")
        rig.write_config({"windows": {"comeBack": True}})
        rig.wait_for(lambda: (_kept(rig, "units") or {}).get("open"), 5, what="the units window kept again")
        rig.restart_shell("KILL")
        _up(rig, ["assistant", "units"])


def check_a_new_login_starts_with_none(rig):
    """What a session before left (its windows open as it ended) does not
    come back in the next: another Hyprland's name is in the session file."""
    with _scene(rig):
        _open(rig, "units", "assistant")
        rig.settle(1)
        rig.stop_shell()
        assert _kept(rig, "units")["open"] is True
        with open(_path(rig, SESSION_FILE), "w") as f:
            f.write("another-hyprland\n")
        rig.start_shell()
        rig.settle(2)
        assert rig.probe("Windows.newSession") is True
        assert _open_keys(rig) == [] and rig.windows() == [], _open_keys(rig)
        # nor in the restart after that
        rig.restart_shell()
        rig.settle(2)
        assert _open_keys(rig) == [], _open_keys(rig)


def check_not_a_third_time_after_two_falls(rig):
    """The shell killed twice just after its windows came back: the next
    start brings none, and says so in the log and in a toast. Stopped
    meanwhile, or up a while with them, the count starts anew."""
    falls = lambda: _text(rig, FALLS) or "0"
    with _scene(rig, allow=(r"none is brought back this time",)):
        _open(rig, "units", "journal")
        rig.settle(1)
        rig.restart_shell()
        _up(rig, ["units", "journal"])
        assert falls() == "1", falls()
        # stopped, which it logs: not a fall
        rig.restart_shell()
        _up(rig, ["units", "journal"])
        assert falls() == "1", falls()
        rig.restart_shell("KILL")
        _up(rig, ["units", "journal"])
        assert falls() == "2", falls()
        # it stood a while: forgotten
        rig.probe("(Windows.steadyMs = 300, 1)")
        rig.wait_for(lambda: falls() == "0", 20, what="the falls forgotten")
        rig.restart_shell("KILL")
        _up(rig, ["units", "journal"])
        rig.restart_shell("KILL")
        _up(rig, ["units", "journal"])
        assert falls() == "2", falls()
        mark = rig.mark()
        rig.restart_shell("KILL")
        rig.settle(2)
        assert _open_keys(rig) == [], _open_keys(rig)
        said = [l for l in rig.log(mark).splitlines() if "none is brought back this time" in l]
        assert len(said) == 1 and "Units" in said[0], said
        rig.wait_probe("Toasts.toasts.some(t => t.title === 'Windows left shut')", True, 5)
        rig.ipc("toast", "clear")
        # and the next is as ever
        assert falls() == "0", falls()
        _open(rig, "units")
        rig.settle(1)
        rig.restart_shell()
        _up(rig, ["units"])
