# tools/rig/checks/check_remote.py
"""A run on another machine (tools/rig/remote.py, `tools/rig/run --on
HOST`), with a stand-in `ssh` that runs what it is given here, under a
scratch home, and stand-ins for systemd-run, systemd-inhibit and
systemctl there: the tree goes as it stands (uncommitted edits, new
files, files taken out; not what is ignored) and nothing of the
repository here changes; each run has a directory and a unit of its own
under the sleep inhibitor; the arguments arrive as they were given, with
the host's count of rigs; the log is followed to the runner's own
summary and exit status; a failed check's picture is brought back; a run
is found again with --attach, stopped with --stop, and said to have
ended with no status when it has; old runs go; and with no key in the
agent or a host that does not answer it stops at once and says which.
No real ssh, host or systemd is touched: what stays untested is in
docs/dev/rig.md."""

import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time

from rig import HERE

RIG = None

REMOTE = os.path.join(HERE, "remote.py")
RUN = os.path.join(HERE, "run")

# ssh: options passed over, then the host, then one command for sh. The
# host "down" does not answer, "locked" lets nobody in; any other runs
# the command here with the scratch home as its home.
FAKE_SSH = r"""#!/bin/sh
while [ $# -gt 0 ]; do
    case "$1" in
        -o) shift 2 ;;
        -*) shift ;;
        *) break ;;
    esac
done
host="$1"; shift
echo "$host: $*" >> "$FAKE_HOME/ssh.calls"
case "$host" in
    down) echo "ssh: connect to host down port 22: No route to host" >&2; exit 255 ;;
    locked) echo "user@locked: Permission denied (publickey)." >&2; exit 255 ;;
esac
cd "$FAKE_HOME" && HOME="$FAKE_HOME" exec sh -c "$*"
"""
FAKE_SSH_ADD = r"""#!/bin/sh
if [ -e "$FAKE_HOME/no-key" ]; then echo "The agent has no identities."; exit 1; fi
echo "256 SHA256:made-up a key (ED25519)"
"""
# systemd-run --user --collect -q -u UNIT -E K=V ... CMD: the command in a
# session of its own, its pid kept under the unit's name
FAKE_SYSTEMD_RUN = r"""#!/bin/sh
echo "$*" >> "$HOME/systemd-run.calls"
unit=
while [ $# -gt 0 ]; do
    case "$1" in
        -u) unit="$2"; shift 2 ;;
        -E) export "$2"; shift 2 ;;
        -*) shift ;;
        *) break ;;
    esac
done
mkdir -p "$HOME/units"
setsid "$@" >/dev/null 2>&1 < /dev/null &
echo $! > "$HOME/units/$unit"
"""
FAKE_SYSTEMD_INHIBIT = r"""#!/bin/sh
echo "$*" >> "$HOME/systemd-inhibit.calls"
while [ $# -gt 0 ]; do
    case "$1" in
        -*) shift ;;
        *) break ;;
    esac
done
exec "$@"
"""
FAKE_SYSTEMCTL = r"""#!/bin/sh
# systemctl --user is-active -q UNIT | stop UNIT
shift
case "$1" in
    is-active) kill -0 "$(cat "$HOME/units/$3" 2>/dev/null)" 2>/dev/null ;;
    stop) kill -TERM -- "-$(cat "$HOME/units/$2")" ;;
esac
"""
# The scratch repository's own tools/rig/run: says what it was given and
# what the tree holds, then does as its first name says.
FAKE_RUN = r"""#!/usr/bin/env python3
import os, sys, time
args = sys.argv[1:]
if "--list" in args:
    print("# the default rig (group made-up)")
    sys.exit(0)
results = args[args.index("--results") + 1]
names = [a for i, a in enumerate(args) if not a.startswith("-") and args[i - 1] not in ("-j", "--results")]
print("ARGS %r" % (args,))
print("SLOTS %s" % os.environ.get("RIG_SLOTS"))
print("CWD %s" % os.getcwd())
for name in ("word.txt", "new.txt", "gone.txt", "ignored.log"):
    print("FILE %s %s" % (name, open(name).read().strip() if os.path.exists(name) else None))
sys.stdout.flush()
if "slow" in names:
    for i in range(16):
        print("step %d" % i, flush=True)
        time.sleep(0.25)
if "fail" in names:
    os.makedirs(results, exist_ok=True)
    open(os.path.join(results, "check_made.up.png"), "wb").write(b"\x89PNG made up")
    open(os.path.join(results, "check_made.up.log"), "w").write("it failed\n")
    print("FAIL  check_made.up    0.1s")
    print("\n1 checks: 0 passed, 1 failed, 0 skipped, 0 known bugs (XFAIL), 0 known bugs gone (XPASS), in 0.1s")
    print("results: " + results)
    sys.exit(1)
print("\n1 checks: 1 passed, 0 failed, 0 skipped, 0 known bugs (XFAIL), 0 known bugs gone (XPASS), in 0.1s")
"""


class World:
    """A scratch repository with edits not committed, a scratch home for
    the stand-in host, and the stand-ins first on PATH."""

    def __init__(self):
        self.dir = tempfile.mkdtemp(prefix="crit-rig-remote-check-")
        self.repo, self.home, self.bin, self.tmp = (os.path.join(self.dir, n) for n in ("repo", "home", "bin", "tmp"))
        for d in (self.repo, self.home, self.bin, self.tmp, os.path.join(self.repo, "tools", "rig")):
            os.makedirs(d)
        for name, text in (("ssh", FAKE_SSH), ("ssh-add", FAKE_SSH_ADD), ("systemd-run", FAKE_SYSTEMD_RUN),
                           ("systemd-inhibit", FAKE_SYSTEMD_INHIBIT), ("systemctl", FAKE_SYSTEMCTL)):
            self.script(os.path.join(self.bin, name), text)
        self.env = dict(os.environ, PATH=self.bin + os.pathsep + os.environ["PATH"], FAKE_HOME=self.home, RIG_REMOTE_REPO=self.repo,
                        RIG_CACHE=os.path.join(self.dir, "cache"), TMPDIR=self.tmp, GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")
        # (a runner this check is run by counts its slots for its own)
        for name in ("GIT_SSH_COMMAND", "RIG_SLOTS", "RIG_SLOTS_DIR", "RIG_REMOTE_KEEP"):
            self.env.pop(name, None)
        # (the package, as the job builds it before the runner starts)
        self.write("tools/rig/rig.py", "def package():\n    open('package.built', 'w').close()\n")
        self.script(os.path.join(self.repo, "tools", "rig", "run"), FAKE_RUN)
        self.write("word.txt", "committed\n")
        self.write("gone.txt", "committed\n")
        self.write(".gitignore", "*.log\n")
        self.git("init", "-q", "-b", "main")
        self.git("add", "-A")
        self.git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "first")
        # as a tree stands in the middle of work
        self.write("word.txt", "edited and not committed\n")
        self.write("new.txt", "new and not added\n")
        self.write("ignored.log", "ignored\n")
        os.remove(os.path.join(self.repo, "gone.txt"))

    def __enter__(self):
        return self

    def __exit__(self, *_exc):
        # (a run still going: its unit's processes)
        units = os.path.join(self.home, "units")
        for name in os.listdir(units) if os.path.isdir(units) else []:
            with open(os.path.join(units, name)) as f:
                pid = f.read().strip()
            if pid.isdigit():
                try:
                    os.killpg(int(pid), 15)
                except OSError:
                    pass
        shutil.rmtree(self.dir, ignore_errors=True)

    @staticmethod
    def script(path, text):
        with open(path, "w") as f:
            f.write(text)
        os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)

    def write(self, name, text):
        with open(os.path.join(self.repo, name), "w") as f:
            f.write(text)

    def git(self, *args):
        return subprocess.run(["git", "-C", self.repo] + list(args), env=self.env, capture_output=True, text=True, check=True).stdout

    def remote(self, *args, timeout=60, **kw):
        """remote.py with these arguments: (exit status, stdout, stderr)."""
        got = subprocess.run([sys.executable, REMOTE] + list(args), env=self.env, capture_output=True, text=True, timeout=timeout,
                             stdin=subprocess.DEVNULL, **kw)
        return got.returncode, got.stdout, got.stderr

    def runs(self):
        d = os.path.join(self.home, ".cache", "criticality-rig", "remote", "runs")
        return sorted(os.listdir(d)) if os.path.isdir(d) else []

    def run_dir(self, run):
        return os.path.join(self.home, ".cache", "criticality-rig", "remote", "runs", run)

    def calls(self, name):
        try:
            with open(os.path.join(self.home, name + ".calls")) as f:
                return f.read().splitlines()
        except OSError:
            return []


def check_no_key_or_no_host_stops_at_once():
    """With no key in the agent and a host that lets nobody in, and with
    a host that does not answer, it says which and exits 2 before
    anything is sent or started."""
    with World() as w:
        open(os.path.join(w.home, "no-key"), "w").close()
        t = time.monotonic()
        code, out, err = w.remote("--on", "locked", "load")
        assert code == 2 and "holds no key (ssh-add -l)" in err and "run ssh-add" in err and "Permission denied" in err, (code, err)
        assert time.monotonic() - t < 10
        os.remove(os.path.join(w.home, "no-key"))
        code, out, err = w.remote("--on", "down", "load")
        assert code == 2 and "cannot reach down" in err and "No route to host" in err and "ssh-add" not in err, (code, err)
        assert w.runs() == [] and not w.calls("systemd-run")
        # (a host that takes us without a key in the agent is not refused)
        open(os.path.join(w.home, "no-key"), "w").close()
        code, out, err = w.remote("--on", "desk", "pass")
        assert code == 0, (code, out, err)
        # and the arguments that cannot go
        for args, word in ((["--on"], "--on wants a value"), (["--attach"], "--on wants a host"), (["--on", "desk", "--results", "/tmp/x"], "--results is not for"),
                           (["--on", "desk", "--rigs", "0"], "--rigs wants a number"), (["--on", "desk", "--rigs", "4", "--cpu"], "neither -j nor --cpu"),
                           (["--on", "desk", "--attach", "load"], "take no checks")):
            code, out, err = w.remote(*args)
            assert code == 2 and word in err, (args, code, err)


def check_the_tree_goes_as_it_stands():
    """An edit not committed, a new file and a file taken out are what
    the run sees, an ignored file is not; here the branch, the index and
    the work tree are as they were; the arguments arrive as given, with
    the host's rigs; and the run is a unit of its own under the sleep
    inhibitor."""
    with World() as w:
        before = (w.git("rev-parse", "HEAD"), w.git("status", "--porcelain"), w.git("for-each-ref"), w.git("ls-files", "-s"))
        code, out, err = w.remote("--on", "vengeance", "pass", "windows.bar_*", "a name with spaces", "--keep")
        assert code == 0, (code, out, err)
        assert (w.git("rev-parse", "HEAD"), w.git("status", "--porcelain"), w.git("for-each-ref"), w.git("ls-files", "-s")) == before
        (run,) = w.runs()
        assert "FILE word.txt edited and not committed" in out and "FILE new.txt new and not added" in out, out
        assert "FILE gone.txt None" in out and "FILE ignored.log None" in out, out
        tree = os.path.join(w.run_dir(run), "tree")
        assert "CWD " + os.path.realpath(tree) in out or "CWD " + tree in out, out
        results = os.path.join(w.run_dir(run), "results")
        assert "ARGS %r" % (["-j", "16", "--results", results, "pass", "windows.bar_*", "a name with spaces", "--keep"],) in out, out
        assert "SLOTS 16" in out
        assert "1 checks: 1 passed" in out and "remote: exit status 0" in out, out
        assert "3 paths not committed" in err and "16 rigs" in err, err
        (unit,) = w.calls("systemd-run")
        assert unit.startswith("--user --collect -q -u crit-rig-%s -E PATH=" % run), unit
        assert " systemd-inhibit --what=sleep:idle --who=rig " in unit and unit.endswith("job.sh %s 16" % w.run_dir(run)), unit
        # the tree there is a work tree git knows: its checks that ask git get answers
        assert subprocess.run(["git", "-C", tree, "ls-files"], env=w.env, capture_output=True, text=True).stdout.split() == [
            ".gitignore", "new.txt", "tools/rig/rig.py", "tools/rig/run", "word.txt"]
        # and the package was built before the runner started
        assert os.path.exists(os.path.join(tree, "package.built")) and "Traceback" not in out, out
        # --rigs, a -j of the arguments' own, --cpu and a host not known
        for args, want, slots in ((["--on", "vengeance", "--rigs", "3", "pass"], ["-j", "3", "--results"], "3"),
                                  (["--on", "vengeance", "-j", "5", "pass"], ["--results"], "None"),
                                  (["--on", "vengeance", "--cpu"], ["--results"], "None"),
                                  (["--on", "laptop", "pass"], ["--results"], "None")):
            code, out, err = w.remote(*args)
            assert code == 0, (args, code, out, err)
            got = eval(re.search(r"^ARGS (.*)$", out, re.M).group(1))
            assert got[:len(want)] == want and "SLOTS " + slots in out, (args, got, out)
        # a clean tree goes as its commit
        w.git("add", "-A")
        w.git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "second")
        code, out, err = w.remote("--on", "vengeance", "pass")
        assert code == 0 and "not committed" not in err and w.git("rev-parse", "HEAD")[:8] in w.runs()[-1], (code, err, w.runs())


def check_a_failure_comes_back_with_its_picture():
    """A run with a failed check exits 1 here too, its summary is said
    again, and its picture and log are in a directory here that is
    named; two runs have a directory each there."""
    with World() as w:
        code, out, err = w.remote("--on", "vengeance", "fail")
        assert code == 1, (code, out, err)
        assert "FAIL  check_made.up" in out and "remote: exit status 1" in out, out
        (run,) = w.runs()
        assert re.search(r"remote: %s on vengeance: 1 checks: 0 passed, 1 failed" % re.escape(run), out), out
        into = re.search(r"remote: the failed checks' logs and 1 pictures brought back: (\S+)", out).group(1)
        assert into == os.path.join(w.tmp, "crit-rig-results", "vengeance-" + run), into
        assert sorted(os.listdir(into)) == ["check_made.up.log", "check_made.up.png"], os.listdir(into)
        with open(os.path.join(into, "check_made.up.png"), "rb") as f:
            assert f.read() == b"\x89PNG made up"
        code, out, err = w.remote("--on", "vengeance", "pass")
        assert code == 0 and len(w.runs()) == 2 and "brought back" not in out, (code, w.runs(), out)
        code, out, err = w.remote("--on", "vengeance", "--runs")
        assert code == 0 and re.search(r"^%s  status 1  fail" % re.escape(run), out, re.M) and "status 0  pass" in out, out


def check_a_run_is_found_again():
    """Left by the one that started it (its connection cut), a run goes
    on; --attach follows it to its end with its exit status, by name or
    as the last one started from here; --stop ends one, which is then
    said to have ended with no status (3)."""
    with World() as w:
        started = subprocess.Popen([sys.executable, REMOTE, "--on", "vengeance", "slow", "fail"], env=w.env, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)
        try:
            end = time.monotonic() + 30
            while not (w.runs() and os.path.exists(os.path.join(w.run_dir(w.runs()[0]), "log"))):
                assert time.monotonic() < end, "the run did not start"
                time.sleep(0.1)
            (run,) = w.runs()
            time.sleep(1)
            # the laptop goes: the follower and its ssh with it
            os.killpg(started.pid, 9)
        finally:
            started.wait()
            started.stdout.close()
            started.stderr.close()
        assert not os.path.exists(os.path.join(w.run_dir(run), "status"))
        code, out, err = w.remote("--on", "vengeance", "--attach")
        assert code == 1, (code, out, err)
        assert "step 15" in out and "1 checks: 0 passed, 1 failed" in out and "brought back" in out and run in err, (out, err)
        # over, and by name: its end again
        code, out, err = w.remote("--on", "vengeance", "--attach", run)
        assert code == 1 and "remote: exit status 1" in out, (code, out, err)
        # stopped
        started = subprocess.Popen([sys.executable, REMOTE, "--on", "vengeance", "slow"], env=w.env, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            end = time.monotonic() + 30
            while len(w.runs()) < 2 or not os.path.exists(os.path.join(w.run_dir(w.runs()[1]), "log")):
                assert time.monotonic() < end, "the second run did not start"
                time.sleep(0.1)
            time.sleep(0.5)
            code, out, err = w.remote("--on", "vengeance", "--stop")
            assert code == 0 and "stopped " + w.runs()[1] in out, (code, out, err)
            out, err = started.communicate(timeout=30)
        finally:
            if started.poll() is None:
                started.kill()
                started.communicate()
        assert started.returncode == 3 and "ended with no status" in err and "step 0" in out, (started.returncode, out, err)
        code, out, err = w.remote("--on", "vengeance", "--attach", "20260101-000000-0123abcd-nobody-0000")
        assert code == 4 and "no run 20260101-000000-0123abcd-nobody-0000" in err, (code, err)


def check_old_runs_go():
    """More runs than are kept: the oldest that are over go, their work
    trees and refs with them."""
    with World() as w:
        w.env["RIG_REMOTE_KEEP"] = "2"
        first = None
        for _ in range(4):
            code, out, err = w.remote("--on", "vengeance", "pass")
            assert code == 0, (code, out, err)
            first = first or w.runs()[0]
            # (a run's name is by the second: in order)
            time.sleep(1.05)
        # (the run that starts does its clearing before it has ended itself)
        assert len(w.runs()) == 2 and first not in w.runs(), w.runs()
        bare = os.path.join(w.home, ".cache", "criticality-rig", "remote", "repo.git")
        refs = subprocess.run(["git", "--git-dir", bare, "for-each-ref", "--format=%(refname)", "refs/rig"], env=w.env, capture_output=True,
                              text=True).stdout.split()
        assert sorted(r.split("/")[-1] for r in refs) == w.runs(), (refs, w.runs())
        trees = subprocess.run(["git", "--git-dir", bare, "worktree", "list"], env=w.env, capture_output=True, text=True).stdout
        assert trees.count("/tree") == len(w.runs()), trees


def check_the_runner_hands_on_to_it():
    """`tools/rig/run --on HOST` is this, whatever else is on the line."""
    with World() as w:
        got = subprocess.run([sys.executable, RUN, "load", "--on", "down"], env=w.env, capture_output=True, text=True, timeout=60,
                             stdin=subprocess.DEVNULL)
        assert got.returncode == 2 and "remote: cannot reach down" in got.stderr, (got.returncode, got.stderr)
        got = subprocess.run([sys.executable, RUN, "--on=vengeance", "pass"], env=w.env, capture_output=True, text=True, timeout=60,
                             stdin=subprocess.DEVNULL)
        assert got.returncode == 0 and "1 checks: 1 passed" in got.stdout, (got.returncode, got.stdout, got.stderr)
