#!/usr/bin/env python3
# tools/rig/remote.py
"""Run the rig's checks on another machine: `tools/rig/run --on HOST ...`.

    tools/rig/run --on vengeance              the whole suite there
    tools/rig/run --on vengeance load 'windows.bar_*'
                                              the usual arguments go as
                                              they are
    tools/rig/run --on vengeance --rigs 8     that many rigs side by side
                                              (default: HOSTS below; a
                                              host not in it chooses)
    tools/rig/run --on vengeance --attach [RUN]
                                              follow a run again (the last
                                              one started from here)
    tools/rig/run --on vengeance --stop [RUN] stop it
    tools/rig/run --on vengeance --runs       the runs kept there

The tree goes as it stands, uncommitted edits and new files included
(what .gitignore names left out), with no push to anywhere else: a commit
of it is made beside the index (no branch, the index and the work tree
are not touched) and pushed over ssh into a bare repository in the
host's rig cache, where each run gets a work tree of its own. The run is
a user unit of the host's systemd under an inhibitor of sleep, so it
outlives the connection: Ctrl-C here, or a laptop put to sleep, leaves it
running, and --attach finds it again. The log is followed as it is
written; at the end the failed checks' pictures and logs are brought
back into a directory that is named, and the exit status is the rig's
own (2 when the host could not be reached or the run not started, 3 when
the run ended with no status: stopped, or the machine went down).

Needs on the host: ssh with a key the agent holds (`ssh-add`), git, and
what the rig itself needs (nix). Nothing else of ours has to be there."""

import os
import re
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))

# What is known of a host. rigs: how many side by side there (-j and
# RIG_SLOTS; 16 is where a 32-thread desktop's timing checks still hold).
# seed: a clone of this repository under its home, if it has one: the
# first run copies its objects on the host itself and does not send the
# whole history over ssh. It is not needed, and not used after.
HOSTS = {
    "vengeance": {"rigs": 16, "seed": "Dev/criticality-shell-suite"},
}

# under the host's home: the bare repository, and a directory a run
BASE = ".cache/criticality-rig/remote"
# runs kept on the host, the newest; older ones go as a new one starts
KEEP = 8
# (never a question asked, and a connection that went is noticed in a minute)
SSH = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=4"]
RUN_ID = re.compile(r"[0-9]{8}-[0-9]{6}-[0-9a-f]{8}-[A-Za-z0-9_]+-[0-9a-f]{4}")
# ours, and what the remote run is given by us
OURS = ("--on", "--attach", "--stop", "--runs", "--rigs")
REFUSED = ("--results", "--worker")

# The scripts run on the host, each given to `sh -s` there. $1 is always
# the base directory under the home.

# (a non-interactive ssh has a short PATH on some systems: the places a
# NixOS and a nix profile keep programs, after its own)
PATHS = 'PATH="$PATH:/run/current-system/sw/bin:/etc/profiles/per-user/$(id -un)/bin:$HOME/.nix-profile/bin"\n'

READY = PATHS + r"""
set -eu
base="$HOME/$1"; seed="${2:-}"
command -v git >/dev/null || { echo "no git on this host" >&2; exit 2; }
mkdir -p "$base/runs"
if [ ! -d "$base/repo.git" ]; then
    git init -q --bare "$base/repo.git"
    if [ -n "$seed" ] && [ -d "$HOME/$seed/.git" ]; then
        git --git-dir="$base/repo.git" fetch -q "$HOME/$seed" '+refs/remotes/origin/*:refs/seed/*' 2>/dev/null || true
    fi
fi
"""

# $2 the run, $3 the commit, $4 the rigs (0: the host's own choice), then
# the runner's arguments
LAUNCH = PATHS + r"""
set -eu
base="$HOME/$1"; run="$2"; sha="$3"; rigs="$4"; shift 4
dir="$base/runs/$run"
mkdir "$dir"
git --git-dir="$base/repo.git" worktree add -q --detach "$dir/tree" "$sha"
for a in "$@"; do printf '%s\n' "$a"; done > "$dir/args"
cat > "$dir/job.sh" <<'JOB'
#!/bin/sh
# the run itself: the build first, so that it is not in the suite's time
dir="$1"; rigs="$2"
cd "$dir/tree" || exit 2
set --
while IFS= read -r a; do set -- "$@" "$a"; done < "$dir/args"
export PYTHONUNBUFFERED=1
{
    date +%s > "$dir/start"
    cat /proc/loadavg > "$dir/load" 2>/dev/null
    if tools/rig/run --list "$@" 2>/dev/null | grep '^#' | grep -qv '^# no rig$'; then
        python3 -c 'import sys; sys.path.insert(0, "tools/rig"); import rig; rig.package()' >/dev/null || echo "remote: the package was not built before the run"
    fi
    date +%s > "$dir/built"
    if [ "$rigs" -gt 0 ]; then
        RIG_SLOTS="$rigs" tools/rig/run -j "$rigs" --results "$dir/results" "$@"
    else
        tools/rig/run --results "$dir/results" "$@"
    fi
    code=$?
    date +%s > "$dir/end"
    echo "$code" > "$dir/status.new" && mv "$dir/status.new" "$dir/status"
} > "$dir/log" 2>&1
JOB
unit="crit-rig-$run"
if command -v systemd-run >/dev/null && systemd-run --user --collect -q -u "$unit" -E PATH="$PATH" \
        systemd-inhibit --what=sleep:idle --who=rig --why="rig run $run" sh "$dir/job.sh" "$dir" "$rigs"; then
    echo systemd > "$dir/how"
else
    # (no systemd for the user here: it still outlives the connection,
    # with nothing to keep the machine awake)
    echo "remote: no systemd-run for this user: started without the sleep inhibitor" >&2
    nohup setsid sh "$dir/job.sh" "$dir" "$rigs" >/dev/null 2>&1 &
    echo $! > "$dir/pid"
    echo nohup > "$dir/how"
fi
# the runs before the newest few go, but not one still running
keep=@KEEP@
ls -1 "$base/runs" | sort -r | tail -n +$((keep + 1)) | while IFS= read -r old; do
    case "$old" in [0-9]*-*) ;; *) continue ;; esac
    o="$base/runs/$old"
    [ -e "$o/status" ] || continue
    git --git-dir="$base/repo.git" worktree remove --force "$o/tree" 2>/dev/null || true
    rm -rf -- "$o"
    git --git-dir="$base/repo.git" update-ref -d "refs/rig/$old" 2>/dev/null || true
done
git --git-dir="$base/repo.git" worktree prune 2>/dev/null || true
""".replace("@KEEP@", os.environ.get("RIG_REMOTE_KEEP") or str(KEEP))

# whether the run of $dir is still going
ALIVE = r"""
alive() {
    if [ "$(cat "$dir/how" 2>/dev/null)" = systemd ]; then
        systemctl --user is-active -q "crit-rig-$run"
    else
        kill -0 "$(cat "$dir/pid" 2>/dev/null)" 2>/dev/null
    fi
}
"""

# $2 the run, $3 what tail starts from (+1: the whole log)
FOLLOW = PATHS + ALIVE + r"""
base="$HOME/$1"; run="$2"; from="$3"
dir="$base/runs/$run"
[ -d "$dir" ] || { echo "no run $run on this host" >&2; exit 4; }
i=0
while [ ! -e "$dir/log" ] && [ ! -e "$dir/status" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
[ -e "$dir/log" ] || { echo "the run $run wrote no log: it did not start" >&2; exit 3; }
tail -n "$from" -f "$dir/log" &
t=$!
trap 'kill $t 2>/dev/null' EXIT INT TERM HUP
lost=0
while [ ! -e "$dir/status" ]; do
    if ! alive; then
        # (it may have ended between the two looks)
        sleep 1
        [ -e "$dir/status" ] || lost=1
        break
    fi
    sleep 0.3
done
# (what tail has not shown yet)
sleep 0.4
kill $t 2>/dev/null
wait $t 2>/dev/null
trap - EXIT
if [ $lost = 1 ]; then
    echo "remote: the run ended with no status: it was stopped, or the machine went down" >&2
    exit 3
fi
if [ -e "$dir/start" ] && [ -e "$dir/end" ]; then
    echo "remote: $(( $(cat "$dir/end") - $(cat "$dir/built" 2>/dev/null || cat "$dir/start") )) s on $(hostname) after $(( $(cat "$dir/built" 2>/dev/null || cat "$dir/start") - $(cat "$dir/start") )) s of building, load before $(cut -d' ' -f1 "$dir/load" 2>/dev/null)"
fi
exit "$(cat "$dir/status")"
"""

STOP = PATHS + ALIVE + r"""
base="$HOME/$1"; run="$2"
dir="$base/runs/$run"
[ -d "$dir" ] || { echo "no run $run on this host" >&2; exit 4; }
[ -e "$dir/status" ] && { echo "the run $run is over (status $(cat "$dir/status"))"; exit 0; }
if [ "$(cat "$dir/how" 2>/dev/null)" = systemd ]; then
    systemctl --user stop "crit-rig-$run"
else
    kill -TERM -- "-$(cat "$dir/pid")" 2>/dev/null || kill -TERM "$(cat "$dir/pid")"
fi
echo "stopped $run"
"""

RUNS = PATHS + ALIVE + r"""
base="$HOME/$1"
ls -1 "$base/runs" 2>/dev/null | sort | while IFS= read -r run; do
    dir="$base/runs/$run"
    if [ -e "$dir/status" ]; then said="status $(cat "$dir/status")"; elif alive; then said="running"; else said="ended with no status"; fi
    echo "$run  $said  $(tr '\n' ' ' < "$dir/args" 2>/dev/null)"
done
"""

NEWEST = r"""ls -1 "$HOME/$1/runs" 2>/dev/null | sort | tail -n 1"""

# the results of a run as a tar, or nothing when it left none
RESULTS = r"""
dir="$HOME/$1/runs/$2"
[ -d "$dir/results" ] && [ -n "$(ls -A "$dir/results" 2>/dev/null)" ] && tar -cf - -C "$dir" results
exit 0
"""


class RemoteError(Exception):
    """What stops a remote run before it starts: said, exit status 2."""


def say(text):
    print("remote: " + text, file=sys.stderr, flush=True)


def ssh(host, script, *args, **kw):
    """A script run by sh on the host, its arguments after it."""
    cmd = SSH + [host, "sh -s -- " + " ".join(shlex.quote(str(a)) for a in args)]
    return subprocess.run(cmd, input=script, text=True, **kw)


def reach(host):
    """Whether the host answers, before anything is made or sent; a
    RemoteError that says why not: no key in the agent first, since that
    is all it is most times."""
    if not shutil.which("ssh"):
        raise RemoteError("no ssh on this machine")
    try:
        agent = subprocess.run(["ssh-add", "-l"], capture_output=True, text=True, timeout=10)
        keys = agent.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        keys = False
    try:
        got = subprocess.run(SSH + [host, "true"], capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        raise RemoteError("%s did not answer in 30 s" % host)
    if got.returncode == 0:
        return
    why = (got.stderr.strip().splitlines() or ["ssh gave status %d" % got.returncode])[-1]
    if not keys:
        raise RemoteError("the ssh agent holds no key (ssh-add -l), and %s did not let us in without one: run ssh-add, then this again\n"
                          "        (ssh said: %s)" % (host, why))
    raise RemoteError("cannot reach %s: %s" % (host, why))


def git(repo, *args, env=None, check=True):
    got = subprocess.run(["git", "-C", repo] + list(args), capture_output=True, text=True, env=env)
    if check and got.returncode != 0:
        raise RemoteError("git %s: %s" % (" ".join(args[:2]), got.stderr.strip() or got.stdout.strip()))
    return got.stdout.strip()


def snapshot(repo):
    """A commit of the tree as it stands (what is staged or not, new
    files, files taken out; nothing .gitignore names), made with an index
    of its own: HEAD itself when nothing differs. No branch moves, and the
    index and the work tree are as they were. Gives (commit, how many
    paths differ from HEAD)."""
    head = git(repo, "rev-parse", "HEAD")
    with tempfile.TemporaryDirectory(prefix="crit-rig-remote-") as tmp:
        index = os.path.join(tmp, "index")
        # (the real index for a start: its record of what is unchanged
        # saves reading every file)
        real = git(repo, "rev-parse", "--git-path", "index")
        real = real if os.path.isabs(real) else os.path.join(repo, real)
        if os.path.exists(real):
            shutil.copy(real, index)
        env = dict(os.environ, GIT_INDEX_FILE=index, GIT_AUTHOR_NAME="rig", GIT_AUTHOR_EMAIL="rig@localhost",
                   GIT_COMMITTER_NAME="rig", GIT_COMMITTER_EMAIL="rig@localhost")
        if not os.path.exists(index):
            git(repo, "read-tree", "HEAD", env=env)
        git(repo, "add", "-A", ".", env=env)
        tree = git(repo, "write-tree", env=env)
        if tree == git(repo, "rev-parse", "HEAD^{tree}"):
            return head, 0
        differ = len(git(repo, "diff-tree", "-r", "--name-only", "HEAD", tree).splitlines())
        return git(repo, "commit-tree", tree, "-p", head, "-m", "rig: the tree as it stood for a run on another machine", env=env), differ


def send(host, repo, sha, run):
    """The commit into the host's repository, under a ref of the run's."""
    env = dict(os.environ, GIT_SSH_COMMAND=" ".join(SSH))
    there = "%s:%s/repo.git" % (host, BASE)
    got = subprocess.run(["git", "-C", repo, "push", "-q", there, "%s:refs/rig/%s" % (sha, run)], capture_output=True, text=True, env=env)
    if got.returncode != 0:
        raise RemoteError("the tree did not reach %s: %s" % (host, got.stderr.strip()))
    # (for --changed there: what it measures against. Not needed otherwise)
    if git(repo, "rev-parse", "-q", "--verify", "refs/remotes/origin/main", check=False):
        subprocess.run(["git", "-C", repo, "push", "-q", there, "+refs/remotes/origin/main:refs/remotes/origin/main"],
                       capture_output=True, text=True, env=env)


def new_run(sha):
    name = re.sub(r"[^A-Za-z0-9_]", "_", socket.gethostname().split(".")[0]) or "host"
    return "%s-%s-%s-%s" % (time.strftime("%Y%m%d-%H%M%S"), sha[:8], name, os.urandom(2).hex())


def last_file(host):
    cache = os.environ.get("RIG_CACHE") or os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "criticality-rig")
    return os.path.join(cache, "remote-last-" + re.sub(r"[^A-Za-z0-9_.-]", "_", host))


def which_run(host, given):
    """The run named, else the last one started from here, else the
    newest on the host."""
    if given:
        return given
    try:
        with open(last_file(host)) as f:
            run = f.read().strip()
        if RUN_ID.fullmatch(run):
            return run
    except OSError:
        pass
    run = ssh(host, NEWEST, BASE, capture_output=True).stdout.strip()
    if not RUN_ID.fullmatch(run):
        raise RemoteError("no run on %s to go to" % host)
    return run


def follow(host, run, start="+1"):
    """The run's log as it is written, until it ends: (its exit status,
    its last lines). 255 is ssh's own: the connection went."""
    cmd = SSH + [host, "sh -s -- " + " ".join(shlex.quote(a) for a in (BASE, run, start))]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, errors="replace")
    last = []
    try:
        proc.stdin.write(FOLLOW)
        proc.stdin.close()
        for line in proc.stdout:
            sys.stdout.write(line)
            sys.stdout.flush()
            last = (last + [line.rstrip("\n")])[-40:]
        return proc.wait(), last
    except KeyboardInterrupt:
        proc.terminate()
        proc.wait()
        raise
    finally:
        proc.stdout.close()


def fetch(host, run):
    """The run's results (each failed check's picture and log) into a
    directory here: its path, or None when the run left none."""
    base = os.path.join(os.environ.get("TMPDIR") or tempfile.gettempdir(), "crit-rig-results")
    into = os.path.join(base, "%s-%s" % (re.sub(r"[^A-Za-z0-9_.-]", "_", host), run))
    cmd = SSH + [host, "sh -s -- " + " ".join(shlex.quote(a) for a in (BASE, run))]
    got = subprocess.run(cmd, input=RESULTS.encode(), capture_output=True)
    if got.returncode != 0 or not got.stdout:
        return None
    os.makedirs(into, exist_ok=True)
    # (only what is under results/, and nothing that climbs out of it)
    done = subprocess.run(["tar", "-xf", "-", "-C", into, "--strip-components=1", "--no-same-owner", "results"], input=got.stdout, capture_output=True)
    if done.returncode != 0:
        say("the results did not unpack: %s" % done.stderr.decode(errors="replace").strip())
        return None
    return into


def finish(host, run, status, last):
    """What is said once a followed run is over, and the exit status."""
    if status == 255:
        say("the connection to %s went; the run goes on there. To follow it again: tools/rig/run --on %s --attach %s" % (host, host, run))
        return 255
    if status in (3, 4):
        return status
    into = fetch(host, run)
    summary = next((line for line in reversed(last) if re.match(r"\d+ checks: ", line)), None)
    print()
    print("remote: %s on %s%s" % (run, host, ": " + summary if summary else ""))
    if into:
        pictures = [n for at, _dirs, files in os.walk(into) for n in files if n.endswith(".png")]
        print("remote: the failed checks' logs and %d pictures brought back: %s" % (len(pictures), into))
    print("remote: exit status %d" % status)
    return status


def parse(argv):
    """(what is ours as a dict, what goes to the runner on the host)."""
    ours, rest, i = {"on": None, "attach": None, "stop": None, "runs": False, "rigs": None}, [], 0
    while i < len(argv):
        a = argv[i]
        if a in ("--on", "--rigs"):
            if i + 1 >= len(argv):
                raise RemoteError("%s wants a value" % a)
            ours[a[2:]] = argv[i + 1]
            i += 1
        elif a.startswith("--on=") or a.startswith("--rigs="):
            ours[a[2:a.index("=")]] = a[a.index("=") + 1:]
        elif a in ("--attach", "--stop"):
            ours[a[2:]] = ""
            if i + 1 < len(argv) and RUN_ID.fullmatch(argv[i + 1]):
                ours[a[2:]] = argv[i + 1]
                i += 1
        elif a == "--runs":
            ours["runs"] = True
        else:
            rest.append(a)
        i += 1
    if not ours["on"] or ours["on"].startswith("-"):
        raise RemoteError("--on wants a host: tools/rig/run --on vengeance [the usual arguments]")
    if ours["rigs"] is not None:
        if not ours["rigs"].isdigit() or int(ours["rigs"]) < 1:
            raise RemoteError("--rigs wants a number, 1 or more")
        ours["rigs"] = int(ours["rigs"])
    bad = [a for a in rest if a.split("=")[0] in REFUSED]
    if bad:
        raise RemoteError("%s is not for a run on another machine (its results are brought back by themselves)" % bad[0])
    if any("\n" in a for a in rest):
        raise RemoteError("an argument with a line break in it cannot be sent")
    return ours, rest


def rigs_for(host, ours, rest):
    """How many rigs side by side: --rigs, else the host's in HOSTS; 0
    (the host's runner chooses) for a host not known, and where the
    arguments say it themselves (-j) or forbid it (--cpu, which runs
    alone)."""
    own = any(a == "-j" or a == "--jobs" or re.fullmatch(r"-j\d+|--jobs=\d+", a) for a in rest)
    if own or "--cpu" in rest:
        if ours["rigs"] is not None:
            raise RemoteError("--rigs goes with neither -j nor --cpu")
        return 0
    return ours["rigs"] if ours["rigs"] is not None else HOSTS.get(host, {}).get("rigs", 0)


def main(argv):
    repo = os.environ.get("RIG_REMOTE_REPO") or REPO
    try:
        ours, rest = parse(argv)
        host = ours["on"]
        if ours["attach"] is not None or ours["stop"] is not None or ours["runs"]:
            if rest:
                raise RemoteError("--attach, --stop and --runs take no checks: %s" % " ".join(rest))
            reach(host)
            if ours["runs"]:
                return ssh(host, RUNS, BASE).returncode
            if ours["stop"] is not None:
                return ssh(host, STOP, BASE, which_run(host, ours["stop"])).returncode
            run = which_run(host, ours["attach"])
            say("%s on %s, from its last 40 lines" % (run, host))
            try:
                status, last = follow(host, run, "40")
            except KeyboardInterrupt:
                print()
                say("left as it is on %s" % host)
                return 130
            return finish(host, run, status, last)
        rigs = rigs_for(host, ours, rest)
        reach(host)
        sha, differ = snapshot(repo)
        run = new_run(sha)
        got = ssh(host, READY, BASE, HOSTS.get(host, {}).get("seed", ""), capture_output=True)
        if got.returncode != 0:
            raise RemoteError("%s could not be made ready: %s" % (host, got.stderr.strip()))
        send(host, repo, sha, run)
        got = ssh(host, LAUNCH, BASE, run, sha, rigs, *rest, capture_output=True)
        if got.stderr.strip():
            print(got.stderr.strip(), file=sys.stderr)
        if got.returncode != 0:
            raise RemoteError("the run did not start on %s (status %d)" % (host, got.returncode))
        try:
            os.makedirs(os.path.dirname(last_file(host)), exist_ok=True)
            with open(last_file(host), "w") as f:
                f.write(run + "\n")
        except OSError:
            pass
        say("%s on %s: %s%s, %s" % (run, host, git(repo, "rev-parse", "--short", "HEAD"),
                                    " and %d paths not committed" % differ if differ else "",
                                    "%d rigs" % rigs if rigs else "as many rigs as it chooses"))
    except RemoteError as e:
        say(str(e))
        return 2
    except KeyboardInterrupt:
        return 130
    try:
        status, last = follow(host, run)
    except KeyboardInterrupt:
        print()
        say("left running on %s. To follow it again: tools/rig/run --on %s --attach %s (to stop it: --stop %s)" % (host, host, run, run))
        return 130
    return finish(host, run, status, last)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
