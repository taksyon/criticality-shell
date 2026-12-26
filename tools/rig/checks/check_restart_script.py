# tools/rig/checks/check_restart_script.py
"""hypr/restart.sh as the rig can try it: the script itself, run with small
scripts in the place of hyprctl, crit-shell and pgrep, so nothing real is
asked or stopped. When it has stand-ins for the windows (hypr/standins/), in
what order it does things, and that it goes on without them where it must.
What the stand-ins do on a real Hyprland is tried in a VM (hypr/tests/)."""

import os
import shutil
import signal
import subprocess
import tempfile
import time

from rig import REPO, static

# the fakes; $T is the check's own folder. Files in it say how things are:
# nolua (every eval fails), nowindow, stuck (the stand-ins never get ready)
FAKES = {
    "hyprctl": r'''
echo "hyprctl $*" >> "$T/log"
case "$1 $2" in
    "eval "*)
        [ ! -e "$T/nolua" ] || { echo "error: no Lua here"; exit 1; }
        case $2 in
            *ready*)
                [ -e "$T/standing" ] && [ ! -e "$T/stuck" ] || { echo "error: not yet"; exit 1; }
                # the old shell is to be there still
                kill -0 "$(cat "$T/old")" 2>/dev/null && echo "ready, the old shell up" >> "$T/log" ;;
        esac
        echo ok ;;
    "clients "*) [ -e "$T/nowindow" ] || printf 'Window 1 -> Files:\n\tmapped: 1\n\tpid: %s\n\n' "$(cat "$T/old")" ;;
    "locked "*) echo false ;;
    "getoption "*) echo "bool: true" ;;
    "animations "*) printf '\tname: fadeLayersOut\n\t\toverridden: 1\n\t\tbezier: std\n\t\tenabled: 1\n\t\tspeed: 6.00\n\t\tstyle: \n' ;;
    "layers "*) echo "Layer 1: namespace: criticality-shell, pid: $(cat "$T/shells")" ;;
esac''',
    "crit-shell": r'''
echo "crit-shell $*" >> "$T/log"
case $1 in
    list) for p in $(cat "$T/shells"); do kill -0 "$p" 2>/dev/null && printf 'Instance x:\n  Process ID: %s\n  Shell ID: criticality\n' "$p"; done ;;
    standins) echo "standins for $CRITICALITY_STANDINS" >> "$T/log"; echo $$ >> "$T/started"; touch "$T/standing"; exec sleep 20 ;;
    -d)
        ! kill -0 "$(cat "$T/old")" 2>/dev/null || echo "started beside the old shell" >> "$T/log"
        sleep 60 > /dev/null 2>&1 &
        echo $! | tee -a "$T/started" > "$T/shells" ;;
esac''',
    # (nothing by its command line: the list has all there are)
    "pgrep": "exit 1",
}


class _Desk:
    """One old shell with a window, and the fakes."""

    def __enter__(self):
        self.dir = tempfile.mkdtemp(prefix="crit-restart-")
        os.mkdir(self.path("bin"))
        for name, body in FAKES.items():
            with open(self.path("bin", name), "w") as f:
                f.write("#!/bin/sh\n" + body.strip() + "\n")
            os.chmod(self.path("bin", name), 0o755)
        # (no child of ours: one that has ended is to be gone)
        out = subprocess.run(["sh", "-c", "sleep 60 > /dev/null 2>&1 & echo $!"], stdout=subprocess.PIPE, text=True, check=True, timeout=10).stdout
        self.old = int(out)
        self.pids = [self.old]
        self.put("old", str(self.old))
        self.put("shells", str(self.old))
        self.env = {"PATH": self.path("bin") + ":" + os.environ["PATH"], "T": self.dir, "HOME": self.dir, "XDG_RUNTIME_DIR": self.dir,
                    "HYPRLAND_INSTANCE_SIGNATURE": "none", "CRITICALITY_STAND_INS_WAIT": "2"}
        return self

    def __exit__(self, *exc):
        pids = [self.old] + [int(p) for p in self.read("started").split()]
        for pid in pids:
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        shutil.rmtree(self.dir, ignore_errors=True)

    def path(self, *parts):
        return os.path.join(self.dir, *parts)

    def put(self, name, text=""):
        os.makedirs(os.path.dirname(self.path(name)), exist_ok=True)
        with open(self.path(name), "w") as f:
            f.write(text)

    def read(self, name):
        try:
            with open(self.path(name)) as f:
                return f.read()
        except FileNotFoundError:
            return ""

    def start(self, **env):
        return subprocess.Popen(["sh", os.path.join(REPO, "hypr", "restart.sh")], env=self.env | env, stdin=subprocess.DEVNULL,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def restart(self, **env):
        """What was asked and done, a line each."""
        assert self.start(**env).wait(40) == 0, self.read("log")
        log = self.read("log").splitlines()
        assert log.count("crit-shell -d") == 1, log
        assert "started beside the old shell" not in log, log
        assert not os.path.lexists(self.path("criticality-restart")), "its turn is not given back"
        return log


@static
def check_stand_ins_are_up_before_the_old_shell_goes():
    """The stand-ins are asked for the old shell's windows and seen ready
    while it is still there; the new shell starts once it is gone, and then
    they are told to finish."""
    with _Desk() as d:
        log = d.restart()
        where = [next((i for i, l in enumerate(log) if w in l), None) for w in
                 ("standins for %d" % d.old, "ready, the old shell up", "crit-shell -d", "criticalityStandIns.finish(3000)")]
        assert None not in where and where == sorted(where), (where, log)
        # what it changed for the hold is put back, last of the evals
        last = [l for l in log if l.startswith("hyprctl eval")][-1]
        assert 'leaf = "fadeLayersOut", enabled = true, speed = 6.00, bezier = "std"' in last, last


@static
def check_stand_ins_follow_the_setting():
    """windows.standIns is read with no shell to ask: from the settings in
    force that the shell writes, or your file where there are none, however
    it is laid out; and CRITICALITY_STAND_INS wins for once."""
    off, on = '{ "windows": {\n  "standIns" : false\n} }', '{"windows":{"standIns":true}}'
    mine, force = ".config/criticality/shell.json", "criticality/shell.in-force.json"
    for files, env, want in (
        ({}, {}, True),
        ({mine: off}, {}, False),
        ({mine: "{}"}, {}, True),
        ({mine: off, force: on}, {}, True),
        ({mine: on, force: off}, {}, False),
        ({mine: off}, {"CRITICALITY_STAND_INS": "1"}, True),
        ({}, {"CRITICALITY_STAND_INS": "0"}, False),
    ):
        with _Desk() as d:
            for name, text in files.items():
                d.put(name, text)
            log = d.restart(**env)
            assert ("crit-shell standins" in log) == want, (files, env, log)


@static
def check_restart_goes_on_without_stand_ins():
    """No window open, no Lua config, or stand-ins that do not get ready in
    time: the restart is done all the same."""
    for how, tried in (("nowindow", False), ("nolua", False), ("stuck", True)):
        with _Desk() as d:
            d.put(how)
            began = time.time()
            log = d.restart()
            assert ("crit-shell standins" in log) == tried, (how, log)
            assert not any("StandIns.finish" in l for l in log), (how, log)
            assert time.time() - began < 15, how
            for pid in d.read("started").split()[:-1]:
                # (stopped, as they are of no use)
                assert not os.path.exists("/proc/%s/cmdline" % pid) or b"sleep" not in open("/proc/%s/cmdline" % pid, "rb").read(), how


@static
def check_restarts_take_turns():
    """Two at once: the second waits for the first, then restarts the shell
    that one started. A turn left by a script that was killed is taken."""
    with _Desk() as d:
        first, second = d.start(), None
        try:
            end = time.time() + 10
            while not os.path.lexists(d.path("criticality-restart")) and time.time() < end:
                time.sleep(0.02)
            second = d.start(CRITICALITY_STAND_INS="0")
            assert first.wait(40) == 0
            assert d.read("log").count("crit-shell -d\n") <= 1, d.read("log")
            assert second.wait(40) == 0
        finally:
            for p in (first, second):
                if p and p.poll() is None:
                    p.kill()
                    p.wait()
        assert d.read("log").count("crit-shell -d\n") == 2
        up = [p for p in d.read("started").split() if p in d.read("shells").split()]
        assert len(up) == 1, up
    with _Desk() as d:
        gone = subprocess.Popen(["true"])
        gone.wait()
        os.symlink(str(gone.pid), d.path("criticality-restart"))
        d.restart()
