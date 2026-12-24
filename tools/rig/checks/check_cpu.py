# tools/rig/checks/check_cpu.py
"""What the shell costs in CPU, state by state, against the budgets of
cpu_baseline.json: the desktop idle, each dashboard page, bar panel and
app window open, a window being resized, the assistant writing a long
reply, the screens off and the session locked. It measures, so it runs
alone: `tools/rig/run --cpu`, one rig at a time, and no other run holds
these checks.

How it measures. Each thread's time on a CPU is read from
/proc/PID/task/TID/schedstat (nanoseconds; the clock ticks of stat where
a kernel has no schedstat) at both ends of a window of two seconds:
three or five windows a state, after a pause for the state to settle, and
the median counts. Nothing is asked of the shell inside a window: a probe
costs its main thread over a millisecond. The first state is the idle
desktop of a shell just started; before the others every plate, panel and
window is opened and closed once (warm_up), since what the shell loads
then stays and goes on costing, and a state's numbers must not depend on
which states came before it. What is kept of a state:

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

What fails:
- a state that does more work than was recorded for it (over its
  tolerance), whether it is within its budget or not;
- a state over its GUI budget with no overrun recorded, or far over the
  one recorded;
- a state that should be still (idle, the bar hidden, the screens off,
  locked) whose GUI thread wakes more often than was recorded;
- the screens off, and something still draws: any render thread, or sway,
  at work.
A state that fails is measured a second time before it is failed: the
shell answers what happens on the machine, and one such moment is not a
state got worse. Where today's shell does not meet a budget the baseline
holds what it measured instead, and the check says XFAIL (a known
overrun) as long as it is no worse than that, and XPASS once it is under
the budget. The XFAIL lines are the to-do list. A state measured while
the rest of the machine took more than BUSY is never failed, only
skipped.

A second rig, with WAYLAND_DEBUG=client, counts the commits of each
surface in a few of the states (the protocol log names each layer surface
by its namespace): which surface draws how often is the same on any
machine, and a still state with a surface that commits is the plainest
sign of something left ticking.

Time depends on the machine, and on mains or battery (the governor): a
run's time is judged only against what was recorded for the same machine,
power source and governor (the baseline's "recorded"); work and wakeups
are held to what the same machine recorded on any power source. Every
state of every run is appended to cpu-history.jsonl in the rig's cache
with the machine, the power source, the governor, the tree and its
commit beside it.

    python3 tools/rig/checks/check_cpu.py history [--work|--wake] [--all] [STATE...]
        the runs kept for this machine and power source, a column each:
        a slow creep shows here
    python3 tools/rig/checks/check_cpu.py record [--runs 3] [--at-least N] [--rest P]
        write the medians of the last three measurements of each state
        (those made on a quiet machine) into cpu_baseline.json, as what
        this machine measures on this power source; with fewer than
        three of a state it refuses, unless --at-least allows fewer.
        Quiet is the rest of the machine under one CPU: --rest 150
        takes what was measured with up to a CPU and a half busy, for a
        machine that is never quieter (the entry says so, "rest_under")
    Both take --profile "MACHINE, on POWER, GOVERNOR" for another power
    source of the history than the one the machine is on now.
"""

import contextlib
import fcntl
import json
import math
import os
import platform
import re
import socket
import statistics
import struct
import subprocess
import sys
import threading
import time

if __name__ == "__main__":
    sys.dont_write_bytecode = True
    sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import rig as rigmod  # noqa: E402
from rig import REPO, KnownBug, Skip, static  # noqa: E402

# a rig of its own, never beside another: "alone" keeps these checks out
# of every run but `tools/rig/run --cpu`.
# appearance.ambientFps is held at 5, the rate the default (20) has on a
# quiet machine. Left to itself the ambient tick follows the machine's
# load (services/Pulse.qml), and in a rig that load is the rig's own
# drawing in software and whatever else the machine is doing: the idle
# desktop then woke 45 to 85 times a second from one run to the next.
RIG = {"group": "cpu", "alone": True, "timeout": 180, "config": {"appearance": {"ambientFps": 5}}}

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
CLASSES = ("gui", "render", "llvmpipe", "other")
# what is kept of a state: the median of each over its windows
NUMBERS = CLASSES + ("shell", "sway", "wake", "rest", "work")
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

def load_baseline():
    """(the baseline, "") or ({}, what is wrong with it). Read as the file
    is loaded, by every runner: it must be cheap and must not raise."""
    try:
        with open(BASELINE) as f:
            data = json.load(f)
        if not isinstance(data, dict) or not isinstance(data.get("budgets"), dict):
            return {}, "%s has no \"budgets\"" % BASELINE_REL
        return data, ""
    except (OSError, ValueError) as e:
        return {}, "%s can't be read: %s" % (BASELINE_REL, e)


BASE, BROKEN = load_baseline()


def _dict(value):
    return value if isinstance(value, dict) else {}


def tolerance(kind, value, name=""):
    """How far over a recorded number a run may be before it counts as
    worse: so many points, or so much of the number, whichever is more.
    A state can have a ratio of its own ("states"), where what it does
    comes in bursts that a few windows catch more or fewer of."""
    t = _dict(_dict(BASE.get("tolerance")).get(kind))
    ratio = _dict(t.get("states")).get(name, t.get("ratio", 0))
    return max(float(t.get("points", 0)), float(ratio) * value)


def budget_of(name):
    b = _dict(BASE.get("budgets")).get(name)
    return float(b) if isinstance(b, (int, float)) and not isinstance(b, bool) else None


def recorded_of(name, profile=None):
    """What this machine measured in that state on this power source and
    governor when the baseline was recorded, or None."""
    states = _dict(_dict(_dict(BASE.get("recorded")).get(profile or PROFILE)).get("states"))
    r = states.get(name)
    return r if isinstance(r, dict) and isinstance(r.get("gui"), (int, float)) else None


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


def over(value, budget):
    return value > (budget if budget > 0 else ZERO)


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


def other_rigs(rig):
    """The scratch dirs of other rigs that are up (anything that carries a
    rig's XDG_RUNTIME_DIR but this one's). Only read, never touched."""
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
                if d != rig.run_dir:
                    found.add(os.path.dirname(d))
    return sorted(found)


def measure(rig, state):
    """The state's windows, and the median of each number over them:
    {"gui", "render", "llvmpipe", "other", "shell", "sway", "wake",
    "rest" (what the rest of the machine took), "work" (None without the
    counter), "windows": the GUI share of each, "busy": the rest of the
    machine was too much at work for this to be judged}."""
    time.sleep(state.settle)
    sampler = Sampler(rig)
    stop = threading.Event()
    worker = None
    if state.during:
        worker = threading.Thread(target=state.during, args=(rig, stop), daemon=True)
        worker.start()
    try:
        rows = [sampler.window(state.seconds) for _ in range(state.windows)]
    finally:
        stop.set()
        if worker is not None:
            worker.join(20)
        sampler.work.close()
    got = {k: None if any(r[k] is None for r in rows) else statistics.median(r[k] for r in rows) for k in NUMBERS}
    got["windows"] = [round(r["gui"], 3) for r in rows]
    got["busy"] = got["rest"] > BUSY
    return got


# ---- the verdict -------------------------------------------------------

def _is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def verdict(state, got):
    """(status, text) for what a state measured: "PASS"; "XFAIL", over
    its budget but no worse than recorded; "FAIL"; or "SKIP", where it
    cannot be judged (over its budget with nothing recorded for this
    machine, or the machine was busy)."""
    name = state.name
    budget = budget_of(name)
    if budget is None:
        return "FAIL", "%s has no budget for %s" % (BASELINE_REL, name)
    rec = recorded_of(name)
    kin, kin_profile = kin_of(name)
    gui = got["gui"]
    said = "GUI %.2f%% of one CPU (budget %g%%), %s, %.0f wakeups/s; shell %.1f%%, sway %.1f%%" % (
        gui, budget, "%.1f M instructions/s" % got["work"] if got["work"] is not None else "no instruction counter", got["wake"], got["shell"], got["sway"])
    wrong = []
    # what holds on any machine: nothing draws while the screens are off
    if state.off:
        drawn = got["render"] + got["llvmpipe"]
        if drawn > ZERO:
            wrong.append("something draws with the screens off: the render threads took %.2f%%" % drawn)
        if got["sway"] > ZERO:
            wrong.append("the compositor works with the screens off: %.2f%%" % got["sway"])
    # worse than recorded, by the two steady measures
    if kin and got["work"] is not None and _is_number(kin.get("work")):
        most = kin["work"] + tolerance("work", kin["work"], name)
        if got["work"] > most:
            wrong.append("the GUI thread does more work than recorded: %.1f M instructions/s against %.1f (at most %.1f)" % (got["work"], kin["work"], most))
        elif got["work"] < kin["work"] - tolerance("work", kin["work"], name):
            said += " (less work than the %.1f recorded: record again to hold it there)" % kin["work"]
    if state.still and kin and _is_number(kin.get("wake")):
        most = kin["wake"] + tolerance("wake", kin["wake"], name)
        if got["wake"] > most:
            wrong.append("it should be still, and the GUI thread wakes %.0f times a second (recorded %.0f, at most %.0f)" % (got["wake"], kin["wake"], most))
    # the budget, in time
    status = "PASS"
    if over(gui, budget):
        if rec is not None:
            most = rec["gui"] + tolerance("gui", rec["gui"], name)
            if over(rec["gui"], budget) and not rec.get("overrun"):
                # (a budget lowered by hand: the mark is the say-so)
                wrong.append("GUI %.2f%% is over its budget of %g%%, and the %.2f%% recorded for it is not marked as a known overrun" % (
                    gui, budget, rec["gui"]))
            elif gui > most:
                wrong.append("GUI %.2f%% against a budget of %g%%: worse than the %.2f%% recorded (at most %.2f%%)" % (gui, budget, rec["gui"], most))
            else:
                status = "XFAIL"
                said = "%s: %s; recorded %.2f%%, fails over %.2f%%" % ("over its budget, as recorded" if rec.get("overrun") else "at its budget",
                                                                     said, rec["gui"], most)
        elif kin is not None and kin.get("overrun") and over(kin["gui"], budget):
            status = "XFAIL"
            said = "over its budget, as recorded on another power source (%s: %.2f%%): %s" % (kin_profile, kin["gui"], said)
        elif PROFILE in _dict(BASE.get("recorded")):
            wrong.append("GUI %.2f%% is over its budget of %g%%, and no overrun is recorded for it" % (gui, budget))
        else:
            status = "SKIP"
            said = "GUI %.2f%% is over its budget of %g%%, and nothing is recorded for this machine, power source and governor (%s) to say " \
                   "if that is new: run --cpu three times, then `check_cpu.py record`" % (gui, budget, PROFILE)
    if wrong:
        if got["busy"]:
            return "SKIP", "the machine was busy (the rest of it took %.0f%% of a CPU), so this is not judged: %s" % (got["rest"], "; ".join(wrong))
        return "FAIL", "; ".join(wrong) + " [%s]" % said
    return status, said


def mark_of(name):
    """The known-bug mark of a state whose recorded number is over its
    budget on this machine: (reason, racy), or None."""
    budget = budget_of(name)
    rec, profile = kin_of(name)
    if budget is None or rec is None or not rec.get("overrun") or not over(rec["gui"], budget):
        return None
    # one that a quiet run can bring under the budget is not gone for
    # that; and time on another power source says little
    racy = profile != PROFILE or not over(rec["gui"] - tolerance("gui", rec["gui"], name), budget)
    return ("%s: %s is recorded over its budget (GUI %.2f%% against %g%%) on %s. Under it for good? Then record again: "
            "python3 %s record" % (BASELINE_REL, name, rec["gui"], budget, profile, os.path.relpath(__file__, REPO)), racy)


# ---- history -----------------------------------------------------------

_tree = {}


def tree_facts():
    """The commit this tree is at, and whether it has changes on top."""
    if not _tree:
        def git(*args):
            try:
                return subprocess.run(["git", "-C", REPO] + list(args), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                      stderr=subprocess.DEVNULL, text=True, timeout=20).stdout
            except (OSError, subprocess.TimeoutExpired):
                return ""
        _tree.update({"tree": REPO, "commit": git("rev-parse", "--short", "HEAD").strip(), "dirty": bool(git("status", "--porcelain").strip())})
    return _tree


def history_path():
    return os.path.join(rigmod.cache_dir(), "cpu-history.jsonl")


def append_history(entry):
    """One line a state a run, as it is measured: an interrupted run keeps
    what it had. Shared by every tree, so each line says which."""
    line = dict(entry, run=RUN_ID, at=time.strftime("%Y-%m-%dT%H:%M:%S"), profile=PROFILE, machine=MACHINE,
                load=float((_read("/proc/loadavg").split() or ["0"])[0]), **tree_facts())
    try:
        path = history_path()
        with open(path + ".lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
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


def read_history(profile=None):
    """The lines kept, oldest first; for one profile when given."""
    out = []
    try:
        with open(history_path()) as f:
            for line in f:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                if isinstance(e, dict) and (profile is None or e.get("profile") == profile):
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


# ---- the table ---------------------------------------------------------

ROWS = []
COMMIT_ROWS = []


def _num(value, width=6, places=2):
    return "%*.*f" % (width, places, value) if isinstance(value, (int, float)) else "%*s" % (width, "-")


def after_run():
    """The runner calls this when the run is over: the table."""
    if not ROWS and not COMMIT_ROWS:
        return
    m = MACHINE
    print("\nCPU per state: the median of each state's windows")
    print("%s, on %s; governor %s, EPP %s, platform profile %s; load %s" % (
        machine_of(m), m["power"], m["governor"] or "-", m["epp"] or "-", m["platform_profile"] or "-", (_read("/proc/loadavg").split() or ["?"])[0]))
    facts = tree_facts()
    print("tree %s at %s%s; run %s; history: %s" % (facts["tree"], facts["commit"] or "?", " with changes" if facts["dirty"] else "", RUN_ID, history_path()))
    if PROFILE not in _dict(BASE.get("recorded")):
        print("nothing is recorded in %s for this machine on this power source and governor: an overrun in time is not judged" % BASELINE_REL)
    if ROWS:
        earlier = [r for run, r in runs_of(read_history(PROFILE)).items() if run != RUN_ID][-10:]

        def past(name, key):
            v = [r[name][key] for r in earlier if name in r and _is_number(r[name].get(key))]
            return "%.2f x%d" % (statistics.median(v), len(v)) if v else "-"

        print()
        print("%-26s | %6s %11s %6s %8s %10s | %6s %8s %10s | %6s %8s | %6s %5s %5s | %s" % (
            "state", "GUI %", "windows", "budget", "recorded", "earlier", "work", "recorded", "earlier", "wake/s", "recorded", "shell", "sway", "rest",
            "verdict"))
        for state, got, status, text in ROWS:
            rec, kin = recorded_of(state.name), kin_of(state.name)[0]
            word = status
            if status == "XFAIL":
                word = "XFAIL at its budget" if rec and not rec.get("overrun") else "XFAIL known overrun"
            elif status == "SKIP":
                word = "SKIP busy machine" if got["busy"] else "SKIP nothing recorded"
            print("%-26s | %s %11s %6s %s %10s | %s %s %10s | %s %s | %s %s %s | %s" % (
                state.name, _num(got["gui"]), "%.2f..%.2f" % (min(got["windows"]), max(got["windows"])), "%g" % (budget_of(state.name) or 0),
                _num(rec["gui"] if rec else None, 8), past(state.name, "gui"),
                _num(got["work"], 6, 1), _num(kin.get("work") if kin else None, 8, 1), past(state.name, "work"),
                _num(got["wake"], 6, 0), _num(kin.get("wake") if kin else None, 8, 0), _num(got["shell"], 6, 1), _num(got["sway"], 5, 1),
                _num(got["rest"], 5, 0), word))
        print("GUI %: the shell's main thread, in per cent of one CPU; the number with a budget. work: what that thread did, in millions of "
              "instructions a second.")
        print("wake/s: how often it woke. shell, sway: every thread of each, in per cent of one CPU (software drawing in a rig). "
              "rest: what the rest of the machine took meanwhile")
        print("(over %.0f: not for recording; over %.0f: not judged). earlier: the median of the runs before, and how many." % (QUIET, BUSY))
    if COMMIT_ROWS:
        print()
        print("Commits a second by surface, counted on a second rig (WAYLAND_DEBUG=client); in brackets, what the state is allowed")
        for state, rates, allow, status in COMMIT_ROWS:
            shown = ", ".join("%s %.1f (%g)" % (k, rates[k], allow.get(k, 0)) for k in sorted(rates, key=lambda k: -rates[k]) if rates[k] > 0)
            print("%-26s %-6s %s" % (state.name, status, shown or "none"))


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
WINDOWS = ["files", "editor", "assistant", "settings", "grapher", "calendar", "shiftlog", "alarms", "processes", "netmon", "units",
           "storage", "displays", "network", "bluetooth", "plant", "mimic", "cheatsheet"]
PAGES = ["dashboard", "media", "performance", "weather", "operator", "simulator"]
RESIZES_A_SECOND = 10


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


def resizer(rig, stop):
    """Resize the settings window so many times a second, by the clock:
    the load follows the rate, so the rate is fixed. Over sway's socket
    itself, not a swaymsg a time (ten processes a second would be the
    machine's load, not the shell's)."""
    title = rig.probe("ShellApps.find('settings').title")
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
            try:
                s.sendall(b"i3-ipc" + struct.pack("<II", len(command), 0) + command)
                take(struct.unpack("<II", take(14)[6:])[0])
            except OSError:
                return
            i += 1
            stop.wait(max(0.0, began + i / RESIZES_A_SECOND - time.monotonic()))


@contextlib.contextmanager
def streaming(rig):
    rig.ipc("assistant", "chat")
    rig.wait_plate("assistant", True)
    try:
        # (longer than every window of the state; it is stopped after)
        assert rig.ipc("assistant", "ask", "stream 40 for the CPU check") == "sent"
        rig.wait_probe("Assistant.busy", True, 10)
        yield
        rig.probe("Assistant.chat.stop()")
        rig.wait_probe("Assistant.busy", False, 15)
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)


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
    in it (more windows, and its wakeups are held to what was recorded).
    off: the screens are off, so nothing may draw. during: a function
    (rig, stop) run in a thread while the windows are taken. commits: its
    surfaces' commits are counted too, on the second rig. lock: it locks
    the rig, for good."""

    def __init__(self, name, doc, scene, settle=1.5, windows=3, seconds=2.0, still=False, off=False, during=None, commits=False, lock=False,
                 fresh=False, warms=False, once=False):
        self.name, self.doc, self.scene = name, doc, scene
        self.settle, self.windows, self.seconds = settle, windows, seconds
        self.still, self.off, self.during, self.commits, self.lock = still, off, during, commits, lock
        # fresh: measured on a shell that has had nothing open. warms: its
        # scene is one of those gone through once before the others
        self.fresh, self.warms = fresh, warms
        # once: it cannot be measured a second time as it was the first
        # (a reply that grows as it is written)
        self.once = once


STATES = [
    # (the shell has just come up: longer to settle)
    State("idle", "The desktop idle on a shell just started: the bar, the frame, nothing opened yet.", nothing, settle=5.0, windows=5, still=True,
          commits=True, fresh=True),
    State("bar_hidden", "The bar hidden.", bar_hidden, settle=2.0, windows=5, still=True),
]
STATES += [State("dashboard_" + p, "The dashboard down on its %s page." % p, dashboard(p), commits=p == "dashboard", warms=True) for p in PAGES]
STATES += [
    State("popout_clock", "A bar panel open and still: the clock.", popout("clock"), commits=True, warms=True),
    State("popout_core", "A bar panel that moves: the core.", popout("core"), warms=True),
    State("launcher", "The launcher open.", plate("launcher", "launcher"), commits=True, warms=True),
    State("fuelmap", "The fuel map open.", fuelmap, commits=True, warms=True),
    State("apps", "The apparatus rack open.", plate("apps", "apps"), warms=True),
]
# (the plant room reads the Nix store as it opens: some seconds of commands)
STATES += [State("window_" + k, "The %s window open and idle." % k, window(k), commits=k == "settings", warms=True, settle=6.0 if k == "plant" else 1.5)
           for k in WINDOWS]
STATES += [
    State("window_resized", "A window (settings) resized %d times a second." % RESIZES_A_SECOND, resized, settle=1.0, during=resizer),
    State("assistant_streaming", "The assistant writing a long reply (the fake claude's `stream`).", streaming, settle=1.0, once=True),
    # (the GUI thread takes a few seconds to wind down after the screens go)
    State("screens_off", "The screens off.", screens_off, settle=4.0, windows=5, still=True, off=True, commits=True),
    State("screens_off_dashboard", "The screens off with the dashboard left down.", dashboard_screens_off, settle=4.0, windows=5, still=True, off=True),
    State("idle_after", "The desktop idle again, after all of the above: what was opened and closed should be still.", nothing, settle=3.0, windows=5,
          still=True),
    # last: a locked rig stays locked
    State("locked", "The session locked.", locked, settle=3.0, windows=5, still=True, commits=True, lock=True),
    State("locked_screens_off", "The session locked and the screens off.", locked_screens_off, settle=3.0, windows=5, still=True, off=True,
          commits=True, lock=True),
]


def _same_power():
    """Skip when the machine was plugged in or unplugged, or its governor
    changed, since this run began: the run's numbers are filed and judged
    under what it began with."""
    now = profile_of(machine())
    if now != PROFILE:
        raise Skip("the power source or governor changed during the run (it began as %s, and is now %s): run it again" % (PROFILE, now))


def _refuse_locked(rig, state):
    if rig.dir in _locked and not state.lock:
        raise Skip("this rig was locked by a check before, and a rig cannot be unlocked")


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


def _cpu_check(state):
    def check(rig):
        assert not BROKEN, BROKEN
        _refuse_locked(rig, state)
        if state.fresh and rig.dir in _warm:
            raise Skip("this rig's shell has had everything open: this state is measured on one just started")
        others = other_rigs(rig)
        if others:
            raise Skip("another rig is up (%s): beside it the numbers mean nothing. Run --cpu alone" % ", ".join(others))
        _same_power()
        if not state.fresh:
            warm_up(rig)
        again = ""
        with state.scene(rig):
            got = measure(rig, state)
            _same_power()
            status, text = verdict(state, got)
            if status == "FAIL" and not state.once:
                # a failure has to hold: the shell answers what happens on
                # the machine (a drive, a unit, a notification), and one
                # such moment is not a state got worse. Measured once more
                again = text
                got = measure(rig, state)
                _same_power()
                status, text = verdict(state, got)
                text += " (measured twice: the first time %s)" % ("it failed too" if status == "FAIL" else "it failed: " + again.split(" [")[0])
        ROWS.append((state, got, status, text))
        append_history(dict({k: None if got[k] is None else round(got[k], 3) for k in NUMBERS}, kind="cpu", state=state.name,
                            windows=got["windows"], busy=got["busy"], budget=budget_of(state.name), verdict=status, twice=bool(again)))
        if status == "SKIP":
            raise Skip(text)
        if status == "XFAIL":
            raise KnownBug(text)
        assert status == "PASS", text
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
        _refuse_locked(rig, state)
        wire = wire_of(rig)
        with state.scene(rig):
            time.sleep(state.settle)
            wire.read_to(os.path.getsize(rig.shell_log))
            began = time.monotonic()
            time.sleep(COMMIT_SECONDS)
            counts = wire.read_to(os.path.getsize(rig.shell_log))
            seconds = time.monotonic() - began
        assert wire.name, "no surface in the shell's log: is WAYLAND_DEBUG=client still what libwayland reads?"
        rates = {k: round(v / seconds, 2) for k, v in counts.items()}
        status, text = commit_verdict(state.name, rates, seconds)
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


for _state in STATES:
    globals()["check_" + _state.name] = _cpu_check(_state)
for _state in STATES:
    if _state.commits:
        globals()["check_commits_" + _state.name] = _commit_check(_state)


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
    for kind in ("gui", "work", "wake"):
        t = _dict(_dict(BASE.get("tolerance")).get(kind))
        if not all(isinstance(t.get(k), (int, float)) and t[k] >= 0 for k in ("points", "ratio")):
            wrong.append("tolerance.%s wants points and ratio" % kind)
        wrong += ["tolerance.%s.states names %s, which is no state" % (kind, n) for n in _dict(t.get("states")) if n not in names]
    budgets = BASE["budgets"]
    wrong += ["no budget for the state %s" % n for n in names if budget_of(n) is None or budget_of(n) < 0]
    wrong += ["a budget for %s, which is no state" % n for n in budgets if n not in names]
    counted = [s.name for s in STATES if s.commits]
    commits = _dict(BASE.get("commits"))
    wrong += ["no \"commits\" entry for the state %s" % n for n in counted if not isinstance(commits.get(n), dict)]
    wrong += ["commits of %s, a state whose commits are not counted" % n for n in commits if n not in counted]
    for n, c in commits.items():
        for part in ("allow", "known"):
            if not isinstance(_dict(c).get(part), dict) or not all(isinstance(v, (int, float)) for v in c[part].values()):
                wrong.append("commits.%s.%s is not {surface: commits a second}" % (n, part))
    for profile, rec in _dict(BASE.get("recorded")).items():
        for n, r in _dict(_dict(rec).get("states")).items():
            if n not in names:
                wrong.append("recorded for %s: %s is no state" % (profile, n))
            elif not isinstance(_dict(r).get("gui"), (int, float)):
                wrong.append("recorded for %s: %s has no gui number" % (profile, n))
            elif budget_of(n) is not None and bool(r.get("overrun")) != over(r["gui"], budget_of(n)):
                wrong.append("recorded for %s: %s measured %g against a budget of %g, so \"overrun\" should be %s" % (
                    profile, n, r["gui"], budget_of(n), "true" if over(r["gui"], budget_of(n)) else "left out"))
    have, want = set(WINDOWS), set(_registry_windows())
    assert len(want) > 10, "only %d windows read from services/ShellApps.qml" % len(want)
    wrong += ["the app %s has a window and no state here: add its key to WINDOWS and a budget for window_%s" % (k, k) for k in sorted(want - have)]
    wrong += ["WINDOWS names %s, which the registry has no window for" % k for k in sorted(have - want)]
    assert not wrong, "%s:\n%s" % (BASELINE_REL, "\n".join(wrong))


# ---- by hand: the history, and recording a baseline ---------------------

def _option(argv, name, default):
    return argv[argv.index(name) + 1] if name in argv[:-1] else default


def _history(argv):
    profile = _option(argv, "--profile", PROFILE)
    wanted = [a for i, a in enumerate(argv) if not a.startswith("-") and argv[i - 1:i] != ["--profile"]]
    key = "work" if "--work" in argv else "wake" if "--wake" in argv else "gui"
    runs = runs_of(read_history(None if "--all" in argv else profile))
    if not runs:
        print("no run kept in %s for %s" % (history_path(), "any machine" if "--all" in argv else profile))
        print("kept there: " + ("; ".join(sorted(set(str(e.get("profile")) for e in read_history()))) or "nothing"))
        return 1
    last = list(runs.items())[-12:]
    print("The GUI thread's %s; a column a run, the oldest first (%s)" % (
        {"gui": "share of one CPU, in per cent", "work": "work, in millions of instructions a second", "wake": "wakeups a second"}[key],
        "every machine" if "--all" in argv else profile))
    print("%-26s %s" % ("run", " ".join("%7s" % run[4:13].replace("-", " ")[:7] for run, _ in last)))
    print("%-26s %s" % ("commit", " ".join("%7s" % ((next(iter(r.values())).get("commit") or "?")[:6] + ("+" if next(iter(r.values())).get("dirty") else ""))
                                           for _, r in last)))
    for state in STATES:
        if wanted and state.name not in wanted:
            continue
        cells = [_num(r[state.name].get(key), 7) if state.name in r else "%7s" % "-" for _, r in last]
        print("%-26s %s%s" % (state.name, " ".join(cells), "   budget %g" % (budget_of(state.name) or 0) if key == "gui" else ""))
    return 0


def _record(argv):
    count = int(_option(argv, "--runs", 3))
    least = int(_option(argv, "--at-least", count))
    profile = _option(argv, "--profile", PROFILE)
    rest = float(_option(argv, "--rest", QUIET))
    assert not BROKEN, BROKEN
    runs = list(runs_of(read_history(profile)).values())
    states, short = {}, []
    for state in STATES:
        n = state.name
        # the last measurements of the state on a quiet machine, whichever
        # runs they are in: on a shared machine few runs are quiet throughout
        last = [r[n] for r in runs if n in r and _is_number(r[n].get("gui")) and _is_number(r[n].get("rest")) and r[n]["rest"] <= rest][-count:]
        if len(last) < least:
            short.append("%s (%d)" % (n, len(last)))
            continue
        entry = {k: round(statistics.median(e[k] for e in last), 2) for k in ("gui", "shell", "sway")}
        entry["wake"] = round(statistics.median(e["wake"] for e in last), 1)
        if all(_is_number(e.get("work")) for e in last):
            entry["work"] = round(statistics.median(e["work"] for e in last), 2)
        if over(entry["gui"], budget_of(n) or 0):
            entry["overrun"] = True
        states[n] = entry
    if short:
        print("%d measurements on a quiet machine (the rest of it under %g%% of one CPU) are wanted of each state, for %s; too few of: %s. Run tools/rig/run --cpu again" % (
            least, rest, profile, ", ".join(short)))
        return 1
    facts = next((e for r in reversed(runs) for e in r.values()), {})
    BASE.setdefault("recorded", {})[profile] = {
        "when": time.strftime("%Y-%m-%d"), "commit": facts.get("commit", ""), "measurements": count, "rest_under": rest,
        "platform_profile": _dict(facts.get("machine")).get("platform_profile", ""), "states": states}
    with open(BASELINE + ".tmp", "w") as f:
        json.dump(BASE, f, indent=2)
        f.write("\n")
    os.replace(BASELINE + ".tmp", BASELINE)
    overruns = [n for n in states if states[n].get("overrun")]
    print("recorded %d states for %s, the median of the last %d measurements of each; %d over their budgets: %s" % (
        len(states), profile, count, len(overruns), ", ".join(overruns) or "none"))
    return 0


if __name__ == "__main__":
    if sys.argv[1:2] == ["history"]:
        sys.exit(_history(sys.argv[2:]))
    if sys.argv[1:2] == ["record"]:
        sys.exit(_record(sys.argv[2:]))
    print(__doc__)
    sys.exit(0 if sys.argv[1:2] in ([], ["-h"], ["--help"]) else 2)
