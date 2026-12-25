# tools/rig/checks/check_app_process.py
"""The grapher as a Quickshell process of its own (apps/grapher.qml), the
experiment of phase 3 stage 1: started beside the core as
`crit-shell -p apps/grapher.qml` would, it resolves the qs modules and the
plugin only through links laid beside it, answers IPC by its own path,
follows shell.json live, takes no D-Bus name of the core's and ends with
its window. What it still pulls in of the core (the IPC targets and
global shortcuts of ShellState and the rest) is a known bug until the
role guard of stage 2. A measuring check prints memory and start time
against the grapher opened in the core. Findings: docs/dev/app-processes.md."""

import os
import shutil
import subprocess
import time

from rig import REPO, KnownBug, Rig, RigError, known_bug, netns_prefix, static, tool

RIG = {"group": "app_process"}

# what the app's root reaches through `qs.*`: Quickshell takes the root
# file's own directory as the root of `qs`, so these are linked beside it
# (and Quickshell.shellDir + "/assets", "/tools", "/services" are found
# through them too)
LINKS = ("config", "services", "components", "modules", "assets", "tools")
TITLE = "Graphing calculator"
# the Criticality plugin, seen from the app (the probe does not import it)
PLUGIN = "root.make('import QtQml\\nimport Criticality\\nQtObject { readonly property bool ok: typeof Logger.warn === \\'function\\' }').ok"
# IPC targets only the core should have: ShellState's, whose global
# shortcuts come with them
CORE_ONLY = ("launcher", "bar", "dashboard", "panels", "osd", "switcher", "settings")


def _lay(rig, links=True):
    """apps/ copied into the rig's copy of the tree (it is not in rig.py's
    TREE: the shell itself never reads it), with or without the links."""
    apps = os.path.join(rig.shell_dir, "apps")
    shutil.rmtree(apps, ignore_errors=True)
    shutil.copytree(os.path.join(REPO, "apps"), apps)
    if links:
        for name in LINKS:
            os.symlink("../" + name, os.path.join(apps, name))
    return apps


def _start(rig, links=True, wait=True):
    """The grapher's process, started as the core is (the package's
    wrapper, in the shell's sandbox), its root apps/grapher.qml. Returns
    (the Popen, a Rig attached to the same rig whose ipc() and probe()
    reach the app by its path, not the core)."""
    apps = _lay(rig, links)
    wrapper = os.path.join(rig.dir, "crit-shell-grapher")
    with open(rig.wrapper) as f:
        text = f.read()
    if "-p " + rig.shell_dir not in text:
        raise RigError("the rig's wrapper does not run `quickshell -p %s`" % rig.shell_dir)
    with open(wrapper, "w") as f:
        f.write(text.replace("-p " + rig.shell_dir, "-p " + os.path.join(apps, "grapher.qml")))
    os.chmod(wrapper, 0o755)
    log = os.path.join(rig.dir, "grapher.log")
    if os.path.exists(log):
        os.remove(log)
    app = Rig(attach=rig.dir)
    app.wrapper = wrapper
    app.shell_log = log
    app.spawned = time.monotonic()
    proc = rig._spawn("grapher", netns_prefix() + [wrapper], rig.env(), "grapher.log")
    if wait:
        _wait_up(rig, proc, app)
    return proc, app


def _wait_up(rig, proc, app, timeout=30, interval=0.1):
    """Waits for the app's window and for its IPC, each looked for on every
    round until it is seen, so neither waits on the other. Returns (window,
    ipc): seconds from the spawn to the first round that saw the window,
    and to the end of the first IPC call that was answered."""
    seen = {}

    def up():
        if "window" not in seen and _window(rig, proc.pid):
            seen["window"] = time.monotonic() - app.spawned
        if "ipc" not in seen and app._ipc_raw(["show"], check=False, timeout=5).returncode == 0:
            seen["ipc"] = time.monotonic() - app.spawned
        return len(seen) == 2

    try:
        rig.wait_for(up, timeout, interval, what="the app's window and its IPC", proc=proc)
    except RigError as e:
        raise RigError("%s (seen: %s)" % (e, ", ".join(sorted(seen)) or "neither"))
    return seen["window"], seen["ipc"]


def _window(rig, pid):
    return next((w for w in rig.windows() if w["pid"] == pid), None)


def _stop(proc):
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(15)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(10)


def _memory(pid):
    """(RSS, PSS) of a process in MB."""
    got = {}
    with open("/proc/%d/smaps_rollup" % pid) as f:
        for line in f:
            parts = line.split()
            if parts[0] in ("Rss:", "Pss:"):
                got[parts[0]] = int(parts[1]) // 1024
    return got["Rss:"], got["Pss:"]


def _bus_names(rig):
    """The well-known names on the rig's session bus: {name: owner's pid}."""
    bus = rig.env()["DBUS_SESSION_BUS_ADDRESS"]

    def call(*args):
        r = subprocess.run([tool("dbus-send"), "--bus=" + bus, "--print-reply=literal", "--dest=org.freedesktop.DBus", "/org/freedesktop/DBus"] + list(args),
                           env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
        return r.stdout.split()

    names = [n for n in call("org.freedesktop.DBus.ListNames") if n not in ("array", "[", "]") and not n.startswith(":")]
    return {n: int(call("org.freedesktop.DBus.GetConnectionUnixProcessID", "string:" + n)[-1]) for n in names if n != "org.freedesktop.DBus"}


@static
def check_start_times_are_each_from_the_spawn():
    """_wait_up on a made-up clock: IPC answering in the first round and
    the window seen in the third come out as 0.1 s and 0.3 s from the
    spawn, neither held back by waiting for the other first."""
    clock = [5.0]

    class Fake:
        spawned = 5.0

        def wait_for(self, predicate, timeout, interval, what=None, proc=None):
            for _ in range(10):
                clock[0] += 0.1
                if predicate():
                    return True
            raise RigError("never")

        def windows(self):
            return [{"pid": 7}] if clock[0] >= 5.29 else []

        def _ipc_raw(self, args, check=True, timeout=30):
            return subprocess.CompletedProcess(args, 0 if clock[0] >= 5.09 else 1)

    class Proc:
        pid = 7

    global time
    real = time
    time = type("Clock", (), {"monotonic": staticmethod(lambda: clock[0])})
    try:
        fake = Fake()
        window, ipc = _wait_up(fake, Proc(), fake)
    finally:
        time = real
    assert (round(window, 2), round(ipc, 2)) == (0.3, 0.1), (window, ipc)


def check_app_root_needs_the_tree_beside_it(rig):
    """Without the links the qs modules are looked for under apps/ and the
    root does not load: what stage 2's package layout has to answer."""
    proc, app = _start(rig, links=False, wait=False)
    try:
        proc.wait(30)
    except subprocess.TimeoutExpired:
        _stop(proc)
        raise AssertionError("the app came up with no qs modules beside it")
    with open(app.shell_log, errors="replace") as f:
        log = f.read()
    assert 'module "qs.modules.grapher" is not installed' in log, log[-2000:]


def check_grapher_runs_as_its_own_process(rig):
    """Its window is its own pid's, IPC by its path reaches it and not the
    core, and the plugin and the qs singletons are there."""
    proc, app = _start(rig)
    try:
        win = _window(rig, proc.pid)
        assert win["title"] == TITLE, win
        assert app.probe("Quickshell.processId") == proc.pid
        assert rig.probe("Quickshell.processId") == rig.shell_pid()
        # the plugin (Logger is C++) and a qs singleton, in the app
        assert app.probe(PLUGIN) is True
        assert app.probe("Colours.base + ''") == rig.probe("Colours.base + ''")
        # the core's grapher stays shut: they are two processes
        assert rig.probe("ShellState.grapherOpen") is False
        assert not [w for w in rig.windows() if w["title"] == TITLE and w["pid"] != proc.pid]
    finally:
        _stop(proc)


def check_app_follows_shell_json(rig):
    """A setting written to shell.json reaches the app as it reaches the
    core: both read the one file."""
    proc, app = _start(rig)
    try:
        assert app.probe("Config.appearance.animationSpeed") == 1
        rig.write_config({"appearance": {"animationSpeed": 0.5}})
        app.wait_probe("Config.appearance.animationSpeed", 0.5)
        rig.wait_probe("Config.appearance.animationSpeed", 0.5)
    finally:
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.wait_probe("Config.appearance.animationSpeed", 1)
        _stop(proc)


def check_app_takes_no_bus_name(rig):
    """With the core down the app takes none of the core's D-Bus names
    (notifications, the tray's watcher): the grapher never reaches
    Notifs or the tray. The core comes back and takes them."""
    rig.stop_shell()
    proc = None
    try:
        proc, app = _start(rig)
        time.sleep(2)
        names = _bus_names(rig)
        assert proc.pid not in names.values(), names
        assert "org.freedesktop.Notifications" not in names, names
    finally:
        if proc:
            _stop(proc)
        rig.start_shell()
    names = _bus_names(rig)
    assert names.get("org.freedesktop.Notifications") == rig.shell_pid(), names


def check_app_ends_with_its_window(rig):
    """Its window shut from outside (as Hyprland's killactive would), the
    process ends cleanly, and the core is not touched."""
    proc, app = _start(rig)
    try:
        rig.swaymsg("[pid=%d] kill" % proc.pid)
        assert proc.wait(15) == 0
        assert rig.probe("1 + 1") == 2
    finally:
        _stop(proc)


@known_bug("an app process makes the core's IPC targets and global shortcuts (the service graph; stage 2's role guard)")
def check_app_holds_no_core_targets(rig):
    """The app should offer its own targets, not ShellState's: today
    AppWindow reaches ShellApps and Windows, which make most services."""
    proc, app = _start(rig)
    try:
        held = sorted(t for t in app.ipc_show() if t in CORE_ONLY)
        if held:
            raise KnownBug("the app process answers %s" % ", ".join(held))
    finally:
        _stop(proc)


def check_app_memory_and_start(rig):
    """Measures, for the docs: the grapher in the core (time from the IPC
    call to its window, what the core grows by) against the grapher as its
    own process (time from the spawn to its window and, apart, to its first
    IPC answer; its RSS and PSS). Fails only when either never comes."""
    core = rig.shell_pid()
    time.sleep(2)
    idle = _memory(core)
    t0 = time.monotonic()
    rig.ipc("grapher", "open")
    rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == TITLE], 20, what="the core's grapher")
    core_open = time.monotonic() - t0
    time.sleep(3)
    with_grapher = _memory(core)
    rig.ipc("grapher", "close")
    rig.wait_for(lambda: not [w for w in rig.windows() if w["title"] == TITLE], 20, what="the core's grapher shut")
    time.sleep(2)
    proc, app = _start(rig, wait=False)
    try:
        app_open, app_ipc = _wait_up(rig, proc, app, interval=0.02)
        # what one answered call costs, so the IPC figure can be read
        t0 = time.monotonic()
        app._ipc_raw(["show"])
        ipc_call = time.monotonic() - t0
        time.sleep(3)
        mine, beside = _memory(proc.pid), _memory(core)
        targets = len(app.ipc_show())
        with open(app.shell_log, errors="replace") as f:
            shortcuts = f.read().count("GlobalShortcut will not work")
    finally:
        _stop(proc)
    return ("in the core: window %.2f s, core +%d MB RSS +%d MB PSS; own process from its spawn: window %.2f s, "
            "IPC answered %.2f s (one call takes %.2f s), RSS %d MB, PSS %d MB "
            "(core PSS beside it %d MB, so +%d MB PSS together); app makes %d IPC targets, %d global shortcuts"
            % (core_open, with_grapher[0] - idle[0], with_grapher[1] - idle[1], app_open, app_ipc, ipc_call, mine[0], mine[1],
               beside[1], mine[1] + beside[1] - idle[1], targets, shortcuts))
