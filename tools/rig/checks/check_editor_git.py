# tools/rig/checks/check_editor_git.py
"""The editor's left column has square tabs over it: the file tree, the
search, and git (Ctrl+Shift+G). The git tab, on throwaway repositories and
a bare one on this disk for a remote: the branch, ahead and behind, the
changed files; a click opens one, its key and Space stage and unstage it;
a commit and SYNC only once the folder is trusted, SYNC taking in a fast
forward and pushing, and doing nothing where the two have parted; a
repository that names programs of its own is held and runs none; and
nothing is read while the tab is not seen."""

import os
import re
import subprocess
import time

from rig import static

# the shell's own git sees no global or system config, and commits as this
RIG = {"group": "editor-git", "timeout": 240, "config": {"appearance": {"fontScale": 1.1}}, "env": {
    "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_AUTHOR_NAME": "Rig Operator", "GIT_AUTHOR_EMAIL": "rig@example.invalid",
    "GIT_COMMITTER_NAME": "Rig Operator", "GIT_COMMITTER_EMAIL": "rig@example.invalid"}}

PANE = "Procedures.pane"
PANEL = PANE + ".gitPanel"
WORK = PANEL + ".work"
MESSAGE = "root.find(%s, 'objectName', 'editorGitMessage')" % PANEL
MODULE = os.path.join(os.path.dirname(__file__), "..", "..", "..", "modules", "editor", "GitWork.qml")
IDENTITY = ["-c", "user.name=Rig Operator", "-c", "user.email=rig@example.invalid"]


def _git(repo, *args):
    env = {"PATH": os.environ.get("PATH", ""), "HOME": repo, "GIT_CONFIG_GLOBAL": "/dev/null",
           "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"}
    return subprocess.run(["git", "-C", repo] + IDENTITY + list(args), env=env, check=True,
                          capture_output=True, text=True).stdout


def _write(top, rel, text):
    path = os.path.join(top, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def _repo(rig, name):
    top = os.path.join(rig.home, "repos", name)
    os.makedirs(top)
    _git(top, "init", "-q", "-b", "main")
    _write(top, "core.txt", "rods in\n")
    _write(top, "sub/keep.txt", "kept\n")
    _git(top, "add", "--", ".")
    _git(top, "commit", "-q", "-m", "first light")
    return top


def _marker(rig, name):
    """A program that leaves a file when it is run: (program, that file)."""
    d = os.path.join(rig.dir, "programs")
    os.makedirs(d, exist_ok=True)
    mark = os.path.join(rig.dir, "fired-" + name)
    prog = os.path.join(d, name)
    with open(prog, "w") as f:
        f.write("#!/bin/sh\ntouch '%s'\ncat\n" % mark)
    os.chmod(prog, 0o755)
    return prog, mark


def _rect(rig):
    last = [None]

    def still():
        found = [w["rect"] for w in rig.windows() if w["title"] == "Procedures"]
        now = found[0] if found else None
        same = now is not None and now == last[0]
        last[0] = now
        if not same:
            time.sleep(0.2)
        return same

    rig.wait_for(still, 10, what="the editor's window still")
    return last[0]


def _at(rig, name, top=PANE):
    at = rig.wait_for(lambda: rig.spot("objectName", name, top=top), 8, what=name)
    rect = _rect(rig)
    return round(rect[0] + at[0]), round(rect[1] + at[1])


def _row(rig, path, part=""):
    """The screen point of a file's row in the list, or of its key."""
    find = "root.find(it, 'objectName', '%s')" % part if part else "it"
    at = rig.wait_for(lambda: rig.probe(
        "(function() { const l = root.find(%s, 'objectName', 'editorGitList'); const i = %s.rows.findIndex(r => r.path === '%s');"
        " if (i < 0) return null; const it = l.itemAtIndex(i); return it ? root.spot(%s) : null; })()" % (PANEL, PANEL, path, find)),
        8, what="the row of " + path)
    rect = _rect(rig)
    return round(rect[0] + at[0]), round(rect[1] + at[1])


def _quiet(rig):
    rig.wait_probe("%s.busy || %s.stale" % (WORK, WORK), False, 20)


def _files(rig):
    return sorted(rig.probe("%s.files.map(f => f.area + ' ' + f.code + ' ' + f.path)" % WORK))


def _open(rig, folder):
    rig.ipc("editor", "open", folder)
    rig.wait_probe(PANE + " !== null && Procedures.windowOpen", True, 10)
    rig.wait_probe("Procedures.root", folder, 5)


def _hold(rig, at):
    rig.pointer.move(*at)
    rig.pointer.press()
    time.sleep(rig.probe("Config.session.holdMs") / 1000.0 + 0.8)
    rig.pointer.release()


def check_side_tabs_and_git(rig):
    """The tabs turn the column; the git tab reads only while seen, stages,
    commits and syncs."""
    mark = rig.mark()
    depot = os.path.join(rig.home, "repos", "depot.git")
    os.makedirs(depot)
    _git(depot, "init", "-q", "--bare", "-b", "main")
    top = _repo(rig, "reactor")
    _git(top, "remote", "add", "origin", depot)
    _git(top, "push", "-q", "-u", "origin", "main")
    other = os.path.join(rig.home, "repos", "other")
    _git(rig.home, "clone", "-q", depot, other)
    _write(top, "core.txt", "rods out\n")
    _write(top, "sub/a b;$(touch pwned).txt", "odd\n")
    _write(top, "--force", "odd\n")
    try:
        _open(rig, top)
        rig.settle(1.0)
        assert rig.probe(WORK + ".reads") == 0, "git was read with its tab not seen"

        # the tabs
        rig.click(*_at(rig, "editorSide-search"))
        rig.wait_probe(PANE + ".searchPanel.visible", True, 5)
        assert rig.probe(PANE + ".fileTree.visible") is False
        rig.click(*_at(rig, "editorSide-tree"))
        rig.wait_probe(PANE + ".fileTree.visible", True, 5)
        cells = rig.probe("['tree', 'search', 'git'].map(k => { const t = root.find(%s, 'objectName', 'editorSide-' + k); return [t.width, t.height]; })" % PANE)
        assert all(w == h and w > 20 for w, h in cells), "the tabs are not square: %r" % cells
        rig.click(*_at(rig, "editorSide-git"))
        rig.wait_probe(PANEL + ".visible", True, 5)
        rig.wait_probe(WORK + ".known", True, 20)
        _quiet(rig)
        assert rig.probe("[%s.branch, %s.upstream, %s.ahead, %s.behind]" % (WORK, WORK, WORK, WORK)) == ["main", "origin/main", 0, 0]
        odd = "sub/a b;$(touch pwned).txt"
        assert _files(rig) == sorted(["unstaged M core.txt", "untracked ? --force", "untracked ? " + odd]), _files(rig)
        rig.settle(0.4)
        rig.shot("git-untrusted")

        # a click opens the file, its key stages it, Space takes it out
        rig.click(*_row(rig, "core.txt"))
        rig.wait_probe("%s.buffer?.path" % PANE, os.path.join(top, "core.txt"), 5)
        rig.click(*_row(rig, "core.txt", "editorGitFlip"))
        rig.wait_for(lambda: "staged M core.txt" in _files(rig), 10, what="core.txt staged")
        _quiet(rig)
        # (the row picked went with it, or is the one in its place)
        rig.click(*_row(rig, "--force", "editorGitFlip"))
        rig.wait_for(lambda: "staged A --force" in _files(rig), 10, what="--force staged as a file")
        _quiet(rig)
        rig.probe("%s.pick(%s.rows.findIndex(r => r.path === '--force'))" % (PANEL, PANEL))
        rig.key_until("space", lambda: "untracked ? --force" in _files(rig), 6, what="--force unstaged at Space")
        _quiet(rig)
        assert _git(top, "diff", "--cached", "--name-only").split() == ["core.txt"]

        # not trusted: no COMMIT and no SYNC, whoever asks
        assert rig.probe(WORK + ".trusted") is False
        assert not rig.spot("objectName", "editorGitCommit", top=PANEL) and not rig.spot("objectName", "editorGitSync", top=PANEL)
        rig.probe(WORK + ".commit('no')")
        rig.probe(WORK + ".sync()")
        rig.settle(0.6)
        assert rig.probe(WORK + ".doing") == ""
        assert _git(top, "rev-list", "--count", "HEAD").strip() == "1"
        _hold(rig, _at(rig, "editorGitTrust", PANEL))
        rig.wait_probe(WORK + ".trusted", True, 5)

        # the message, and Ctrl+Enter
        rig.click(*_at(rig, "editorGitMessage", PANEL))
        rig.wait_probe(MESSAGE + ".activeFocus", True, 5)
        rig.type("pull the rods")
        rig.wait_probe(MESSAGE + ".text", "pull the rods", 5)
        rig.settle(0.4)
        rig.shot("git-trusted")
        rig.key_until("ctrl+Return", lambda: _git(top, "log", "-1", "--format=%s").strip() == "pull the rods", 8, what="the commit")
        rig.wait_probe(MESSAGE + ".text", "", 5)
        _quiet(rig)
        assert rig.probe("[%s.ahead, %s.behind]" % (WORK, WORK)) == [1, 0]
        assert "unstaged M core.txt" not in _files(rig)

        # SYNC pushes it
        rig.click(*_at(rig, "editorGitSync", PANEL))
        rig.wait_probe(WORK + ".notice", "PUSHED 1", 20)
        _quiet(rig)
        assert _git(depot, "log", "-1", "--format=%s", "main").strip() == "pull the rods"
        assert rig.probe(WORK + ".ahead") == 0

        # one made elsewhere: SYNC takes it in, and the file open follows
        _git(other, "pull", "-q", "--ff-only")
        _write(other, "core.txt", "rods half way\n")
        _git(other, "commit", "-q", "-a", "-m", "steady")
        _git(other, "push", "-q")
        rig.click(*_at(rig, "editorGitSync", PANEL))
        rig.wait_probe(WORK + ".notice", "PULLED 1", 20)
        _quiet(rig)
        assert open(os.path.join(top, "core.txt")).read() == "rods half way\n"

        # both have one the other has not: said, and nothing moves
        _write(other, "core.txt", "theirs\n")
        _git(other, "commit", "-q", "-a", "-m", "theirs")
        _git(other, "push", "-q")
        _write(top, "mine.txt", "mine\n")
        _git(top, "add", "--", "mine.txt")
        _git(top, "commit", "-q", "-m", "mine")
        here, there = _git(top, "rev-parse", "HEAD"), _git(depot, "rev-parse", "main")
        # (a refspec that forces, in the repository's config, changes nothing)
        _git(top, "config", "remote.origin.push", "+refs/heads/*:refs/heads/*")
        rig.click(*_at(rig, "editorGitSync", PANEL))
        rig.wait_probe("%s.error.startsWith('NOT A FAST FORWARD')" % WORK, True, 20)
        _quiet(rig)
        assert (_git(top, "rev-parse", "HEAD"), _git(depot, "rev-parse", "main")) == (here, there)
        assert rig.probe("[%s.ahead, %s.behind]" % (WORK, WORK)) == [1, 1]
        rig.settle(0.4)
        rig.shot("git-parted")

        # no upstream: said
        _git(top, "switch", "-q", "-c", "side")
        rig.probe(WORK + ".sync()")
        rig.wait_probe("%s.error.startsWith('NO UPSTREAM')" % WORK, True, 20)
        _quiet(rig)
        assert rig.probe(WORK + ".branch") == "side"
        assert _git(depot, "branch", "--format=%(refname:short)").split() == ["main"]

        # put away: nothing is read, whatever changes; back, it is
        rig.key_until("ctrl+shift+e", lambda: rig.probe(PANE + ".side") == "tree", 4, what="the tree back")
        n = rig.probe(WORK + ".reads")
        _write(top, "new.txt", "new\n")
        rig.probe(WORK + ".touch()")
        rig.settle(1.5)
        assert rig.probe(WORK + ".reads") == n, "git ran with its tab away"
        rig.key_until("ctrl+shift+g", lambda: rig.probe(PANE + ".side") == "git", 4, what="the git tab at its key")
        rig.wait_for(lambda: "untracked ? new.txt" in _files(rig), 15, what="the new file")
        _quiet(rig)
        # and seen, it is read when something happens, not on a timer
        rig.settle(1.0)
        _quiet(rig)
        n = rig.probe(WORK + ".reads")
        rig.settle(3.0)
        assert rig.probe(WORK + ".reads") == n, "it polls"

        # Escape gives the keys to the text and closes nothing
        rig.key("Escape")
        rig.settle(0.3)
        rig.type("zq")
        rig.wait_probe(PANE + ".buffer.edit.text.includes('zq')", True, 5)
        rig.probe(PANE + ".buffer.doc.save()")
        assert rig.probe("Procedures.windowOpen") is True
        assert not os.path.exists(os.path.join(top, "pwned")) and not os.path.exists(os.path.join(top, "sub", "pwned"))
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Procedures.pane?.showTree()")
        rig.ipc("editor", "close")


def check_git_tab_holds_a_repository_that_runs_programs(rig):
    """One whose own config names a filter and an fsmonitor, and with a
    hook: held, all three listed, none run, nothing to stage, commit or
    sync with, the folder trusted or not; the key opens it in the git
    console. And a folder in no repository says so."""
    mark0 = rig.mark()
    top = _repo(rig, "unpacked")
    marks = []
    for name in ("filter", "fsmonitor", "hook"):
        prog, m = _marker(rig, "ed-" + name)
        marks.append(m)
        if name == "filter":
            _write(top, ".gitattributes", "* filter=mark\n")
            _git(top, "config", "filter.mark.clean", prog)
        elif name == "fsmonitor":
            _git(top, "config", "core.fsmonitor", prog)
        else:
            os.makedirs(os.path.join(top, ".git", "hooks"), exist_ok=True)
            os.symlink(prog, os.path.join(top, ".git", "hooks", "pre-commit"))
    for m in marks:
        if os.path.exists(m):
            os.unlink(m)
    _write(top, "core.txt", "rods out\n")
    plain = os.path.join(rig.home, "plain")
    _write(plain, "a.txt", "a\n")
    try:
        rig.probe("EditorTrust.trust('%s')" % top)
        _open(rig, top)
        n = rig.probe(WORK + ".reads")
        rig.probe(PANE + ".showGit()")
        rig.wait_probe(WORK + ".held", True, 20)
        _quiet(rig)
        assert len(rig.probe(WORK + ".heldItems")) == 3, rig.probe(WORK + ".heldItems")
        for call in (".stage('core.txt')", ".stageAll()", ".commit('no')", ".sync()", ".reread()"):
            rig.probe(WORK + call)
            _quiet(rig)
        for name in ("editorGitCommit", "editorGitSync", "editorGitStageAll", "editorGitMessage"):
            assert not rig.spot("objectName", name, top=PANEL), name
        assert rig.probe(WORK + ".reads") == n, "status ran in a held repository"
        assert not [m for m in marks if os.path.exists(m)], "a program of the repository's ran"
        rig.settle(0.4)
        rig.shot("git-held")
        rig.click(*_at(rig, "editorGitConsole", PANEL))
        rig.wait_probe("GitConsole.open && GitConsole.held && GitConsole.repo === '%s'" % top, True, 20)
        rig.ipc("gitconsole", "close")
        rig.wait_probe("GitConsole.open", False, 5)
        assert not [m for m in marks if os.path.exists(m)], "a program of the repository's ran"

        rig.probe("Procedures.open('%s', -1, 0)" % plain)
        rig.probe(PANE + ".showGit()")
        rig.wait_probe("%s.absent !== '' && !%s.held" % (WORK, WORK), True, 15)
        assert rig.spot("text", "No git repository here", top=PANEL)
        assert not rig.log_errors(since=mark0), rig.log_errors(since=mark0)
    finally:
        rig.probe("Procedures.pane?.showTree()")
        rig.ipc("editor", "close")


@static
def check_editor_git_calls_are_lists_of_allowed_kinds():
    """Every git call of the tab is a list whose first word is an allowed
    subcommand; none forces, discards or resets hard, and the one reset
    names the paths it takes out of the index."""
    src = open(MODULE).read()
    calls = re.findall(r"\b(?:git|call)\(\[\s*\"([^\"]+)\"([^\]]*)\]", src)
    kinds = {c[0] for c in calls}
    assert kinds == {"add", "reset", "commit", "for-each-ref", "fetch", "rev-list", "merge", "push"}, kinds
    assert "Process {" not in src and "execDetached" not in src
    for kind, rest in calls:
        if kind != "commit" and "--all" not in rest:
            assert '"--"' in rest or kind == "merge", (kind, rest)
        if kind == "merge":
            assert '"--ff-only"' in rest, rest
    for word in ("--force", "-f", "--hard", "--force-with-lease", "--mirror", "--delete", "clean", "restore", "checkout",
                 "rebase", "pull", "sh", "bash"):
        assert '["%s"' % word not in src and ', "%s"' % word not in src, word
