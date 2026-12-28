# tools/rig/checks/check_gitconsole.py
"""Configuration control, the git console: on a throwaway repository of
its own it reads status, branches and history only while open, stages,
unstages, commits, makes, switches and deletes branches, discards only on
a held key, and passes awkward file names to git as names, never as
options or shell words. Its git calls are argument lists of the allowed
kinds only: nothing pushes, fetches, pulls, resets hard, cleans or
rebases."""

import os
import re
import subprocess
import time

from rig import static

# the shell's own git sees no global or system config, and commits as this
RIG = {"group": "gitconsole", "timeout": 180, "env": {
    "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_AUTHOR_NAME": "Rig Operator", "GIT_AUTHOR_EMAIL": "rig@example.invalid",
    "GIT_COMMITTER_NAME": "Rig Operator", "GIT_COMMITTER_EMAIL": "rig@example.invalid"}}

TITLE = "Configuration control"
PANE = "GitConsole.pane"
SERVICE = os.path.join(os.path.dirname(__file__), "..", "..", "..", "services", "GitConsole.qml")
RUNNER = os.path.join(os.path.dirname(SERVICE), "GitRunner.qml")
# an identity on the command line, so no config file is read or written for it
IDENTITY = ["-c", "user.name=Rig Operator", "-c", "user.email=rig@example.invalid"]


def _git(repo, *args):
    env = {"PATH": os.environ.get("PATH", ""), "HOME": repo, "GIT_CONFIG_GLOBAL": "/dev/null",
           "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"}
    return subprocess.run(["git", "-C", repo] + IDENTITY + list(args), env=env, check=True,
                          capture_output=True, text=True).stdout


def _make_repo(rig, name="reactor"):
    top = os.path.join(rig.dir, "repos", name)
    os.makedirs(os.path.join(top, "sub"))
    _git(top, "init", "-q", "-b", "main")
    with open(os.path.join(top, "core.txt"), "w") as f:
        f.write("rods in\n")
    with open(os.path.join(top, "sub", "keep.txt"), "w") as f:
        f.write("kept\n")
    _git(top, "add", "--", ".")
    _git(top, "commit", "-q", "-m", "first light")
    return top


def _rect(rig):
    last = [None]

    def still():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        now = found[0] if found else None
        same = now is not None and now == last[0]
        last[0] = now
        if not same:
            time.sleep(0.2)
        return same

    rig.wait_for(still, 10, what="the window still")
    return last[0]


def _click(rig, text):
    at = rig.wait_for(lambda: rig.spot("text", text, top=PANE), 10, what=text)
    rect = _rect(rig)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))


def _settled(rig):
    rig.wait_probe("GitConsole.busy", False, 20)


def check_git_console_on_a_repository_of_its_own(rig):
    """Shut, nothing runs; opened on a folder inside the repository it
    finds the top and remembers it; what it shows and does is what git
    then says of the repository."""
    mark = rig.mark()
    top = _make_repo(rig)
    with open(os.path.join(top, "core.txt"), "w") as f:
        f.write("rods out\n")
    # names that would be an option, or shell words, if put in a string
    odd = ["--force", "$(touch pwned)", "a b;c.txt"]
    for n in odd:
        with open(os.path.join(top, n), "w") as f:
            f.write("odd\n")
    assert rig.probe("GitConsole.open") is False
    assert rig.probe("GitConsole.reads") == 0
    rig.ipc("gitconsole", "open", os.path.join(top, "sub"))
    try:
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("GitConsole.reads > 0", True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.repo") == top
        assert rig.probe("GitConsole.recent[0]") == top
        assert rig.probe("GitConsole.branch") == "main"
        assert rig.probe("GitConsole.unstaged.map(f => f.code + f.path)") == ["Mcore.txt"]
        assert sorted(rig.probe("GitConsole.untracked.map(f => f.path)")) == sorted(odd)
        assert rig.probe("GitConsole.history.map(c => c.subject)") == ["first light"]
        rig.wait_for(lambda: rig.spot("text", "CONFIGURATION CONTROL", top=PANE), 10, what="the window's name")

        # the diff of the file picked
        rig.probe("GitConsole.choose('core.txt', 'unstaged')")
        rig.wait_probe("GitConsole.diff.includes('+rods out')", True)

        # DISCARD wants a hold: a click is not enough
        rect = _rect(rig)
        rig.click(rect[0] + rect[2] // 2, rect[1] + 40)
        rig.settle(0.3)
        _click(rig, "DISCARD CHANGES")
        rig.settle(1.0)
        _settled(rig)
        assert open(os.path.join(top, "core.txt")).read() == "rods out\n", "a click discarded"

        # the odd names are staged as files, and nothing ran
        for n in odd:
            rig.probe("GitConsole.stage(%s)" % _js(n))
        _settled(rig)
        assert not os.path.exists(os.path.join(top, "pwned")) and not os.path.exists(os.path.join(top, "sub", "pwned"))
        assert sorted(_git(top, "diff", "--cached", "--name-only", "-z").strip("\0").split("\0")) == sorted(odd)
        rig.wait_probe("GitConsole.staged.length", 3)
        rig.probe("GitConsole.unstage('--force', '')")
        _settled(rig)
        assert "--force" not in _git(top, "diff", "--cached", "--name-only")

        # STAGE ALL, then a commit with the message typed
        _click(rig, "STAGE ALL")
        rig.wait_probe("GitConsole.staged.length", 4, 10)
        _settled(rig)
        assert rig.probe("GitConsole.commit('pull the rods\\n\\nand why')") is True
        _settled(rig)
        assert _git(top, "log", "-1", "--format=%s%n%an").split("\n")[:2] == ["pull the rods", "Rig Operator"]
        rig.wait_probe("GitConsole.files.length", 0)
        rig.wait_probe("GitConsole.history.length", 2)
        assert rig.probe("GitConsole.commit('nothing')") is False

        # the history: a commit's files and its diff
        head = _git(top, "rev-parse", "HEAD").strip()
        rig.probe("GitConsole.chooseCommit('%s')" % head)
        rig.wait_probe("GitConsole.commitFiles.map(f => f.path).includes('core.txt')", True)
        rig.wait_probe("GitConsole.commitDiff.includes('+rods out')", True)

        # branches: made, switched, deleted with git's own -d
        assert rig.probe("GitConsole.createBranch('--orphan')") is False
        assert rig.probe("GitConsole.createBranch('side/one')") is True
        _settled(rig)
        assert _git(top, "branch", "--show-current").strip() == "side/one"
        rig.wait_probe("GitConsole.branches.find(b => b.current)?.name", "side/one")
        rig.probe("GitConsole.switchTo('main')")
        _settled(rig)
        assert _git(top, "branch", "--show-current").strip() == "main"
        # (an unmerged branch is refused by -d, and said so)
        _git(top, "branch", "-q", "lone", "main")
        _git(top, "switch", "-q", "lone")
        with open(os.path.join(top, "lone.txt"), "w") as f:
            f.write("x\n")
        _git(top, "add", "--", "lone.txt")
        _git(top, "commit", "-q", "-m", "alone")
        _git(top, "switch", "-q", "main")
        _click(rig, "REFRESH")
        rig.wait_probe("GitConsole.branches.length", 3, 10)
        rig.probe("GitConsole.deleteBranch('lone')")
        _settled(rig)
        assert "lone" in _git(top, "branch", "--format=%(refname:short)").split()
        assert "not fully merged" in rig.probe("GitConsole.error"), rig.probe("GitConsole.error")
        rig.probe("GitConsole.deleteBranch('side/one')")
        _settled(rig)
        assert _git(top, "branch", "--format=%(refname:short)").split() == ["lone", "main"]
        # (never the branch you are on)
        rig.probe("GitConsole.deleteBranch('main')")
        _settled(rig)
        assert "main" in _git(top, "branch", "--format=%(refname:short)").split()

        # REFRESH lets go of what the last action said, so the header shows
        # the branch again
        assert rig.probe("GitConsole.createBranch('-x')") is False
        rig.wait_for(lambda: rig.spot("text", "NOT A BRANCH NAME: -x", top=PANE), 10, what="the error in the header")
        _click(rig, "REFRESH")
        rig.wait_probe("GitConsole.error === '' && GitConsole.notice === ''", True, 10)
        rig.wait_for(lambda: rig.spot("text", "  ·  ".join(["ON main", "NO UPSTREAM", "0 STAGED", "0 CHANGED", "0 UNTRACKED"]), top=PANE), 10, what="the branch in the header")

        # a discard held: the file goes back
        with open(os.path.join(top, "core.txt"), "w") as f:
            f.write("scram\n")
        rig.key("F5")
        rig.wait_probe("GitConsole.unstaged.length", 1, 10)
        rig.probe("GitConsole.discard('core.txt')")
        _settled(rig)
        assert open(os.path.join(top, "core.txt")).read() == "rods out\n"

        rig.key("Escape")
        rig.settle(0.3)
        assert rig.probe("GitConsole.open") is True
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    rig.wait_probe("GitConsole.files.length", 0)
    n = rig.probe("GitConsole.reads")
    rig.settle(2.0)
    assert rig.probe("GitConsole.reads") == n, "git ran with the window shut"
    # opened again with no folder, it takes up the last one
    rig.ipc("gitconsole", "open", "")
    try:
        rig.wait_probe("GitConsole.reads > %d" % n, True, 20)
        assert rig.probe("GitConsole.repo") == top
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    assert not rig.log_errors(since=mark)


def _js(s):
    return "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"


# the git subcommands the console may run, and no others
ALLOWED = {"rev-parse", "status", "for-each-ref", "log", "diff", "show", "add", "reset", "restore", "commit",
           "switch", "branch"}


@static
def check_git_calls_are_lists_of_allowed_kinds():
    """Every git call in services/GitConsole.qml is a list whose first word
    is an allowed subcommand, no shell is ever started, and none of the
    words for pushing, fetching, force or a hard reset are in a call."""
    src = open(SERVICE).read()
    calls = re.findall(r"\b(?:git|act)\(\[\s*\"([^\"]+)\"", src)
    assert calls, "no git calls found"
    assert set(calls) <= ALLOWED, sorted(set(calls) - ALLOWED)
    for word in ('"push"', '"fetch"', '"pull"', '"clean"', '"rebase"', '"--hard"', '"--force"', '"-D"', '"-f"',
                 '"sh"', '"bash"'):
        assert word not in src, word
    runner = open(RUNNER).read()
    assert "Process {" not in src and runner.count("Process {") == 1, "git runs another way than services/GitRunner"
    assert 'command = ["git", "-C"' in runner and '"sh"' not in runner and '"bash"' not in runner


# ---- the trust gate (services/GitTrust) ---------------------------------

def _marker_program(rig, name):
    """A program that leaves a file when it is run (and passes its input
    through, as a filter must): returns (program, marker)."""
    d = os.path.join(rig.dir, "programs")
    os.makedirs(d, exist_ok=True)
    mark = os.path.join(rig.dir, "fired-" + name)
    prog = os.path.join(d, name)
    with open(prog, "w") as f:
        f.write("#!/bin/sh\ntouch '%s'\ncat\n" % mark)
    os.chmod(prog, 0o755)
    return prog, mark


def _hostile_repo(rig, name="unpacked"):
    """A repository as one unpacked from an archive could be: its own
    .git/config names a clean filter for every file, and a file is changed,
    so status, diff, add and restore would all run it."""
    top = os.path.join(rig.dir, "repos", name)
    os.makedirs(top)
    _git(top, "init", "-q", "-b", "main")
    with open(os.path.join(top, "core.txt"), "w") as f:
        f.write("rods in\n")
    _git(top, "add", "--", ".")
    _git(top, "commit", "-q", "-m", "first light")
    prog, mark = _marker_program(rig, name + "-clean")
    with open(os.path.join(top, ".gitattributes"), "w") as f:
        f.write("* filter=mark\n")
    with open(os.path.join(top, ".git", "config"), "a") as f:
        f.write("[filter \"mark\"]\n\tclean = %s\n" % prog)
    with open(os.path.join(top, "core.txt"), "w") as f:
        f.write("rods out\n")
    return top, prog, mark


def _hold(rig, text, seconds):
    """Press and hold the HoldButton labelled `text` in the pane."""
    at = rig.wait_for(lambda: rig.spot("text", text, top=PANE), 10, what=text)
    rect = _rect(rig)
    rig.pointer.move(round(rect[0] + at[0]), round(rect[1] + at[1]))
    rig.pointer.press()
    time.sleep(seconds)
    rig.pointer.release()


def check_git_console_holds_a_repository_that_runs_programs(rig):
    """A repository whose own config names a filter is held, through the
    IPC, through the pane's folder field and when it is taken up again as
    the last one: no git command that could run it runs, and the placard
    lists the filter. TRUST held lets it open (and the filter, now trusted,
    runs); one more program in its config, or a hook, asks again on
    REFRESH and before an action. A clean repository opens with no
    placard."""
    mark0 = rig.mark()
    top, prog, mark = _hostile_repo(rig)
    reads = rig.probe("GitConsole.reads")
    rig.ipc("gitconsole", "open", top)
    try:
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.repo") == top
        assert rig.probe("GitConsole.reads") == reads, "status ran in a held repository"
        assert rig.probe("GitConsole.files.length") == 0
        assert rig.probe("GitConsole.heldItems") == ["filter.mark.clean = " + prog]
        rig.wait_for(lambda: rig.spot("text", "REPOSITORY HELD", top=PANE), 10, what="the placard")
        rig.wait_for(lambda: rig.spot("text", "filter.mark.clean = " + prog, top=PANE), 10, what="the filter listed")
        # REFRESH, F5, and every action run nothing while held
        _click(rig, "REFRESH")
        rig.key("F5")
        rig.probe("GitConsole.stage('core.txt')")
        rig.probe("GitConsole.discard('core.txt')")
        rig.probe("GitConsole.choose('core.txt', 'unstaged')")
        _settled(rig)
        assert not os.path.exists(mark), "the repository's filter ran before it was trusted"

        # BACK OUT lets go of it; picked again from the pane's last few, it
        # is held again
        _click(rig, "BACK OUT")
        rig.wait_probe("GitConsole.held === false && GitConsole.repo === ''", True)
        _click(rig, "unpacked")
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert not os.path.exists(mark)

        # shut and opened again with no folder: the last one, held again
        rig.ipc("gitconsole", "close")
        rig.wait_probe("GitConsole.open", False)
        rig.ipc("gitconsole", "open", "")
        rig.wait_probe("GitConsole.held && GitConsole.repo === %s" % _js(top), True, 20)
        _settled(rig)
        assert not os.path.exists(mark)
        assert rig.probe("GitConsole.reads") == reads

        # TRUST wants a hold: a click is not enough
        _click(rig, "TRUST")
        rig.settle(1.0)
        assert rig.probe("GitConsole.held") is True, "a click trusted it"
        hold = rig.probe("Config.session.holdMs") / 1000.0
        _hold(rig, "TRUST", hold + 0.8)
        rig.wait_probe("GitConsole.held", False, 10)
        rig.wait_probe("GitConsole.reads > %d" % reads, True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.unstaged.map(f => f.path)") == ["core.txt"]
        # (STAGE runs the clean filter every time: status only when the
        # file's size and time do not tell)
        rig.probe("GitConsole.stage('core.txt')")
        rig.wait_probe("GitConsole.staged.length", 1, 10)
        _settled(rig)
        assert os.path.exists(mark), "trusted, its filter is git's to run"

        # one more program in its config: REFRESH asks again
        prog2, mark2 = _marker_program(rig, "unpacked-smudge")
        with open(os.path.join(top, ".git", "config"), "a") as f:
            f.write("[filter \"mark\"]\n\tsmudge = %s\n" % prog2)
        n = rig.probe("GitConsole.reads")
        _click(rig, "REFRESH")
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.reads") == n
        assert "filter.mark.smudge = " + prog2 in rig.probe("GitConsole.heldItems")
        _hold(rig, "TRUST", hold + 0.8)
        rig.wait_probe("GitConsole.held", False, 10)
        _settled(rig)

        # a hook put in since the last read: held before COMMIT runs it
        hook, hmark = _marker_program(rig, "pre-commit")
        os.makedirs(os.path.join(top, ".git", "hooks"), exist_ok=True)
        os.symlink(hook, os.path.join(top, ".git", "hooks", "pre-commit"))
        assert rig.probe("GitConsole.commit('scram')") is True
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert "hook pre-commit" in rig.probe("GitConsole.heldItems")
        assert _git(top, "log", "--format=%s").split() == ["first", "light"], "it committed"
        assert not os.path.exists(hmark)
        # and a changed command asks again too
        _hold(rig, "TRUST", hold + 0.8)
        rig.wait_probe("GitConsole.held", False, 10)
        _settled(rig)
        with open(hook, "a") as f:
            f.write("# changed\n")
        _click(rig, "REFRESH")
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert not os.path.exists(hmark)
        rig.shot("held-placard")

        # a clean repository opens at once, with no placard
        clean = _make_repo(rig, "clean")
        rig.ipc("gitconsole", "open", clean)
        rig.wait_probe("GitConsole.repo === %s && GitConsole.reads > %d" % (_js(clean), n), True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.held") is False
        assert not rig.spot("text", "REPOSITORY HELD", top=PANE)
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    assert not rig.log_errors(since=mark0)


def check_git_trust_lets_no_section_through_whole(rig):
    """The list of plain settings names keys, never a whole section: gc.*
    let gc.recentObjectsHook through, a command `git gc` runs (and a commit
    runs `git gc --auto`). A repository that sets it is held and lists it;
    the keys every repository has stay plain."""
    mark0 = rig.mark()
    for key in ("core.filemode", "core.quotepath", "core.repositoryformatversion", "gc.auto",
                "color.ui", "color.diff.meta", "remote.origin.url", "branch.main.merge"):
        assert rig.probe("GitTrust.plain(%s)" % _js(key)) is True, key
    for key in ("gc.recentobjectshook", "gc.repackfilterto", "pack.packsizelimit", "feature.x",
                "color.hook", "remote.origin.uploadpack", "remote.origin.proxy", "core.hookspath",
                "core.worktree", "include.path", "submodule.x.update"):
        assert rig.probe("GitTrust.plain(%s)" % _js(key)) is False, key
    top = _make_repo(rig, "collector")
    prog, mark = _marker_program(rig, "collector-gc")
    _git(top, "config", "gc.recentObjectsHook", prog)
    rig.ipc("gitconsole", "open", top)
    try:
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.heldItems") == ["gc.recentobjectshook = " + prog]
        assert not os.path.exists(mark)
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    assert not rig.log_errors(since=mark0)


def check_git_trust_reads_the_repository_git_will_use(rig):
    """A git folder can name another repository's work tree as its own
    (core.worktree). Opened by that folder, the console works in the work
    tree, where git finds the other repository: it is that one's hooks and
    settings that are read, so its hook holds it and COMMIT runs nothing."""
    mark0 = rig.mark()
    other = _make_repo(rig, "other")
    hook, hmark = _marker_program(rig, "other-pre-commit")
    os.makedirs(os.path.join(other, ".git", "hooks"), exist_ok=True)
    os.symlink(hook, os.path.join(other, ".git", "hooks", "pre-commit"))
    with open(os.path.join(other, "core.txt"), "w") as f:
        f.write("rods out\n")
    _git(other, "add", "--", "core.txt")
    door = os.path.join(rig.dir, "repos", "door")
    os.makedirs(door)
    _git(door, "init", "-q", "--bare")
    _git(door, "config", "core.bare", "false")
    _git(door, "config", "core.worktree", other)
    rig.ipc("gitconsole", "open", door)
    try:
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.repo") == other
        assert rig.probe("GitConsole.heldItems") == ["hook pre-commit"]
        rig.probe("GitConsole.commit('scram')")
        _settled(rig)
        assert _git(other, "log", "--format=%s").split() == ["first", "light"], "it committed"
        assert not os.path.exists(hmark), "a hook that was never read ran"
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    assert not rig.log_errors(since=mark0)


def check_git_console_holds_a_repository_with_a_submodule(rig):
    """A clean repository with a submodule whose own config (under the
    outer .git/modules) names a filter: git status, add and switch would
    walk in and run it there. The outer repository is held with the
    submodule listed, and nothing runs; trusted, its reads still do not
    walk into the submodule."""
    mark0 = rig.mark()
    src = os.path.join(rig.dir, "repos", "subsrc")
    os.makedirs(src)
    _git(src, "init", "-q", "-b", "main")
    with open(os.path.join(src, "x.txt"), "w") as f:
        f.write("x\n")
    with open(os.path.join(src, ".gitattributes"), "w") as f:
        f.write("* filter=mark\n")
    _git(src, "add", "--", ".")
    _git(src, "commit", "-q", "-m", "s")
    top = _make_repo(rig, "outer")
    _git(top, "-c", "protocol.file.allow=always", "submodule", "-q", "add", src, "inner")
    _git(top, "commit", "-q", "-m", "a submodule")
    prog, mark = _marker_program(rig, "sub-clean")
    with open(os.path.join(top, ".git", "modules", "inner", "config"), "a") as f:
        f.write("[filter \"mark\"]\n\tclean = %s\n" % prog)
    with open(os.path.join(top, "inner", "x.txt"), "a") as f:
        f.write("more\n")
    reads = rig.probe("GitConsole.reads")
    rig.ipc("gitconsole", "open", top)
    try:
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.heldItems") == ["submodule inner"]
        assert rig.probe("GitConsole.reads") == reads
        assert not os.path.exists(mark), "the submodule's filter ran"
        print_ = rig.probe("GitConsole.heldPrint")
        rig.probe("GitTrust.trust(%s, %s)" % (_js(top), _js(print_)))
        rig.probe("GitConsole.reread()")
        rig.wait_probe("GitConsole.reads > %d" % reads, True, 20)
        _settled(rig)
        assert rig.probe("GitConsole.held") is False
        assert not os.path.exists(mark), "status walked into the submodule"
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    assert not rig.log_errors(since=mark0)


def check_git_console_asks_again_when_a_named_script_changes(rig):
    """With core.hooksPath set to a folder in the work tree (as husky does)
    the hooks git runs are there, and a filter may name a script in the
    work tree: their contents are part of what was trusted, so a sync that
    changes one asks again on REFRESH."""
    mark0 = rig.mark()
    top = _make_repo(rig, "husky")
    os.makedirs(os.path.join(top, ".githooks"))
    hook = os.path.join(top, ".githooks", "pre-commit")
    with open(hook, "w") as f:
        f.write("#!/bin/sh\nexit 0\n")
    os.chmod(hook, 0o755)
    script = os.path.join(top, "tools", "clean.sh")
    os.makedirs(os.path.dirname(script))
    with open(script, "w") as f:
        f.write("#!/bin/sh\ncat\n")
    os.chmod(script, 0o755)
    _git(top, "config", "core.hooksPath", ".githooks")
    _git(top, "config", "filter.mark.clean", "tools/clean.sh %f")
    rig.ipc("gitconsole", "open", top)
    try:
        rig.wait_probe("GitConsole.held", True, 20)
        _settled(rig)
        items = rig.probe("GitConsole.heldItems")
        assert "hook pre-commit" in items, items
        for body, path in (("#!/bin/sh\nexit 1\n", hook), ("#!/bin/sh\n# changed\ncat\n", script)):
            rig.probe("GitConsole.trustHeld()")
            rig.wait_probe("GitConsole.held", False, 20)
            _settled(rig)
            with open(path, "w") as f:
                f.write(body)
            rig.probe("GitConsole.refresh()")
            rig.wait_probe("GitConsole.held", True, 20)
    finally:
        rig.ipc("gitconsole", "close")
    rig.wait_probe("GitConsole.open", False)
    assert not rig.log_errors(since=mark0)


@static
def check_git_console_reads_are_kept_out_of_submodules():
    """The defence behind the gate: every call has no fsmonitor, no pager,
    no optional locks and no submodule walk, and status and the diffs
    ignore submodules."""
    src = open(SERVICE).read()
    runner = open(RUNNER).read()
    for word in ('"--no-optional-locks"', '"core.fsmonitor=false"', '"core.pager=cat"', '"submodule.recurse=false"',
                 '"diff.ignoreSubmodules=all"', '"protocol.ext.allow=never"'):
        assert word in runner, word
    assert '"--ignore-submodules=all"' in src and '"--ignore-submodules=all"' in runner
    assert "GitTrust.ask(" in src


def check_git_console_in_a_narrow_tile(rig):
    """In a tile a third of the screen wide, at the text sizes 1 and 1.35:
    the page keys stand under the name, side by side and whole, the row of
    the repository ends inside the window, and the list and what is picked
    in it take turns, with BACK between them. (They kept their size and ran
    over the name and off the side.) Wide again, both stand side by side."""
    import check_apps as apps
    top = _make_repo(rig, "narrow")
    with open(os.path.join(top, "core.txt"), "w") as f:
        f.write("rods out\n")
    _git(top, "branch", "fix/a")
    find = "root.find(%s, '%s', '%s')"
    span = "(i => i === null ? null : [i.mapToItem(%s, 0, 0).x, i.mapToItem(%s, i.width, 0).x, i.mapToItem(%s, 0, i.height).y])(%s)"

    def at(pane, prop, value):
        return rig.probe(span % (pane, pane, pane, find % (pane, prop, value)))

    rig.ipc("gitconsole", "open", top)
    try:
        rig.wait_probe("GitConsole.repo", top, 20)
        _settled(rig)
        for scale in (1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Tokens.font.scale", scale, 15)
            pane = apps._made(rig, "narrowGit", "gitconsole", 340, "GitConsolePane")
            wide = rig.wait_for(lambda: rig.probe("%s.width" % pane) or None, 5, what="the pane")
            rig.settle(0.8)
            keys = [at(pane, "text", t) for t in ("CHANGES", "BRANCHES", "HISTORY")]
            name = at(pane, "text", "CONFIGURATION CONTROL")
            assert all(k for k in keys) and name, (scale, keys, name)
            assert all(a[1] <= b[0] for a, b in zip(keys, keys[1:])), ("the page keys lie over each other", scale, keys)
            assert keys[0][0] >= 0 and keys[-1][1] <= wide, ("the page keys run off the side", scale, keys, wide)
            assert min(k[2] for k in keys) > name[2], ("the page keys lie on the name", scale, keys, name)
            opens = at(pane, "text", "OPEN")
            assert opens[1] <= wide, (scale, opens, wide)
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("git-narrow-changes-%s" % scale)
            # the list alone, then the file picked in its place, and back
            assert at(pane, "objectName", "gitChanges") and at(pane, "objectName", "gitDiffBay") is None
            rig.probe("GitConsole.choose('core.txt', 'unstaged')")
            rig.probe("(%s.deep = true)" % pane)
            rig.wait_probe("GitConsole.diff.includes('+rods out')", True)
            rig.settle(0.4)
            assert at(pane, "objectName", "gitChanges") is None
            bay = at(pane, "objectName", "gitDiffBay")
            assert bay[0] >= 0 and bay[1] <= wide, (scale, bay, wide)
            drop = at(pane, "text", "DISCARD CHANGES")
            assert drop and drop[1] <= wide, (scale, drop, wide)
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("git-narrow-diff-%s" % scale)
            rig.probe(find % (pane, "objectName", "gitBack") + ".clicked()")
            assert at(pane, "objectName", "gitChanges")
            rig.probe("(p => { p.page = 'branches'; p.pickedBranch = 'fix/a'; p.deep = true; return true; })(%s)" % pane)
            rig.settle(0.4)
            for what in ("SWITCH", "DELETE BRANCH", "CREATE"):
                end = at(pane, "text", what)
                assert end and 0 <= end[0] and end[1] <= wide, (scale, what, end, wide)
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("git-narrow-branch-%s" % scale)
            apps._unmake(rig, "narrowGit")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Tokens.font.scale", 1, 15)
        pane = apps._made(rig, "wideGit", "gitconsole", 900, "GitConsolePane")
        rig.settle(0.8)
        left, right = at(pane, "objectName", "gitChanges"), at(pane, "objectName", "gitDiffBay")
        assert left and right and left[1] <= right[0], (left, right)
        assert at(pane, "objectName", "gitBack") is None
    finally:
        for name in ("narrowGit", "wideGit"):
            apps._unmake(rig, name)
        rig.ipc("gitconsole", "close")
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)
