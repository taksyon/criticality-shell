# tools/rig/checks/check_diff.py
"""The channel check, the diff window: two files side by side with the
changed words marked, the unified view, change to change, a file against
git HEAD or another revision, faults said plainly, a large file compared
without holding up the shell, more rows than the cap refused, crafted
names and lines kept in step, and neither file ever written."""

import json
import os
import subprocess
import time

RIG = {"group": "diff", "timeout": 420}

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
    slowest, _ = _stalls(rig, lambda: rig.ipc("diff", "open", a, b), lambda: rig.probe("%s.reads" % M) > reads, timeout=60)
    assert rig.probe("%s.status" % M) == "ready"
    assert rig.probe("%s.rows" % M) == n
    assert rig.probe("%s.changeCount" % M) == n // 100
    assert len(rig.probe("%s.overview" % M)) <= 400
    assert slowest < 1.0, "the shell was held %.1f s while comparing" % slowest
    rig.ipc("diff", "close")
    rig.wait_probe("%s.rows" % M, 0)
    return "the shell was held at most %.2f s while comparing" % slowest


# RowCap in plugin/src/diffmodel.cpp
ROW_CAP = 1000000


def _timed(fn):
    t = time.monotonic()
    got = fn()
    return got, time.monotonic() - t


def _stalls(rig, start, done, timeout=120):
    """Start something and time every call to the shell from then until
    done() is true, and a few after: the slowest less an ordinary round
    trip (the median of ten taken just before), and that round trip. The
    call that starts it and each done() are timed too, one after another
    with no gap, so that work landing at any moment falls in a timed call
    (timing only probes between untimed ones missed it half the time). A
    round trip starts a `crit-shell ipc` client, which is most of its cost
    and all of its noise under load."""
    def trip():
        return _timed(lambda: rig.probe("1+1"))[1]
    before = sorted(trip() for _ in range(10))
    usual = before[len(before) // 2]
    trips = [_timed(start)[1]]
    t0 = time.monotonic()
    while True:
        over, took = _timed(done)
        trips.append(took)
        if over:
            break
        assert time.monotonic() - t0 < timeout, "not done in %d s" % timeout
    # a few more after: what lands as the result is drawn
    trips.extend(trip() for _ in range(5))
    return max(trips) - usual, usual


def _held(rig, step, limit, tries=3):
    """A step timed (step() brings its state about and gives _stalls'
    pair) until it holds the shell under `limit`, at most `tries` times:
    the stalls and round trips of every try, the last the one judged. A
    busy machine (a whole suite beside this rig) now and then holds one
    round trip 100 ms or more, at any moment; work the shell does as the
    step lands is there on every try, so a step that really holds the
    shell fails all of them."""
    got = []
    for n in range(tries):
        if n:
            rig.settle(1.0)
        got.append(step())
        if got[-1][0] < limit:
            break
    return got


def _ms(got):
    return ", then ".join("%.0f ms (a round trip %.0f)" % (stall * 1000, trip * 1000) for stall, trip in got)


def check_rows_are_capped(rig):
    """More rows than the cap is refused in words, never held: a file of
    newlines compared with itself (no difference: the file is read), a
    difference git prints within the cap but that makes more rows than it
    (the parser counts), and one far over it (git is stopped as it
    prints). The rows of a refused comparison are none."""
    mark = rig.mark()
    d = os.path.join(rig.home, "cap")
    os.makedirs(d, exist_ok=True)
    nl = os.path.join(d, "newlines.txt")
    with open(nl, "w") as f:
        f.write("\n" * (ROW_CAP + 1))
    assert _compare(rig, "open", nl, nl) == "error", rig.probe("%s.status" % M)
    assert rig.probe("%s.error" % M).startswith("Too large to compare"), rig.probe("%s.error" % M)
    assert rig.probe("%s.rows" % M) == 0
    # exactly at the cap is shown
    at = os.path.join(d, "at.txt")
    with open(at, "w") as f:
        f.write("\n" * ROW_CAP)
    assert _compare(rig, "open", at, at) == "same"
    assert rig.probe("%s.rows" % M) == ROW_CAP
    # git's output within its slack, the rows over the cap
    a = os.path.join(d, "a.txt")
    b = os.path.join(d, "b.txt")
    with open(a, "w") as f:
        f.write("\n" * (ROW_CAP + 100))
    with open(b, "w") as f:
        f.write("x\n" + "\n" * (ROW_CAP + 99))
    assert _compare(rig, "open", a, b) == "error"
    assert rig.probe("%s.error" % M).startswith("Too large to compare")
    assert rig.probe("%s.rows" % M) == 0
    # far over: git is stopped
    with open(b, "w") as f:
        f.write("x\n" * (4 * ROW_CAP))
    assert _compare(rig, "open", a, b) == "error"
    assert rig.probe("%s.error" % M).startswith("Too large to compare")
    rig.ipc("diff", "close")
    rig.wait_probe("%s.rows" % M, 0)
    assert not rig.log_errors(since=mark)


def check_a_result_at_the_cap_does_not_hold_the_shell(rig):
    """A result of nearly the cap's rows, a change on every other line:
    the shell keeps answering as it lands, as the layout is swapped and
    as the window shuts and the rows are let go. Each is judged by what
    it held the shell beyond an ordinary round trip, and timed again (at
    most three times) when over the limit, so that one slow round trip on
    a busy machine does not fail it."""
    d = os.path.join(rig.home, "near")
    a = os.path.join(d, "a.txt")
    b = os.path.join(d, "b.txt")
    n = ROW_CAP - 10000
    _write(a, "".join("row %d\n" % i for i in range(n)))
    _write(b, "".join(("row %d\n" if i % 2 else "ROW %d\n") % i for i in range(n)))
    # the window open first: what is timed is the result, not the window
    small = os.path.join(d, "small.txt")
    _write(small, "one\n")

    def land():
        assert _compare(rig, "open", small, small) == "same"
        rig.settle(0.5)
        reads = rig.probe("%s.reads" % M)
        return _stalls(rig, lambda: rig.ipc("diff", "open", a, b), lambda: rig.probe("%s.reads" % M) > reads)

    def swap():
        rig.probe("ChannelCheck.unified = false")
        rig.wait_probe("%s.rows" % M, n)
        return _stalls(rig, lambda: rig.probe("ChannelCheck.unified = true"), lambda: rig.probe("%s.rows" % M) == n + n // 2)

    def shut():
        if rig.probe("%s.rows" % M) != n:
            assert _compare(rig, "open", a, b) == "ready", rig.probe("%s.error" % M)
        return _stalls(rig, lambda: rig.ipc("diff", "close"), lambda: rig.probe("%s.rows" % M) == 0)

    landed = _held(rig, land, 0.1)
    assert rig.probe("%s.status" % M) == "ready", rig.probe("%s.error" % M)
    assert rig.probe("%s.rows" % M) == n
    assert rig.probe("%s.changeCount" % M) == n // 2
    assert len(rig.probe("%s.overview" % M)) <= 400
    swapped = _held(rig, swap, 0.1)
    # the first line is changed: its removed half over its added one
    first = [rig.probe("%s.rowAt(%d)" % (M, i)) for i in range(3)]
    assert [(r["kind"], r["leftNo"], r["rightNo"], r["leftText"], r["rightText"]) for r in first] == [
        ("del", 1, 0, "row 0", ""), ("add", 0, 1, "", "ROW 0"), ("same", 2, 2, "row 1", "row 1")], first
    rig.probe("ChannelCheck.unified = false")
    rig.wait_probe("%s.rows" % M, n)
    shuts = _held(rig, shut, 0.1)
    report = "held %s as it landed, %s on the swap, %s as it shut" % (_ms(landed), _ms(swapped), _ms(shuts))
    assert max(landed[-1][0], swapped[-1][0], shuts[-1][0]) < 0.1, report
    return report


def check_crafted_names_and_lines_keep_the_parser_in_step(rig):
    """Two folders whose files have a quote, a space and a newline in their
    names, CRLF ends, no newline at the end, lines that look like a hunk
    header, a diff header and a file header, and a binary file: each file
    gets its own title with its real name and its lines in place."""
    mark = rig.mark()
    left = os.path.join(rig.home, "craft", "L")
    right = os.path.join(rig.home, "craft", "R")
    for side in (left, right):
        os.makedirs(side, exist_ok=True)
    with open(os.path.join(left, "bin.dat"), "wb") as f:
        f.write(b"\x00\x01\x02 one")
    with open(os.path.join(right, "bin.dat"), "wb") as f:
        f.write(b"\x00\x01\x02 two")
    _write(os.path.join(left, "line\nbreak.txt"), "a\n@@ -1,2 +1,2 @@\ndiff --git a b\n--- x\n+++ y\n")
    _write(os.path.join(right, "line\nbreak.txt"), "a\n@@ -9 +9 @@\ndiff --git a b\n--- x\n+++ y\nz")
    with open(os.path.join(left, 'we"ird name.txt'), "wb") as f:
        f.write(b"same\r\nold\r\n")
    with open(os.path.join(right, 'we"ird name.txt'), "wb") as f:
        f.write(b"same\r\nnew\r\n")
    assert _compare(rig, "open", left, right) == "ready", rig.probe("%s.error" % M)
    rows = _rows(rig)
    got = [(r["kind"], r["leftNo"], r["rightNo"], r["leftText"], r["rightText"]) for r in rows]
    br = os.path.join(left, "line\nbreak.txt"), os.path.join(right, "line\nbreak.txt")
    wl = os.path.join(left, 'we"ird name.txt'), os.path.join(right, 'we"ird name.txt')
    assert got[0][0] == "file" and got[1][0] == "note" and got[1][3].startswith("Binary files"), got[:2]
    assert got[2:] == [
        ("file", 0, 0) + br,
        ("same", 1, 1, "a", "a"),
        ("change", 2, 2, "@@ -1,2 +1,2 @@", "@@ -9 +9 @@"),
        ("same", 3, 3, "diff --git a b", "diff --git a b"),
        ("same", 4, 4, "--- x", "--- x"),
        ("same", 5, 5, "+++ y", "+++ y"),
        ("add", 0, 6, "", "z"),
        ("file", 0, 0) + wl,
        ("same", 1, 1, "same", "same"),
        ("change", 2, 2, "old", "new"),
    ], got
    assert list(rows[-1]["leftMarks"]) == [0, 3] and list(rows[-1]["rightMarks"]) == [0, 3], rows[-1]
    assert (rig.probe("%s.added" % M), rig.probe("%s.removed" % M)) == (3, 2)
    rig.probe("ChannelCheck.unified = true")
    rig.wait_probe("%s.rows" % M, len(rows) + 2)
    kinds = [r["kind"] for r in _rows(rig)]
    assert kinds == ["file", "note", "file", "same", "del", "add", "same", "same", "same", "add", "file", "same", "del", "add"], kinds
    rig.probe("ChannelCheck.unified = false")
    # a line of 1.5 million characters is cut, and a pair that differs only
    # past the cut has its two ends marked; the shell is not held as it is
    # drawn
    _write(os.path.join(left, "long.txt"), ", ".join(str(i) for i in range(200000)) + "\n")
    _write(os.path.join(right, "long.txt"), ", ".join(str(i) for i in range(200001)) + "\n")
    held, _ = _stalls(rig, lambda: rig.ipc("diff", "open", os.path.join(left, "long.txt"), os.path.join(right, "long.txt")),
                      lambda: rig.probe("%s.reads > 0 && %s.rows === 1 && %s.status === 'ready'" % (M, M, M)))
    ch = rig.probe("%s.rowAt(0)" % M)
    assert ch["kind"] == "change", ch["kind"]
    assert len(ch["rightText"]) == 5001 and ch["rightText"].endswith("\u2026"), len(ch["rightText"])
    assert list(ch["leftMarks"]) == [5000, 1] and list(ch["rightMarks"]) == [5000, 1], (ch["leftMarks"], ch["rightMarks"])
    assert held < 1.0, "a long line held the shell %.1f s" % held
    rig.ipc("diff", "close")
    rig.wait_probe("%s.rows" % M, 0)
    assert not rig.log_errors(since=mark)


def check_tabs_are_counted_as_spread(rig):
    """Tabs are spread to four columns before a line is cut, so a file
    well inside the byte and row caps can still hold gigabytes as rows:
    what is held is counted in characters, and past the budget the
    comparison is refused in words, a difference and a file with none
    alike. (85 MB of tabs grew the shell by 1.2 GB before.)"""
    mark = rig.mark()
    d = os.path.join(rig.home, "tabs")
    line = "\t" * 1249
    a = os.path.join(d, "a.txt")
    b = os.path.join(d, "b.txt")
    _write(a, "".join(line + "a%d\n" % i for i in range(36000)))
    _write(b, "".join(line + "b%d\n" % i for i in range(36000)))
    assert _compare(rig, "open", a, b) == "error", rig.probe("%s.status" % M)
    assert rig.probe("%s.error" % M).startswith("Too large to compare"), rig.probe("%s.error" % M)
    assert rig.probe("%s.rows" % M) == 0
    same = os.path.join(d, "same.txt")
    _write(same, "".join(line + "s%d\n" % i for i in range(25000)))
    assert _compare(rig, "open", same, same) == "error", rig.probe("%s.status" % M)
    assert rig.probe("%s.error" % M).startswith("Too large to compare")
    # well under the budget is shown
    small = os.path.join(d, "small.txt")
    _write(small, "".join(line + "s%d\n" % i for i in range(1000)))
    assert _compare(rig, "open", small, small) == "same"
    assert rig.probe("%s.rows" % M) == 1000
    rig.ipc("diff", "close")
    rig.wait_probe("%s.rows" % M, 0)
    assert not rig.log_errors(since=mark)


def check_a_repository_runs_none_of_its_programs(rig):
    """A file in a repository that names programs of its own, an fsmonitor,
    a clean filter in .gitattributes, a process filter in info/attributes
    and one more clean filter defined in an included config: compared
    against HEAD, none of them runs, and the comparison is still right."""
    mark = rig.mark()
    repo = os.path.join(rig.home, "hostile")
    f = os.path.join(repo, "f.txt")
    _write(f, "a\nkeep\n")
    _git(repo, "init", "-q")
    _git(repo, "add", "f.txt")
    _git(repo, "commit", "-qm", "first")
    _write(f, "b\nkeep\n")
    ran = os.path.join(rig.home, "ran")
    os.makedirs(ran, exist_ok=True)
    _git(repo, "config", "core.fsmonitor", "touch %s/fsmonitor; false" % ran)
    _git(repo, "config", "filter.c.clean", "touch %s/clean; cat" % ran)
    _git(repo, "config", "filter.p.process", "touch %s/process" % ran)
    _write(os.path.join(repo, "more.cfg"), "[filter \"i.j\"]\n\tclean = touch %s/included; cat\n" % ran)
    _git(repo, "config", "include.path", os.path.join(repo, "more.cfg"))
    _write(os.path.join(repo, ".gitattributes"), "f.txt filter=c\n*.txt filter=i.j\n")
    _write(os.path.join(repo, ".git", "info", "attributes"), "f.txt filter=p\n")
    # (trusted, so the gate lets it through: this is the model's own guard,
    # which runs none of them even so)
    rig.probe("(() => { GitTrust.ask(%s, r => GitTrust.trust(r.top, r.print)); return true; })()" % json.dumps(repo))
    rig.wait_probe("GitTrust.trusts > 0 && !GitTrust.busy", True, 20)
    for attrs in ("f.txt filter=c\n", "f.txt filter=i.j\n", None):
        if attrs:
            _write(os.path.join(repo, ".gitattributes"), attrs)
        else:
            os.remove(os.path.join(repo, ".gitattributes"))
        assert _compare(rig, "open", f, "") == "ready", rig.probe("%s.error" % M)
        kinds = [r["kind"] for r in _rows(rig)]
        assert kinds == ["change", "same"], kinds
    assert os.listdir(ran) == [], "the repository ran %s" % os.listdir(ran)
    rig.ipc("diff", "close")
    rig.wait_probe("%s.rows" % M, 0)
    assert not rig.log_errors(since=mark)


# ---- the trust gate (services/GitTrust) ---------------------------------

def _marker(rig, name):
    """A program that leaves a file when run and passes its input through."""
    d = os.path.join(rig.dir, "programs")
    os.makedirs(d, exist_ok=True)
    mark = os.path.join(rig.dir, "fired-" + name)
    prog = os.path.join(d, name)
    with open(prog, "w") as f:
        f.write("#!/bin/sh\ntouch '%s'\ncat\n" % mark)
    os.chmod(prog, 0o755)
    return prog, mark


def _hostile(rig, repo, tag):
    """A repository whose own config names a clean filter, a textconv and an
    fsmonitor, each a program leaving a marker; returns the markers."""
    clean, m1 = _marker(rig, tag + "-clean")
    conv, m2 = _marker(rig, tag + "-textconv")
    fsmon, m3 = _marker(rig, tag + "-fsmonitor")
    with open(os.path.join(repo, ".gitattributes"), "w") as f:
        f.write("* filter=mark diff=mark\n")
    with open(os.path.join(repo, ".git", "config"), "a") as f:
        f.write("[filter \"mark\"]\n\tclean = %s\n[diff \"mark\"]\n\ttextconv = %s\n[core]\n\tfsmonitor = %s\n"
                % (clean, conv, fsmon))
    return {"clean": m1, "textconv": m2, "fsmonitor": m3}


def _fired(marks):
    return sorted(k for k, m in marks.items() if os.path.exists(m))


def check_against_git_holds_an_untrusted_repository(rig):
    """A file in a repository whose own config names programs is held: no
    git of the model's runs, nothing fires, and the pane says so and points
    to CONFIGURATION CONTROL. Trusted there, it is compared (its filter is
    then git's to run, but never its fsmonitor or textconv)."""
    mark = rig.mark()
    repo = os.path.join(rig.home, "unpacked")
    f = os.path.join(repo, "notes.txt")
    _write(f, "one\ntwo\n")
    _git(repo, "init", "-q")
    _git(repo, "add", "notes.txt")
    _git(repo, "commit", "-qm", "first")
    marks = _hostile(rig, repo, "rev")
    _write(f, "one\n2\n")
    reads = rig.probe("%s.reads" % M)
    rig.ipc("diff", "revision", f, "HEAD")
    rig.wait_probe("ChannelCheck.held", repo, 20)
    rig.wait_probe("GitTrust.busy", False, 10)
    rig.settle(1.0)
    assert _fired(marks) == [], _fired(marks)
    assert rig.probe("%s.reads" % M) == reads, "the model ran git in a held repository"
    assert rig.probe("%s.rows" % M) == 0
    assert rig.probe("%s.status" % M) == "idle"
    # F5 and the IPC's open run nothing either
    rig.probe("ChannelCheck.reload()")
    rig.ipc("diff", "open", f, "")
    rig.wait_probe("GitTrust.busy", False, 10)
    rig.settle(0.5)
    assert _fired(marks) == [] and rig.probe("%s.reads" % M) == reads

    # trusted in the console: the diff window compares by itself
    rig.ipc("gitconsole", "open", repo)
    try:
        rig.wait_probe("GitConsole.held", True, 20)
        rig.probe("GitConsole.trustHeld()")
        rig.wait_probe("ChannelCheck.held", "", 20)
        rig.wait_probe("%s.reads > %d" % (M, reads), True, 30)
        assert rig.probe("%s.status" % M) == "ready"
        assert "fsmonitor" not in _fired(marks) and "textconv" not in _fired(marks), _fired(marks)
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    assert not rig.log_errors(since=mark)


def check_a_new_revision_waits_for_a_new_clearance(rig):
    """The clearance GitTrust gives is for one file, one revision and one
    asking. A new revision, a reopened window or F5 takes it back at once,
    before the model's 0 ms timer can start git, so a filter put in since
    the last clearance never runs before the hold."""
    mark = rig.mark()
    repo = os.path.join(rig.home, "cleared")
    f = os.path.join(repo, "n.txt")
    _write(f, "1\n2\n")
    _git(repo, "init", "-q")
    _git(repo, "add", "n.txt")
    _git(repo, "commit", "-qm", "a")
    _git(repo, "commit", "-q", "--allow-empty", "-m", "b")
    _write(f, "1\nX\n")
    assert _compare(rig, "revision", f, "HEAD") == "ready"
    marks = _hostile(rig, repo, "late")
    # (the file's time moved, so git must read it through the filter)
    os.utime(f, (time.time() + 5, time.time() + 5))
    # in the same turn of the event loop as the change: the model has
    # already lost its A, so its timer has nothing to run
    for change in ("ChannelCheck.revision = 'HEAD~1'", "ChannelCheck.reload()",
                   "(ChannelCheck.open = false, ChannelCheck.open = true)"):
        got = rig.probe("(%s, [%s.left, %s.active])" % (change, M, M))
        assert got == ["", False], (change, got)
    rig.ipc("diff", "revision", f, "HEAD~2")
    rig.wait_probe("ChannelCheck.held", repo, 20)
    rig.wait_probe("GitTrust.busy", False, 10)
    rig.settle(1.0)
    assert _fired(marks) == [], _fired(marks)
    rig.ipc("diff", "close")
    assert not rig.log_errors(since=mark)


def check_two_files_read_no_repository_settings(rig):
    """Two files compared with git --no-index read no repository's config
    or attributes, not the one the shell was started in, not the one the
    files are in."""
    mark = rig.mark()
    work = rig.work_dir
    os.makedirs(work, exist_ok=True)
    _git(work, "init", "-q")
    marks = _hostile(rig, work, "cwd")
    inside = os.path.join(rig.home, "inrepo")
    _write(os.path.join(inside, "a.txt"), "a\n")
    _git(inside, "init", "-q")
    marks.update({"in-" + k: v for k, v in _hostile(rig, inside, "in").items()})
    a = os.path.join(inside, "a.txt")
    b = os.path.join(work, "b.txt")
    _write(b, "b\n")
    assert _compare(rig, "open", a, b) == "ready"
    assert _fired(marks) == [], _fired(marks)
    assert rig.probe("ChannelCheck.held") == ""
    assert not rig.log_errors(since=mark)


def check_a_pipe_is_refused_and_a_path_is_the_home_folders(rig):
    """A pipe given as a channel is refused at once (git waited on one for
    ever, with the pane left at WORKING), and a path that is not whole is
    taken from the home folder, as the readers take theirs, never from the
    folder the shell was started in."""
    mark = rig.mark()
    d = os.path.join(rig.home, "pp")
    os.makedirs(d, exist_ok=True)
    for name, text in (("a.txt", "one\ntwo\n"), ("b.txt", "one\n2\n")):
        with open(os.path.join(d, name), "w") as f:
            f.write(text)
    pipe = os.path.join(d, "pipe")
    if not os.path.exists(pipe):
        os.mkfifo(pipe)
    try:
        assert _compare(rig, "open", os.path.join(d, "a.txt"), pipe) == "error"
        assert "Not a file or a folder" in rig.probe("%s.error" % M), rig.probe("%s.error" % M)
        assert _compare(rig, "open", pipe, os.path.join(d, "a.txt")) == "error"
        assert _compare(rig, "open", "pp/a.txt", "pp/b.txt") == "ready", rig.probe("%s.error" % M)
        assert rig.probe("ChannelCheck.left") == os.path.join(d, "a.txt")
    finally:
        rig.ipc("diff", "close")
    assert not rig.log_errors(since=mark)
