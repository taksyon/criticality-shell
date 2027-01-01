# tools/rig/checks/check_cpu.py
"""What the shell costs in CPU, state by state, against the budgets of
cpu_baseline.json: the desktop idle, each dashboard page, bar panel and
app window open, a window being resized, the assistant writing a long
reply, the screens off and the session locked. It measures, so it runs
alone: `tools/rig/run --cpu`, one rig at a time, and no other run holds
these checks.

How it measures. Each thread's time on a CPU is read from
/proc/PID/task/TID/schedstat (nanoseconds; the clock ticks of stat where
a kernel has no schedstat) at both ends of a window of two seconds: five
windows a state, after a pause for the state to settle. Nothing is asked
of the shell inside a window: a probe costs its main thread over a
millisecond. The first state is the idle desktop of a shell just started;
before the others every plate, panel and window is opened and closed once
(warm_up), since what the shell loads then stays and goes on costing, and
a state's numbers must not depend on which states came before it. What is
kept of a state, each the median of its windows:

    GUI %   the shell's main thread (the task whose id is the process's),
            in per cent of one CPU. The number with a budget: QML,
            JavaScript, timers and bindings run here, as they do on a
            real machine
    work    what that thread did, in millions of instructions a second
            (perf_event_open, user space only). The same work is the same
            count at any clock frequency, where its time on battery
            swings by half from one run to the next: this is what says
            that a state got worse
    wake/s  how often that thread woke (its voluntary context switches):
            what a timer or an animation left running shows as first
    shell   every thread of the shell, in per cent of one CPU. In a rig
            this is mostly drawing in software (llvmpipe, one thread a
            CPU), which a real machine hands to its GPU: it says that
            something draws, not what that costs
    sway    the rig's compositor, which composites in software too

A median is the typical two seconds: it leaves out whatever comes less
often than every other window, however heavy. So the work is also kept
as the average over all the windows of the state ("avg", with the
heaviest window beside it), and that is judged too: a main thread that
stalls for a third of a second every ten shows there and nowhere else.

The assistant's reply is not a steady state: each piece costs more the
longer the reply already is. It is read at two fixed points, one window
four seconds into the reply and the judged windows from twenty seconds
in, and how many times more work the late ones are ("growth") has a
budget of its own.

What fails:
- a state that does more work than was recorded for it (over its
  tolerance), in its typical window or on average, whether it is within
  its budget or not;
- a state over its GUI budget with no overrun recorded for it, or far
  over the one recorded;
- a state that should be still (idle, the bar hidden, the screens off,
  locked) or at rest (a panel or a window open, nothing moving) whose
  GUI thread wakes more often than was recorded;
- the screens off, and something still draws: any render thread, or sway,
  at work;
- a state whose driver (the resizes, the reply) did not keep going
  through its windows.
A state that fails is measured a second time before it is failed: the
shell answers what happens on the machine, and one such moment is not a
state got worse (and a third time, where all that failed was a burst:
work that came and went within the measurement). How many needed that is
said at the end, and kept in the history. Where today's shell does not
meet a budget the baseline holds what it measured instead, marked
"overrun", and the check says XFAIL as long as it is no worse than the
worst of the runs that was recorded from. The XFAIL lines are the list of
recorded overruns, and the to-do list. A state recorded over its budget
that comes in under it is a PASS that says so, and XPASS once it has been
under in three runs in a row since it was recorded.

What is not judged is not a pass: a state measured while the rest of the
machine took more than BUSY, while another rig was up, or over its
budget where nothing is recorded for this machine and power source, is
skipped, and a run with any such state ends with a line that says so and
exit status 2.

A second rig, with WAYLAND_DEBUG=client, counts the commits of each
surface in a few of the states (the protocol log names each layer surface
by its namespace): which surface draws how often is the same on any
machine, and a still state with a surface that commits is the plainest
sign of something left ticking.

Time depends on the machine, and on mains or battery (the governor): a
run's time is judged only against what was recorded for the same machine,
power source and governor (the baseline's "recorded"); work and wakeups
are held to what the same machine recorded, on this power source where
that record has the number and on another where it has not (held_of). Every
state of every run is appended to cpu-history.jsonl in the rig's cache
with the machine, the power source, the governor, the tree and its
commit beside it.

    python3 tools/rig/checks/check_cpu.py history [--work|--wake|--avg] [--all] [--any-tree] [STATE...]
        the runs of this tree kept for this machine and power source, a
        column each, as many as the terminal is wide: a slow creep shows
        here. A * marks a state that was measured twice
    python3 tools/rig/checks/check_cpu.py record [--runs 3] [--at-least N] [--rest P] [--accept STATE,...]
        write the medians of the last three measurements of each state
        into cpu_baseline.json, as what this machine measures on this
        power source. Only runs of this tree count, made with no changes
        on top of a commit, all at one commit (that of the latest), and
        no measurement that failed; --any-tree, --dirty, --mixed and
        --failed lift those. It prints the runs it used and what moved,
        and refuses to write a state that got worse past its tolerance,
        or newly over its budget, unless --accept names it (or "all").
        With fewer than three measurements of a state it refuses, unless
        --at-least allows fewer. Only measurements made on a quiet
        machine count (the rest of it under one CPU): --rest 150 takes
        what was measured with up to a CPU and a half busy, for a
        machine that is never quieter (the entry says so, "rest_under").
        --without STATE,... leaves states out of the record (what the
        history holds of them was measured another way): they are then
        not judged on that power source until recorded. --only STATE,...
        records those states again and leaves the rest of the record as
        it is (a new state; a fix to one): each gets a "from" that says
        which runs it is from
    python3 tools/rig/checks/check_cpu.py forget RUN...
        take a run out of the history (one made to try something)
    history and record take --profile "MACHINE, on POWER, GOVERNOR" for
    another power source of the history than the one the machine is on.
"""

import collections
import contextlib
import copy
import fcntl
import io
import json
import math
import os
import platform
import re
import shutil
import socket
import statistics
import struct
import subprocess
import sys
import tempfile
import textwrap
import threading
import time

if __name__ == "__main__":
    sys.dont_write_bytecode = True
    sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import rig as rigmod  # noqa: E402
from rig import REPO, Gone, KnownBug, Skip, static  # noqa: E402

# a rig of its own, never beside another: "alone" keeps these checks out
# of every run but `tools/rig/run --cpu`.
# appearance.ambientFps is held at 5, the rate the default (20) has on a
# quiet machine. Left to itself the ambient tick follows the machine's
# load (services/Pulse.qml), and in a rig that load is the rig's own
# drawing in software and whatever else the machine is doing: the idle
# desktop then woke 45 to 85 times a second from one run to the next.
# plant.tempWarn is out of reach for the same reason: a busy laptop goes
# over the real limit for a moment now and then, and each time the bar's
# core fades to its scram look and back, at the full rate, and as that
# starts every surface of the shell commits once (START, below).
RIG = {"group": "cpu", "alone": True, "timeout": 180, "config": {"appearance": {"ambientFps": 5}, "plant": {"tempWarn": 500}}}

BASELINE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cpu_baseline.json")
BASELINE_REL = os.path.relpath(BASELINE, REPO)

# under this much of one CPU, in per cent, a thread did nothing (a
# twentieth of a per cent is a millisecond in two seconds)
ZERO = 0.05
# The rest of the machine at work while a state is measured, in per cent
# of one CPU. Up to QUIET the measurement may be recorded as a baseline:
# over it the clock runs faster, and the same work takes a third less
# time. Over BUSY (three CPUs in eight) nothing is failed, only skipped.
# Between the two the work done and the wakeups hold (two busy loops
# beside the rig added a twelfth to the work, nothing to the wakeups).
QUIET = 100.0
BUSY = 100.0 * max(1, (os.cpu_count() or 4) * 3 // 8)
# how long the commits of a state are counted for, in seconds
COMMIT_SECONDS = 3.0
# and once more, for this long, where that failed (counted)
LOOK_AGAIN = 10.0
# The surfaces that draw once and then stay as they are. While the shell
# comes up they commit again and again: sway sends every layer surface its
# size anew as another comes up, and Qt draws every window of a process
# again as an animation starts in one. The start is over once they have been
# quiet for START_QUIET seconds; START_LIMIT is the longest it is waited for.
START = ("criticality-exclusion", "criticality-wallpaper")
START_QUIET = 3.0
START_LIMIT = 20.0
CLASSES = ("gui", "render", "llvmpipe", "other")
# what is kept of a state: the median of each over its windows
NUMBERS = CLASSES + ("shell", "sway", "wake", "rest", "work")
# and what else a measurement holds, kept in the history beside those
MORE = ("gui_avg", "gui_max", "work_avg", "work_max", "growth", "processes")
# the kinds of tolerance the baseline has (its "about" says what each is)
TOLERANCES = ("gui", "work", "avg", "wake", "budget", "growth")
# how many runs in a row a state recorded over its budget has to be under
# it before the check says XPASS: one quiet run is not the overrun gone
IN_A_ROW = 3
TICK = os.sysconf("SC_CLK_TCK")
RUN_ID = time.strftime("%Y%m%d-%H%M%S") + "-%d" % os.getpid()


# ---- the machine ------------------------------------------------------

def _read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def power_source():
    """"mains" or "battery": a mains supply that is online, else a battery
    that is discharging. A machine with neither is on mains."""
    base = "/sys/class/power_supply"
    try:
        names = sorted(os.listdir(base))
    except OSError:
        return "mains"
    mains = [n for n in names if _read(os.path.join(base, n, "type")) == "Mains"]
    if mains:
        return "mains" if any(_read(os.path.join(base, n, "online")) == "1" for n in mains) else "battery"
    return "battery" if any(_read(os.path.join(base, n, "status")) == "Discharging" for n in names) else "mains"


def machine():
    """What the numbers depend on, as far as it can be read."""
    cpu = ""
    try:
        with open("/proc/cpuinfo") as f:
            for line in f:
                if line.startswith("model name"):
                    cpu = line.split(":", 1)[1].strip()
                    break
    except OSError:
        pass
    freq = "/sys/devices/system/cpu/cpu0/cpufreq/"
    return {
        "model": _read("/sys/class/dmi/id/product_name") or "unknown",
        "cpu": cpu or "unknown",
        "cpus": os.cpu_count() or 0,
        "power": power_source(),
        "governor": _read(freq + "scaling_governor"),
        "epp": _read(freq + "energy_performance_preference"),
        "platform_profile": _read("/sys/firmware/acpi/platform_profile"),
    }


def machine_of(m):
    return "%s, %s, %d CPUs" % (m["model"], m["cpu"], m["cpus"])


def profile_of(m):
    """The name a run is recorded and compared under, like with like: the
    machine, then its power source and governor."""
    governor = "/".join(v for v in (m["governor"], m["epp"]) if v) or "no governor"
    return "%s, on %s, %s" % (machine_of(m), m["power"], governor)


MACHINE = machine()
PROFILE = profile_of(MACHINE)


# ---- the baseline ------------------------------------------------------

def _is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def _dict(value):
    return value if isinstance(value, dict) else {}


def _faults(data):
    """What is wrong with the shape of a baseline, as lines: only what
    the code below would trip over (the static check says the rest)."""
    if not isinstance(data, dict) or not isinstance(data.get("budgets"), dict):
        return ["it has no \"budgets\""]
    out = []
    for kind in TOLERANCES:
        t = _dict(data.get("tolerance")).get(kind)
        if not isinstance(t, dict) or not all(_is_number(t.get(k)) and t[k] >= 0 for k in ("points", "ratio")):
            out.append("tolerance.%s wants \"points\" and \"ratio\", both numbers" % kind)
            continue
        if not isinstance(t.get("states", {}), dict):
            out.append("tolerance.%s.states is not {state: ratio}" % kind)
            continue
        for name, own in t.get("states", {}).items():
            # a ratio, or {"points": .., "ratio": ..} with either
            if not (_is_number(own) or (isinstance(own, dict) and own and all(k in ("points", "ratio") and _is_number(v) for k, v in own.items()))):
                out.append("tolerance.%s.states.%s is neither a ratio nor {\"points\", \"ratio\"}" % (kind, name))
    for key in ("growth", "commits", "recorded"):
        if not isinstance(data.get(key, {}), dict):
            out.append("\"%s\" is not an object" % key)
    return out


def load_baseline(path=None):
    """(the baseline, "") or ({}, what is wrong with it). Read as the file
    is loaded, by every runner: it must be cheap and must not raise."""
    try:
        with open(path or BASELINE) as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        return {}, "%s can't be read: %s" % (BASELINE_REL, e)
    faults = _faults(data)
    if faults:
        return {}, "%s: %s" % (BASELINE_REL, "; ".join(faults))
    return data, ""


BASE, BROKEN = load_baseline()


def tolerance(kind, value, name=""):
    """How far over a recorded number a run may be before it counts as
    worse: so many points, or so much of the number, whichever is more.
    A state can have a ratio of its own ("states"; or points, or both,
    as {"points", "ratio"}), where what it does comes in bursts. It never
    raises, whatever the file holds: every runner loads this module."""
    t = _dict(_dict(BASE.get("tolerance")).get(kind))
    own = _dict(t.get("states")).get(name)
    own = own if isinstance(own, dict) else {"ratio": own} if _is_number(own) else {}

    def of(key):
        v = own.get(key, t.get(key))
        return float(v) if _is_number(v) else 0.0
    return max(of("points"), of("ratio") * value)


def budget_of(name):
    b = _dict(BASE.get("budgets")).get(name)
    return float(b) if _is_number(b) else None


def growth_budget_of(name):
    """How many times the work of its first window a state's late windows
    may be (the assistant's reply), or None for a state with no such
    budget."""
    b = _dict(BASE.get("growth")).get(name)
    return float(b) if _is_number(b) else None


def recorded_of(name, profile=None):
    """What this machine measured in that state on this power source and
    governor when the baseline was recorded, or None."""
    states = _dict(_dict(_dict(BASE.get("recorded")).get(profile or PROFILE)).get("states"))
    r = states.get(name)
    return r if isinstance(r, dict) and _is_number(r.get("gui")) else None


def kin_of(name):
    """(what was recorded, under which profile): for this very profile,
    else for this machine on another power source or governor. The work
    done and the wakeups are the same there; the time is not."""
    if recorded_of(name):
        return recorded_of(name), PROFILE
    for profile in _dict(BASE.get("recorded")):
        if profile.startswith(machine_of(MACHINE) + ",") and recorded_of(name, profile):
            return recorded_of(name, profile), profile
    return None, ""


def held_of(name, key):
    """What this machine recorded for one of a state's steady numbers
    (its "work", "work_avg", "wake", "growth", or what it follows): on
    this power source and governor where that record has it, else on
    another. So a record made before a number was kept does not switch
    its rule off where a later record of the same machine has it."""
    profiles = [PROFILE] + [p for p in _dict(BASE.get("recorded")) if p != PROFILE and p.startswith(machine_of(MACHINE) + ",")]
    for profile in profiles:
        r = recorded_of(name, profile)
        if r is not None and _is_number(r.get(key)):
            return r[key]
    return None


def over(value, budget):
    return value > (budget if budget > 0 else ZERO)


def worst_of(rec):
    """The most a state took in the runs it was recorded from ("most";
    its median where an older record has none): what decides whether it
    is marked as an overrun."""
    return rec["most"] if _is_number(rec.get("most")) else rec["gui"]


# ---- sampling ----------------------------------------------------------

def _thread_ns(pid, tid):
    """A thread's time on a CPU so far, in nanoseconds."""
    try:
        with open("/proc/%d/task/%d/schedstat" % (pid, tid)) as f:
            return int(f.read().split()[0])
    except (OSError, ValueError, IndexError):
        pass
    with open("/proc/%d/task/%d/stat" % (pid, tid)) as f:
        fields = f.read().rsplit(")", 1)[1].split()
    return (int(fields[11]) + int(fields[12])) * 1000000000 // TICK


def _class(pid, tid):
    """Which kind of thread: told by its id (the GUI thread is the task
    whose id is the process's; its name is the wrapper's, and a dozen
    workers carry the same) or by Qt's and Mesa's names."""
    if tid == pid:
        return "gui"
    name = _read("/proc/%d/task/%d/comm" % (pid, tid))
    if name.startswith("QSGRenderThread"):
        return "render"
    if name.startswith("llvmpipe"):
        return "llvmpipe"
    return "other"


def _process_ticks(pid):
    try:
        with open("/proc/%d/stat" % pid) as f:
            fields = f.read().rsplit(")", 1)[1].split()
        # its own time, and that of the children it has waited for (a
        # command the shell ran and that is gone again)
        return sum(int(fields[i]) for i in (11, 12, 13, 14))
    except (OSError, ValueError, IndexError):
        return 0


def _machine_ticks():
    with open("/proc/stat") as f:
        v = [int(x) for x in f.readline().split()[1:9]]
    # user, nice, system, irq, softirq, steal (not idle, not iowait)
    return v[0] + v[1] + v[2] + v[5] + v[6] + v[7]


def _wakeups(pid):
    try:
        with open("/proc/%d/task/%d/status" % (pid, pid)) as f:
            for line in f:
                if line.startswith("voluntary_ctxt_switches"):
                    return int(line.split()[1])
    except (OSError, ValueError, IndexError):
        pass
    return 0


class Work:
    """Counts the instructions a thread retires in user space, through
    perf_event_open (the kernel allows that of one's own processes while
    kernel.perf_event_paranoid is 2 or less). It is the steady measure:
    the same work is the same count at any clock frequency and on either
    kind of core, where the time it takes on battery swings by half with
    the governor. Where the counter cannot be had, read() gives None and
    the checks go by time alone."""

    SYSCALL = {"x86_64": 298, "aarch64": 241}.get(platform.machine())

    def __init__(self, tid):
        self.fds = []
        if self.SYSCALL is None:
            return
        # a machine with two kinds of core has a counter for each
        kinds = [int(t) for t in (_read("/sys/bus/event_source/devices/%s/type" % n) for n in ("cpu_core", "cpu_atom")) if t.isdigit()] or [None]
        try:
            import ctypes
            libc = ctypes.CDLL(None, use_errno=True)
            for kind in kinds:
                # struct perf_event_attr, its first 64 bytes: type
                # PERF_TYPE_HARDWARE (0), size, config
                # PERF_COUNT_HW_INSTRUCTIONS (1) with the kind of core in
                # the upper half, and the flags exclude_kernel, exclude_hv
                attr = struct.pack("IIQQQQQIIQ", 0, 64, 1 | ((kind or 0) << 32), 0, 0, 0, (1 << 5) | (1 << 6), 0, 0, 0)
                fd = libc.syscall(self.SYSCALL, ctypes.create_string_buffer(attr, len(attr)), tid, -1, -1, 0)
                if fd < 0:
                    raise OSError(ctypes.get_errno(), "perf_event_open")
                self.fds.append(fd)
        except (OSError, AttributeError, ValueError):
            self.close()

    def read(self):
        if not self.fds:
            return None
        try:
            return sum(struct.unpack("Q", os.read(fd, 8))[0] for fd in self.fds)
        except (OSError, struct.error):
            return None

    def close(self):
        for fd in self.fds:
            try:
                os.close(fd)
            except OSError:
                pass
        self.fds = []


def sway_pid(rig):
    p = rig.procs.get("sway")
    if p is not None:
        return p.pid
    for pid in rigmod.pids_of(rig.run_dir):
        if _read("/proc/%d/comm" % pid) == "sway":
            return pid
    raise rigmod.RigError("no sway among the rig's processes")


class Sampler:
    """Reads the shell's threads, sway and the whole machine, twice."""

    def __init__(self, rig):
        self.shell = rig.shell_pid()
        self.sway = sway_pid(rig)
        # everything of the rig (the shell's helpers, the fake claude):
        # what is left of the machine's work is somebody else's
        self.ours = sorted(set(rigmod.pids_of(rig.run_dir)) | {self.shell, self.sway})
        self.kind = {}
        self.work = Work(self.shell)

    def _threads(self, pid):
        out = {}
        try:
            tids = os.listdir("/proc/%d/task" % pid)
        except OSError:
            return out
        for name in tids:
            try:
                out[int(name)] = _thread_ns(pid, int(name))
            except (OSError, ValueError, IndexError):
                # (it ended between the listing and the read)
                pass
        return out

    def read(self):
        return {"at": time.monotonic(), "shell": self._threads(self.shell), "sway": self._threads(self.sway), "work": self.work.read(),
                "wake": _wakeups(self.shell), "machine": _machine_ticks(), "ours": sum(_process_ticks(p) for p in self.ours)}

    def window(self, seconds):
        """One window: per cent of one CPU for each kind of thread of the
        shell, for the whole of it, for sway, and for the rest of the
        machine; the GUI thread's wakeups a second, and its work in
        millions of instructions a second (None without the counter)."""
        a = self.read()
        time.sleep(seconds)
        b = self.read()
        dt = b["at"] - a["at"]
        out = {k: 0.0 for k in CLASSES}
        for tid, ns in b["shell"].items():
            if tid not in self.kind:
                self.kind[tid] = _class(self.shell, tid)
            # a thread that was not there at the start began at nought
            out[self.kind[tid]] += (ns - a["shell"].get(tid, 0)) / 1e9 / dt * 100
        out["shell"] = sum(out[k] for k in CLASSES)
        out["sway"] = sum(ns - a["sway"].get(tid, 0) for tid, ns in b["sway"].items()) / 1e9 / dt * 100
        out["wake"] = (b["wake"] - a["wake"]) / dt
        out["work"] = None if a["work"] is None or b["work"] is None else (b["work"] - a["work"]) / dt / 1e6
        out["rest"] = max(0.0, ((b["machine"] - a["machine"]) - (b["ours"] - a["ours"])) / TICK / dt * 100)
        return out


def other_rigs(rig=None):
    """The scratch dirs of other rigs that are up (anything that carries a
    rig's XDG_RUNTIME_DIR but this one's; every rig, with none given).
    Only read, never touched."""
    mine = rig.run_dir if rig is not None else None
    found = set()
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        try:
            with open("/proc/%s/environ" % name, "rb") as f:
                env = f.read()
        except OSError:
            continue
        for part in env.split(b"\0"):
            if part.startswith(b"XDG_RUNTIME_DIR=") and b"/crit-rig-" in part:
                d = part[len(b"XDG_RUNTIME_DIR="):].decode("utf-8", "replace")
                if d != mine:
                    found.add(os.path.dirname(d))
    return sorted(found)


def _processes():
    """How many processes the machine has: what the processes window
    lists, so what its work follows."""
    try:
        return sum(1 for name in os.listdir("/proc") if name.isdigit())
    except OSError:
        return 0


# what a state's scene has to tell its driver or the sampler, by rig: the
# title of the window to resize, when the reply began
_scene = {}


def scene_facts(rig):
    return _scene.setdefault(rig.dir, {})


def _sleep_to(at):
    time.sleep(max(0.0, at - time.monotonic()))


def _driven(driver, rig, stop, tally):
    """Run a state's driver in its thread; what ends it is written down,
    not lost with the thread."""
    try:
        driver(rig, stop, tally)
    except Exception as e:
        tally["error"] = "%s: %s" % (type(e).__name__, e)


def measure(rig, state):
    """The state's windows, and of each number in NUMBERS the median over
    them: "gui", "render", "llvmpipe", "other", "shell", "sway", "wake",
    "rest" (what the rest of the machine took), "work" (None without the
    counter). Beside those: "windows" and "work_windows", the GUI share
    and the work of each window; "gui_avg", "gui_max", "work_avg",
    "work_max", the average and the most over the windows (what a median
    hides); "busy", the rest of the machine was too much at work for this
    to be judged; "processes", how many the machine had; and for a state
    read at two points (State.early), "early", the numbers of its first
    window, and "growth", how many times that window's work the judged
    ones did.

    A state's driver (State.during) runs from before the pause to the
    last window, so nothing of its start falls into a window; if it
    stopped or fell behind, the state was not what it says and this
    raises."""
    sampler = Sampler(rig)
    stop = threading.Event()
    tally = {"count": 0, "error": ""}
    worker = None
    early = None
    if state.during:
        worker = threading.Thread(target=_driven, args=(state.during, rig, stop, tally), daemon=True)
        worker.start()
    try:
        if state.early is None:
            time.sleep(state.settle)
        else:
            began = scene_facts(rig)["began"]
            _sleep_to(began + state.early)
            early = sampler.window(state.seconds)
            _sleep_to(began + state.late)
            late = time.monotonic() - began
            assert late < state.late + 3, "%s: its judged windows began %.1f s in, not %g: the machine is too slow for this to say anything" % (
                state.name, late, state.late)
        done, start = tally["count"], time.monotonic()
        rows = [sampler.window(state.seconds) for _ in range(state.windows)]
        done, spent = tally["count"] - done, time.monotonic() - start
        alive = worker is None or worker.is_alive()
    finally:
        stop.set()
        if worker is not None:
            worker.join(20)
        sampler.work.close()
    if worker is not None:
        assert alive and not tally["error"], "%s: its driver stopped before the windows were over (%s), so what was measured is not this state" % (
            state.name, tally["error"] or "it returned")
        assert done >= 0.8 * state.rate * spent, "%s: its driver did %d steps in %.1f s where %g a second were wanted, so what was measured is not this state" % (
            state.name, done, spent, state.rate)
    got = {k: None if any(r[k] is None for r in rows) else statistics.median(r[k] for r in rows) for k in NUMBERS}
    got["windows"] = [round(r["gui"], 3) for r in rows]
    got["gui_avg"] = statistics.fmean(r["gui"] for r in rows)
    got["gui_max"] = max(r["gui"] for r in rows)
    counted = got["work"] is not None
    got["work_windows"] = [round(r["work"], 2) for r in rows] if counted else None
    got["work_avg"] = statistics.fmean(r["work"] for r in rows) if counted else None
    got["work_max"] = max(r["work"] for r in rows) if counted else None
    got["busy"] = got["rest"] > BUSY
    got["processes"] = _processes()
    got["early"] = None
    got["growth"] = None
    if early is not None:
        got["early"] = {k: None if early[k] is None else round(early[k], 3) for k in ("gui", "work", "wake")}
        # by the work where it is counted, else by the time
        key = "work" if counted and early["work"] else "gui"
        got["growth"] = got[key] / early[key] if early[key] else None
    return got


# ---- the verdict -------------------------------------------------------

# status: PASS, XFAIL, XPASS, FAIL or SKIP. text: the line the runner
# prints (short where nothing is wrong, the whole story where something
# is). word: the table's verdict. better: what came in under the record.
# kinds: of a FAIL, which rules it broke ("work", "avg", "wake", "gui",
# "growth", "draws", "budget")
Verdict = collections.namedtuple("Verdict", "status text word better kinds", defaults=(frozenset(),))


def verdict(state, got, earlier=()):
    """What a measurement says, as a Verdict:

    PASS   within its budget (or at it: a run may read over an unmarked
           budget by tolerance.budget) and no worse than recorded. Its
           text says where it came in better than recorded, and where it
           is under a budget it is recorded over
    XFAIL  over its budget, as recorded ("overrun"), and no worse
    XPASS  under its budget where an overrun is recorded, in this run and
           the IN_A_ROW - 1 before it (earlier: the state's lines of the
           runs since its record, oldest first: earlier_of)
    FAIL   more work than recorded, typically or on average; more
           wakeups, in a state held to them; over its budget with no
           overrun recorded, or further over than the worst run it was
           recorded from; something drawing with the screens off
    SKIP   not judged: the machine was busy, or the state is over its
           budget and nothing is recorded for this machine, power source
           and governor to say whether that is new"""
    name = state.name
    budget = budget_of(name)
    if budget is None:
        return Verdict("FAIL", "%s has no budget for %s" % (BASELINE_REL, name), "FAIL", [])
    rec = recorded_of(name)
    # the steady numbers, from whichever record of this machine has them
    was = {key: held_of(name, key) for key in ("work", "work_avg", "wake", "growth", state.follows) if key}
    gui, work, wake = got["gui"], got["work"], got["wake"]
    known, better, kinds = [], [], set()
    unjudged, word, gone, under = "", "PASS", False, ""

    class Wrong(list):
        """What is wrong, each with the rule it broke."""

        def add(self, kind, text):
            kinds.add(kind)
            self.append(text)
    wrong = Wrong()
    said = "GUI %.2f/%g" % (gui, budget)

    # what holds on any machine: nothing draws while the screens are off
    if state.off:
        drawn = got["render"] + got["llvmpipe"]
        if drawn > ZERO:
            wrong.add("draws", "something draws with the screens off: the render threads took %.2f%%" % drawn)
        if got["sway"] > ZERO:
            wrong.add("draws", "the compositor works with the screens off: %.2f%%" % got["sway"])

    # worse than recorded, by the steady measures: the typical window,
    if work is not None and was["work"] is not None:
        room = tolerance("work", was["work"], name)
        if work > was["work"] + room:
            # (with its quietest window as recorded, what raised the median
            # came and went within the measurement: "uneven", which has to
            # hold a third time, as a burst has: _again)
            quietest = min(got.get("work_windows") or [work])
            wrong.add("work" if quietest > was["work"] + room else "uneven",
                      "the GUI thread does more work than recorded: %.1f M instructions/s against %.1f (at most %.1f)" % (
                          work, was["work"], was["work"] + room))
        elif work < was["work"] - room:
            better.append("work %.1f against the %.1f recorded" % (work, was["work"]))
    # all the windows together (what comes in bursts a median leaves out),
    if got.get("work_avg") is not None and was["work_avg"] is not None:
        most = was["work_avg"] + tolerance("avg", was["work_avg"], name)
        if got["work_avg"] > most:
            wrong.add("avg", "the GUI thread does more work in bursts than recorded: over all its windows it averages %.1f M instructions/s against "
                             "%.1f (at most %.1f), and the heaviest window did %.1f" % (got["work_avg"], was["work_avg"], most, got["work_max"]))
    elif work is None and rec and _is_number(rec.get("gui_avg")):
        # (no instruction counter: by the time, against the same profile)
        most = rec["gui_avg"] + tolerance("gui", rec["gui_avg"], name)
        if got["gui_avg"] > most:
            wrong.add("avg", "the GUI thread takes more time in bursts than recorded: over all its windows it averages %.2f%% against %.2f%% "
                             "(at most %.2f%%), and the heaviest window took %.2f%%" % (got["gui_avg"], rec["gui_avg"], most, got["gui_max"]))
    # and the wakeups, of a state where nothing should move
    if state.wakes and was["wake"] is not None:
        room = tolerance("wake", was["wake"], name)
        if wake > was["wake"] + room:
            wrong.add("wake", "it should be %s, and the GUI thread wakes %.0f times a second (recorded %.0f, at most %.0f)" % (
                "still" if state.still else "at rest", wake, was["wake"], was["wake"] + room))
        elif wake < was["wake"] - room:
            better.append("%.0f wakeups/s against the %.0f recorded" % (wake, was["wake"]))

    # the budget, in time
    if over(gui, budget):
        if rec is None:
            unjudged = "GUI %.2f%% is over its budget of %g%%, and nothing is recorded for this state on this machine, power source and governor " \
                       "(%s) to say if that is new: run --cpu three times, then `check_cpu.py record`" % (gui, budget, PROFILE)
        elif rec.get("overrun"):
            # (from the worst of the runs it was recorded from, not their
            # median: time comes at two levels on a machine with two kinds
            # of core, and a run the record was made from has to pass it)
            worst = worst_of(rec)
            most = worst + tolerance("gui", worst, name)
            said += " (recorded up to %.2f, fails over %.2f)" % (worst, most)
            if gui > most:
                wrong.add("gui", "GUI %.2f%% against a budget of %g%%: worse than the overrun recorded, %.2f%% (at most %.2f%%)" % (
                    gui, budget, worst, most))
            else:
                known.append("GUI")
        else:
            # no overrun is recorded, so over the budget fails; a run may
            # read a little over a budget the state is right at
            most = budget + tolerance("budget", budget, name)
            if gui > most:
                wrong.add("budget", "GUI %.2f%% is over its budget of %g%% (a run may read up to %.2f%%), and no overrun is recorded for it: it "
                                    "measured %.2f%% when recorded" % (gui, budget, most, rec["gui"]))
            else:
                word = "PASS at its budget"
                said += " (at its budget)"
    elif rec is not None and rec.get("overrun"):
        before = [e["gui"] for e in earlier if _is_number(e.get("gui"))][-(IN_A_ROW - 1):]
        if len(before) == IN_A_ROW - 1 and not any(over(g, budget) for g in before):
            gone = True
        else:
            # (not "better" yet: a state at its budget is under it every
            # other run)
            word = "PASS under its budget"
            under = " (under its budget: %.2f recorded as an overrun, XPASS after %d runs in a row)" % (worst_of(rec), IN_A_ROW)
    if rec is not None and rec.get("overrun") and over(gui, budget) and not wrong:
        # still over, but well under what was recorded, this run and the
        # ones before: time is noise, so one run does not say it
        last = [e["gui"] for e in earlier if _is_number(e.get("gui"))][-(IN_A_ROW - 1):] + [gui]
        if len(last) == IN_A_ROW and max(last) < rec["gui"] - max(0.1, 0.25 * rec["gui"]):
            better.append("GUI under %.2f%% in %d runs in a row, against the %.2f%% recorded" % (max(last), IN_A_ROW, rec["gui"]))
    said += under + "  work %s  wake %.0f" % ("%.1f" % work if work is not None else "-", wake)

    # a state read at two points: how much more its late windows cost
    limit, growth = growth_budget_of(name), got.get("growth")
    if limit is not None and growth is not None:
        said += "  grows x%.1f/%g" % (growth, limit)
        grew = was["growth"]
        if growth > limit:
            if grew is None:
                unjudged = unjudged or "its work grows %.1f times over from the first window to the judged ones (budget %g), and no growth is " \
                                       "recorded for this machine to say if that is new: run --cpu three times, then `check_cpu.py record`" % (growth, limit)
            elif grew <= limit:
                wrong.add("growth", "its work grows %.1f times over from the first window to the judged ones, over its budget of %g, and no such "
                                    "overrun is recorded: it was %.1f" % (growth, limit, grew))
            elif growth > grew + tolerance("growth", grew, name):
                wrong.add("growth", "its work grows %.1f times over from the first window to the judged ones: worse than the %.1f recorded (at most "
                                    "%.1f)" % (growth, grew, grew + tolerance("growth", grew, name)))
            else:
                known.append("growth")
        elif grew is not None and grew > limit:
            better.append("its work grows %.1f times over, under its budget of %g (recorded %.1f)" % (growth, limit, grew))

    if wrong:
        if got["busy"]:
            return Verdict("SKIP", "the machine was busy (the rest of it took %.0f%% of a CPU), so this is not judged: %s" % (got["rest"], "; ".join(wrong)),
                           "SKIP busy machine", better)
        count = state.follows and got.get(state.follows)
        if count and was[state.follows] is not None and count > 1.25 * was[state.follows]:
            # (the processes window lists the real machine's processes)
            return Verdict("SKIP", "not judged: the machine has %d %s against %d when this was recorded, and this state's work follows them: %s" % (
                count, state.follows, was[state.follows], "; ".join(wrong)), "SKIP more " + state.follows, better)
        return Verdict("FAIL", "; ".join(wrong) + " [%s]" % said, "FAIL", better, frozenset(kinds))
    if unjudged:
        return Verdict("SKIP", unjudged + " [%s]" % said, "SKIP nothing recorded", better)
    if known:
        return Verdict("XFAIL", said + (";  better than recorded: " + "; ".join(better) if better else ""),
                       "XFAIL known, better" if better else "XFAIL known overrun", better)
    if gone:
        return Verdict("XPASS", "%s: under its budget in %d runs in a row, where %.2f%% is recorded as an overrun. Make three fresh runs of this tree, "
                                "then record again: python3 %s record" % (said, IN_A_ROW, worst_of(rec), os.path.relpath(__file__, REPO)),
                       "XPASS under budget x%d" % IN_A_ROW, better)
    if better:
        return Verdict("PASS", said + ";  better than recorded: " + "; ".join(better), "PASS, better: record", better)
    return Verdict("PASS", said, word, better)


def mark_of(name):
    """What `--list` says of a state with an overrun recorded on this
    machine: (reason, True), or None. Always "racy": a pass of such a
    check is not the overrun gone (one quiet run can bring a state under
    its budget), so the check says XPASS itself, from the history."""
    budget = budget_of(name)
    rec, profile = kin_of(name)
    if budget is None or rec is None:
        return None
    marks = []
    if rec.get("overrun") and over(worst_of(rec), budget):
        marks.append("GUI %.2f%% against a budget of %g%%" % (worst_of(rec), budget))
    if rec.get("growth_overrun") and growth_budget_of(name) is not None and _is_number(rec.get("growth")):
        marks.append("its work grows %.1f times over against a budget of %g" % (rec["growth"], growth_budget_of(name)))
    if not marks:
        return None
    return ("%s: %s is recorded over its budget (%s) on %s" % (BASELINE_REL, name, "; ".join(marks), profile), True)


# ---- history -----------------------------------------------------------

_tree = {}


def tree_facts():
    """The commit this tree is at, and whether it has changes on top. The
    baseline does not count as a change: it is what a run is judged by,
    not what is measured, and `record` rewrites it between runs."""
    if not _tree:
        def git(*args):
            try:
                return subprocess.run(["git", "-C", REPO] + list(args), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                      stderr=subprocess.DEVNULL, text=True, timeout=20).stdout
            except (OSError, subprocess.TimeoutExpired):
                return ""
        changes = git("status", "--porcelain", "--", ".", ":(exclude)" + BASELINE_REL)
        _tree.update({"tree": REPO, "commit": git("rev-parse", "--short", "HEAD").strip(), "dirty": bool(changes.strip())})
    return _tree


def history_path():
    return os.path.join(rigmod.cache_dir(), "cpu-history.jsonl")


@contextlib.contextmanager
def _history_lock():
    with open(history_path() + ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def append_history(entry):
    """One line a state a run, as it is measured: an interrupted run keeps
    what it had. Shared by every tree, so each line says which."""
    line = dict(entry, run=RUN_ID, at=time.strftime("%Y-%m-%dT%H:%M:%S"), profile=PROFILE, machine=MACHINE,
                load=float((_read("/proc/loadavg").split() or ["0"])[0]), **tree_facts())
    try:
        path = history_path()
        with _history_lock():
            # (kept from growing for ever: the older half goes at 8 MB)
            if os.path.exists(path) and os.path.getsize(path) > 8 * 1024 * 1024:
                with open(path) as f:
                    lines = f.readlines()
                with open(path + ".tmp", "w") as f:
                    f.writelines(lines[len(lines) // 2:])
                os.replace(path + ".tmp", path)
            with open(path, "a") as f:
                f.write(json.dumps(line, sort_keys=True) + "\n")
    except OSError:
        pass


def read_history(profile=None, tree=None):
    """The lines kept, oldest first; for one profile, and of one tree,
    when given."""
    out = []
    try:
        with open(history_path()) as f:
            for line in f:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                if isinstance(e, dict) and (profile is None or e.get("profile") == profile) and (tree is None or e.get("tree") == tree):
                    out.append(e)
    except OSError:
        pass
    return out


def runs_of(entries, kind="cpu"):
    """{run id: {state: entry}} in the order the runs were made."""
    runs = {}
    for e in entries:
        if e.get("kind") == kind and "state" in e and "run" in e:
            runs.setdefault(e["run"], {})[e["state"]] = e
    return runs


_before = []


def earlier_runs():
    """The runs of this tree before this one, on this machine and power
    source, oldest first: [{state: entry}]. Another tree's runs are
    another shell's numbers. Read once a run."""
    if not _before:
        _before.append([r for run, r in runs_of(read_history(PROFILE, REPO)).items() if run != RUN_ID])
    return _before[0]


def recorded_from(name):
    """The runs a state's record on this power source was made from (its
    own "from" where it was recorded apart), or []."""
    entry = _dict(_dict(BASE.get("recorded")).get(PROFILE))
    rec = _dict(_dict(entry.get("states")).get(name))
    runs = _dict(rec.get("from")).get("runs") or entry.get("runs")
    return [r for r in runs if isinstance(r, str)] if isinstance(runs, list) else []


def earlier_of(name):
    """A state's lines in the runs made since its record, oldest first:
    what "three runs in a row" counts. The runs a record was made from
    are not runs under it (a state at its budget would be an XPASS on the
    first run after recording: two of its three runs were under), and a
    run id begins with its time, so the later run sorts after. A line
    measured on a busy machine says nothing; one that was not judged for
    want of a record is a measurement like any other."""
    since = max(recorded_from(name), default="")
    return [r[name] for r in earlier_runs() if name in r and str(r[name].get("run", "")) > since and not r[name].get("busy")]


def forget(runs):
    """Take those runs out of the history. Returns how many lines went."""
    path = history_path()
    with _history_lock():
        try:
            with open(path) as f:
                lines = f.readlines()
        except OSError:
            return 0
        kept = []
        for line in lines:
            try:
                if json.loads(line).get("run") in runs:
                    continue
            except (ValueError, AttributeError):
                pass
            kept.append(line)
        with open(path + ".tmp", "w") as f:
            f.writelines(kept)
        os.replace(path + ".tmp", path)
    return len(lines) - len(kept)


# ---- the table ---------------------------------------------------------

# what this run measured: {"state", "got", "v" (its Verdict), "twice"}
ROWS = []
COMMIT_ROWS = []
# the states this run did not judge: (name, why in a few words)
NOT_JUDGED = []


def _num(value, width=6, places=2):
    return "%*.*f" % (width, places, value) if _is_number(value) else "%*s" % (width, "-")


def _width():
    """How wide what is printed may be: the terminal (80 columns where
    there is none: a pipe, a log), or everything with RIG_CPU_WIDE=1."""
    if os.environ.get("RIG_CPU_WIDE") == "1":
        return 1000
    return max(60, shutil.get_terminal_size((80, 24)).columns)


def _say(text, width, indent=""):
    print(textwrap.fill(text, width=min(width, 100), subsequent_indent=indent, break_long_words=False, break_on_hyphens=False))


def _fitted(columns, width):
    """Of [(title, width, rank, cell)], the columns that fit side by
    side: the ones of the highest rank go first, rank 0 never."""
    shown = list(columns)
    while sum(c[1] + 1 for c in shown) - 1 > width and any(c[2] for c in shown):
        shown.remove(max(shown, key=lambda c: c[2]))
    return shown


def _table(width):
    past = earlier_runs()[-10:]

    def before(name, key):
        v = [r[name][key] for r in past if name in r and _is_number(r[name].get(key))]
        return "%.2f x%d" % (statistics.median(v), len(v)) if v else "-"

    def rec(row, key, held=False):
        if held:
            return held_of(row["state"].name, key)
        r = recorded_of(row["state"].name)
        return r.get(key) if r else None

    # (the verdict is the last column and as wide as its words; the ranks
    # say what a narrow terminal does without first)
    columns = [
        ("state", 22, 0, lambda r: "%-22s" % r["state"].name),
        ("GUI %", 6, 0, lambda r: _num(r["got"]["gui"])),
        ("lo..hi", 11, 5, lambda r: "%11s" % ("%.2f..%.2f" % (min(r["got"]["windows"]), max(r["got"]["windows"])))),
        ("budget", 6, 0, lambda r: "%6g" % (budget_of(r["state"].name) or 0)),
        ("record", 6, 1, lambda r: _num(rec(r, "gui"))),
        ("before", 10, 6, lambda r: "%10s" % before(r["state"].name, "gui")),
        ("work", 7, 0, lambda r: _num(r["got"]["work"], 7, 1)),
        ("avg", 7, 3, lambda r: _num(r["got"]["work_avg"], 7, 1)),
        ("record", 7, 2, lambda r: _num(rec(r, "work", True), 7, 1)),
        ("before", 10, 7, lambda r: "%10s" % before(r["state"].name, "work")),
        ("wake/s", 6, 0, lambda r: _num(r["got"]["wake"], 6, 0)),
        ("record", 6, 4, lambda r: _num(rec(r, "wake", True), 6, 0)),
        ("shell", 6, 8, lambda r: _num(r["got"]["shell"], 6, 1)),
        ("sway", 5, 8, lambda r: _num(r["got"]["sway"], 5, 1)),
        ("rest", 5, 8, lambda r: _num(r["got"]["rest"], 5, 0)),
        ("verdict", 23, 0, lambda r: r["v"].word + (" *" if r["twice"] else "")),
    ]
    shown = _fitted(columns, width)
    print(" ".join("%-*s" % (c[1], c[0]) if c[0] in ("state", "verdict") else "%*s" % (c[1], c[0]) for c in shown).rstrip())
    for row in ROWS:
        print(" ".join(c[3](row) for c in shown).rstrip())
    print()
    _say("GUI %: the shell's main thread, in per cent of one CPU, the median of the state's windows; the number with a budget. "
         "work: what that thread did, in millions of instructions a second. wake/s: how often it woke. "
         "*: measured again, since a measurement failed.", width)
    if len(shown) < len(columns):
        _say("Left out for the width: the windows' range (lo..hi), what was recorded (record) and the median of the runs before (before), the work "
             "averaged over all windows (avg), and what the whole shell, sway and the rest of the machine took. A terminal of %d columns shows them, "
             "or RIG_CPU_WIDE=1; all of it is in the history." % (sum(c[1] + 1 for c in columns) - 1), width)
    else:
        _say("lo..hi: the least and the most of the windows. record: what the baseline holds. before: the median of this tree's runs before, and how "
             "many. avg: the work averaged over all the windows. shell, sway: every thread of each, in per cent of one CPU (software drawing in a "
             "rig). rest: what the rest of the machine took meanwhile (over %.0f: not for recording; over %.0f: not judged)." % (QUIET, BUSY), width)


def _so_many(n, what):
    return "%d %s%s" % (n, what, "" if n == 1 else "s")


def _listed(names, most=8):
    names = list(names)
    return ", ".join(names[:most]) + (" and %d more" % (len(names) - most) if len(names) > most else "")


def after_run():
    """The runner calls this when the run is over: the table, and what
    the run comes to. Returns 2, to be the run's exit status where no
    check failed, when a state was not judged: such a run is not a pass."""
    if not ROWS and not COMMIT_ROWS and not NOT_JUDGED:
        return None
    width = _width()
    m = MACHINE
    facts = tree_facts()
    print("\nCPU per state")
    _say("%s, on %s; governor %s, EPP %s, platform profile %s; load %s" % (
        machine_of(m), m["power"], m["governor"] or "-", m["epp"] or "-", m["platform_profile"] or "-", (_read("/proc/loadavg").split() or ["?"])[0]),
        width, "  ")
    _say("tree %s at %s%s; run %s" % (facts["tree"], facts["commit"] or "?", " with changes" if facts["dirty"] else "", RUN_ID), width, "  ")
    _say("history: %s" % history_path(), width, "  ")
    if PROFILE not in _dict(BASE.get("recorded")):
        _say("Nothing is recorded in %s for this machine on this power source and governor: a state over its budget is not judged." % BASELINE_REL, width)
    if ROWS:
        print()
        _table(width)
        twice = [r["state"].name for r in ROWS if r["twice"] and r["v"].status != "FAIL"]
        if twice:
            _say("%s of %d failed a measurement and not the next (*): %s. A state that leans on that will flake one day: "
                 "`check_cpu.py history` shows how often." % (_so_many(len(twice), "state"), len(ROWS), _listed(twice)), width)
        overruns = [r["state"].name for r in ROWS if r["v"].status == "XFAIL"]
        if overruns:
            _say("%s (XFAIL), still to do: %s." % (_so_many(len(overruns), "known overrun"), _listed(overruns, 40)), width)
        better = [r for r in ROWS if r["v"].better]
        if better:
            _say("%s came in better than recorded: %s. To hold that: three fresh runs, then `check_cpu.py record`." % (
                _so_many(len(better), "state"), "; ".join("%s (%s)" % (r["state"].name, "; ".join(r["v"].better)) for r in better[:8])
                + (" and %d more" % (len(better) - 8) if len(better) > 8 else "")), width)
    if COMMIT_ROWS:
        print()
        _say("Commits a second by surface, counted on a second rig (WAYLAND_DEBUG=client); in brackets, what the state is allowed.", width)
        for state, rates, allow, status in COMMIT_ROWS:
            shown = ", ".join("%s %.1f (%g)" % (k, rates[k], allow.get(k, 0)) for k in sorted(rates, key=lambda k: -rates[k]) if rates[k] > 0)
            _say("%-22s %-5s %s" % (state.name, status, shown or "none"), width, " " * 29)
    if NOT_JUDGED:
        why = {}
        for name, reason in NOT_JUDGED:
            why.setdefault(reason, []).append(name)
        print()
        _say("NOT A PASS: %s not judged (%s). Exit status 2 unless a check failed." % (
            _so_many(len(NOT_JUDGED), "state"), "; ".join("%s: %s" % (reason, _listed(names, 6)) for reason, names in why.items())), width)
        return 2
    return None


def before_run(names):
    """The runner calls this before it starts anything, with the names of
    this file's checks in the run. A line back refuses the run: with
    another rig up, nothing --cpu measures would mean anything."""
    if not MEASURING.intersection(names):
        return ""
    others = other_rigs()
    if others:
        return "--cpu runs alone, and another rig is up (%s): beside it the numbers mean nothing. Wait for it, or stop it if it is yours " \
               "(tools/rig/rig.py down DIR), and run again" % ", ".join(others)
    return ""


# ---- commits by surface (WAYLAND_DEBUG=client) -------------------------

# a line of libwayland's protocol log; a request (what the shell sends)
# has "->". The time is wall-clock in new versions, milliseconds in old.
WIRE = re.compile(r"^\[\s*[\d:.]+\]\s*(?:\{[^}]*\}\s*)?(->)?\s*(\w+)#(\d+)\.(\w+)\((.*)\)\s*$")


class Wire:
    """The shell's protocol log, read as it grows: which wl_surface is
    which (a layer surface by its namespace, a window by its title, the
    lock, a popup), and how often each commits."""

    def __init__(self, path):
        self.path = path
        self.pos = 0
        self.tail = b""
        self.name = {}
        self.role = {}
        self.counts = {}
        # whether the shell's start came to an end; None before it was
        # waited for (start_over)
        self.started = None

    def label(self, surface):
        return self.name.get(surface, "a surface with no role")

    def feed(self, line):
        m = WIRE.match(line)
        if not m or not m.group(1):
            return
        kind, oid, call, args = m.group(2), int(m.group(3)), m.group(4), m.group(5)
        if kind == "wl_surface":
            if call == "commit":
                self.counts[self.label(oid)] = self.counts.get(self.label(oid), 0) + 1
            elif call == "destroy":
                # (ids are used again)
                self.name.pop(oid, None)
        elif kind == "zwlr_layer_shell_v1" and call == "get_layer_surface":
            a = re.match(r'new id zwlr_layer_surface_v1#\d+, wl_surface#(\d+), .*, "([^"]*)"', args)
            if a:
                # several windows can share a namespace: they are added up
                self.name[int(a.group(1))] = a.group(2)
        elif kind == "xdg_wm_base" and call == "get_xdg_surface":
            a = re.match(r"new id xdg_surface#(\d+), wl_surface#(\d+)", args)
            if a:
                self.role[("xdg_surface", int(a.group(1)))] = int(a.group(2))
                self.name[int(a.group(2))] = "a window"
        elif kind == "xdg_surface" and call == "get_toplevel":
            a = re.match(r"new id xdg_toplevel#(\d+)", args)
            if a and ("xdg_surface", oid) in self.role:
                self.role[("xdg_toplevel", int(a.group(1)))] = self.role[("xdg_surface", oid)]
        elif kind == "xdg_surface" and call == "get_popup":
            if ("xdg_surface", oid) in self.role:
                self.name[self.role[("xdg_surface", oid)]] = "a popup"
        elif kind == "xdg_toplevel" and call == "set_title":
            if ("xdg_toplevel", oid) in self.role:
                self.name[self.role[("xdg_toplevel", oid)]] = "window " + args.strip('"')
        elif kind == "ext_session_lock_v1" and call == "get_lock_surface":
            a = re.match(r"new id ext_session_lock_surface_v1#\d+, wl_surface#(\d+)", args)
            if a:
                self.name[int(a.group(1))] = "the lock"
        elif kind == "wl_subcompositor" and call == "get_subsurface":
            a = re.match(r"new id wl_subsurface#\d+, wl_surface#(\d+), wl_surface#(\d+)", args)
            if a:
                self.name[int(a.group(1))] = self.label(int(a.group(2)))

    def read_to(self, end):
        """Take the log in up to that byte; returns the commits by surface
        in what was new."""
        self.counts = {}
        if end > self.pos:
            with open(self.path, "rb") as f:
                f.seek(self.pos)
                data = self.tail + f.read(end - self.pos)
            self.pos = end
            lines = data.split(b"\n")
            self.tail = lines.pop()
            for raw in lines:
                self.feed(raw.decode("utf-8", "replace"))
        return dict(self.counts)


def start_over(wire, now=time.monotonic, sleep=time.sleep):
    """Wait, once a shell, until its start is over (START): on a busy
    machine the last of it came five seconds in, inside a state's window.
    A surface that never stops is not waited for past START_LIMIT, and is
    then counted like any other. Returns whether it did stop."""
    if wire.started is None:
        began = quiet = now()
        while wire.started is None:
            counts = wire.read_to(os.path.getsize(wire.path))
            if any(counts.get(s) for s in START):
                quiet = now()
            if now() - quiet >= START_QUIET:
                wire.started = True
            elif now() - began >= START_LIMIT:
                wire.started = False
            else:
                sleep(0.1)
    return wire.started


def counted(name, wire, now=time.monotonic, sleep=time.sleep):
    """(rates, status, text): the commits of the state that is up. A
    failure has to hold, as the CPU's do: it is counted again, and longer,
    so what happened once is gone and what comes back every ten seconds or
    oftener is there again."""
    def look(seconds):
        wire.read_to(os.path.getsize(wire.path))
        began = now()
        sleep(seconds)
        counts = wire.read_to(os.path.getsize(wire.path))
        took = now() - began
        rates = {k: round(v / took, 2) for k, v in counts.items()}
        return (rates,) + commit_verdict(name, rates, took)
    rates, status, text = look(COMMIT_SECONDS)
    if status != "FAIL":
        return rates, status, text
    first = text
    rates, status, text = look(LOOK_AGAIN)
    return rates, status, text + (" (counted twice: it failed both times)" if status == "FAIL" else " (counted twice: before, it failed: %s)" % first)


_wires = {}


def wire_of(rig):
    """The reader of this rig's protocol log (one a shell: its ids start
    again with it)."""
    key = (rig.dir, rig.shell_pid())
    if key not in _wires:
        _wires[key] = Wire(rig.shell_log)
    return _wires[key]


def commit_rules(name):
    """(allowed, known): commits a second each surface may make in that
    state, and what a surface over that is known to make today."""
    c = _dict(_dict(BASE.get("commits")).get(name))
    return _dict(c.get("allow")), _dict(c.get("known"))


def commit_verdict(name, rates, seconds):
    """(status, text). A surface may commit as often as the state allows,
    and a quarter more, and twice in the window on top (a clock's minute,
    a toast leaving); over that it fails unless it is known to, and is no
    more than half as much again as known."""
    allow, known = commit_rules(name)
    wrong, expected = [], []
    for surface in sorted(set(rates) | set(known)):
        rate = rates.get(surface, 0.0)
        count = rate * seconds
        allowed = float(allow.get(surface, 0))
        if count <= math.ceil(allowed * seconds * 1.25) + 2:
            continue
        said = "%s commits %.1f times a second (allowed %g)" % (surface, rate, allowed)
        if surface in known and count <= math.ceil(float(known[surface]) * seconds * 1.5) + 2:
            expected.append(said + ", known: %g" % known[surface])
        else:
            wrong.append(said + (", worse than the %g known" % known[surface] if surface in known else ""))
    if wrong:
        return "FAIL", "; ".join(wrong + expected)
    if expected:
        return "XFAIL", "; ".join(expected)
    return "PASS", ", ".join("%s %.1f/s" % (k, rates[k]) for k in sorted(rates, key=lambda k: -rates[k]) if rates[k] > 0) or "no surface commits"


# ---- the states --------------------------------------------------------

# the rigs that were locked: they cannot be unlocked (that takes the real
# password, or logind, which a rig has not), so nothing else runs on one
_locked = set()

# the app windows, by their keys in services/ShellApps.qml (the static
# check below fails when the registry has one that is not here)
WINDOWS = ["files", "editor", "diff", "assistant", "settings", "grapher", "calendar", "shiftlog", "alarms", "processes", "netmon", "units",
           "reader", "storage", "hardware", "sysmon", "pdf", "gitconsole", "journal", "displays", "network", "bluetooth", "plant", "mimic", "cheatsheet", "spreadsheet", "maps", "trim", "touchtest", "pictures"]
PAGES = ["dashboard", "media", "performance", "weather", "operator", "simulator"]
RESIZES_A_SECOND = 10
# the fake claude's reply: so many seconds of it (longer than the state
# needs), one window read at EARLY seconds in and the judged ones from
# LATE. At 25 pieces a second the judged windows see a reply of 500 to
# 650 pieces, some 15,000 characters: a long answer, not an odd one
STREAM_SECONDS = 40
STREAM_EARLY = 4.0
STREAM_LATE = 20.0
# the long conversation scrolled: so many exchanges (a question, and a
# reply of paragraphs and a block of code: 200 rows), and so many wheel
# notches a second, turning back every so many
SCROLL_EXCHANGES = 100
WHEELS_A_SECOND = 12
WHEELS_EACH_WAY = 30


@contextlib.contextmanager
def nothing(rig):
    yield


@contextlib.contextmanager
def bar_hidden(rig):
    rig.ipc("bar", "toggle")
    try:
        yield
    finally:
        rig.ipc("bar", "toggle")


def dashboard(page):
    @contextlib.contextmanager
    def scene(rig):
        rig.ipc("dashboard", "open", page)
        rig.wait_plate("dashboard", True)
        try:
            yield
        finally:
            rig.ipc("dashboard", "close")
            rig.wait_plate("dashboard", False)
    return scene


def popout(name):
    @contextlib.contextmanager
    def scene(rig):
        rig.ipc("bar", "open", name)
        rig.wait_plate(name, True)
        try:
            yield
        finally:
            rig.ipc("bar", "close")
            rig.wait_for(lambda: rig.plates()["current"] == "", 10, what="the bar's panel to close")
    return scene


def plate(target, name):
    @contextlib.contextmanager
    def scene(rig):
        rig.ipc(target, "open")
        rig.wait_plate(name, True)
        try:
            yield
        finally:
            rig.ipc(target, "close")
            rig.wait_plate(name, False)
    return scene


@contextlib.contextmanager
def fuelmap(rig):
    rig.ipc("fuelmap", "open")
    rig.wait_probe("FuelMap.open", True, 5)
    try:
        yield
    finally:
        rig.ipc("fuelmap", "close")
        rig.wait_probe("FuelMap.open", False, 10)


def _titles(rig):
    return [w["title"] for w in rig.windows()]


# what has to be over before a window is "open and idle": the plant room
# reads the Nix store as it opens, some seconds of commands on mains and
# more on battery (a pause alone once measured it still at work)
WINDOW_READY = {"plant": "!(NixStore.loading || NixStore.diffing || NixStore.surveying || NixStore.searching)"}


def window(key):
    """An app's window, opened as the registry opens it, so that a new
    app needs only its key above."""
    @contextlib.contextmanager
    def scene(rig):
        app = "ShellApps.find(%s)" % json.dumps(key)
        title = rig.probe(app + ".title")
        rig.probe(app + ".open()")
        rig.wait_probe(app + ".isOpen", True, 10)
        if title:
            # (mimic and cheatsheet have none: they are layer surfaces)
            rig.wait_for(lambda: title in _titles(rig), 10, what="the window %s" % title)
        try:
            if key in WINDOW_READY:
                # (a moment for it to begin, then until it is done)
                time.sleep(0.5)
                rig.wait_probe(WINDOW_READY[key], True, 60)
            yield
        finally:
            rig.probe(app + ".close()")
            rig.wait_probe(app + ".isOpen", False, 10)
            if title:
                rig.wait_for(lambda: title not in _titles(rig), 10, what="the window %s to go" % title)
    return scene


@contextlib.contextmanager
def resized(rig):
    title = rig.probe("ShellApps.find('settings').title")
    # (for the resizer: it asks the shell nothing while it runs)
    scene_facts(rig)["title"] = title
    rig.ipc("settings", "open")
    rig.wait_for(lambda: title in _titles(rig), 10, what="the settings window")
    # floating, so that sway takes the sizes it is sent
    rig.swaymsg('[title="^%s$"]' % title, "floating", "enable")
    try:
        yield
    finally:
        rig.ipc("settings", "close")
        rig.wait_for(lambda: title not in _titles(rig), 10, what="the settings window to go")
        # the size it was left at is not for the next check
        rig.probe("Windows.forget('')")


def resizer(rig, stop, tally):
    """Resize the settings window so many times a second, by the clock:
    the load follows the rate, so the rate is fixed. Over sway's socket
    itself, not a swaymsg a time (ten processes a second would be the
    machine's load, not the shell's). Each resize sway took is counted
    in tally["count"]; one it refuses, or a socket that fails, raises:
    measure() fails a state whose driver did not keep going."""
    title = scene_facts(rig)["title"]
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(5)
        s.connect(rig.swaysock)

        def take(n):
            data = b""
            while len(data) < n:
                more = s.recv(n - len(data))
                if not more:
                    raise OSError("sway closed its socket")
                data += more
            return data

        began = time.monotonic()
        i = 0
        while not stop.is_set():
            command = ('[title="^%s$"] resize set width %d px height %d px' % (title, 900 + 20 * (i % 10), 700 + 10 * (i % 10))).encode()
            s.sendall(b"i3-ipc" + struct.pack("<II", len(command), 0) + command)
            reply = take(struct.unpack("<II", take(14)[6:])[0])
            if b'"success":true' not in reply.replace(b" ", b"").replace(b"\n", b""):
                raise OSError("sway did not resize the window: %s" % reply[:200].decode("utf-8", "replace"))
            tally["count"] += 1
            i += 1
            stop.wait(max(0.0, began + i / RESIZES_A_SECOND - time.monotonic()))


@contextlib.contextmanager
def streaming(rig):
    rig.ipc("assistant", "chat")
    rig.wait_plate("assistant", True)
    try:
        assert rig.ipc("assistant", "ask", "stream %d for the CPU check" % STREAM_SECONDS) == "sent"
        rig.wait_probe("Assistant.busy", True, 10)
        # where the reply is read is counted from here
        scene_facts(rig)["began"] = time.monotonic()
        yield
        # (reached only when the windows were taken) the reply has to
        # have been coming through all of them, or they measured a pane
        # at rest
        assert rig.probe("Assistant.busy") is True, "the assistant's reply ended before the windows were over: what was measured is not a reply being written"
        rig.probe("Assistant.chat.stop()")
        rig.wait_probe("Assistant.busy", False, 15)
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)


@contextlib.contextmanager
def scrolling(rig):
    rig.probe("Assistant.chat.clear()")
    # (in one go: a probe a row would be the shell's work while it is set)
    rig.probe("""(function() {
        for (let i = 0; i < %d; i++) {
            Assistant.chat.add('you', 'Question ' + i + ': how does the loop in part ' + i + ' end, and what does it hand back?');
            Assistant.chat.add('claude', '## Part ' + i + '\\n\\nThe loop runs until **the queue is empty**, then hands back what it gathered. '
                + 'Each pass takes one item, looks at `item.state`, and either keeps it or drops it.\\n\\n'
                + '```python\\ndef drain(queue):\\n    out = []\\n    while queue:\\n        item = queue.pop()\\n        if item.state == \\'ok\\':\\n            out.append(item)\\n    return out\\n```\\n\\n'
                + '- it never blocks\\n- it keeps the order it was given\\n\\nThat is all there is to part ' + i + '.');
        }
        return Assistant.chat.log.count;
    })()""" % SCROLL_EXCHANGES)
    rig.ipc("assistant", "chat")
    rig.wait_plate("assistant", True)
    try:
        view = "root.find(null, 'objectName', 'talkView')"
        rig.wait_for(lambda: (rig.probe("%s.contentHeight" % view) or 0) > 20 * (rig.probe("%s.height" % view) or 1e9) or None, 20,
                     what="the long conversation laid out")
        x, y = rig.probe("root.spot(%s)" % view)
        rig.move(round(x), round(y))
        yield
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)


def scroller(rig, stop, tally):
    """Turn the wheel over the conversation so many notches a second, by
    the clock, up and down by turns, so the view is always coasting.
    Through the rig's pointer, so the shell is asked nothing meanwhile."""
    began = time.monotonic()
    i = 0
    while not stop.is_set():
        rig.wheel(-1 if (i // WHEELS_EACH_WAY) % 2 else 1)
        tally["count"] += 1
        i += 1
        stop.wait(max(0.0, began + i / WHEELS_A_SECOND - time.monotonic()))


@contextlib.contextmanager
def screens_off(rig):
    # the shell's own flag (what its idle timeout sets), and the output
    # really off: no frame callbacks, as under DPMS on a real machine
    rig.probe("Idle.screensOff = true")
    rig.swaymsg("output", "HEADLESS-1", "power", "off")
    try:
        yield
    finally:
        rig.swaymsg("output", "HEADLESS-1", "power", "on")
        rig.probe("Idle.screensOff = false")


@contextlib.contextmanager
def dashboard_screens_off(rig):
    with dashboard("dashboard")(rig):
        with screens_off(rig):
            yield


@contextlib.contextmanager
def locked(rig):
    if rig.dir not in _locked:
        # no reader and no camera is asked for anything; and no key is
        # ever sent to a locked rig: a passkey would go to the real PAM
        # (Rig.type and Rig.key refuse from here on: rig.py notes the
        # lock as it is asked for)
        rig.write_config({"lock": {"fingerprint": False, "face": False}})
        rig.wait_probe("[Config.lock.fingerprint, Config.lock.face]", [False, False], 10)
        rig.ipc("lock", "lock")
        rig.wait_for(lambda: rig.ipc("lock", "isLocked") == "true", 10, what="the lock")
        _locked.add(rig.dir)
    yield


@contextlib.contextmanager
def locked_screens_off(rig):
    with locked(rig):
        with screens_off(rig):
            yield


class State:
    """One state the shell is measured in. scene: a context manager that
    brings it about and puts the desktop back. still: nothing should move
    in it. rests: something is open and nothing moves. Either way its
    wakeups are held to what was recorded (`wakes`); a state with neither
    animates, or follows the machine's load, and is held by its work
    alone. off: the screens are off, so nothing may draw. during: a
    driver (rig, stop, tally) run in a thread from before the pause to
    the last window, which counts its steps in tally["count"]; rate: how
    many a second it has to keep up. early, late: seconds into the scene
    (from scene_facts' "began") at which one window, and then the judged
    ones, are read, for a state that is not steady. follows: a number of
    the measurement its work goes with ("processes"). commits: its
    surfaces' commits are counted too, on the second rig. lock: it locks
    the rig, for good."""

    def __init__(self, name, doc, scene, settle=1.5, windows=5, seconds=2.0, still=False, rests=False, off=False, during=None, rate=0, early=None,
                 late=None, follows="", commits=False, lock=False, fresh=False, warms=False, once=False):
        self.name, self.doc, self.scene = name, doc, scene
        self.settle, self.windows, self.seconds = settle, windows, seconds
        self.still, self.rests, self.off, self.commits, self.lock = still, rests, off, commits, lock
        self.wakes = still or rests
        self.during, self.rate, self.early, self.late, self.follows = during, rate, early, late, follows
        # fresh: measured on a shell that has had nothing open. warms: its
        # scene is one of those gone through once before the others
        self.fresh, self.warms = fresh, warms
        # once: its scene cannot be measured a second time as it was the
        # first (a reply that grows as it is written): a second
        # measurement starts the scene again
        self.once = once


def _window_state(key):
    # the plant room has just read the Nix store (WINDOW_READY); the
    # processes window's first passes are its heaviest.
    # The processes window is not at rest: it reads the machine again
    # every few seconds, and its work follows how many processes that is
    settle = {"plant": 3.0, "processes": 4.0}.get(key, 1.5)
    return State("window_" + key, "The %s window open and idle." % key, window(key), settle=settle, rests=key != "processes",
                 follows="processes" if key == "processes" else "", commits=key == "settings", warms=True)


STATES = [
    # (the shell has just come up: longer to settle)
    State("idle", "The desktop idle on a shell just started: the bar, the frame, nothing opened yet.", nothing, settle=5.0, still=True,
          commits=True, fresh=True),
    State("bar_hidden", "The bar hidden.", bar_hidden, settle=2.0, still=True),
]
# (a dashboard page animates, and by the frame: not held to its wakeups)
STATES += [State("dashboard_" + p, "The dashboard down on its %s page." % p, dashboard(p), commits=p == "dashboard", warms=True) for p in PAGES]
STATES += [
    State("popout_clock", "A bar panel open and still: the clock.", popout("clock"), rests=True, commits=True, warms=True),
    State("popout_core", "A bar panel that moves: the core.", popout("core"), warms=True),
    State("launcher", "The launcher open.", plate("launcher", "launcher"), rests=True, commits=True, warms=True),
    State("fuelmap", "The fuel map open.", fuelmap, rests=True, commits=True, warms=True),
    State("apps", "The apparatus rack open.", plate("apps", "apps"), rests=True, warms=True),
]
STATES += [_window_state(k) for k in WINDOWS]
STATES += [
    State("window_resized", "A window (settings) resized %d times a second." % RESIZES_A_SECOND, resized, settle=1.0, during=resizer,
          rate=RESIZES_A_SECOND),
    State("assistant_scrolling", "A long conversation (%d rows with code) on the assistant's plate, scrolled by the wheel %d notches a second."
          % (2 * SCROLL_EXCHANGES, WHEELS_A_SECOND), scrolling, settle=1.0, during=scroller, rate=WHEELS_A_SECOND),
    State("assistant_streaming", "The assistant writing a long reply (the fake claude's `stream`), read %g seconds into it." % STREAM_LATE, streaming,
          windows=3, early=STREAM_EARLY, late=STREAM_LATE, once=True),
    # (the GUI thread takes a few seconds to wind down after the screens go)
    State("screens_off", "The screens off.", screens_off, settle=4.0, still=True, off=True, commits=True),
    State("screens_off_dashboard", "The screens off with the dashboard left down.", dashboard_screens_off, settle=4.0, still=True, off=True),
    State("idle_after", "The desktop idle again, after all of the above: what was opened and closed should be still.", nothing, settle=3.0,
          still=True),
    # last: a locked rig stays locked
    State("locked", "The session locked.", locked, settle=3.0, still=True, commits=True, lock=True),
    State("locked_screens_off", "The session locked and the screens off.", locked_screens_off, settle=3.0, still=True, off=True,
          commits=True, lock=True),
]


def _not_judged(state, why, text):
    """Skip the state, and write down that it was: a run with a state
    that was not judged is not a pass (after_run)."""
    NOT_JUDGED.append((state.name, why))
    raise Skip(text)


def _alone(rig, state):
    """Skip when another rig is up: asked before a state is measured and
    again after, since one can come up meanwhile."""
    others = other_rigs(rig)
    if others:
        _not_judged(state, "another rig was up", "another rig is up (%s): beside it the numbers mean nothing. Run --cpu alone" % ", ".join(others))


def _same_power(state):
    """Skip when the machine was plugged in or unplugged, or its governor
    changed, since this run began: the run's numbers are filed and judged
    under what it began with."""
    now = profile_of(machine())
    if now != PROFILE:
        _not_judged(state, "the power source changed",
                    "the power source or governor changed during the run (it began as %s, and is now %s): run it again" % (PROFILE, now))


def _refuse_locked(rig, state):
    if rig.dir in _locked and not state.lock:
        _not_judged(state, "its rig was locked", "this rig was locked by a check before, and a rig cannot be unlocked")


# the rigs whose shell has had every plate, panel and window open once
_warm = set()


def warm_up(rig):
    """Open and close every plate, panel and window once. What the shell
    loads the first time something opens stays loaded, and some of it
    goes on costing: the idle desktop does about a third more work after
    than before. So every state but the first idle is measured on a shell
    that has had it all, whichever states a run names and in whatever
    order: without this a state's numbers would depend on which states
    came before it."""
    if rig.dir in _warm:
        return
    _warm.add(rig.dir)
    for state in STATES:
        if state.warms:
            with state.scene(rig):
                pass
    # (the plant room's commands, the last windows closing)
    time.sleep(8)


def _measured(rig, state):
    """One measurement of a state whose scene is up, and what it says."""
    got = measure(rig, state)
    # (asked again: beside a rig that came up meanwhile, or under another
    # governor, what was just measured says nothing, and is not kept)
    _alone(rig, state)
    _same_power(state)
    return got, verdict(state, got, earlier_of(state.name))


# the rules a burst breaks: work that came and went within a measurement
UNEVEN = frozenset(("avg", "uneven"))


def _again(v, failed):
    """Whether a state is measured once more after the verdict v; failed
    holds the verdicts that failed before, and gets v when it did. A
    failure has to hold: the shell answers what happens on the machine
    (a drive, a unit, a notification), and one such moment is not a
    state got worse. So a state is failed only when it fails twice
    running; and three times running where all that is wrong is uneven
    (UNEVEN: the average over its windows, or its typical window with
    its quietest one as recorded). Today's shell has a burst of its own
    every few minutes, in whatever state it happens to be in (about one
    state a run sees one, and now and then two in one measurement), so
    two measurements running with one each is only a matter of time; a
    burst that belongs to the state, every ten seconds or oftener, is
    in all three."""
    if v.status != "FAIL":
        return False
    failed.append(v)
    return len(failed) < (3 if all(f.kinds and f.kinds <= UNEVEN for f in failed) else 2)


def _cpu_check(state):
    def check(rig):
        assert not BROKEN, BROKEN
        _refuse_locked(rig, state)
        if state.fresh and rig.dir in _warm:
            _not_judged(state, "its rig was not fresh", "this rig's shell has had everything open: this state is measured on one just started")
        _alone(rig, state)
        _same_power(state)
        if not state.fresh:
            warm_up(rig)
        failed = []
        if state.once:
            # (a scene that cannot be measured twice begins again)
            while True:
                with state.scene(rig):
                    got, v = _measured(rig, state)
                if not _again(v, failed):
                    break
        else:
            with state.scene(rig):
                while True:
                    got, v = _measured(rig, state)
                    if not _again(v, failed):
                        break
        text = v.text
        if failed:
            text += " (measured %d times: %s)" % (len(failed) + (v.status != "FAIL"), "it failed each time" if v.status == "FAIL" else
                                                 "before, it failed: " + failed[0].text.split(" [")[0])
        ROWS.append({"state": state, "got": got, "v": v, "twice": bool(failed)})
        line = {k: None if got[k] is None else round(got[k], 3) for k in NUMBERS + MORE}
        line.update(kind="cpu", state=state.name, windows=got["windows"], work_windows=got["work_windows"], early=got["early"], busy=got["busy"],
                    budget=budget_of(state.name), verdict=v.status, twice=bool(failed), measured=len(failed) + (v.status != "FAIL"))
        append_history(line)
        if v.status == "SKIP":
            _not_judged(state, {"SKIP busy machine": "the machine was busy", "SKIP nothing recorded": "nothing is recorded for them"}.get(
                v.word, v.word[len("SKIP "):]), text)
        if v.status == "XFAIL":
            raise KnownBug(text)
        if v.status == "XPASS":
            raise Gone(text)
        assert v.status == "PASS", text
        return text
    check.__name__ = "check_" + state.name
    check.__qualname__ = check.__name__
    check.__doc__ = state.doc
    mark = mark_of(state.name)
    if mark:
        check.known_bug = mark
    return check


def _commit_check(state):
    def check(rig):
        assert not BROKEN, BROKEN
        if rig.dir in _locked and not state.lock:
            raise Skip("this rig was locked by a check before, and a rig cannot be unlocked")
        wire = wire_of(rig)
        if not start_over(wire):
            print("  the start was not over after %g s: %s went on committing" % (START_LIMIT, " or ".join(START)))
        with state.scene(rig):
            time.sleep(state.settle)
            rates, status, text = counted(state.name, wire)
        assert wire.name, "no surface in the shell's log: is WAYLAND_DEBUG=client still what libwayland reads?"
        COMMIT_ROWS.append((state, rates, commit_rules(state.name)[0], status))
        append_history({"kind": "commits", "state": state.name, "commits": rates, "verdict": status})
        if status == "XFAIL":
            raise KnownBug(text)
        assert status == "PASS", text
        return text
    check.__name__ = "check_commits_" + state.name
    check.__qualname__ = check.__name__
    check.__doc__ = "Commits by surface: " + state.doc[0].lower() + state.doc[1:]
    # the protocol log costs the shell time: a rig of its own, after the
    # one the CPU is measured on
    check.rig_options = {"env": {"WAYLAND_DEBUG": "client"}}
    if commit_rules(state.name)[1]:
        check.known_bug = ("%s: %s is known to commit in this state (%s). Gone? Then take it out of \"known\"" % (
            BASELINE_REL, " and ".join(sorted(commit_rules(state.name)[1])), state.name), False)
    return check


# the names of the checks that measure (before_run: what makes a run one
# that has to be alone)
MEASURING = set()
for _state in STATES:
    globals()["check_" + _state.name] = _cpu_check(_state)
    MEASURING.add("check_" + _state.name)
for _state in STATES:
    if _state.commits:
        globals()["check_commits_" + _state.name] = _commit_check(_state)
        MEASURING.add("check_commits_" + _state.name)


# ---- always, with the static checks ------------------------------------

def _registry_windows():
    """The keys of the apps with a window, as services/ShellApps.qml
    writes them."""
    with open(os.path.join(REPO, "services", "ShellApps.qml")) as f:
        text = f.read()
    keys = []
    for block in re.finditer(r"\n        ShellApp \{\n(.*?)\n        \}", text, re.S):
        fields = dict(re.findall(r"^            (\w+): (.*)$", block.group(1), re.M))
        key = re.fullmatch(r'"([^"]*)"', fields.get("key", "").strip())
        if key and fields.get("window", "").strip() not in ("", '""'):
            keys.append(key.group(1))
    return keys


@static
def check_cpu_baseline_holds_together():
    """cpu_baseline.json can be read, has a budget for every state and
    names no other, marks as overruns exactly what was recorded over its
    budget, and every app window of the registry has a state."""
    assert not BROKEN, BROKEN
    names = [s.name for s in STATES]
    wrong = []
    for kind in TOLERANCES:
        t = _dict(_dict(BASE.get("tolerance")).get(kind))
        wrong += ["tolerance.%s.states names %s, which is no state" % (kind, n) for n in _dict(t.get("states")) if n not in names]
    wrong += ["tolerance.%s is no kind of tolerance (they are %s)" % (k, ", ".join(TOLERANCES)) for k in _dict(BASE.get("tolerance")) if k not in TOLERANCES]
    budgets = BASE["budgets"]
    wrong += ["no budget for the state %s" % n for n in names if budget_of(n) is None or budget_of(n) < 0]
    wrong += ["a budget for %s, which is no state" % n for n in budgets if n not in names]
    grows = [s.name for s in STATES if s.early is not None]
    wrong += ["no \"growth\" budget for %s, a state read at two points" % n for n in grows if growth_budget_of(n) is None or growth_budget_of(n) < 1]
    wrong += ["a \"growth\" budget for %s, which is not a state read at two points" % n for n in _dict(BASE.get("growth")) if n not in grows]
    counted = [s.name for s in STATES if s.commits]
    commits = _dict(BASE.get("commits"))
    wrong += ["no \"commits\" entry for the state %s" % n for n in counted if not isinstance(commits.get(n), dict)]
    wrong += ["commits of %s, a state whose commits are not counted" % n for n in commits if n not in counted]
    for n, c in commits.items():
        for part in ("allow", "known"):
            if not isinstance(_dict(c).get(part), dict) or not all(_is_number(v) for v in c[part].values()):
                wrong.append("commits.%s.%s is not {surface: commits a second}" % (n, part))
    for profile, rec in _dict(BASE.get("recorded")).items():
        for n, r in _dict(_dict(rec).get("states")).items():
            if n not in names:
                wrong.append("recorded for %s: %s is no state" % (profile, n))
                continue
            if not _is_number(_dict(r).get("gui")):
                wrong.append("recorded for %s: %s has no gui number" % (profile, n))
                continue
            if budget_of(n) is not None and bool(r.get("overrun")) != over(worst_of(r), budget_of(n)):
                wrong.append("recorded for %s: %s took up to %g against a budget of %g, so \"overrun\" should be %s" % (
                    profile, n, worst_of(r), budget_of(n), "true" if over(worst_of(r), budget_of(n)) else "left out"))
            if growth_budget_of(n) is not None and _is_number(r.get("growth")) and bool(r.get("growth_overrun")) != (r["growth"] > growth_budget_of(n)):
                wrong.append("recorded for %s: %s grows %g times over against a budget of %g, so \"growth_overrun\" should be %s" % (
                    profile, n, r["growth"], growth_budget_of(n), "true" if r["growth"] > growth_budget_of(n) else "left out"))
    have, want = set(WINDOWS), set(_registry_windows())
    assert len(want) > 10, "only %d windows read from services/ShellApps.qml" % len(want)
    wrong += ["the app %s has a window and no state here: add its key to WINDOWS and a budget for window_%s" % (k, k) for k in sorted(want - have)]
    wrong += ["WINDOWS names %s, which the registry has no window for" % k for k in sorted(have - want)]
    assert not wrong, "%s:\n%s" % (BASELINE_REL, "\n".join(wrong))


# ---- the judging itself, on made-up numbers ----------------------------
#
# The checks above this line need a rig and a quiet machine, and run only
# under --cpu. What they decide with is plain arithmetic, and these check
# it in every run: each rule here once let something through.

# a machine that is not, under two governors: only the first has a record
NO_MACHINE = {"model": "a machine", "cpu": "made up", "cpus": 4, "power": "mains", "governor": "one", "epp": "", "platform_profile": "made up"}
MADE_UP = profile_of(NO_MACHINE)
MADE_UP_OTHER = profile_of(dict(NO_MACHINE, power="battery", governor="another"))


@contextlib.contextmanager
def _pretend(base, profile=MADE_UP):
    """A made-up baseline and profile in place of the real ones, and a
    scratch dir as the rig's cache (the history) and as where `record`
    writes; nothing of it stays. Yields the scratch dir."""
    g = globals()
    names = ("BASE", "BROKEN", "PROFILE", "BASELINE", "MACHINE")
    kept = {k: g[k] for k in names}
    lists = (ROWS, COMMIT_ROWS, NOT_JUDGED, _before)
    held = [list(x) for x in lists]
    env = {k: os.environ.get(k) for k in ("RIG_CACHE", "COLUMNS", "RIG_CPU_WIDE")}
    tmp = tempfile.mkdtemp(prefix="crit-cpu-check-", dir=rigmod.tmp_base())
    try:
        g.update(BASE=copy.deepcopy(base), BROKEN="", PROFILE=profile, BASELINE=os.path.join(tmp, "cpu_baseline.json"), MACHINE=dict(NO_MACHINE))
        os.environ["RIG_CACHE"] = tmp
        os.environ.pop("RIG_CPU_WIDE", None)
        for x in lists:
            del x[:]
        yield tmp
    finally:
        g.update(kept)
        for k, v in env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v
        for x, was in zip(lists, held):
            x[:] = was
        shutil.rmtree(tmp, ignore_errors=True)


def _made_up():
    """A baseline with the real states and round numbers."""
    budgets = {s.name: 2 for s in STATES}
    budgets.update(idle=1, bar_hidden=1, idle_after=1, screens_off=0, screens_off_dashboard=0, locked=0, locked_screens_off=0, window_resized=13,
                   assistant_streaming=15)
    states = {
        "idle": {"gui": 0.6, "most": 0.7, "gui_avg": 0.65, "work": 4.0, "work_avg": 4.2, "work_max": 5.0, "wake": 45.0},
        "window_settings": {"gui": 0.7, "most": 0.8, "work": 5.0, "work_avg": 5.0, "work_max": 5.5, "wake": 56.0},
        "dashboard_media": {"gui": 1.5, "most": 1.6, "work": 16.0, "work_avg": 16.0, "work_max": 17.0, "wake": 160.0},
        "popout_core": {"gui": 2.45, "most": 2.6, "work": 15.0, "work_avg": 15.0, "work_max": 16.0, "wake": 210.0, "overrun": True},
        "screens_off": {"gui": 0.49, "most": 0.55, "work": 4.4, "work_avg": 4.4, "work_max": 4.6, "wake": 20.0, "overrun": True},
        "locked_screens_off": {"gui": 0.7, "most": 1.27, "work": 7.3, "work_avg": 7.3, "work_max": 7.8, "wake": 69.0, "overrun": True},
        "window_processes": {"gui": 1.4, "most": 1.5, "work": 37.0, "work_avg": 45.0, "work_max": 90.0, "wake": 98.0, "processes": 400},
        "assistant_streaming": {"gui": 22.0, "most": 23.0, "work": 2000.0, "work_avg": 2000.0, "work_max": 2100.0, "wake": 230.0, "growth": 4.5,
                                "growth_overrun": True, "overrun": True},
    }
    return {
        "budgets": budgets,
        "tolerance": {"gui": {"points": 0.5, "ratio": 0.75}, "work": {"points": 0.5, "ratio": 0.25}, "avg": {"points": 1.0, "ratio": 0.5},
                      "wake": {"points": 3, "ratio": 0.2}, "budget": {"points": 0.1, "ratio": 0.2}, "growth": {"points": 0.5, "ratio": 0.25}},
        "growth": {"assistant_streaming": 1.5},
        "commits": {},
        "recorded": {MADE_UP: {"states": states}},
    }


def _state(name):
    return next(s for s in STATES if s.name == name)


def _got(gui, work, wake, **more):
    """A measurement with every window alike."""
    got = {k: 0.0 for k in NUMBERS}
    got.update(gui=gui, work=work, wake=wake, shell=gui, windows=[gui] * 5, work_windows=None if work is None else [work] * 5, gui_avg=gui, gui_max=gui,
               work_avg=work, work_max=work, busy=False, processes=400, early=None, growth=None)
    got.update(more)
    return got


def _says(name, got, status, words="", earlier=()):
    v = verdict(_state(name), got, earlier)
    assert v.status == status and words in v.text, "%s with %s: wanted %s%s, and it said %s: %s" % (
        name, {k: got[k] for k in ("gui", "work", "work_avg", "wake", "growth")}, status, " (%s)" % words if words else "", v.status, v.text)
    return v


@static
def check_cpu_verdicts():
    """verdict() on made-up measurements: what has to fail fails (over a
    budget with no overrun recorded, a burst a median hides, a timer in
    a window at rest, growth), and what cannot be judged is a SKIP, not
    a known overrun."""
    with _pretend(_made_up()):
        v = _says("idle", _got(0.6, 4.0, 45), "PASS")
        assert len(v.text) <= 40 and not v.better, "the line of a plain PASS is short (the runner puts 60 columns before it): %r" % v.text
        # over a budget fails unless an overrun is recorded: a run may
        # read a fifth over, no more (it was let off up to recorded + 75%)
        assert _says("idle", _got(1.15, 4.0, 45), "PASS").word == "PASS at its budget"
        _says("idle", _got(1.5, 4.0, 45), "FAIL", "no overrun is recorded")
        _says("dashboard_media", _got(2.6, 16.0, 160), "FAIL", "no overrun is recorded")
        # worse than recorded by the work, within the budget (below)
        # a burst: four quiet windows and one that did forty times the
        # work. The median is the quiet number; the average is not
        burst = _got(0.6, 4.0, 45, work_windows=[4.0, 4.0, 160.0, 4.0, 4.0], work_avg=35.2, work_max=160.0)
        bursts = _says("idle", burst, "FAIL", "in bursts")
        more = _says("idle", _got(0.6, 5.5, 45), "FAIL", "more work than recorded")
        assert bursts.kinds == {"avg"} and more.kinds == {"work"}, (bursts.kinds, more.kinds)
        # ... and two bursts in five windows, which move the median too:
        # the quietest window is as recorded, so it is no steady rise
        uneven = _says("idle", _got(0.6, 5.6, 45, work_windows=[90.0, 5.6, 4.1, 4.0, 41.0], work_avg=28.9, work_max=90.0), "FAIL", "more work than recorded")
        assert uneven.kinds == {"uneven", "avg"}, uneven.kinds
        # a failure is measured again, and has to hold: twice, and three
        # times where it is a burst alone (the shell has one of its own
        # now and then, in whatever state it is in)
        failed = []
        assert _again(bursts, failed) and _again(bursts, failed) and not _again(bursts, failed) and len(failed) == 3
        failed = []
        assert _again(more, failed) and not _again(more, failed)
        failed = []
        assert _again(uneven, failed) and _again(bursts, failed) and not _again(uneven, failed) and len(failed) == 3
        failed = []
        assert _again(bursts, failed) and not _again(more, failed), "a burst and then more work is a state that failed twice"
        failed = []
        assert _again(verdict(_state("idle"), _got(0.6, 4.0, 45), ()), failed) is False and not failed
        none = Verdict("FAIL", "no budget", "FAIL", [])
        assert _again(none, failed) and not _again(none, failed), "a failure of no kind is not a burst"
        assert not _again(_says("idle", _got(0.6, 4.0, 45), "PASS"), [])
        _says("window_settings", _got(0.7, 5.0, 56, work_avg=12.0, work_max=40.0), "FAIL", "in bursts")
        # wakeups: held in a still state, and in one at rest (a 30 Hz
        # timer in a window passed: its work is inside the tolerance)
        _says("idle", _got(0.6, 4.0, 60), "FAIL", "should be still")
        _says("window_settings", _got(0.7, 5.5, 80), "FAIL", "should be at rest")
        _says("window_settings", _got(0.7, 5.0, 60), "PASS")
        # ... and not where the state animates with the machine's load
        _says("dashboard_media", _got(1.5, 16.0, 260), "PASS")
        # a recorded overrun: XFAIL while no worse, FAIL when worse
        v = _says("popout_core", _got(2.4, 15.0, 210), "XFAIL")
        assert v.word == "XFAIL known overrun" and not v.better, v
        _says("popout_core", _got(4.7, 15.0, 210), "FAIL", "worse than the overrun recorded")
        # ... than the worst of the runs it was recorded from: a state
        # whose time comes at two levels (0.7 and 1.27 in its three runs)
        # failed at 1.25 against the median of them
        _says("locked_screens_off", _got(1.27, 7.3, 69), "XFAIL", "recorded up to 1.27, fails over 2.22")
        _says("locked_screens_off", _got(2.3, 7.3, 69), "FAIL", "worse than the overrun recorded")
        # ... and when it gets better that is said: under the budget once
        # is a PASS that says so, three runs in a row an XPASS
        v = _says("popout_core", _got(1.2, 15.0, 210), "PASS", "under its budget")
        assert v.word == "PASS under its budget", v
        _says("popout_core", _got(1.2, 15.0, 210), "PASS", "under its budget", earlier=[{"gui": 2.3}, {"gui": 1.1}])
        _says("popout_core", _got(1.2, 15.0, 210), "XPASS", "record again", earlier=[{"gui": 2.6}, {"gui": 1.3}, {"gui": 1.1}])
        v = _says("popout_core", _got(2.4, 9.0, 210), "XFAIL", "better than recorded")
        assert v.better and v.word == "XFAIL known, better", v
        assert _says("idle", _got(0.6, 2.0, 45), "PASS", "better than recorded").better
        assert _says("popout_core", _got(2.1, 15.0, 210), "XFAIL").better == []
        # "in a row" counts the runs made since the record, not the runs
        # it was made from (a state at its budget was an XPASS on the
        # first run after recording), with the ones not judged for want
        # of a record and without the ones on a busy machine
        core = _state("popout_core")
        globals()["BASE"]["recorded"][MADE_UP]["runs"] = ["20260101-000001-1", "20260101-000002-1"]
        runs = [("20260101-000001-1", 0.9, {}), ("20260101-000002-1", 0.9, {}), ("20260101-000003-1", 2.6, {"verdict": "SKIP"}),
                ("20260101-000004-1", 0.9, {"busy": True, "verdict": "SKIP"}), ("20260101-000005-1", 0.8, {})]
        _write_history([_line(run, core, gui=gui, **more) for run, gui, more in runs])
        del _before[:]
        assert recorded_from("popout_core") == ["20260101-000001-1", "20260101-000002-1"]
        assert [e["gui"] for e in earlier_of("popout_core")] == [2.6, 0.8], earlier_of("popout_core")
        _says("popout_core", _got(1.2, 15.0, 210), "PASS", "under its budget", earlier=earlier_of("popout_core"))
        _write_history([_line(run, core, gui=0.9) for run, gui, more in runs[:2]])
        del _before[:]
        assert earlier_of("popout_core") == [], "the runs a record was made from are not runs under it"
        globals()["BASE"]["recorded"][MADE_UP]["states"]["popout_core"]["from"] = {"runs": ["20260101-000000-1"]}
        assert len(earlier_of("popout_core")) == 2, "a state recorded apart counts from its own runs"
        del globals()["BASE"]["recorded"][MADE_UP]["states"]["popout_core"]["from"]
        del globals()["BASE"]["recorded"][MADE_UP]["runs"]
        _write_history([])
        del _before[:]
        # (still over its budget, and far under the record three times)
        _says("screens_off", _got(0.2, 4.4, 20), "XFAIL", "runs in a row", earlier=[{"gui": 0.25}, {"gui": 0.2}])
        # the screens off: nothing draws, on any machine
        _says("screens_off", _got(0.4, 4.4, 20, render=0.5), "FAIL", "draws with the screens off")
        _says("screens_off", _got(0.4, 4.4, 20, sway=0.3), "FAIL", "compositor works")
        # a busy machine is no judge
        assert _says("idle", _got(0.6, 5.5, 45, busy=True, rest=400.0), "SKIP", "busy").word == "SKIP busy machine"
        # the reply: its growth has a budget and a recorded overrun
        _says("assistant_streaming", _got(21.0, 2000.0, 230, growth=4.6), "XFAIL", "grows x4.6/1.5")
        _says("assistant_streaming", _got(21.0, 2000.0, 230, growth=7.0), "FAIL", "worse than the 4.5 recorded")
        _says("assistant_streaming", _got(14.0, 1900.0, 230, growth=1.2), "PASS", "under its budget")
        # the processes window on a machine with twice the processes
        _says("window_processes", _got(1.4, 60.0, 98, processes=900), "SKIP", "900 processes against 400")
        _says("window_processes", _got(1.4, 60.0, 98, processes=420), "FAIL", "more work than recorded")
        # no instruction counter: by the time alone, bursts too
        _says("idle", _got(0.6, None, 45), "PASS")
        _says("idle", _got(0.6, None, 45, gui_avg=3.0, gui_max=15.0), "FAIL", "more time in bursts")
        _says("idle", _got(1.5, None, 45), "FAIL", "no overrun is recorded")
    base = _made_up()
    base["recorded"][MADE_UP]["states"]["assistant_streaming"].update(growth=1.2, growth_overrun=False)
    with _pretend(base):
        _says("assistant_streaming", _got(21.0, 2000.0, 230, growth=2.0), "FAIL", "no such overrun is recorded")
    # the same machine under a governor with no record: its time is not
    # judged (it was XFAIL "as recorded" at any time at all), its work is,
    # against what the machine recorded under the other governor
    with _pretend(_made_up(), MADE_UP_OTHER):
        assert kin_of("popout_core")[1] == MADE_UP and recorded_of("popout_core") is None
        v = _says("popout_core", _got(9.0, 15.0, 210), "SKIP", "nothing is recorded")
        assert v.word == "SKIP nothing recorded", v
        _says("popout_core", _got(9.0, 40.0, 210), "FAIL", "more work than recorded")
        _says("popout_core", _got(1.0, 15.0, 210), "PASS")
        _says("window_settings", _got(0.7, 5.0, 90), "FAIL", "should be at rest")
    # a record made before the average was kept: the burst rule holds all
    # the same where another record of the machine has the number
    base = _made_up()
    base["recorded"][MADE_UP_OTHER] = {"states": {"idle": {"gui": 1.3, "most": 1.4, "work": 4.0, "wake": 45.0, "overrun": True}}}
    with _pretend(base, MADE_UP_OTHER):
        assert held_of("idle", "work_avg") == 4.2 and held_of("idle", "work") == 4.0 and held_of("idle", "growth") is None
        _says("idle", _got(1.3, 4.0, 45), "XFAIL")
        _says("idle", _got(1.3, 4.0, 45, work_avg=35.2, work_max=160.0), "FAIL", "in bursts")
    # a baseline with a tolerance of the wrong type breaks no import: the
    # loader says so (every runner loads this module, and mark_of() runs
    # at import)
    with _pretend(_made_up()) as tmp:
        bad = _made_up()
        bad["tolerance"]["gui"]["points"] = None
        with open(os.path.join(tmp, "bad.json"), "w") as f:
            json.dump(bad, f)
        data, broken = load_baseline(os.path.join(tmp, "bad.json"))
        assert data == {} and "tolerance.gui" in broken, (data, broken)
        globals()["BASE"] = bad
        assert tolerance("gui", 2.0, "idle") == 1.5 and mark_of("popout_core"), "tolerance() and mark_of() must not raise on a bad file"
        bad["tolerance"]["wake"]["states"] = {"bar_hidden": {"points": 6}}
        assert _faults(bad) == ["tolerance.gui wants \"points\" and \"ratio\", both numbers"], _faults(bad)
        assert tolerance("wake", 27.0, "bar_hidden") == 6 and tolerance("wake", 27.0, "idle") == 27.0 * 0.2


def _line(run, state, commit="abc1234", tree=REPO, dirty=False, verdict="PASS", times=1.0, at="2026-01-01T00:00:00", **more):
    e = {"kind": "cpu", "run": run, "state": state.name, "profile": MADE_UP, "tree": tree, "commit": commit, "dirty": dirty, "verdict": verdict,
         "at": at, "machine": {"platform_profile": "made up"}, "gui": 0.5 * times, "gui_avg": 0.55 * times, "gui_max": 0.7 * times, "shell": 2.0,
         "sway": 0.2, "wake": 40.0 * times, "work": 4.0 * times, "work_avg": 4.2 * times, "work_max": 5.0 * times, "rest": 20.0, "processes": 400,
         "growth": 1.2 if state.early is not None else None, "twice": False}
    e.update(more)
    return e


def _write_history(lines):
    with open(history_path(), "w") as f:
        for e in lines:
            f.write(json.dumps(e) + "\n")


def _quietly(fn, *args):
    """(what fn returned, what it printed)."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        status = fn(*args)
    return status, out.getvalue()


def _flat(text):
    """Printed text without its line breaks: prose is wrapped to the
    terminal, so a phrase can be broken anywhere."""
    return " ".join(text.split())


@static
def check_cpu_commits_wait_for_the_start():
    """The commit checks on a made-up protocol log and clock: the bursts of
    a shell coming up are waited out, one that happens once is not a
    failure, and a surface that goes on committing is one, however the
    start is waited for."""
    names = {10: "criticality-wallpaper", 11: "criticality-exclusion", 12: "criticality-exclusion", 13: "criticality-exclusion",
             14: "criticality-exclusion", 15: "criticality-ambient"}

    class Log:
        """Every surface commits at each of those times (`more` holds
        times without an end), as the clock is slept past them."""

        def __init__(self, path, bursts=(), every=0.0, first=0.0):
            self.path, self.at = path, 0.0
            self.due = sorted(list(bursts) + ([first + every * n for n in range(int(200 / every))] if every else []))
            with open(path, "w") as f:
                for n, (oid, name) in enumerate(names.items()):
                    f.write('[10:00:00.000001] {Default Queue}  -> zwlr_layer_shell_v1#5.get_layer_surface(new id zwlr_layer_surface_v1#%d, '
                            'wl_surface#%d, wl_output#4, 2, "%s")\n' % (20 + n, oid, name))

        def now(self):
            return self.at

        def sleep(self, seconds):
            self.at += seconds
            with open(self.path, "a") as f:
                while self.due and self.due[0] <= self.at:
                    self.due.pop(0)
                    f.writelines("[10:00:01.000001] {mesa egl surface queue}  -> wl_surface#%d.commit()\n" % oid for oid in names)

        def run(self, settle, wait=True):
            wire = Wire(self.path)
            over = start_over(wire, self.now, self.sleep) if wait else None
            self.sleep(settle)
            return (over,) + counted("popout_clock", wire, self.now, self.sleep)[1:]

    base = _made_up()
    base["commits"] = {"popout_clock": {"allow": {"criticality-ambient": 8}, "known": {}}}
    with _pretend(base) as tmp:
        path = os.path.join(tmp, "shell.log")
        start = (0.1, 0.9, 2.4, 5.0)
        over, status, text = Log(path, start).run(1.5)
        assert (over, status) == (True, "PASS") and "twice" not in text, ("the start's last burst was counted", over, status, text)
        # (not waited for, it is in the window: what the wait is for)
        _, status, text = Log(path, start).run(3.0, wait=False)
        assert status == "PASS" and "before, it failed: criticality-exclusion" in text, (status, text)
        # one that comes once, long after the start
        over, status, text = Log(path, start + (11.0,)).run(1.5)
        assert (over, status) == (True, "PASS") and "counted twice: before" in text, (over, status, text)
        # what goes on is never waited out, nor let off the second time
        for every in (0.5, 2.0):
            over, status, text = Log(path, start, every).run(1.5)
            assert (over, status) == (False, "FAIL") and "both times" in text, (every, over, status, text)
        over, status, text = Log(path, start, 9.0, first=10.0).run(1.5)
        assert (over, status) == (True, "FAIL") and "criticality-wallpaper" not in text and "criticality-exclusion" in text, (over, status, text)


@static
def check_cpu_record_takes_only_its_own_runs():
    """`record` writes a baseline from this tree's runs alone, made on a
    commit with nothing on top, at one commit, without the measurements
    that failed; it says what it used, refuses a state that got worse
    unless it is named, and `forget` takes a run out."""
    base = _made_up()
    del base["recorded"][MADE_UP]
    with _pretend(base):
        good = [_line(run, s) for run in ("run-a", "run-b", "run-c") for s in STATES]
        # three times the numbers, from where they should not be taken:
        # another tree, a tree with changes, and a measurement that failed
        other = [_line("run-d", s, tree="/somewhere/else", commit="deadbee", times=3.0) for s in STATES]
        dirty = [_line("run-e", s, dirty=True, times=3.0) for s in STATES]
        failed = [_line("run-f", s, verdict="FAIL" if s.name == "idle" else "PASS", times=3.0 if s.name == "idle" else 1.0) for s in STATES]
        _write_history(good + other + dirty + failed)
        status, said = _quietly(_record, [])
        assert status == 0, said
        entry = BASE["recorded"][MADE_UP]
        idle = entry["states"]["idle"]
        assert (idle["gui"], idle["work"], idle["wake"], idle["most"]) == (0.5, 4.0, 40.0, 0.5), "idle was recorded from runs that are not its own: %s\n%s" % (idle, said)
        assert entry["commits"] == ["abc1234"] and entry["measurements"] == 3 and "dirty" not in entry, entry
        assert "run-d" not in entry["runs"] and "run-e" not in entry["runs"] and "run-a" in entry["runs"], entry["runs"]
        for words in ("of another tree", "with changes on top", "1 measurements that failed", "used run run-c"):
            assert words in _flat(said), "record does not say %r:\n%s" % (words, said)
        with open(BASELINE) as f:
            assert json.load(f)["recorded"][MADE_UP]["states"]["idle"] == idle
        # every number tripled, and asked for by flag: worse than the
        # record there now is, so not without --accept
        status, said = _quietly(_record, ["--any-tree", "--dirty", "--mixed", "--failed"])
        assert status == 1 and "WORSE idle" in said and "--accept" in _flat(said), said
        assert BASE["recorded"][MADE_UP]["states"]["idle"]["work"] == 4.0, "a refused record was written all the same"
        # one state alone: the rest of the record stays, and the state
        # says where it is from
        status, said = _quietly(_record, ["--only", "idle", "--any-tree", "--dirty", "--mixed", "--failed", "--accept", "idle"])
        entry = BASE["recorded"][MADE_UP]
        idle = entry["states"]["idle"]
        assert status == 0 and idle["work"] == 12.0 and idle["from"]["dirty"] is True and "run-e" in idle["from"]["runs"], (said, idle)
        assert entry["states"]["window_settings"]["work"] == 4.0 and "run-e" not in entry["runs"] and "dirty" not in entry, entry
        assert list(entry["states"]) == [s.name for s in STATES], "the states of a record are no longer in their order"
        status, said = _quietly(_record, ["--any-tree", "--dirty", "--mixed", "--failed", "--accept", "all"])
        entry = BASE["recorded"][MADE_UP]
        assert status == 0 and entry["states"]["idle"]["work"] == 12.0 and entry["dirty"] is True and "window_settings" in entry["accepted"], (said, entry)
        assert entry["states"]["idle"]["overrun"] is True and "/somewhere/else" in entry["trees"], entry
        # a run to try something is taken out by name
        assert forget({"run-e"}) == len(STATES)
        assert "run-e" not in runs_of(read_history()) and "run-a" in runs_of(read_history())
        # a later commit with one run: the earlier commit's runs do not
        # fill it up to three
        _write_history(good + [_line("run-g", s, commit="fed9876") for s in STATES])
        status, said = _quietly(_record, [])
        assert status == 1 and "too few" in _flat(said) and "at another commit than the latest, fed9876" in _flat(said), said
    # a state at its budget (under it in the median, over it in one run)
    # is recorded as an overrun: otherwise the next such run fails
    with _pretend(base):
        lines = [_line(run, s, gui=g if s.name == "window_files" else 0.5) for run, g in (("run-a", 1.9), ("run-b", 1.8), ("run-c", 2.1)) for s in STATES]
        _write_history(lines)
        status, said = _quietly(_record, [])
        files = BASE["recorded"][MADE_UP]["states"]["window_files"]
        assert status == 0 and files["gui"] == 1.9 and files["most"] == 2.1 and files["overrun"] is True, (said, files)
        _says("window_files", _got(2.3, 4.0, 40), "XFAIL")


@static
def check_cpu_report_fits_the_terminal():
    """What a --cpu run prints at its end, and `history`, fit a terminal
    of 80 columns, and show the rest of the columns in a wide one."""
    with _pretend(_made_up()):
        longest = Verdict("XPASS", "", "XPASS under budget x%d" % IN_A_ROW, ["work 3.1 against the 4.0 recorded"], frozenset())
        for s in STATES:
            ROWS.append({"state": s, "got": _got(123.45, 2345.6, 240, rest=250.0), "v": longest, "twice": True})
            COMMIT_ROWS.append((s, {"criticality-core": 55.0, "criticality-shell": 17.3, "criticality-ambient": 6.3},
                                {"criticality-core": 60, "criticality-shell": 25, "criticality-ambient": 8}, "XFAIL"))
        NOT_JUDGED.extend((s.name, "another rig was up") for s in STATES)
        _write_history([_line("20260101-%06d-1" % n, s, twice=True) for n in range(20) for s in STATES])
        os.environ["COLUMNS"] = "80"
        status, said = _quietly(after_run)
        wide = [line for line in said.splitlines() if len(line) > 80 and "/" not in line]
        assert not wide, "wider than 80 columns:\n%s" % "\n".join(wide)
        assert "Left out for the width" in _flat(said) and "NOT A PASS" in _flat(said) and status == 2, said
        status, said = _quietly(_history, ["--any-tree"])
        wide = [line for line in said.splitlines() if len(line) > 80]
        assert status == 0 and not wide and "window_cheatsheet" in said, "history is wider than 80 columns:\n%s" % "\n".join(wide or [said])
        os.environ["COLUMNS"] = "200"
        status, said = _quietly(after_run)
        head = next(line for line in said.splitlines() if line.startswith("state "))
        assert all(w in head for w in ("lo..hi", "record", "before", "avg", "shell", "sway", "rest")) and "Left out" not in _flat(said), head
        assert max(len(line) for line in said.splitlines()) <= 200


@static
def check_cpu_run_that_judged_nothing_is_no_pass():
    """A --cpu run is refused while another rig is up, and one with a
    state that was not judged does not end with exit status 0."""
    global other_rigs
    real = other_rigs
    with _pretend(_made_up()):
        try:
            other_rigs = lambda rig=None: ["/tmp/crit-rig-made-up"]  # noqa: E731
            assert "another rig is up" in before_run(["check_idle"]), "before_run lets a measuring run start beside another rig"
            assert "another rig is up" in before_run(["check_commits_idle", "check_cpu_baseline_holds_together"])
            # (the file's static checks run in every run, beside any rig)
            assert before_run(["check_cpu_baseline_holds_together", "check_cpu_verdicts"]) == ""
            try:
                _alone(None, _state("idle"))
                raise AssertionError("a state is measured beside another rig")
            except Skip:
                pass
            assert NOT_JUDGED == [("idle", "another rig was up")], NOT_JUDGED
            status, said = _quietly(after_run)
            assert status == 2 and "NOT A PASS" in _flat(said) and "another rig was up: idle" in _flat(said), (status, said)
            other_rigs = lambda rig=None: []  # noqa: E731
            assert before_run(["check_idle"]) == ""
            del NOT_JUDGED[:]
            ROWS.append({"state": _state("idle"), "got": _got(0.6, 4.0, 45), "v": verdict(_state("idle"), _got(0.6, 4.0, 45)), "twice": False})
            status, said = _quietly(after_run)
            assert status is None and "NOT A PASS" not in said, (status, said)
        finally:
            other_rigs = real


# ---- by hand: the history, and recording a baseline ---------------------

# options of the commands below that take a value
VALUED = ("--profile", "--runs", "--at-least", "--rest", "--accept", "--without", "--only")


def _option(argv, name, default):
    return argv[argv.index(name) + 1] if name in argv[:-1] else default


def _words(argv):
    """The arguments that are neither options nor an option's value."""
    return [a for i, a in enumerate(argv) if not a.startswith("-") and (i == 0 or argv[i - 1] not in VALUED)]


def _history(argv):
    profile = _option(argv, "--profile", PROFILE)
    wanted = _words(argv)
    key = "work" if "--work" in argv else "wake" if "--wake" in argv else "work_avg" if "--avg" in argv else "gui"
    everywhere = "--all" in argv
    runs = runs_of(read_history(None if everywhere else profile, None if "--any-tree" in argv or everywhere else REPO))
    if not runs:
        print("no run kept in %s for %s%s" % (history_path(), "any machine" if everywhere else profile,
                                              "" if "--any-tree" in argv or everywhere else " and this tree (%s; --any-tree for every tree)" % REPO))
        print("kept there: " + ("; ".join(sorted(set("%s of %s" % (e.get("profile"), e.get("tree")) for e in read_history()))) or "nothing"))
        return 1
    if "--list" in argv:
        # the runs by their names, as `forget` takes them
        for run, r in runs.items():
            first = next(iter(r.values()))
            verdicts = collections.Counter(e.get("verdict") for e in r.values())
            print("%s  %s  %s%s  %s  %s" % (run, first.get("at", "?"), first.get("commit") or "?", "+" if first.get("dirty") else "",
                                            ", ".join("%d %s" % (n, v) for v, n in sorted(verdicts.items(), key=str)), first.get("tree")))
        return 0
    width = _width()
    fit = max(1, (min(width, 400) - 22 - (12 if key == "gui" else 0)) // 8)
    last = list(runs.items())[-fit:]
    _say("The GUI thread's %s; a column a run, the oldest first, the last %d of %d (%s). * after a number: measured again, a measurement had "
         "failed. F: it failed. + after a commit: with changes on top." % (
             {"gui": "share of one CPU, in per cent", "work": "work, in millions of instructions a second",
              "work_avg": "work averaged over all windows, in millions of instructions a second", "wake": "wakeups a second"}[key],
             len(last), len(runs), "every machine" if everywhere else profile), width)
    firsts = [next(iter(r.values())) for _, r in last]
    print(("%-22s%s" % ("day", "".join(" %6s " % run[4:8] for run, _ in last))).rstrip())
    print(("%-22s%s" % ("time", "".join(" %6s " % run[9:13] for run, _ in last))).rstrip())
    print(("%-22s%s" % ("commit", "".join(" %6s%s" % ((f.get("commit") or "?")[:6], "+" if f.get("dirty") else " ") for f in firsts))).rstrip())
    for state in STATES:
        if wanted and state.name not in wanted:
            continue
        cells = []
        for _, r in last:
            e = r.get(state.name)
            flag = " " if e is None else "F" if e.get("verdict") == "FAIL" else "*" if e.get("twice") else " "
            cells.append(" " + _num(e.get(key) if e else None, 6, 2 if key == "gui" else 1) + flag)
        print(("%-22s%s%s" % (state.name, "".join(cells), "  budget %g" % (budget_of(state.name) or 0) if key == "gui" else "")).rstrip())
    return 0


# what `record` holds a new number to: the recorded key, and the kind of
# tolerance over the old number past which it is "worse"
HELD = (("gui", "gui"), ("work", "work"), ("work_avg", "avg"), ("wake", "wake"), ("growth", "growth"))


def _entry(state, last):
    """What is recorded of a state, from its measurements (history
    lines): the median of each number, the most its GUI thread took in
    any of them, and the marks."""
    name = state.name

    def median(key, places=2):
        return round(statistics.median(e[key] for e in last), places)

    def have(key):
        return all(_is_number(e.get(key)) for e in last)

    entry = {"gui": median("gui"), "most": round(max(e["gui"] for e in last), 2), "shell": median("shell"), "sway": median("sway"),
             "wake": median("wake", 1)}
    if have("gui_avg"):
        entry["gui_avg"] = median("gui_avg")
    if have("work"):
        entry["work"] = median("work")
    if have("work_avg") and have("work_max"):
        entry["work_avg"] = median("work_avg")
        entry["work_max"] = round(max(e["work_max"] for e in last), 2)
    if state.follows and have(state.follows):
        entry[state.follows] = int(median(state.follows, 0))
    if growth_budget_of(name) is not None and have("growth"):
        entry["growth"] = median("growth")
        if entry["growth"] > growth_budget_of(name):
            entry["growth_overrun"] = True
    # over its budget in any of the runs it is recorded from: a state at
    # its budget is an overrun, or the next noisy run fails
    if over(entry["most"], budget_of(name) or 0):
        entry["overrun"] = True
    return entry


def _record(argv):
    count = int(_option(argv, "--runs", 3))
    least = int(_option(argv, "--at-least", count))
    profile = _option(argv, "--profile", PROFILE)
    rest = float(_option(argv, "--rest", QUIET))
    accept = set(a for a in _option(argv, "--accept", "").split(",") if a)
    without = set(a for a in _option(argv, "--without", "").split(",") if a)
    only = set(a for a in _option(argv, "--only", "").split(",") if a)
    unknown = sorted((accept | without | only) - set(s.name for s in STATES) - {"all"})
    if unknown:
        print("no such state: %s" % ", ".join(unknown))
        return 2
    if only and not _dict(_dict(BASE.get("recorded")).get(profile)).get("states"):
        print("--only records some states again in a record there is: there is none for %s" % profile)
        return 2
    assert not BROKEN, BROKEN
    # which runs count: this tree's, made on a commit with nothing on top,
    # all at the commit of the latest
    runs, left = [], collections.Counter()
    for run, r in runs_of(read_history(profile)).items():
        first = next(iter(r.values()))
        if "--any-tree" not in argv and first.get("tree") != REPO:
            left["of another tree (--any-tree takes them)"] += 1
        elif "--dirty" not in argv and first.get("dirty"):
            left["of a tree with changes on top of its commit (--dirty takes them)"] += 1
        else:
            runs.append((run, first, r))
    if runs and "--mixed" not in argv:
        commit = runs[-1][1].get("commit")
        left["at another commit than the latest, %s (--mixed takes them)" % commit] += sum(1 for _, f, _r in runs if f.get("commit") != commit)
        runs = [x for x in runs if x[1].get("commit") == commit]
    states, short, used, failed = {}, [], set(), 0
    for state in STATES:
        n = state.name
        if n in without or (only and n not in only):
            continue
        # the last measurements of the state on a quiet machine, whichever
        # of those runs they are in: on a shared machine few runs are
        # quiet throughout. One that failed is not what the state costs
        good = [(run, r[n]) for run, _f, r in runs if n in r and _is_number(r[n].get("gui")) and _is_number(r[n].get("rest")) and r[n]["rest"] <= rest]
        if "--failed" not in argv:
            failed += sum(1 for _run, e in good if e.get("verdict") == "FAIL")
            good = [(run, e) for run, e in good if e.get("verdict") != "FAIL"]
        last = good[-count:]
        if len(last) < least:
            short.append("%s (%d)" % (n, len(last)))
            continue
        used.update(run for run, _e in last)
        states[n] = _entry(state, [e for _run, e in last])
        states[n]["_n"] = len(last)
    print("for %s" % profile)
    for run, first, r in runs:
        print("  %s run %s of %s, %s%s, %d states" % ("used" if run in used else "    ", run, first.get("at", "?"), first.get("commit") or "?",
                                                    " with changes" if first.get("dirty") else "", len(r)))
    for why, n in left.items():
        if n:
            print("  left out: %d runs %s" % (n, why))
    if failed:
        print("  left out: %d measurements that failed (--failed takes them)" % failed)
    if short:
        _say("%d measurements on a quiet machine (the rest of it under %g%% of one CPU) are wanted of each state; too few of: %s. Run "
             "tools/rig/run --cpu again, on this tree as it is committed%s." % (
                 least, rest, ", ".join(short), "" if runs else " (no run of it is in %s)" % history_path()), _width())
        return 1
    # what moved against the record there is, and what got worse
    old = _dict(_dict(_dict(BASE.get("recorded")).get(profile)).get("states"))
    moved, worse = [], []
    for n, new in states.items():
        was = _dict(old.get(n))
        if not was:
            continue
        said, bad = [], False
        for key, kind in HELD:
            a, b = was.get(key), new.get(key)
            if not (_is_number(a) and _is_number(b)):
                continue
            if abs(b - a) > max(0.05 * abs(a), 0.05):
                said.append("%s %g -> %g" % (key, a, b))
            if b > a + tolerance(kind, a, n):
                bad = True
        if new.get("overrun") and not was.get("overrun"):
            said.append("now over its budget of %g (the most it took: %g)" % (budget_of(n) or 0, new["most"]))
            bad = True
        if new.get("growth_overrun") and not was.get("growth_overrun") and _is_number(was.get("growth")):
            bad = True
        if said:
            moved.append("  %s%s: %s" % ("WORSE " if bad else "", n, ", ".join(said)))
        if bad:
            worse.append(n)
    if moved:
        print("against what was recorded:")
        print("\n".join(moved))
    refused = [n for n in worse if n not in accept and "all" not in accept]
    if refused:
        _say("Not written: %s got worse past the tolerance, or newly over the budget: %s. A record takes that only by name: "
             "--accept %s (or --accept all), and the commit says why." % (_so_many(len(refused), "state"), ", ".join(refused), ",".join(refused)), _width())
        return 1
    least_had = min(e.pop("_n") for e in states.values())
    firsts = [first for run, first, _r in runs if run in used]
    # where the numbers are from
    entry = {"when": time.strftime("%Y-%m-%d"), "commits": sorted(set(f.get("commit") or "?" for f in firsts)), "runs": sorted(used),
             "measurements": least_had, "rest_under": rest,
             "platform_profile": _dict(firsts[-1].get("machine")).get("platform_profile", "") if firsts else ""}
    if any(f.get("dirty") for f in firsts):
        entry["dirty"] = True
    if "--any-tree" in argv:
        entry["trees"] = sorted(set(str(f.get("tree")) for f in firsts))
    if worse:
        entry["accepted"] = sorted(worse)
    if only:
        # these states alone, each with where it is from; the rest of the
        # record stays as it is
        whole = copy.deepcopy(BASE["recorded"][profile])
        for n, new in states.items():
            whole["states"][n] = dict(new, **{"from": entry})
        whole["states"] = {s.name: whole["states"][s.name] for s in STATES if s.name in whole["states"]}
        if isinstance(whole.get("without"), list):
            whole["without"] = [n for n in whole["without"] if n not in states]
            if not whole["without"]:
                del whole["without"]
        entry = whole
    else:
        if without:
            entry["without"] = sorted(without)
        entry["states"] = states
    BASE.setdefault("recorded", {})[profile] = entry
    with open(BASELINE + ".tmp", "w") as f:
        json.dump(BASE, f, indent=2)
        f.write("\n")
    os.replace(BASELINE + ".tmp", BASELINE)
    overruns = [n for n in states if states[n].get("overrun") or states[n].get("growth_overrun")]
    _say("recorded %s, the median of the last %d measurements of each (at least %d); %d over budget: %s" % (
        _so_many(len(states), "state"), count, least_had, len(overruns), ", ".join(overruns) or "none"), _width())
    return 0


def _forget(argv):
    runs = set(_words(argv))
    if not runs:
        print("which run? `check_cpu.py history` names them in full in %s" % history_path())
        return 2
    known = set(e.get("run") for e in read_history())
    gone = forget(runs)
    print("%d lines of %s taken out of %s%s" % (gone, ", ".join(sorted(runs & known)) or "no run", history_path(),
                                               "; not there: %s" % ", ".join(sorted(runs - known)) if runs - known else ""))
    return 0 if runs <= known else 1


if __name__ == "__main__":
    if sys.argv[1:2] == ["history"]:
        sys.exit(_history(sys.argv[2:]))
    if sys.argv[1:2] == ["record"]:
        sys.exit(_record(sys.argv[2:]))
    if sys.argv[1:2] == ["forget"]:
        sys.exit(_forget(sys.argv[2:]))
    print(__doc__)
    sys.exit(0 if sys.argv[1:2] in ([], ["-h"], ["--help"]) else 2)
