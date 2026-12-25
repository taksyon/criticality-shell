# tools/rig/checks/check_diff.py
"""The channel check, the diff window: two files side by side with the
changed words marked, the unified view, change to change, a file against
git HEAD or another revision, faults said plainly, a large file compared
without holding up the shell, and neither file ever written."""

import os
import subprocess
import time

RIG = {"group": "diff", "timeout": 180}

TITLE = "Channel check"
M = "ChannelCheck.model"


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def _compare(rig, fn, *args):
    reads = rig.probe("%s.reads" % M)
    rig.ipc("diff", fn, *args)
    rig.wait_probe("%s.reads > %d" % (M, reads), True, timeout=30)
    return rig.probe("%s.status" % M)


def _rows(rig):
    return rig.probe("Array.from({length: %s.rows}, (_, i) => %s.rowAt(i))" % (M, M))


def _git(cwd, *args):
    env = dict(os.environ, GIT_AUTHOR_NAME="rig", GIT_AUTHOR_EMAIL="rig@rig", GIT_COMMITTER_NAME="rig",
               GIT_COMMITTER_EMAIL="rig@rig", GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")
    subprocess.run(["git", "-c", "init.defaultBranch=main", *args], cwd=cwd, env=env, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def check_two_files_side_by_side(rig):
    """Two files: the window opens on them, a changed line is one row with
    both sides and only the changed word marked, a line put in has no left
    side, and the counts say so; UNIFIED makes one column of the same,
    removed over added; next and previous go round the changes; and
    neither file was touched."""
    mark = rig.mark()
    a = os.path.join(rig.home, "cc", "a.txt")
    b = os.path.join(rig.home, "cc", "b.txt")
    _write(a, "alpha\nthe quick brown fox\ngamma\ndelta\n")
    _write(b, "alpha\nthe quick red fox\ngamma\ndelta\nepsilon\n")
    before = [(os.stat(p).st_mtime_ns, open(p).read()) for p in (a, b)]
    assert _compare(rig, "open", a, b) == "ready"
    rig.wait_for(lambda: any(w["title"] == TITLE for w in rig.windows()), 10, what="the window")
    assert rig.probe("ChannelCheck.open") is True
    rows = _rows(rig)
    assert [r["kind"] for r in rows] == ["same", "change", "same", "same", "add"], rows
    ch = rows[1]
    assert (ch["leftNo"], ch["rightNo"]) == (2, 2), ch
    # "brown" is characters 10 to 15 of the line, "red" 10 to 13
    assert list(ch["leftMarks"]) == [10, 5], ch
    assert list(ch["rightMarks"]) == [10, 3], ch
    assert (rows[4]["leftNo"], rows[4]["rightNo"], rows[4]["rightText"]) == (0, 5, "epsilon"), rows[4]
    assert (rig.probe("%s.added" % M), rig.probe("%s.removed" % M), rig.probe("%s.changeCount" % M)) == (2, 1, 2)
    assert rig.probe("%s.nextChange(0, 1)" % M) == 1
    assert rig.probe("%s.nextChange(1, 1)" % M) == 4
    assert rig.probe("%s.nextChange(4, 1)" % M) == 1, "next does not go round"
    assert rig.probe("%s.nextChange(1, -1)" % M) == 4, "previous does not go round"
    assert len(rig.probe("%s.overview" % M)) == 2

    rig.probe("ChannelCheck.unified = true")
    rig.wait_probe("%s.rows" % M, 6)
    kinds = [r["kind"] for r in _rows(rig)]
    assert kinds == ["same", "del", "add", "same", "same", "add"], kinds
    rig.probe("ChannelCheck.unified = false")
    rig.wait_probe("%s.rows" % M, 5)

    # two folders: each file gets a title row with its whole path
    _write(os.path.join(rig.home, "cc2", "a.txt"), "alpha\n")
    assert _compare(rig, "open", os.path.dirname(a), os.path.join(rig.home, "cc2")) == "ready"
    titles = [r for r in _rows(rig) if r["kind"] == "file"]
    assert titles and titles[0]["leftText"] == a, titles

    after = [(os.stat(p).st_mtime_ns, open(p).read()) for p in (a, b)]
    assert after == before, "a file was written"
    assert not rig.log_errors(since=mark)


def check_against_git(rig):
    """One file in a repository: read against HEAD with B left empty, and
    against an older revision by name; a file with no change says the
    channels agree and shows it all; outside a repository, and a file not
    there, are faults in words."""
    mark = rig.mark()
    repo = os.path.join(rig.home, "repo")
    f = os.path.join(repo, "notes.txt")
    _write(f, "one\ntwo\n")
    _git(repo, "init", "-q")
    _git(repo, "add", "notes.txt")
    _git(repo, "commit", "-qm", "first")
    _write(f, "one\ntwo\nthree\n")
    _git(repo, "commit", "-qam", "second")

    assert _compare(rig, "open", f, "") == "same"
    assert rig.probe("%s.rows" % M) == 3
    assert rig.probe("%s.leftTitle" % M) == "HEAD:notes.txt"

    _write(f, "one\n2\nthree\n")
    assert _compare(rig, "open", f, "") == "ready"
    kinds = [r["kind"] for r in _rows(rig)]
    assert kinds == ["same", "change", "same"], kinds

    assert _compare(rig, "revision", f, "HEAD~1") == "ready"
    assert rig.probe("%s.leftTitle" % M) == "HEAD~1:notes.txt"
    kinds = [r["kind"] for r in _rows(rig)]
    assert kinds == ["same", "change", "add"], kinds

    loose = os.path.join(rig.home, "loose.txt")
    _write(loose, "x\n")
    assert _compare(rig, "open", loose, "") == "error"
    assert "Not in a git repository" in rig.probe("%s.error" % M)
    assert _compare(rig, "open", os.path.join(rig.home, "nothing.txt"), loose) == "error"
    assert "No such file" in rig.probe("%s.error" % M)
    assert rig.probe("%s.rows" % M) == 0
    assert not rig.log_errors(since=mark)


def check_large_files_do_not_hold_the_shell(rig):
    """Two files of 200,000 lines with a change every hundred: the shell
    answers while they are compared, and the result is all there."""
    a = os.path.join(rig.home, "big", "a.txt")
    b = os.path.join(rig.home, "big", "b.txt")
    n = 200000
    _write(a, "".join("line %d of the first channel\n" % i for i in range(n)))
    _write(b, "".join(("line %d of the second channel\n" if i % 100 == 0 else "line %d of the first channel\n") % i
                      for i in range(n)))
    reads = rig.probe("%s.reads" % M)
    rig.ipc("diff", "open", a, b)
    slowest = 0.0
    while rig.probe("%s.reads" % M) == reads:
        t = time.monotonic()
        rig.probe("1")
        slowest = max(slowest, time.monotonic() - t)
        assert time.monotonic() - t < 60
    assert rig.probe("%s.status" % M) == "ready"
    assert rig.probe("%s.rows" % M) == n
    assert rig.probe("%s.changeCount" % M) == n // 100
    assert len(rig.probe("%s.overview" % M)) <= 400
    assert slowest < 1.0, "the shell was held %.1f s while comparing" % slowest
    rig.ipc("diff", "close")
    rig.wait_probe("%s.rows" % M, 0)
    return "the shell answered within %.2f s while comparing" % slowest
