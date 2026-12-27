# tools/rig/checks/check_app_process.py
"""The shell's apps as processes of their own, tried on the grapher
(apps/grapher/shell.qml, which is not shipped): the core starts it, shows
and hides its window, keeps it loaded, starts it again when it dies and
takes it along when it goes; the app holds none of the core's IPC targets,
global shortcuts, servers or files, and asks the core to write shell.json.
Static checks hold every app's folder to what its files name, and the
commands that kill and restart the shell to finding the apps too. A
measuring check prints memory and start time. docs/dev/app-processes.md."""

import json
import os
import re
import signal
import subprocess
import sys
import time
from urllib.parse import quote

from rig import REPO, Rig, Skip, netns_prefix, no_core, static, tool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from check_settings import qml_code  # noqa: E402

RIG = {"group": "app_process"}

TITLE = "Graphing calculator"
APP = "grapher"
ENTRY = "ShellApps.find('grapher')"
KEEP = "AppProcesses.find('grapher')"
# the Criticality plugin, seen from the app (the probe does not import it)
PLUGIN = "root.make('import QtQml\\nimport Criticality\\nQtObject { readonly property bool ok: typeof Logger.warn === \\'function\\' }').ok"


# ---- helpers ----------------------------------------------------------------


def _attach(rig, name=APP):
    """A Rig on the same rig whose ipc() and probe() reach the app, by its
    path, and whose log is the app's own."""
    wrapper = os.path.join(rig.dir, "crit-shell-" + name)
    with open(wrapper, "w") as f:
        f.write('#!/bin/sh\nexec "%s" app %s "$@"\n' % (rig.wrapper, name))
    os.chmod(wrapper, 0o755)
    app = Rig(attach=rig.dir)
    app.wrapper = wrapper
    app.shell_log = os.path.join(rig.dir, "app.log")
    return app


def _app_log(rig, app):
    """What the app's process has written, as Quickshell keeps it (the core
    does not read its output)."""
    r = subprocess.run([app.wrapper, "log"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30)
    with open(app.shell_log, "w") as f:
        f.write(r.stdout)
    return app.log()


def _windows(rig):
    return [w for w in rig.windows() if w["title"] == TITLE]


def _pid(rig):
    return rig.probe(KEEP + "?.pid ?? 0")


def _move(rig):
    """The grapher moved to a process of its own, as an entry of ShellApps
    with `process` would be; everything as it was before any was started."""
    rig.probe("(%s.process = 'grapher')" % ENTRY)
    rig.wait_probe("!!%s" % KEEP)
    rig.probe("(%s.deaths = [])" % KEEP)
    return _attach(rig)


def _open(rig, timeout=30):
    """Opened over its IPC target; its window, once the app says it is up."""
    rig.ipc("grapher", "open")
    win = rig.wait_for(lambda: next(iter(_windows(rig)), None), timeout, what="the app's window")
    rig.wait_probe(KEEP + ".up", True, timeout)
    return win


def _shut(rig):
    """Shut, and its process ended: as if it had never been opened."""
    rig.ipc("grapher", "close")
    rig.wait_for(lambda: not _windows(rig), 20, what="the app's window gone")
    pid = _pid(rig)
    if pid:
        rig.ipc("app-host", "stop", APP)
        rig.wait_probe(KEEP + ".pid", 0)
    rig.probe("(%s.process = '')" % ENTRY)
    rig.wait_probe("%s === null" % KEEP)


def _alive(pid):
    return os.path.exists("/proc/%d/exe" % pid)


def _children(pid):
    out = []
    for task in os.listdir("/proc/%d/task" % pid):
        with open("/proc/%d/task/%s/children" % (pid, task)) as f:
            out += [int(p) for p in f.read().split()]
    return out


def _memory(pid):
    """(RSS, PSS) of a process in MB."""
    got = {}
    with open("/proc/%d/smaps_rollup" % pid) as f:
        for line in f:
            parts = line.split()
            if parts[0] in ("Rss:", "Pss:"):
                got[parts[0]] = int(parts[1]) // 1024
    return got["Rss:"], got["Pss:"]


def _alone(rig, name="grapher"):
    """The app started by hand, with no core to belong to."""
    app = _attach(rig)
    proc = rig._spawn("grapher", netns_prefix() + [app.wrapper], rig.env(), name + ".log")
    app.shell_log = os.path.join(rig.dir, name + ".log")
    rig.wait_for(lambda: [w for w in rig.windows() if w["pid"] == proc.pid], 30, what="the app's window", proc=proc)
    return proc, app


def _stop(proc):
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(15)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(10)


def _bus_names(rig):
    """The well-known names on the rig's session bus: {name: owner's pid}."""
    bus = rig.env()["DBUS_SESSION_BUS_ADDRESS"]

    def call(*args):
        r = subprocess.run([tool("dbus-send"), "--bus=" + bus, "--print-reply=literal", "--dest=org.freedesktop.DBus", "/org/freedesktop/DBus"] + list(args),
                           env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
        return r.stdout.split()

    names = [n for n in call("org.freedesktop.DBus.ListNames") if n not in ("array", "[", "]") and not n.startswith(":")]
    return {n: int(call("org.freedesktop.DBus.GetConnectionUnixProcessID", "string:" + n)[-1]) for n in names if n != "org.freedesktop.DBus"}


def _stamps(rig):
    """{path: (mtime, size)} of what the shell keeps, Quickshell's own run
    files and sockets left out."""
    out = {}
    for top in (rig.state_dir, rig.run_dir, os.path.dirname(rig.config_path)):
        for d, dirs, files in os.walk(top):
            dirs[:] = [x for x in dirs if x not in ("quickshell", "hypr")]
            for f in files:
                path = os.path.join(d, f)
                st = os.lstat(path)
                out[os.path.relpath(path, rig.dir)] = (st.st_mtime_ns, st.st_size)
    return out


def _crash(rig):
    """SIGSEGV to the rig's own shell, old enough for Quickshell to relaunch
    it, and the relaunched one, in the same pid, answering. What was done to
    the shell by the probe is gone with it. Two faults that kept it
    from coming back now and then are mended (plugin/src/crashinfo.h, tried
    by check_crash.py), but a crash can still break what a relaunch needs,
    and the checks here are not about that: should the shell end, it is
    started afresh and False returned, for the caller to try again. It is
    kept to one processor meanwhile, where the relaunched shell and the
    crash reporter, which read one file, hardly ever meet."""
    pid = rig.shell_pid()
    with open("/proc/%d/stat" % pid) as f:
        began = int(f.read().rsplit(")", 1)[1].split()[19]) / os.sysconf("SC_CLK_TCK")
    with open("/proc/uptime") as f:
        age = float(f.read().split()[0]) - began
    # (the launch it counts from is a moment after the process's start)
    time.sleep(max(0, 12 - age))
    mark = rig.mark()
    cpus = os.sched_getaffinity(pid)
    os.sched_setaffinity(pid, {min(cpus)})
    with no_core(pid):
        os.kill(pid, signal.SIGSEGV)
        rig.wait_for(lambda: "Quickshell has been restarted" in rig.log(mark) or rig.shell_pid() is None, 30, what="the crash dealt with")
        try:
            rig.wait_for(lambda: "Configuration Loaded" in rig.log(mark) or rig.shell_pid() is None, 40, what="the shell relaunched")
        finally:
            if rig.shell_pid():
                for task in os.listdir("/proc/%d/task" % pid):
                    try:
                        os.sched_setaffinity(int(task), cpus)
                    except OSError:
                        pass
    if rig.shell_pid() is None:
        rig.start_shell()
        return False
    rig.wait_ready()
    assert rig.shell_pid() == pid
    return True


# ---- every app's folder (static) ----------------------------------------------


def _apps():
    top = os.path.join(REPO, "apps")
    return sorted(d for d in os.listdir(top) if os.path.isfile(os.path.join(top, d, "shell.qml")))


def _in_role(text, role="app"):
    """QML text as Quickshell reads it in that role: what `//@ if` takes
    out is gone (the rig's probe stays out)."""
    out, off = [], []
    for line in text.splitlines():
        m = re.match(r"\s*//@ if (.*)", line)
        if m:
            cond = m.group(1).strip()
            keep = {'env("CRITICALITY_ROLE") !== "app"': role != "app", 'env("CRITICALITY_RIG") === "1"': False}
            assert cond in keep, "a condition this check does not know: " + cond
            off.append(not keep[cond])
        elif re.match(r"\s*//@ endif", line):
            off.pop()
        elif not any(off):
            out.append(line)
    assert not off, "an //@ if with no //@ endif"
    return "\n".join(out)


def _reached(root):
    """{path: code} of the files an app at `root` loads: from its shell.qml,
    each type a file names that its folder or its imports have, and every
    file of services/ and config/ (importing a module of singletons reads
    them all). Paths are the app's own, so a name its services/ does not
    link is not found."""
    got, todo = {}, [os.path.join(root, "shell.qml")]
    todo += [os.path.join(root, d, f) for d in ("services", "config") for f in sorted(os.listdir(os.path.join(root, d))) if f.endswith(".qml")]
    while todo:
        path = todo.pop()
        if path in got:
            continue
        with open(path) as f:
            code = qml_code(_in_role(f.read()))
        got[path] = code
        dirs = [os.path.dirname(path)] + [os.path.join(root, *m.split(".")) for m in re.findall(r"^import qs\.([\w.]+)", code, re.M)]
        for name in set(re.findall(r"\b[A-Z]\w*", code)):
            for d in dirs:
                if os.path.isfile(os.path.join(d, name + ".qml")):
                    todo.append(os.path.join(d, name + ".qml"))
    return got


@static
def check_app_folders_are_links_that_resolve():
    """What is beside an app's root is relative links into the tree (so they
    hold wherever it is installed), each with a file at its end."""
    assert APP in _apps(), _apps()
    for name in _apps():
        root = os.path.join(REPO, "apps", name)
        links = [os.path.join(d, f) for d, ds, fs in os.walk(root) for f in ds + fs if os.path.islink(os.path.join(d, f))]
        assert {"config", "components", "modules", "assets"} <= {os.path.relpath(p, root) for p in links}, links
        for path in links:
            to = os.readlink(path)
            assert not os.path.isabs(to), "%s is an absolute link" % path
            assert os.path.exists(path), "%s leads nowhere (%s)" % (path, to)
            assert os.path.realpath(path).startswith(os.path.realpath(REPO) + os.sep), path
        for f in os.listdir(os.path.join(root, "services")):
            assert os.path.islink(os.path.join(root, "services", f)), "apps/%s/services/%s is a copy" % (name, f)


@static
def check_app_links_hold_where_it_is_installed():
    """Every link of a shipped app leads to something the package installs
    too, from the same place beside it (CMakeLists.txt), and that the Nix
    source holds (nix/local.nix)."""
    with open(os.path.join(REPO, "CMakeLists.txt")) as f:
        cmake = f.read()
    with open(os.path.join(REPO, "nix", "local.nix")) as f:
        source = set(re.findall(r"^\s+\.\./([\w./-]+)$", f.read(), re.M))
    dirs = {d for m in re.findall(r"install\(DIRECTORY ([\w\s]+?)\s+DESTINATION \"\$\{INSTALL_QSCONFDIR\}\"", cmake) for d in m.split()}
    assert {"apps", "services", "modules"} <= dirs and "tools/gen-schemes.py" in cmake, dirs
    for name in _apps() + ["common"]:
        for d, ds, fs in os.walk(os.path.join(REPO, "apps", name)):
            for path in (os.path.join(d, f) for f in ds + fs):
                if name == APP or not os.path.islink(path):
                    continue
                to = os.path.relpath(os.path.normpath(os.path.join(d, os.readlink(path))), REPO)
                assert to == "tools" or to.split(os.sep)[0] in dirs & source, "%s leads to %s, which is not installed" % (path, to)


@static
def check_app_has_every_service_it_names():
    """No file an app loads names a service its folder has no link to: that
    is a ReferenceError the moment the line is reached."""
    services = {f[:-4] for f in os.listdir(os.path.join(REPO, "services")) if f.endswith(".qml")}
    for name in _apps():
        root = os.path.join(REPO, "apps", name)
        has = {f[:-4] for f in os.listdir(os.path.join(root, "services"))}
        reached = _reached(root)
        assert len(reached) > 30, sorted(reached)
        missing = sorted({(n, os.path.relpath(p, root)) for p, code in reached.items() for n in re.findall(r"(?<![\w.])([A-Z]\w*)(?=\s*\.|\s*\{)", code) if n in services - has})
        assert not missing, "apps/%s names services it does not link:\n%s" % (name, "\n".join("%s in %s" % m for m in missing))


# what an app's code names that is not there in an app, in functions nothing
# of an app calls: (service, member, the file that names it)
NEVER_IN_AN_APP = {
    # Fuel handling's own: its window, and a file opened from it; and a
    # link followed (Files.follow: the assistant's, the reader's)
    ("Windows", "summon", "services/Files.qml"),
    ("Procedures", "show", "services/Files.qml"),
    ("Procedures", "reveal", "services/Files.qml"),
}


@static
def check_app_has_every_member_it_names():
    """What an app's files ask of a service is there in the app: the
    stand-ins of apps/common/ have every member that is used, and nothing
    uses one that `//@ if` lines leave to the core."""
    for name in _apps():
        root = os.path.join(REPO, "apps", name)
        reached = _reached(root)
        singletons = {os.path.basename(p)[:-4]: code for p, code in reached.items()
                      if os.path.basename(os.path.dirname(p)) == "services" and re.search(r"^pragma Singleton", code, re.M)}
        assert len(singletons) > 10, sorted(singletons)
        missing = set()
        for path, code in reached.items():
            for service, member in re.findall(r"(?<![\w.])([A-Z]\w*)\s*\??\.\s*([a-z]\w*)", code):
                made = r"(?:\bproperty\s+(?:list<\w+>|[\w.]+)\s+|\bfunction\s+|\bsignal\s+|\bid:\s*)%s\b" % member
                if service in singletons and not re.search(made, singletons[service]):
                    missing.add((service, member, os.path.relpath(path, root)))
        assert not missing - NEVER_IN_AN_APP, "apps/%s has no such members:\n%s" % (name, "\n".join("%s.%s in %s" % m for m in sorted(missing - NEVER_IN_AN_APP)))
        # (this check sees what it is to see)
        assert name == APP or missing == NEVER_IN_AN_APP, missing


@static
def check_app_roots_say_what_they_are():
    """Every app's root gives its role and its name by pragma, under a shell
    ID the kill and restart commands know; the core's gives its own."""
    for name in _apps():
        with open(os.path.join(REPO, "apps", name, "shell.qml")) as f:
            head = f.read().split("\nimport ")[0]
        for pragma in ("ShellId criticality-" + name, "Env CRITICALITY_ROLE=app", "Env CRITICALITY_APP=" + name):
            assert "//@ pragma %s\n" % pragma in head, "apps/%s/shell.qml has no pragma %s" % (name, pragma)
    with open(os.path.join(REPO, "shell.qml")) as f:
        assert "//@ pragma Env CRITICALITY_ROLE=core\n" in f.read().split("\nimport ")[0]


@static
def check_app_reads_no_shortcut_or_server():
    """Nothing an app loads makes a global shortcut (Hyprland ends a client
    that asks for one already taken), a notification server, a tray or a
    polkit agent, and its only IPC target is `app`."""
    for name in _apps():
        for path, code in _reached(os.path.join(REPO, "apps", name)).items():
            made = re.findall(r"\b(GlobalShortcut|NotificationServer|PolkitAgent|SystemTray|IpcHandler)\s*\{", code)
            if os.path.basename(path) == "CoreLink.qml":
                assert made == ["IpcHandler"], made
            else:
                assert not made, "%s makes %s in an app" % (os.path.relpath(path, REPO), ", ".join(made))


# an instance list of Quickshell's, and what pgrep -f has to match
LISTED = (("11", "criticality"), ("12", "criticality-editor"), ("13", "some-other-shell"), ("14", "criticality"), ("17", "crit-standins"))
COMMANDS = (("11", "/nix/store/a-quickshell/bin/.quickshell-wrapped -p /nix/store/b/share/criticality-shell -d"),
            ("12", "/nix/store/a-quickshell/bin/.quickshell-wrapped -p /nix/store/b/share/criticality-shell/apps/editor"),
            ("13", "/usr/bin/quickshell -p /etc/xdg/quickshell/other"),
            ("15", "quickshell -p /usr/share/criticality-shell"),
            ("16", "quickshell -p /usr/share/criticality-shell/apps/assistant"),
            # (a restart's stand-ins, which are to outlive the shell)
            ("17", "quickshell -p /usr/share/criticality-shell/hypr/standins"))


def _pids_said(script):
    """What a piece of shell script prints with `crit-shell list` and
    `pgrep` standing in: only the two functions below are asked, and
    nothing real is looked at."""
    listing = "".join("Instance x:\n  Process ID: %s\n  Shell ID: %s\n" % row for row in LISTED)
    fake = ("crit-shell() { cat <<'END'\n%sEND\n}\n" % listing
            + "pgrep() { while [ $# -gt 1 ]; do shift; done; grep -E -- \"$1\" <<'END' | cut -d' ' -f1\n%s\nEND\n}\n" % "\n".join("%s %s" % row for row in COMMANDS)
            + "kill() { echo \"kill $*\" >&2; }\n")
    r = subprocess.run(["bash", "-c", fake + script], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=20)
    assert r.returncode == 0 and not r.stderr, (r.returncode, r.stderr)
    return r.stdout.split()


@static
def check_restart_script_finds_the_apps():
    """hypr/restart.sh: the shells it waits for are the shell's alone, and
    what it stops is those and every app process."""
    with open(os.path.join(REPO, "hypr", "restart.sh")) as f:
        text = f.read()
    start, end = text.index("uid=$(id -u)"), text.index("# any of those still there")
    # (without the waiting for another restart's end, which is a real file's)
    turn, shells = text.index("# One restart at a time"), text.index("shells=$(pids")
    head = (text[start:turn] + text[shells:end]).replace('here=$(dirname "$(readlink -f "$0")")\n', "")
    assert _pids_said(head + "echo $shells") == ["11", "14", "15"]
    assert sorted(_pids_said(head + "echo $old")) == ["11", "12", "14", "15", "16"]


@static
def check_lua_kill_finds_the_apps():
    """hypr/criticality.lua: M.pids (is the shell running?) is the shell's
    alone, M.all_pids (what the kill and restart keys stop) the apps' too,
    and M.stop goes by the second."""
    try:
        lua = tool("lua")
    except Exception as e:
        raise Skip(str(e))
    r = subprocess.run([lua, "-e", "local m = dofile(arg[1]); io.write(m.pids, '\\0', m.all_pids, '\\0', m.running, '\\0', m.stop)", os.path.join(REPO, "hypr", "criticality.lua")],
                       stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=20)
    if r.returncode != 0:
        # (an older lua gives -e no arguments)
        r = subprocess.run([lua, "-e", "local m = dofile(%s); io.write(m.pids, '\\0', m.all_pids, '\\0', m.running, '\\0', m.stop)" % json.dumps(os.path.join(REPO, "hypr", "criticality.lua"))],
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=20)
    assert r.returncode == 0, r.stderr
    pids, every, running, stop = r.stdout.split("\0")
    assert _pids_said(pids) == ["11", "14", "15"]
    assert _pids_said(every) == ["11", "12", "14", "15", "16"]
    assert pids in running and every not in running
    assert every in stop and pids not in stop


# ---- what an app process is -----------------------------------------------------


def check_app_holds_no_core_targets(rig):
    """The app answers its own target and the probe's, and nothing of the
    core's; it asks for no global shortcut, and once up it has no child
    process."""
    app = _move(rig)
    try:
        _open(rig)
        assert sorted(app.ipc_show()) == ["app", "rig"], sorted(app.ipc_show())
        log = _app_log(rig, app)
        assert "GlobalShortcut" not in log, log[-3000:]
        # (the grapher's own, on a start slowed by a busy machine: an empty
        # field's hint, settled a turn later. The rest of its code is as it is)
        errors = app.log_errors(allow=[r'QML MathField at .*Binding loop detected for property "blank"'])
        assert not errors, errors
        pid = _pid(rig)
        rig.wait_for(lambda: not _children(pid), 10, what="no child process of the app's")
        assert app.probe("Role.app && Role.name") == APP
        assert rig.probe("Role.core && Role.name === ''") is True
    finally:
        _shut(rig)


def check_app_takes_nothing_of_the_cores(rig):
    """With the core down, the app (started by hand) takes none of its D-Bus
    names and writes none of its files: only its own copy of the settings
    in force and what the grapher keeps. Shut by hand it ends, since there
    is no core to keep it for; and the core comes back and takes its
    names."""
    _move(rig)
    rig.stop_shell()
    proc = None
    try:
        before = _stamps(rig)
        proc, app = _alone(rig)
        time.sleep(2)
        names = _bus_names(rig)
        assert proc.pid not in names.values(), names
        assert "org.freedesktop.Notifications" not in names, names
        after = _stamps(rig)
        wrote = {p for p in after if after[p] != before.get(p)}
        assert wrote <= {"run/criticality/shell.in-force.grapher.json", "state/criticality/grapher.json"}, wrote
        assert "run/criticality/shell.in-force.grapher.json" in wrote, wrote
        rig.swaymsg("[pid=%d] kill" % proc.pid)
        assert proc.wait(15) == 0
    finally:
        if proc:
            _stop(proc)
        rig.start_shell()
    names = _bus_names(rig)
    assert names.get("org.freedesktop.Notifications") == rig.shell_pid(), names


def check_wrapper_names_an_app(rig):
    """`crit-shell app NAME` is Quickshell on that app's root, and says so
    when there is none; the package ships what every app stands on, its
    links whole, and not the grapher's root."""
    for args, code, words in ((["app"], 2, "crit-shell app NAME"), (["app", "../x"], 2, "crit-shell app NAME"), (["app", "nosuch"], 1, "no app nosuch")):
        r = subprocess.run([rig.wrapper] + args, env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=20)
        assert (r.returncode, words in r.stdout) == (code, True), (args, r.returncode, r.stdout)
    share = os.path.join(rig.pkg, "share", "criticality-shell", "apps")
    # (the rig's package is built anew only for the plugin and the build
    # files, so its apps/ can be older than this tree's: what the tree's
    # would be is check_app_links_hold_where_it_is_installed)
    assert "ShellApps.qml" in os.listdir(os.path.join(share, "common")), share
    assert not os.path.exists(os.path.join(share, APP)), "the grapher's root is shipped"
    for d, ds, fs in os.walk(share):
        for f in ds + fs:
            assert os.path.exists(os.path.join(d, f)), "%s leads nowhere" % os.path.join(d, f)


# ---- the core and its app -----------------------------------------------------


def check_core_opens_shows_and_hides_it(rig):
    """Opened by its IPC target, its window is another process's, a child of
    the core's, and the core makes none; shut, the window goes and the
    process stays; opened again it is the same process."""
    app = _move(rig)
    mark = rig.mark()
    try:
        win = _open(rig)
        pid = _pid(rig)
        core = rig.shell_pid()
        assert win["pid"] == pid != core, (win, pid, core)
        assert pid in _children(core)
        assert len(_windows(rig)) == 1
        assert app.probe("Quickshell.processId") == pid
        assert app.probe(PLUGIN) is True
        assert app.probe("Colours.base + ''") == rig.probe("Colours.base + ''")
        assert rig.probe(ENTRY + ".isOpen") is True
        rig.ipc("grapher", "close")
        rig.wait_for(lambda: not _windows(rig), 10, what="the window hidden")
        assert _alive(pid) and _pid(rig) == pid
        assert "hidden" in app.ipc("app", "status") and "hidden" in rig.ipc("app-host", "status")
        for _ in range(3):
            rig.ipc("grapher", "toggle")
            rig.wait_for(lambda: _windows(rig), 10, what="the window back")
            rig.ipc("grapher", "toggle")
            rig.wait_for(lambda: not _windows(rig), 10, what="the window hidden")
        rig.ipc("grapher", "open")
        assert rig.wait_for(lambda: _windows(rig), 10)[0]["pid"] == pid
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_open_and_shut_faster_than_it_starts(rig):
    """Opened and shut again before the app is up, it comes up hidden;
    opened, shut and opened again, it is on show: the last word counts. A
    "closed" that crossed a new "show" on its way is of the showing before,
    and does not shut this one."""
    _move(rig)
    try:
        rig.probe("(%s.open(), %s.close())" % (ENTRY, ENTRY))
        rig.wait_probe(KEEP + ".up", True, 30)
        rig.wait_for(lambda: not _windows(rig), 10, what="no window")
        rig.probe("(%s.open(), %s.close(), %s.open(), %s.close(), %s.open())" % ((ENTRY,) * 5))
        rig.wait_for(lambda: _windows(rig), 10, what="the window")
        time.sleep(1)
        assert _windows(rig) and rig.probe(ENTRY + ".isOpen") is True
        rig.probe("%s.hear('closed', { turn: %s.turn - 1 })" % (KEEP, KEEP))
        assert rig.probe(ENTRY + ".isOpen") is True, "an old showing's end shut this one"
    finally:
        _shut(rig)


def check_shut_by_hand_the_core_knows(rig):
    """Its window shut from outside (as Hyprland's killactive would), the
    core's flag goes with it, the process stays, and its key opens it
    again."""
    _move(rig)
    try:
        _open(rig)
        pid = _pid(rig)
        rig.swaymsg("[pid=%d] kill" % pid)
        rig.wait_probe("ShellState.grapherOpen", False)
        assert not _windows(rig) and _alive(pid)
        rig.ipc("grapher", "toggle")
        assert rig.wait_for(lambda: _windows(rig), 10, what="the window back")[0]["pid"] == pid
    finally:
        _shut(rig)


def check_dead_it_is_started_again(rig):
    """Killed with its window open it is started again (by the core alone: a
    crash does not bring a second one up); killed while hidden it stays
    gone until it is opened."""
    _move(rig)
    try:
        _open(rig)
        # (Quickshell starts again only what crashed ten seconds or more
        # after its launch)
        time.sleep(11)
        for sig in (signal.SIGSEGV, signal.SIGKILL):
            pid = _pid(rig)
            with no_core(pid):
                os.kill(pid, sig)
                rig.wait_for(lambda: _pid(rig) not in (0, pid) and rig.probe(KEEP + ".up"), 30, what="the app started again")
            time.sleep(1.5)
            wins = _windows(rig)
            assert [w["pid"] for w in wins] == [_pid(rig)], wins
        rig.ipc("grapher", "close")
        rig.wait_for(lambda: not _windows(rig), 10)
        os.kill(_pid(rig), signal.SIGKILL)
        rig.wait_probe(KEEP + ".pid", 0)
        time.sleep(1.5)
        assert _pid(rig) == 0 and not _windows(rig)
        _open(rig)
    finally:
        _shut(rig)


def check_crash_loop_stops(rig):
    """One that dies as often as it is started is left shut after the fourth
    time in a minute, with a toast; opened again it is tried again."""
    _move(rig)
    try:
        _open(rig)
        seen = set()
        for _ in range(4):
            pid = rig.wait_for(lambda: (lambda p: p if p and p not in seen else None)(_pid(rig)), 20, what="the app started again")
            seen.add(pid)
            os.kill(pid, signal.SIGKILL)
        rig.wait_probe("ShellState.grapherOpen", False)
        time.sleep(1.5)
        assert _pid(rig) == 0 and not _windows(rig)
        assert rig.probe("Toasts.toasts.some(t => t.title === '%s keeps stopping')" % TITLE)
        rig.probe("Toasts.dismissTitled('%s keeps stopping')" % TITLE)
        _open(rig)
    finally:
        _shut(rig)


def check_idle_it_ends_but_not_with_unsaved_work(rig):
    """Hidden past windows.keepAlive it ends by itself, and opens again; with
    unsaved work it stays until that is saved. The time is the setting's:
    at its default it is still there."""
    app = _move(rig)
    try:
        _open(rig)
        pid = _pid(rig)
        assert app.probe("Config.windows.keepAlive") == 60
        app.probe("(CoreLink.unsaved = true)")
        rig.wait_probe(KEEP + ".unsaved", True)
        rig.write_config({"windows": {"keepAlive": 0}})
        app.wait_probe("Config.windows.keepAlive", 0)
        rig.ipc("grapher", "close")
        rig.wait_for(lambda: not _windows(rig), 10)
        time.sleep(1.5)
        assert _pid(rig) == pid and "unsaved" in rig.ipc("app-host", "status")
        app.probe("(CoreLink.unsaved = false)")
        rig.wait_probe(KEEP + ".pid", 0)
        assert rig.probe(ENTRY + ".isOpen") is False
        assert _open(rig)["pid"] not in (0, pid)
    finally:
        rig.write_config({"windows": {"keepAlive": 60}})
        _shut(rig)


def check_app_goes_with_its_core(rig):
    """However the core ends, stopped or killed outright, its app goes with
    it: nothing of the old build is left for the new one to meet. The end
    of the pipe the core holds is enough by itself: it is all an app sees of
    a core that is relaunched in its own process."""
    _move(rig)
    _open(rig)
    pid = _pid(rig)
    rig.probe("(%s.child.stdinEnabled = false)" % KEEP)
    # (well before its own watch would end it, 2.5 s on)
    rig.wait_for(lambda: not _alive(pid), 2, what="the app gone with the pipe")
    rig.wait_for(lambda: _pid(rig) not in (0, pid), 10, what="the app started again")
    _shut(rig)
    for sig in ("TERM", "KILL"):
        _move(rig)
        _open(rig)
        pid = _pid(rig)
        rig.stop_shell(sig)
        try:
            rig.wait_for(lambda: not _alive(pid), 10, what="the app gone with the core (%s)" % sig)
        finally:
            rig.start_shell()
    # (the window left open comes back, in a moment: the new shell's own)
    assert not [w for w in _windows(rig) if w["pid"] == pid], _windows(rig)


def check_a_stranger_is_told_and_ends(rig):
    """A message of an app that is not the core's own is answered with why,
    and does nothing; an app that has such an answer ends by itself, even
    one the core's own process started, and says why in its log."""
    _move(rig)
    try:
        _open(rig)
        pid = _pid(rig)
        word = quote(json.dumps({"app": APP, "pid": rig.shell_pid(), "what": "closed", "data": {"turn": rig.probe(KEEP + ".turn")}}), safe="")
        assert rig.ipc("app-host", "say", word).startswith("not an app of this shell's: grapher")
        assert rig.probe(ENTRY + ".isOpen") is True
        qml = "import Quickshell.Io\nProcess { property int code: -1; property string said: ''; command: %s; stdinEnabled: true; running: true; stderr: StdioCollector { onStreamFinished: said = text }" % json.dumps([rig.wrapper, "app", APP])
        qml += " onStarted: write(JSON.stringify({ core: %d, turn: 1, title: 'A stranger' }) + '\\n'); onExited: c => code = c }" % rig.shell_pid()
        rig.probe("(root.make(%s), 0)" % json.dumps(qml))
        rig.wait_probe("root.made[root.made.length - 1].code", 0, 30)
        said = rig.probe("root.made[root.made.length - 1].said")
        assert "grapher ends: not an app of this shell's" in said, said[-2000:]
        assert _pid(rig) == pid and [w["pid"] for w in _windows(rig)] == [pid]
    finally:
        _shut(rig)


def check_a_message_that_cant_go_holds_up_nothing(rig):
    """A message too long for a command line, or a call that can't be
    started, is given up, and the ones behind it go."""
    app = _move(rig)
    try:
        _open(rig)
        app.probe("CoreLink.tell('toast', { title: 'big', message: '/'.repeat(60000) })")
        rig.swaymsg("[pid=%d] kill" % _pid(rig))
        rig.wait_probe("ShellState.grapherOpen", False, 10)
        app.probe("Toasts.show('Pages', '/'.repeat(60000), '', 'info', -1, '')")
        rig.wait_probe("Toasts.toasts.some(t => t.title === 'Pages')", True, 10)
        rig.probe("Toasts.dismissTitled('Pages')")
        # (its cut in the middle of an emoji: half of one can't be encoded)
        app.probe("Toasts.show('Half', '/'.repeat(3999) + String.fromCodePoint(0x1F600).repeat(9), '', 'info', -1, '')")
        rig.wait_probe("Toasts.toasts.find(t => t.title === 'Half')?.message ?? ''", "/" * 3999, 10)
        rig.probe("Toasts.dismissTitled('Half')")
        # (a program that is not there never starts, so it never exits)
        rig.probe("(q => { q.refused.connect(m => q.lost = [...q.lost, m.n]); q.send({ n: 1 }); q.send({ n: 2 }); })(root.make('import qs.services\\nIpcQueue { property var lost: []; to: [\"/nonexistent/program\"] }'))")
        rig.wait_probe("root.made[root.made.length - 1].lost", [1, 2], 10)
        assert rig.probe("root.made[root.made.length - 1].count") == 0
    finally:
        _shut(rig)


def check_core_knows_its_window_in_hyprland(rig):
    """A window Hyprland lists under the app's pid is the shell's to the
    core: its keeper, the switcher and what brings it here find it. One of
    the same title under a stranger's pid is not."""
    _move(rig)
    try:
        _open(rig)
        pid = _pid(rig)
        rig.ctl("client", 2, "org.quickshell", TITLE, 1)
        rig.wait_probe("Hyprland.toplevels.values.some(t => t.title === '%s' && t.lastIpcObject?.pid === 1)" % TITLE)
        assert rig.probe("Hypr.shellToplevel('%s') === null" % TITLE) is True
        rig.ctl("client", 2, "org.quickshell", TITLE, pid)
        rig.wait_probe("Hypr.shellToplevel('%s')?.lastIpcObject?.pid ?? 0" % TITLE, pid)
        rig.wait_probe("Windows.keeper('grapher').toplevel?.lastIpcObject?.pid ?? 0", pid)
        mark = len(rig.dispatches())
        rig.probe("Windows.summon('grapher', false)")
        rig.wait_for(lambda: len(rig.dispatches()) > mark, 10, what="the window asked for")
    finally:
        _shut(rig)
        rig.restart_shell()


def check_app_size_is_kept_by_the_core(rig):
    """Resized, the size is the core's to keep (windows.json), and the window
    opens at it again: hidden and shown, and in a new process."""
    _move(rig)
    try:
        _open(rig)
        pid = _pid(rig)
        rig.swaymsg("[pid=%d] floating enable" % pid)
        rig.wait_probe("Windows.keeper('grapher').came !== null")
        # (a size within the first moment is not one you gave it)
        time.sleep(1)
        rig.swaymsg("[pid=%d] resize set 900 600" % pid)
        rig.wait_probe("[Windows.keeper('grapher').place?.w, Windows.keeper('grapher').place?.h].join()", "%d,%d" % _inner(rig))
        want = _inner(rig)
        rig.ipc("grapher", "close")
        rig.wait_for(lambda: not _windows(rig), 10)
        rig.wait_for(lambda: tuple(rig.read_state("windows.json", {}).get("grapher", [])) == want, 10, what="the size in windows.json")
        app = _attach(rig)
        rig.ipc("grapher", "open")
        rig.wait_for(lambda: _windows(rig), 10)
        assert app.probe("[Windows.keeper('grapher').window.implicitWidth, Windows.keeper('grapher').window.implicitHeight].join()") == "%d,%d" % want
        # forgotten, it opens at its own first size again
        rig.ipc("grapher", "close")
        rig.wait_for(lambda: not _windows(rig), 10)
        rig.probe("Windows.forget('grapher')")
        rig.ipc("grapher", "open")
        rig.wait_for(lambda: _windows(rig), 10)
        assert app.probe("(w => w.implicitWidth === Math.max(w.minimumSize.width, w.firstWidth))(Windows.keeper('grapher').window)") is True
    finally:
        _shut(rig)


def _inner(rig):
    app = _attach(rig)
    w, h = app.probe("(w => [w.width, w.height])(Windows.keeper('grapher').window)")
    return round(w), round(h)


def check_only_the_core_writes_the_settings(rig):
    """A setting changed in the app is written to shell.json by the core, and
    followed by both; each has a copy of its own of the settings in force.
    A zoom and a toast in the app are the core's too."""
    app = _move(rig)
    try:
        _open(rig)
        assert app.probe("ShellJson.put('appearance.animationSpeed', 0.5)") == ""
        rig.wait_for(lambda: rig.read_config().get("appearance", {}).get("animationSpeed") == 0.5, 10, what="shell.json written")
        for one in (rig, app):
            one.wait_probe("Config.appearance.animationSpeed", 0.5)
        run = os.path.join(rig.run_dir, "criticality")
        for name in ("shell.in-force.json", "shell.in-force.grapher.json"):
            with open(os.path.join(run, name)) as f:
                assert json.load(f)["appearance"]["animationSpeed"] == 0.5, name
        assert rig.probe("Config.inForcePath").endswith("/shell.in-force.json")
        app.probe("Zoom.set('grapher', 1.25)")
        rig.wait_probe("Zoom.factor('grapher')", 1.25)
        rig.wait_for(lambda: rig.read_state("zoom.json", {}).get("grapher") == 1.25, 10, what="the zoom kept")
        app.probe("Toasts.show('From the app', 'a word, [a list]', 'info', 'ok', -1, 'app:grapher').action")
        rig.wait_probe("Toasts.toasts.find(t => t.title === 'From the app')?.message ?? ''", "a word, [a list]")
        assert not rig.log_errors(), rig.log_errors()
    finally:
        rig.probe("(Toasts.toasts = [], Zoom.set('grapher', 1))")
        rig.write_config({"appearance": {"animationSpeed": 1}})
        rig.wait_probe("Config.appearance.animationSpeed", 1)
        _shut(rig)


def check_words_of_the_apps_own(rig):
    """A word the core has for the app waits until it is up and reaches it
    as `asked`; one of the app's own reaches its entry (`hears`)."""
    app = _move(rig)
    try:
        rig.probe("(o => %s.hears = (what, data) => { o.got = [...o.got, [what, data.n]]; })(root.make('import QtQml\\nQtObject { property var got: [] }'))" % ENTRY)
        _open(rig)
        app.probe("(o => CoreLink.asked.connect((what, data) => o.got.push([what, data.path])))(root.make('import QtQml\\nQtObject { property var got: [] }'))")
        rig.probe("%s.tell('look', { path: '/a b/[c].txt' })" % KEEP)
        app.wait_probe("root.made[root.made.length - 1].got", [["look", "/a b/[c].txt"]])
        app.probe("(CoreLink.tell('one', { n: 1 }), CoreLink.tell('two', { n: 2 }), CoreLink.tell('three', { n: 3 }))")
        rig.wait_probe("root.made[root.made.length - 1].got", [["one", 1], ["two", 2], ["three", 3]])
    finally:
        rig.probe("(%s.hears = null)" % ENTRY)
        _shut(rig)


def check_nothing_moved_yet(rig):
    """The shell as it ships has no app process: every window is made in the
    core, the grapher's too."""
    rig.restart_shell()
    assert rig.probe("ShellApps.all.filter(a => a.process !== '').map(a => a.key)") == []
    assert rig.ipc("app-host", "status") == "no app runs as a process of its own"
    rig.ipc("grapher", "open")
    try:
        assert rig.wait_for(lambda: _windows(rig), 20)[0]["pid"] == rig.shell_pid()
    finally:
        rig.ipc("grapher", "close")
        rig.wait_for(lambda: not _windows(rig), 10)


def check_app_memory_and_start(rig):
    """Measures, for the docs: the grapher in the core (from the IPC call to
    its window, what the core grows by) against its own process (from the
    IPC call to its window the first time and hidden and shown again; its
    memory, and both together). Fails only when a window never comes."""

    def opened():
        t0 = time.monotonic()
        rig.ipc("grapher", "open")
        rig.wait_for(lambda: _windows(rig), 30, interval=0.01, what="the window")
        return time.monotonic() - t0

    def shut():
        rig.ipc("grapher", "close")
        rig.wait_for(lambda: not _windows(rig), 20, what="the window gone")

    core = rig.shell_pid()
    time.sleep(2)
    idle = _memory(core)
    in_core = opened()
    time.sleep(2)
    grown = _memory(core)
    shut()
    _move(rig)
    try:
        time.sleep(1)
        first = opened()
        time.sleep(2)
        pid = _pid(rig)
        mine, beside = _memory(pid), _memory(core)
        shut()
        time.sleep(1)
        again = []
        for _ in range(3):
            again.append(opened())
            shut()
    finally:
        _shut(rig)
    return ("in the core: window %.2f s, core +%d MB RSS +%d MB PSS; own process: window %.2f s the first time, %s s hidden and shown again, "
            "RSS %d MB, PSS %d MB (core PSS beside it %d MB, so +%d MB PSS together)"
            % (in_core, grown[0] - idle[0], grown[1] - idle[1], first, "/".join("%.2f" % t for t in again), mine[0], mine[1], beside[1], mine[1] + beside[1] - idle[1]))
