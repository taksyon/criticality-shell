# tools/rig/checks/check_load.py
"""The shell comes up clean on the rig, and the rig's own parts work."""

import glob
import json
import os
import re
import time

from rig import ENV_PROTECTED, REPO, Rig, RigError, static

# the default rig (1800x1125 at scale 1, a Lua-config fake Hyprland), but
# one of this file's own (`group`): check_no_log_errors reads the log of a
# shell that has only just started
RIG = {"group": "load"}

# IpcHandler targets that are made only while something else is, so a
# shell that has just started need not list them. None today: every
# handler sits in a singleton that shell.qml touches as it starts.
LAZY_TARGETS = set()
# made in an app, never in the core (services/CoreLink.qml)
APP_TARGETS = {"app"}


def source_targets():
    """Every IpcHandler target named in the tree's QML, and every `ipc` of
    services/ShellApps.qml: {target: file}."""
    found = {}
    for top in ("shell.qml", "services", "modules", "components", "config"):
        path = os.path.join(REPO, top)
        files = [path] if os.path.isfile(path) else [os.path.join(d, f) for d, _, fs in os.walk(path) for f in fs if f.endswith(".qml")]
        for f in files:
            with open(f) as fh:
                text = fh.read()
            for block in re.finditer(r"IpcHandler\s*\{(.*?)\n\s*function ", text, re.S):
                m = re.search(r'target:\s*"([^"]+)"', block.group(1))
                if m:
                    found[m.group(1)] = os.path.relpath(f, REPO)
    # and the plain toggle/open/close targets the app registry makes
    with open(os.path.join(REPO, "services", "ShellApps.qml")) as fh:
        for m in re.finditer(r'^\s*ipc:\s*"([^"]+)"', fh.read(), re.M):
            found[m.group(1)] = "services/ShellApps.qml"
    return found


def documented_targets():
    """The targets docs/crit-shell.txt lists under COMMANDS."""
    with open(os.path.join(REPO, "docs", "crit-shell.txt")) as f:
        text = f.read()
    body = text.split("\nCOMMANDS\n", 1)[1]
    body = re.split(r"\n[A-Z][A-Z ]+\n", body, 1)[0]
    # (after the first paragraph, which is prose)
    body = body.split("\n\n", 1)[1]
    # a command line is indented by four spaces and starts in lower case:
    # "    bar toggle   hide or show the bar"
    return set(re.findall(r"^    ([a-z][\w-]*) ", body, re.M))


def check_no_log_errors(rig):
    """The shell loads and settles with no error in its output."""
    # a few seconds, so what starts late (timers, first polls) has run
    time.sleep(4)
    errors = rig.log_errors()
    assert not errors, "%d error lines:\n%s" % (len(errors), "\n".join(errors[:20]))
    assert "Configuration Loaded" in rig.log()
    assert rig.shell_pid(), "the shell is not running"


def check_probe(rig):
    """The state probe evaluates expressions against the singletons."""
    assert rig.probe("1 + 1") == 2
    assert rig.probe("[1, 'two', {three: 3}, null]") == [1, "two", {"three": 3}, None]
    assert rig.probe("Config.bar.side") == rig.read_config()["bar"]["side"]
    assert rig.probe("Assistant.windowOpen") is False
    assert rig.probe("Hyprland.usingLua") is True
    assert rig.probe("typeof ShellState.dismiss") == "function"
    # it can change state too, and the change is real: the settings window
    # comes up as a window of sway's, and the IPC call closes it again
    assert rig.probe("ShellState.settingsOpen") is False
    rig.probe("ShellState.settingsOpen = true")
    rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Shell settings"], 15, what="the settings window")
    rig.ipc("settings", "close")
    rig.wait_probe("ShellState.settingsOpen", False)
    rig.wait_for(lambda: not rig.windows(), 15, what="the settings window to go")
    # a bad expression is an error, not a wrong answer
    for bad in ("noSuchThing.x", "1 +", "(() => { throw new Error('boom'); })()"):
        try:
            rig.probe(bad)
        except Exception as e:
            assert type(e).__name__ == "ProbeError", repr(e)
        else:
            raise AssertionError("no error for " + bad)
    assert not rig.log_errors(allow=[r"RigProbeExpr"]), rig.log_errors(allow=[r"RigProbeExpr"])


def check_safety_settings(rig):
    """The rig's shell.json has the safety keys, whatever a check writes."""
    rig.write_config({"idle": {"enabled": True, "hosts": {"here": {"enabled": True}}}, "polkit": {"enabled": True},
                      "battery": {"criticalAction": "hibernate"}, "osd": {"brightness": True}})
    conf = rig.read_config()
    assert conf["idle"]["enabled"] is False and conf["idle"]["hosts"] == {}
    assert conf["polkit"]["enabled"] is False
    assert conf["battery"]["criticalAction"] == ""
    assert conf["osd"]["brightness"] is False
    assert rig.probe("[Config.idle.enabled, Config.polkit.enabled, Config.battery.criticalAction, Config.osd.brightness]") == [False, False, "", False]
    # nor through this machine's entry of hosts, which the shell lays over
    # the rest (Config.inForce)
    host = rig.probe("Config.hostName")
    assert host, "the shell has no host name"
    conf = rig.write_config({"hosts": {host: {"idle": {"enabled": True, "hosts": {host: {"enabled": True}}}, "polkit": {"enabled": True},
                                              "battery": {"criticalAction": "hibernate"}, "osd": {"brightness": True},
                                              "toasts": {"timeout": 4567}}}})
    assert conf["hosts"][host] == {"idle": {}, "polkit": {}, "battery": {}, "osd": {}, "toasts": {"timeout": 4567}}, conf["hosts"][host]
    rig.wait_probe("Config.toasts.timeout", 4567)
    assert rig.probe("[Config.idle.enabled, Config.polkit.enabled, Config.battery.criticalAction, Config.osd.brightness]") == [False, False, "", False]
    # a null in an entry takes a key out (back to its default): not a
    # safety key, nor a whole section of them
    conf = rig.write_config({"hosts": {host: {"idle": None, "polkit": {"enabled": None}, "osd": None, "toasts": {"timeout": 4568}}}})
    assert conf["hosts"][host] == {"polkit": {}, "battery": {}, "toasts": {"timeout": 4568}}, conf["hosts"][host]
    rig.wait_probe("Config.toasts.timeout", 4568)
    assert rig.probe("[Config.idle.enabled, Config.polkit.enabled, Config.battery.criticalAction, Config.osd.brightness]") == [False, False, "", False]
    # (written whole, as write_config would keep the entry)
    del conf["hosts"]
    with open(rig.config_path + ".tmp", "w") as f:
        f.write(json.dumps(conf, indent=4) + "\n")
    os.replace(rig.config_path + ".tmp", rig.config_path)
    rig.wait_probe("Config.hosts", {})
    # and its world is the scratch dir
    assert rig.probe("Config.path") == rig.config_path
    assert rig.probe("Quickshell.env('XDG_RUNTIME_DIR')") == rig.run_dir
    assert rig.probe("Quickshell.env('HYPRLAND_INSTANCE_SIGNATURE')") == "fake"


def check_gc_runs_whole(rig):
    """The JavaScript garbage collector runs each cycle whole (shell.qml's
    DefaultEnv QV4_GC_TIMELIMIT=0). Sliced (Qt's default), an object made
    between a cycle's marking and its sweep could lose its QML functions
    and properties for good: rarely, on a busy machine, the frame's
    "Property 'refresh' of object QObject_QML_n is not a function" at
    radios.refresh() (Controls.qml) and "Qt.callLater: first argument not
    a function" at the bar's settle (ContentWindow.qml). The object was
    not being deleted: its destroy() and objectName still answered."""
    assert rig.probe("Quickshell.env('QV4_GC_TIMELIMIT')") == "0", rig.probe("Quickshell.env('QV4_GC_TIMELIMIT')")


def check_ipc_targets(rig):
    """Every IPC target of the source and of docs/crit-shell.txt is in the
    shell's own listing (`ipc show`), and the listing has no stranger."""
    shown = rig.ipc_show()
    assert len(shown) > 20, "ipc show lists only %d targets" % len(shown)
    source = source_targets()
    assert not APP_TARGETS & set(shown), "in the core, but only an app has it: %s" % sorted(APP_TARGETS & set(shown))
    missing = sorted(t for t in source if t not in shown and t not in LAZY_TARGETS | APP_TARGETS)
    assert not missing, "in the source but not in ipc show: " + ", ".join("%s (%s)" % (t, source[t]) for t in missing)
    unknown = sorted(t for t in shown if t not in source)
    assert not unknown, "in ipc show but not found in the source: " + ", ".join(unknown)
    undocumented = sorted(t for t in documented_targets() if t not in shown and t not in LAZY_TARGETS)
    assert not undocumented, "in docs/crit-shell.txt but not in ipc show: " + ", ".join(undocumented)
    # the probe is the rig's own, and a function that takes no argument answers
    assert sorted(shown["rig"]) == ["function probe(expr: string): string", "function probeEncoded(expr: string): string",
                                    "function probePart(id: string, part: string): void", "function probeParts(id: string): string"], shown["rig"]
    assert rig.ipc("panels", "dismiss") in ("closed", "none")


def check_rig_parts(rig):
    """The rig's own parts answer: the fake Hyprland, sway, a screenshot."""
    assert rig.ctl("workspace", 3) == "ok"
    rig.wait_probe("Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0", 3)
    assert rig.windows() == [], rig.windows()
    # hyprctl on the rig's PATH is the fake one
    assert '"keyboards"' in rig.hyprctl("devices", "-j"), rig.hyprctl("devices", "-j")[:200]
    img = rig.image()
    assert (img.width, img.height) == (round(rig.size[0] * rig.scale), round(rig.size[1] * rig.scale))
    assert len(img.colours(50)) > 5, "the screen is blank"
    shot = rig.shot("load")
    assert os.path.getsize(shot) > 1000
    os.remove(shot)


def check_no_network(rig):
    """The shell cannot reach the network: it runs in a network namespace
    of its own with no interface, so the weather it asks for as it starts
    (and when the dashboard opens) and the launcher's exchange rates get
    nothing, and no error line comes of it."""
    assert rig.network is False
    pid = rig.shell_pid()
    assert os.readlink("/proc/%d/ns/net" % pid) != os.readlink("/proc/self/ns/net"), "the shell is in the machine's own network namespace"
    # nothing but the loopback is in there (the shell's own /proc/net/dev)
    with open("/proc/%d/net/dev" % pid) as f:
        links = [line.split(":")[0].strip() for line in f.read().splitlines()[2:]]
    assert links == ["lo"], links
    mark = rig.mark()
    # night light on a sun schedule asks for the weather at once
    assert rig.probe("[NightLight.enabled, Config.launcher.currency]") == [True, True]
    rig.wait_probe("Weather.loading", False, 20)
    assert rig.probe("[Weather.hasData, Weather.daily.length]") == [False, 0], rig.probe("[Weather.hasData, Weather.place, Weather.error]")
    rig.ipc("dashboard", "open", "dashboard")
    try:
        rig.wait_plate("dashboard", True)
        rig.settle(1.5)
        rig.wait_probe("Weather.loading", False, 20)
        assert rig.probe("[Weather.hasData, Weather.daily.length]") == [False, 0]
    finally:
        rig.ipc("dashboard", "close")
        rig.wait_plate("dashboard", False)
    # the place it would have learnt was never saved
    assert rig.read_state("nightlight.json") is None, rig.read_state("nightlight.json")
    # and curl and wget, should anything call them, are the stand-ins
    for name in ("curl", "wget"):
        assert os.path.realpath(os.path.join(rig.bin_dir, name)) == os.path.join(rig.dir, "stub.py")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_no_x11_display(rig):
    """The rig's sway opens no X11 display: that would be a socket and a
    lock file in the machine's /tmp, outside the scratch dir."""
    with open(os.path.join(rig.dir, "sway.cfg")) as f:
        assert f.readline() == "xwayland disable\n"
    sway = rig.procs["sway"].pid
    mine = []
    for lock in glob.glob("/tmp/.X*-lock"):
        try:
            with open(lock) as f:
                if f.read().strip() == str(sway):
                    mine.append(lock)
        except OSError:
            pass
    assert not mine, "the rig's sway (pid %d) holds %s" % (sway, mine)
    assert "DISPLAY" not in rig.env()
    assert rig.probe("Quickshell.env('DISPLAY')") in (None, ""), rig.probe("Quickshell.env('DISPLAY')")


def check_attached_rig(rig):
    """A second Rig object attached to the scratch dir (what `rig.py ipc
    DIR ...` uses) drives the same shell and knows its pid."""
    other = Rig(attach=rig.dir)
    assert other.shell_pid() == rig.shell_pid()
    assert other.probe("Quickshell.processId") == rig.probe("Quickshell.processId")
    assert other.ipc("panels", "dismiss") in ("closed", "none")
    # stopping the attached object stops nothing
    other.stop()
    assert rig.shell_pid() and rig.probe("1 + 1") == 2


@static
def check_guards():
    """A check cannot point a rig at the real session: Rig() refuses the
    variables that keep it apart, and sway lines that run or read things."""
    for key in ENV_PROTECTED:
        try:
            Rig(env={key: "/run/user/1000"})
        except RigError as e:
            assert key in str(e), e
        else:
            raise AssertionError("Rig(env={%r: ...}) was taken" % key)
    for line in ("exec touch /tmp/x", "exec_always foo", "include /etc/sway/config", "output HEADLESS-1 scale 3", "xwayland enable",
                 'for_window [title="x"] exec foo', "bindsym a exec foo", "  exec foo"):
        try:
            Rig(sway_config=[line])
        except RigError:
            pass
        else:
            raise AssertionError("Rig(sway_config=[%r]) was taken" % line)
    # what checks do use is taken
    Rig(env={"SOME_SUITE": "x"}, sway_config=['for_window [title="^Assistant$"] floating enable, border none'])
    try:
        Rig(files={"../x": ""})
    except RigError:
        pass
    else:
        raise AssertionError("a file outside the scratch dir was taken")


def check_every_file_compiles(rig):
    """Each QML file of the modules and the components is made ready as a
    component: one that names a type it does not import only says so when
    something opens it, and then no more than "Component is not ready"."""
    files = []
    for top in ("components", "modules"):
        for d, _, fs in os.walk(os.path.join(REPO, top)):
            files += [os.path.relpath(os.path.join(d, f), REPO) for f in sorted(fs) if f.endswith(".qml")]
    assert len(files) > 300, "only %d files found" % len(files)
    bad = []
    for i in range(0, len(files), 20):
        bad += rig.probe("%s.map(f => { const c = Qt.createComponent(Quickshell.shellDir + '/' + f); return c.status === 1 ? '' : c.errorString().trim() || f + ': status ' + c.status; }).filter(e => e !== '')" % json.dumps(files[i:i + 20]))
    # (each with the files that could not load for it: the shortest says it)
    assert not bad, "%d files don't compile:\n  " % len(bad) + "\n  ".join(sorted({b.split("\n")[-1] for b in bad}))
