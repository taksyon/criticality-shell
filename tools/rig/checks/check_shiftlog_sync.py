# tools/rig/checks/check_shiftlog_sync.py
"""The shift log's SYNC (ShiftLog.sync, services/shiftlog-sync.sh): work
orders carried between two machines through a file in scratch clones of
a scratch bare remote, merged both ways, the newer edit winning, a scrap
carried over, a git-crypt locked file refused, a checkout with other
changes not pulled, the user's own commits never pushed, a refused push
rebased and pushed again, a stuck git stopped whole, and an order written
by hand without an id kept under one."""

import glob
import json
import os
import signal
import subprocess

from rig import RigError

RIG = {"group": "shiftlog-sync", "timeout": 300}

PANE = "ShiftLog.pane"
FILE = "private/shiftlog.json"
LOCKED = b"\0GITCRYPT\0" + bytes(range(1, 40))
SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "services", "shiftlog-sync.sh")


def _env(rig):
    # (none of the machine's git config: no signing, no hooks of the user's)
    env = dict(os.environ)
    env.update({"GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1", "HOME": rig.home,
                "GIT_TERMINAL_PROMPT": "0"})
    return env


def _git(rig, cwd, *args):
    r = subprocess.run(["git", *args], cwd=cwd, env=_env(rig), capture_output=True, text=True)
    if r.returncode != 0:
        raise AssertionError("git %s in %s: %s" % (" ".join(args), cwd, r.stderr.strip()))
    return r.stdout


def _world(rig, tag):
    """A scratch bare remote and two clones of it, A and B, each with an
    identity of its own (the shell's scratch HOME has none)."""
    top = os.path.join(rig.home, "sync-" + tag)
    os.makedirs(top)
    bare = os.path.join(top, "remote.git")
    _git(rig, top, "init", "-q", "--bare", "-b", "main", bare)
    w = {"bare": bare}
    for name in ("a", "b"):
        d = os.path.join(top, name)
        _git(rig, top, "clone", "-q", bare, d)
        _git(rig, d, "config", "user.name", "machine " + name)
        _git(rig, d, "config", "user.email", name + "@rig.invalid")
        _git(rig, d, "checkout", "-q", "-B", "main")
        w[name] = d
    with open(os.path.join(w["a"], "README"), "w") as f:
        f.write("dotfiles\n")
    _git(rig, w["a"], "add", "README")
    _git(rig, w["a"], "commit", "-q", "-m", "start")
    _git(rig, w["a"], "push", "-q", "-u", "origin", "main")
    _git(rig, w["b"], "pull", "-q", "origin", "main")
    _git(rig, w["b"], "branch", "-q", "-u", "origin/main")
    for name in ("a", "b"):
        os.makedirs(os.path.join(w[name], "private"), exist_ok=True)
    return w


def _order(oid, title, at, **more):
    o = {"id": oid, "title": title, "description": "", "priority": "normal", "estimate": "", "spent": "", "open": True,
         "created": at, "closed": 0, "changed": at, "summary": "", "shots": []}
    o.update(more)
    return o


SEEN = "[ShiftLog.orders.map(o => o.id + '|' + o.title).sort(), ShiftLog.scrapped.map(g => g.id).sort()]"


def _seen(state):
    return [sorted(o["id"] + "|" + o["title"] for o in state.get("orders", [])),
            sorted(g["id"] for g in state.get("scrapped", []))]


def _load(rig, state):
    """The shell as one machine: its state file (the log and orders it
    holds) as given, read."""
    rig.wait_probe("ShiftLog.loaded", True)
    if rig.read_state("shiftlog.json") is None:
        # (the shell watches the file once there is one: its own first
        # write makes it)
        rig.ipc("shiftlog", "add", "the first note")
        rig.wait_for(lambda: rig.read_state("shiftlog.json") is not None, what="the log's file")
    state = dict({"log": {}, "orders": [], "scrapped": []}, **state)

    def taken():
        rig.write_state("shiftlog.json", state)
        try:
            rig.wait_probe(SEEN, _seen(state), 1.5)
        except RigError:
            return False
        return True

    rig.wait_for(taken, 20, what="the shell to read the log's file")


def _saved(rig):
    """The shell's state file once it holds what the shell does: the
    machine's state, to load again later."""
    want = rig.probe(SEEN)

    def ok():
        s = rig.read_state("shiftlog.json")
        return s if s is not None and _seen(s) == want else None

    return rig.wait_for(ok, 10, what="the state file to be written")


def _machine(rig, clone, state):
    path = os.path.join(clone, FILE)
    rig.write_config({"shiftlog": {"sync": path}})
    rig.wait_probe("ShiftLog.syncFile", path)
    _load(rig, state)


def _sync(rig):
    """A sync, to its end: what `shiftlog synced` then says."""
    said = rig.ipc("shiftlog", "sync")
    assert said.startswith("syncing with "), said
    rig.wait_probe("ShiftLog.syncing", False, 60)
    return rig.ipc("shiftlog", "synced")


def _remote(rig, w):
    return json.loads(_git(rig, w["bare"], "show", "main:" + FILE))


def _ids(state):
    return sorted(o["id"] for o in state["orders"])


def check_sync_is_off_without_the_setting(rig):
    rig.write_config({"shiftlog": {"sync": ""}})
    rig.wait_probe("ShiftLog.syncFile", "")
    assert rig.ipc("shiftlog", "sync") == "nothing to sync with: set shiftlog.syncFolder or shiftlog.sync"
    said = rig.ipc("shiftlog", "synced")
    assert said == "NOT SYNCED: nothing to sync with: set shiftlog.syncFolder or shiftlog.sync", said
    rig.ipc("shiftlog", "open")
    key = "root.find(%s, 'objectName', 'shiftSync').visible" % PANE
    # (the probe finds only what is shown)
    rig.wait_probe(key.replace(".visible", " === null"), True)
    rig.wait_probe("%s !== null" % PANE, True)
    rig.write_config({"shiftlog": {"sync": "~/notes/shiftlog.json"}})
    rig.wait_probe("ShiftLog.syncFile", rig.home + "/notes/shiftlog.json")
    rig.wait_probe(key, True)
    # (a directory that is not a git checkout)
    os.makedirs(os.path.join(rig.home, "notes"), exist_ok=True)
    said = _sync(rig)
    assert said == "NOT SYNCED: %s/notes is not in a git checkout" % rig.home, said
    rig.wait_probe("root.find(%s, 'objectName', 'shiftSyncWhy').visible" % PANE, True)
    rig.ipc("shiftlog", "close")
    rig.write_config({"shiftlog": {"sync": ""}})


def check_sync_merges_two_machines_both_ways(rig):
    w = _world(rig, "both")
    a = {"orders": [_order("a1", "replace the fan", 1797900000000, shots=["shot-20261221-183000-4242.png"]),
                    _order("a2", "panels: the clock drifts", 1797900001000)]}
    b = {"orders": [_order("b1", "oil the hinge", 1797900002000)]}
    mark = rig.mark()

    _machine(rig, w["a"], a)
    said = _sync(rig)
    assert said == "SYNCED: pushed", said
    a = _saved(rig)
    there = _remote(rig, w)
    assert _ids(there) == ["a1", "a2"], there
    assert there["scrapped"] == []
    # the repo's file: the state file's format, keys in a fixed order
    text = _git(rig, w["bare"], "show", "main:" + FILE)
    assert text.endswith("}\n") and text == json.dumps(there, indent=1, ensure_ascii=False) + "\n", text
    assert list(there["orders"][0]) == ["id", "title", "description", "priority", "estimate", "spent", "open",
                                        "created", "closed", "changed", "summary", "shots"], there["orders"][0]
    subject = _git(rig, w["bare"], "log", "-1", "--format=%s", "main").strip()
    assert subject.startswith("shift log: sync from "), subject
    touched = _git(rig, w["bare"], "show", "--format=", "--name-only", "main").split()
    assert touched == [FILE], touched

    _machine(rig, w["b"], b)
    said = _sync(rig)
    assert said == "SYNCED: pushed", said
    b = _saved(rig)
    assert _ids(b) == ["a1", "a2", "b1"], b
    # (the picture's name travels; the file stays on the machine it is on)
    assert [o["shots"] for o in b["orders"] if o["id"] == "a1"] == [["shot-20261221-183000-4242.png"]]
    assert _ids(_remote(rig, w)) == ["a1", "a2", "b1"]

    _machine(rig, w["a"], a)
    said = _sync(rig)
    assert said == "SYNCED", said
    assert _ids(_saved(rig)) == ["a1", "a2", "b1"]
    said = _sync(rig)
    assert said == "UP TO DATE", said
    assert not rig.log_errors(since=mark)


def check_sync_takes_the_newer_edit(rig):
    w = _world(rig, "edit")
    _machine(rig, w["a"], {"orders": [_order("e1", "the fan", 1797900000000), _order("e2", "the pump", 1797900000000)]})
    assert _sync(rig) == "SYNCED: pushed"
    a = _saved(rig)
    _machine(rig, w["b"], {})
    # (nothing of its own to push: it only takes A's)
    assert _sync(rig) == "SYNCED"
    b = _saved(rig)

    # A changes e1 first, B after it: B's is newer, and wins on A
    _machine(rig, w["a"], a)
    rig.ipc("shiftlog", "retitle", "e1", "the fan, as A has it")
    a = _saved(rig)
    _machine(rig, w["b"], b)
    rig.ipc("shiftlog", "retitle", "e1", "the fan, as B has it")
    assert _sync(rig) == "SYNCED: pushed"
    b = _saved(rig)
    _machine(rig, w["a"], a)
    said = _sync(rig)
    assert said.startswith("SYNCED"), said
    a = _saved(rig)
    assert [o["title"] for o in a["orders"] if o["id"] == "e1"] == ["the fan, as B has it"], a

    # and one changed here after the remote's version: this one wins there
    rig.ipc("shiftlog", "retitle", "e2", "the pump, newer here")
    assert _sync(rig) == "SYNCED: pushed"
    there = _remote(rig, w)
    assert [o["title"] for o in there["orders"] if o["id"] == "e2"] == ["the pump, newer here"], there
    _machine(rig, w["b"], b)
    _sync(rig)
    b = _saved(rig)
    assert {o["id"]: o["title"] for o in b["orders"]} == {"e1": "the fan, as B has it", "e2": "the pump, newer here"}, b


def check_sync_keeps_a_time_to_clear_an_older_build_drops(rig):
    """A machine on a build from before orders had a time to clear, or
    files, knows no `spent` or `files` and leaves it out: its newer edit
    wins, the time and the files stay. So does one it left out of this
    machine's own file. A time taken off on a build that knows it stays
    off."""
    w = _world(rig, "older")
    done = {"open": False, "closed": 1797900001000}
    _machine(rig, w["a"], {"orders": [_order("t1", "the fan", 1797900000000, spent="40 min", files=["a1/run.log"], **done),
                                      _order("t2", "the pump", 1797900000000, spent="2 h", **done)]})
    assert _sync(rig) == "SYNCED: pushed"
    a = _saved(rig)

    def older(state, oid, **changes):
        """The state as the older build writes it once it changed one."""
        out = json.loads(json.dumps(state))
        for o in out["orders"]:
            del o["spent"]
            o.pop("files", None)
            if o["id"] == oid:
                o.update(changes, changed=o["changed"] + 5000)
        return out

    # its own sync: the file without the key
    _git(rig, w["b"], "pull", "-q")
    with open(os.path.join(w["b"], FILE), "w") as f:
        f.write(json.dumps(older(_remote(rig, w), "t1", summary="new bearing"), indent=1) + "\n")
    _git(rig, w["b"], "commit", "-q", "-am", "B's sync")
    _git(rig, w["b"], "push", "-q")
    _machine(rig, w["a"], a)
    assert _sync(rig).startswith("SYNCED")
    a = _saved(rig)
    says = lambda s: {o["id"]: (o["spent"], o["summary"]) for o in s["orders"]}  # noqa: E731
    want = {"t1": ("40 min", "new bearing"), "t2": ("2 h", "")}
    assert says(a) == want and says(_remote(rig, w)) == want, (says(a), says(_remote(rig, w)))
    files = lambda s: [o.get("files") for o in s["orders"] if o["id"] == "t1"]  # noqa: E731
    assert files(a) == files(_remote(rig, w)) == [["a1/run.log"]], (a, _remote(rig, w))

    # the machine then brought up to date: its own file has no key yet
    _machine(rig, w["b"], older(a, "t2", summary="new seal"))
    assert _sync(rig).startswith("SYNCED")
    want["t2"] = ("2 h", "new seal")
    b = _saved(rig)
    assert says(b) == want and says(_remote(rig, w)) == want, (says(b), says(_remote(rig, w)))

    # and taken off here: off everywhere
    assert rig.ipc("shiftlog", "spent", "t2", "").startswith("time to clear taken off")
    assert _sync(rig) == "SYNCED: pushed"
    _machine(rig, w["a"], a)
    _sync(rig)
    want["t2"] = ("", "new seal")
    assert says(_saved(rig)) == want, says(_saved(rig))
    rig.write_config({"shiftlog": {"sync": ""}})


def check_sync_carries_a_scrap(rig):
    w = _world(rig, "scrap")
    _machine(rig, w["a"], {"orders": [_order("s1", "hung by mistake", 1797900000000),
                                      _order("s2", "keep this one", 1797900000000)]})
    assert _sync(rig) == "SYNCED: pushed"
    _machine(rig, w["b"], {})
    # (nothing of its own to push: it only takes A's)
    assert _sync(rig) == "SYNCED"
    b = _saved(rig)
    assert _ids(b) == ["s1", "s2"]

    _machine(rig, w["a"], _remote(rig, w))
    assert rig.ipc("shiftlog", "scrap", "s1").startswith("scrapped")
    assert _sync(rig) == "SYNCED: pushed"
    there = _remote(rig, w)
    assert _ids(there) == ["s2"] and [g["id"] for g in there["scrapped"]] == ["s1"], there

    # B still has it hanging: the scrap is newer, so it goes here too and
    # is not brought back to the remote
    # (one shell plays both machines: A's archive is not B's)
    rig.wait_for(lambda: rig.read_state("shiftlog-archive.json") is not None, what="A's archive")
    os.remove(rig.state_path("shiftlog-archive.json"))
    _machine(rig, w["b"], b)
    said = _sync(rig)
    assert said == "SYNCED", said
    b = _saved(rig)
    assert _ids(b) == ["s2"] and [g["id"] for g in b["scrapped"]] == ["s1"], b
    # its words are in this machine's archive too, once, and in no synced file
    kept = lambda: [o["title"] for o in (rig.read_state("shiftlog-archive.json") or {}).get("orders", []) if o["id"] == "s1"]  # noqa: E731
    rig.wait_for(lambda: kept() == ["hung by mistake"], what="the archive's file")
    assert "hung by mistake" not in json.dumps(_remote(rig, w))
    assert _ids(_remote(rig, w)) == ["s2"]


def check_sync_refuses_a_locked_file(rig):
    w = _world(rig, "locked")
    path = os.path.join(w["a"], FILE)
    with open(path, "wb") as f:
        f.write(LOCKED)
    _git(rig, w["a"], "add", FILE)
    _git(rig, w["a"], "commit", "-q", "-m", "the encrypted file")
    _git(rig, w["a"], "push", "-q")
    head = _git(rig, w["bare"], "rev-parse", "main")
    mine = {"orders": [_order("l1", "stays here", 1797900000000)]}
    _machine(rig, w["a"], mine)
    said = _sync(rig)
    assert said == "NOT SYNCED: %s is locked (git-crypt): unlock the checkout first" % path, said
    assert rig.probe("ShiftLog.syncState") == "refused"
    with open(path, "rb") as f:
        assert f.read() == LOCKED
    assert _git(rig, w["bare"], "rev-parse", "main") == head
    assert _ids(_saved(rig)) == ["l1"]


def check_sync_leaves_a_dirty_checkout_unpulled(rig):
    w = _world(rig, "dirty")
    _machine(rig, w["a"], {"orders": [_order("d1", "first", 1797900000000)]})
    assert _sync(rig) == "SYNCED: pushed"
    a = _saved(rig)
    _machine(rig, w["b"], {"orders": [_order("d2", "from B", 1797900001000)]})
    assert _sync(rig) == "SYNCED: pushed"
    remote_head = _git(rig, w["bare"], "rev-parse", "main")

    # A has a change of the user's to README, and another file staged
    with open(os.path.join(w["a"], "README"), "a") as f:
        f.write("half-written line\n")
    with open(os.path.join(w["a"], "notes.txt"), "w") as f:
        f.write("staged, not committed\n")
    _git(rig, w["a"], "add", "notes.txt")
    a["orders"].append(_order("d3", "new on A", 1797900002000))
    _machine(rig, w["a"], a)
    said = _sync(rig)
    assert said.startswith("NOT SYNCED: the push was refused, and the checkout has other changes"), said
    assert "not pulled" in said, said
    # not pulled: B's order is not here, and nothing of the user's moved
    assert _ids(_saved(rig)) == ["d1", "d3"]
    with open(os.path.join(w["a"], "README")) as f:
        assert f.read() == "dotfiles\nhalf-written line\n"
    status = _git(rig, w["a"], "status", "--porcelain").splitlines()
    assert status == [" M README", "A  notes.txt"], status
    assert _git(rig, w["a"], "show", "--format=", "--name-only", "HEAD").split() == [FILE]
    assert _git(rig, w["bare"], "rev-parse", "main") == remote_head

    # the user tidies up: the next sync takes B's order in, rebases its
    # commits on B's and pushes
    _git(rig, w["a"], "checkout", "-q", "--", "README")
    _git(rig, w["a"], "rm", "-q", "--cached", "notes.txt")
    said = _sync(rig)
    assert said.startswith("SYNCED"), said
    assert _ids(_saved(rig)) == ["d1", "d2", "d3"]
    assert _ids(_remote(rig, w)) == ["d1", "d2", "d3"]
    assert os.path.exists(os.path.join(w["a"], "notes.txt"))


def check_sync_retries_a_refused_push(rig):
    w = _world(rig, "race")
    _machine(rig, w["a"], {"orders": [_order("r1", "first", 1797900000000)]})
    assert _sync(rig) == "SYNCED: pushed"
    a = _saved(rig)
    _git(rig, w["b"], "pull", "-q")
    # B's machine commits its own version of the file, and pushes it just
    # as A pushes: A's first push is refused (a hook in A's clone stands
    # in for the race)
    there = json.loads(open(os.path.join(w["b"], FILE)).read())
    there["orders"].append(_order("r2", "raced in from B", 1797900001000))
    with open(os.path.join(w["b"], FILE), "w") as f:
        f.write(json.dumps(there, indent=1) + "\n")
    _git(rig, w["b"], "commit", "-q", "-am", "B's sync")
    raced = os.path.join(rig.home, "sync-race", "raced")
    hook = os.path.join(w["a"], ".git", "hooks", "pre-push")
    with open(hook, "w") as f:
        f.write("#!/bin/sh\n[ -e '%s' ] && exit 0\nunset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE\n"
                "git -C '%s' push -q origin main && touch '%s'\nexit 1\n" % (raced, w["b"], raced))
    os.chmod(hook, 0o755)

    a["orders"].append(_order("r3", "new on A", 1797900002000))
    _machine(rig, w["a"], a)
    said = _sync(rig)
    assert os.path.exists(raced), "the hook did not run"
    assert said == "SYNCED: pushed", said
    mine = _saved(rig)
    assert _ids(mine) == ["r1", "r2", "r3"], (mine, rig.ipc("shiftlog", "synced"))
    assert _ids(_remote(rig, w)) == ["r1", "r2", "r3"], _remote(rig, w)
    subjects = _git(rig, w["bare"], "log", "--format=%s", "main").splitlines()
    assert subjects[0].startswith("shift log: sync from ") and "B's sync" in subjects, subjects

    # and a race with a remote that moved only another file: the
    # upstream's version of the file is only older than ours, so there is
    # no second round, and the push is still said
    _git(rig, w["b"], "pull", "-q")
    with open(os.path.join(w["b"], "README"), "a") as f:
        f.write("a line from B\n")
    _git(rig, w["b"], "commit", "-q", "-am", "B's README")
    os.remove(raced)
    mine["orders"].append(_order("r4", "newer on A", 1797900003000))
    _machine(rig, w["a"], mine)
    said = _sync(rig)
    assert os.path.exists(raced), "the hook did not run"
    assert said == "SYNCED: pushed", said
    assert _ids(_remote(rig, w)) == ["r1", "r2", "r3", "r4"], _remote(rig, w)
    subjects = _git(rig, w["bare"], "log", "--format=%s", "main").splitlines()
    assert subjects[0].startswith("shift log: sync from ") and subjects[1] == "B's README", subjects
    rig.write_config({"shiftlog": {"sync": ""}})


def check_sync_pushes_none_of_the_users_commits(rig):
    w = _world(rig, "own")
    _machine(rig, w["a"], {"orders": [_order("o1", "first", 1797900000000)]})
    assert _sync(rig) == "SYNCED: pushed"
    a = _saved(rig)
    remote_head = _git(rig, w["bare"], "rev-parse", "main")
    # a commit of the user's, not pushed, and the tree clean
    with open(os.path.join(w["a"], "README"), "a") as f:
        f.write("private WIP\n")
    _git(rig, w["a"], "commit", "-q", "-am", "private WIP")
    assert _git(rig, w["a"], "status", "--porcelain") == ""
    a["orders"].append(_order("o2", "new on A", 1797900001000))
    _machine(rig, w["a"], a)
    said = _sync(rig)
    assert said.startswith("NOT SYNCED: local commits not pushed: push them yourself or sync later"), said
    assert _git(rig, w["bare"], "rev-parse", "main") == remote_head
    assert "private WIP" not in _git(rig, w["bare"], "log", "--all", "--format=%s")
    # the sync's own is committed here, on top of the user's
    subjects = _git(rig, w["a"], "log", "-2", "--format=%s").splitlines()
    assert subjects[0].startswith("shift log: sync from ") and subjects[1] == "private WIP", subjects
    assert _ids(_saved(rig)) == ["o1", "o2"]

    # once the user has pushed it, the sync's commit goes too
    _git(rig, w["a"], "push", "-q", "origin", "HEAD~1:main")
    said = _sync(rig)
    assert said == "SYNCED: pushed", said
    assert _ids(_remote(rig, w)) == ["o1", "o2"]


def _gone(pid):
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0] in ("Z", "X")
    except OSError:
        return True


def check_sync_stops_a_stuck_git_whole(rig):
    w = _world(rig, "stuck")
    pidfile = os.path.join(rig.home, "sync-stuck", "hook.pid")
    hook = os.path.join(w["a"], ".git", "hooks", "pre-push")
    with open(hook, "w") as f:
        f.write("#!/bin/sh\necho $$ > '%s'\nexec sleep 600\n" % pidfile)
    os.chmod(hook, 0o755)
    _machine(rig, w["a"], {"orders": [_order("t1", "stuck", 1797900000000)]})
    rig.probe("ShiftLog.syncPatience = 4000")
    try:
        said = _sync(rig)
    finally:
        rig.probe("ShiftLog.syncPatience = 120000")
    assert said == "NOT SYNCED: git took over 4 s: is it asking for something?", said
    pid = int(open(pidfile).read())
    try:
        # (the git the script started, and what git started, stopped with it)
        rig.wait_for(lambda: _gone(pid), 10, what="the stuck hook to be stopped")
    finally:
        if not _gone(pid):
            os.kill(pid, signal.SIGKILL)
    os.remove(hook)

    # a checkout left mid-rebase, or with git busy in it, is not touched
    git_dir = os.path.join(w["a"], ".git")
    open(os.path.join(git_dir, "index.lock"), "w").close()
    said = _sync(rig)
    assert said.startswith("NOT SYNCED: git is busy in the checkout (index.lock)"), said
    os.remove(os.path.join(git_dir, "index.lock"))
    os.makedirs(os.path.join(git_dir, "rebase-merge"))
    head = _git(rig, w["a"], "rev-parse", "HEAD")
    said = _sync(rig)
    assert said == "NOT SYNCED: the checkout is in the middle of a rebase: finish it or abort it there first", said
    assert _git(rig, w["a"], "rev-parse", "HEAD") == head
    os.rmdir(os.path.join(git_dir, "rebase-merge"))

    # the script stopped while it writes: the file it was writing goes too
    p = subprocess.Popen(["sh", SCRIPT, "write", os.path.join(w["a"], FILE)], stdin=subprocess.PIPE,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=_env(rig),
                         start_new_session=True)
    try:
        p.stdin.write(b"{")
        p.stdin.flush()
        temp = os.path.join(w["a"], "private", ".shiftlog-sync.*")
        rig.wait_for(lambda: glob.glob(temp), 10, what="the script to start writing")
        os.killpg(p.pid, signal.SIGTERM)
        p.wait(10)
    finally:
        p.stdin.close()
        if p.poll() is None:
            os.killpg(p.pid, signal.SIGKILL)
    assert glob.glob(temp) == [], glob.glob(temp)
    rig.write_config({"shiftlog": {"sync": ""}})


def check_sync_keeps_one_id_for_an_order_without_one(rig):
    w = _world(rig, "noid")
    _machine(rig, w["a"], {"orders": [_order("n0", "placeholder", 1797900000000)]})
    by_hand = {"title": "written by hand", "created": 1797900001000}
    rig.write_state("shiftlog.json", {"log": {}, "orders": [by_hand]})
    rig.wait_probe("ShiftLog.orders.map(o => o.title)", ["written by hand"])
    first = rig.probe("ShiftLog.orders[0].id")
    assert _sync(rig) == "SYNCED: pushed"
    # read again (as after a restart): the same id, so not hung twice
    note = {"2026-12-25": [{"id": "x1", "at": 1797900002000, "text": "read again"}]}
    rig.write_state("shiftlog.json", {"log": note, "orders": [by_hand]})
    rig.wait_probe("Object.keys(ShiftLog.log).length", 1)
    assert rig.probe("ShiftLog.orders.map(o => o.id)") == [first]
    _sync(rig)
    assert _ids(_remote(rig, w)) == [first], _remote(rig, w)
    assert rig.probe("ShiftLog.orders.length") == 1
    rig.write_config({"shiftlog": {"sync": ""}})
