# tools/rig/checks/check_runner.py
"""The runner leaves nothing behind when it is interrupted or killed.
Each check here starts a runner of its own (tools/rig/run) with a scratch
TMPDIR, stops it the hard way while its rigs are up, and then looks for
processes and scratch dirs it left. Slow: about half a minute each."""

import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

from rig import HERE, RigError, package, pids_of, sweep, tmp_base

# no rig from the runner: each check starts its own runner
RIG = None
# but the runner running this file holds a rig slot for them (the runners
# here count slots of their own: start())
STARTS_RIGS = True

RUN = os.path.join(HERE, "run")


def rig_dirs(tmp):
    return sorted(os.path.join(tmp, n) for n in os.listdir(tmp) if n.startswith("crit-rig-") and n != "crit-rig-results")


def left(tmp):
    """The processes that still carry a scratch runtime dir under tmp."""
    return [pid for d in rig_dirs(tmp) for pid in pids_of(os.path.join(d, "run"))]


def wait(predicate, timeout, what):
    end = time.monotonic() + timeout
    while not predicate():
        if time.monotonic() > end:
            raise RigError("timed out after %ds waiting for %s" % (timeout, what))
        time.sleep(0.3)


def start(tmp, args, extra=None):
    """A runner in a session of its own, its output in tmp/out."""
    # (slots of its own: the run this check is in holds the machine's)
    env = dict(os.environ, TMPDIR=tmp, RIG_PKG=package(), RIG_SLOTS_DIR=os.path.join(tmp, "slots"), RIG_SLOTS="8")
    env.update(extra or {})
    out = open(os.path.join(tmp, "out"), "wb")
    try:
        return subprocess.Popen([sys.executable, RUN] + args, env=env, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT,
                                start_new_session=True)
    finally:
        out.close()


def output(tmp):
    with open(os.path.join(tmp, "out"), errors="replace") as f:
        return f.read()


def scene(body):
    """Run body(tmp) with a scratch TMPDIR, and stop whatever it left."""
    tmp = tempfile.mkdtemp(prefix="crit-runner-", dir=tmp_base())
    procs = []
    try:
        body(tmp, procs)
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
                p.wait(10)
        for d in rig_dirs(tmp):
            sweep(os.path.join(d, "run"))
        shutil.rmtree(tmp, ignore_errors=True)


def check_cpu_runs_alone():
    """The checks that measure (RIG "alone": check_cpu.py) are in no run
    but `--cpu`, which holds nothing else and refuses -j above 1 and
    --changed. Nothing is started: only what the runner would run
    (every call has --list, so that the day a refusal is broken this
    check prints a list and fails, and does not start a CPU run inside
    whatever run it is part of)."""
    def run(*args):
        # (as typed at a prompt: inside a whole run this check is a child
        # of the runner's second start, which keeps the line about what
        # was left out to itself)
        env = {k: v for k, v in os.environ.items() if k != "RIG_REEXEC"}
        r = subprocess.run([sys.executable, RUN] + list(args), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           text=True, timeout=120, env=env)
        return r.returncode, [line.split()[0] for line in r.stdout.splitlines() if line.startswith("check_")], r.stderr

    status, plain, _ = run("--list")
    assert status == 0 and len(plain) > 100, (status, len(plain))
    status, alone, _ = run("--cpu", "--list")
    assert status == 0 and len(alone) > 20, (status, alone)
    assert "check_cpu.check_idle" in alone and "check_cpu.check_locked" in alone, alone
    assert not set(plain) & set(alone), "in both runs: %s" % sorted(set(plain) & set(alone))
    assert all(name.startswith("check_cpu.") for name in alone), [n for n in alone if not n.startswith("check_cpu.")]
    assert "check_cpu.check_cpu_baseline_holds_together" in plain, "the static check of the baseline is not in the plain run"
    # named without --cpu: nothing to run, and a line that says why
    status, named, said = run("--list", "cpu.idle")
    assert named == [] and "--cpu" in said, (status, named, said)
    status, named, said = run("--list", "check_cpu.py")
    assert named and all(n.startswith("check_cpu.check_cpu_") for n in named) and "left out" in said, (status, named, said)
    # ... and no such line where nothing of check_cpu was asked for: a
    # state's name is also that of an ordinary check file
    for name in ("apps", "idle", "fuelmap"):
        status, named, said = run("--list", name)
        assert status == 0 and named and "left out" not in said, (name, status, named, said)
    for more in (["-j", "2"], ["--changed"], ["-j", "3", "cpu.idle"]):
        status, listed, said = run("--cpu", "--list", *more)
        assert status == 2 and "runs alone" in said and not listed, (more, status, listed, said)


def check_ctrl_c_twice_with_jobs():
    """Two rigs up under -j 2, then Ctrl-C twice in a row: the runner
    exits with 130 and no process and no scratch dir of either is left."""
    def body(tmp, procs):
        p = start(tmp, ["-j", "2", "layout.big_left", "layout.small_left"])
        procs.append(p)
        wait(lambda: output(tmp).count("rig up in") >= 2 or p.poll() is not None, 150, "two rigs to be up")
        assert p.poll() is None, output(tmp)
        assert len(rig_dirs(tmp)) == 2 and len(left(tmp)) >= 8, (rig_dirs(tmp), left(tmp))
        os.killpg(p.pid, signal.SIGINT)
        time.sleep(0.1)
        os.killpg(p.pid, signal.SIGINT)
        assert p.wait(120) == 130, (p.returncode, output(tmp))
        assert "(interrupted)" in output(tmp), output(tmp)
        assert left(tmp) == [], "left running: %s" % left(tmp)
        assert rig_dirs(tmp) == [], rig_dirs(tmp)
    scene(body)


def check_a_run_waits_for_a_rig_slot():
    """With every rig slot held, a runner waits, says so, and brings its
    rig up only once one is let go."""
    import fcntl

    def body(tmp, procs):
        slots = os.path.join(tmp, "slots")
        os.makedirs(slots)
        held = open(os.path.join(slots, "0.lock"), "w")
        fcntl.flock(held, fcntl.LOCK_EX)
        try:
            p = start(tmp, ["layout.big_left"], {"RIG_SLOTS": "1"})
            procs.append(p)
            wait(lambda: "waiting for a rig slot" in output(tmp) or p.poll() is not None, 60, "the runner to wait")
            time.sleep(3)
            assert p.poll() is None and "rig up in" not in output(tmp) and rig_dirs(tmp) == [], output(tmp)
        finally:
            held.close()
        wait(lambda: "rig up in" in output(tmp) or p.poll() is not None, 150, "the rig to be up")
        assert p.poll() is None, output(tmp)
        os.kill(p.pid, signal.SIGTERM)
        assert p.wait(120) == 130, (p.returncode, output(tmp))
        assert left(tmp) == [], "left running: %s" % left(tmp)
    scene(body)


def check_cpu_and_other_runs_wait_for_each_other():
    """--cpu measures alone: with another run holding machine.lock shared,
    a --cpu run waits and says so, brings nothing up, and a SIGTERM
    while it waits ends it (130). With a --cpu run holding it, a plain
    run waits the same way and brings its rig up once it is let go."""
    import fcntl

    def body(tmp, procs):
        slots = os.path.join(tmp, "slots")
        os.makedirs(slots)
        gate = os.path.join(slots, "machine.lock")
        other = open(gate, "a")
        fcntl.flock(other, fcntl.LOCK_SH)
        try:
            p = start(tmp, ["--cpu", "cpu.idle"])
            procs.append(p)
            wait(lambda: "waiting for every other run" in output(tmp) or p.poll() is not None, 60, "the --cpu run to wait")
            time.sleep(2)
            assert p.poll() is None and rig_dirs(tmp) == [], output(tmp)
            os.kill(p.pid, signal.SIGTERM)
            assert p.wait(60) == 130, (p.returncode, output(tmp))
        finally:
            other.close()
        os.remove(os.path.join(tmp, "out"))
        measuring = open(gate, "a")
        fcntl.flock(measuring, fcntl.LOCK_EX)
        try:
            p = start(tmp, ["layout.big_left"])
            procs.append(p)
            wait(lambda: "waiting for a --cpu run" in output(tmp) or p.poll() is not None, 60, "the run to wait")
            time.sleep(2)
            assert p.poll() is None and "rig up in" not in output(tmp) and rig_dirs(tmp) == [], output(tmp)
        finally:
            measuring.close()
        wait(lambda: "rig up in" in output(tmp) or p.poll() is not None, 150, "the rig to be up")
        assert p.poll() is None, output(tmp)
        os.kill(p.pid, signal.SIGTERM)
        assert p.wait(120) == 130, (p.returncode, output(tmp))
        assert left(tmp) == [], "left running: %s" % left(tmp)
    scene(body)


def check_sigterm_twice():
    """One rig up, then SIGTERM twice 50 ms apart: nothing is left."""
    def body(tmp, procs):
        p = start(tmp, ["layout.big_left"])
        procs.append(p)
        wait(lambda: "rig up in" in output(tmp) or p.poll() is not None, 150, "the rig to be up")
        assert p.poll() is None, output(tmp)
        os.kill(p.pid, signal.SIGTERM)
        time.sleep(0.05)
        os.kill(p.pid, signal.SIGTERM)
        assert p.wait(120) == 130, (p.returncode, output(tmp))
        assert left(tmp) == [], "left running: %s" % left(tmp)
        assert rig_dirs(tmp) == [], rig_dirs(tmp)
    scene(body)


def check_kill_9():
    """The runner killed with SIGKILL while its rig is up: the rig's
    watchdog stops what it left and removes the scratch dir."""
    def body(tmp, procs):
        p = start(tmp, ["layout.big_left"])
        procs.append(p)
        wait(lambda: "rig up in" in output(tmp) or p.poll() is not None, 150, "the rig to be up")
        assert p.poll() is None, output(tmp)
        dirs = rig_dirs(tmp)
        assert len(dirs) == 1 and len(left(tmp)) >= 4, (dirs, left(tmp))
        os.kill(p.pid, signal.SIGKILL)
        p.wait(10)
        wait(lambda: left(tmp) == [] and rig_dirs(tmp) == [], 40, "the watchdog to clear up (left: %s, dirs: %s)" % (left(tmp), rig_dirs(tmp)))
    scene(body)


def check_reap():
    """`rig.py reap` stops a rig whose runner is gone and whose watchdog
    is gone too, and leaves a rig alone whose runner lives."""
    def body(tmp, procs):
        env = dict(os.environ, TMPDIR=tmp, RIG_PKG=package())
        rig_py = os.path.join(HERE, "rig.py")
        up = subprocess.Popen([sys.executable, rig_py, "up"], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, start_new_session=True)
        procs.append(up)
        line = up.stdout.readline()
        assert line.startswith("rig up in "), line
        d = rig_dirs(tmp)[0]
        said = subprocess.run([sys.executable, rig_py, "reap"], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, timeout=60).stdout
        assert "nothing to reap" in said and os.path.isdir(d) and left(tmp), said
        # the watchdog first (it is the one process with `_watch DIR` on
        # its command line), then the runner: now nothing clears up
        dogs = []
        for name in os.listdir("/proc"):
            try:
                with open("/proc/%s/cmdline" % name, "rb") as f:
                    args = f.read().split(b"\0")
            except OSError:
                continue
            if b"_watch" in args and d.encode() in args:
                dogs.append(int(name))
        assert len(dogs) == 1, dogs
        os.kill(dogs[0], signal.SIGKILL)
        os.kill(up.pid, signal.SIGKILL)
        up.wait(10)
        time.sleep(1)
        assert left(tmp) and os.path.isdir(d), "the rig went by itself"
        said = subprocess.run([sys.executable, rig_py, "reap"], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, timeout=60).stdout
        assert "reaped " + d in said, said
        assert left(tmp) == [] and rig_dirs(tmp) == [], (left(tmp), rig_dirs(tmp))
    scene(body)
