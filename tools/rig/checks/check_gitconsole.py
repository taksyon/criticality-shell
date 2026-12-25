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
# an identity on the command line, so no config file is read or written for it
IDENTITY = ["-c", "user.name=Rig Operator", "-c", "user.email=rig@example.invalid"]


def _git(repo, *args):
    env = {"PATH": os.environ.get("PATH", ""), "HOME": repo, "GIT_CONFIG_GLOBAL": "/dev/null",
           "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"}
    return subprocess.run(["git", "-C", repo] + IDENTITY + list(args), env=env, check=True,
                          capture_output=True, text=True).stdout


def _make_repo(rig):
    top = os.path.join(rig.dir, "repos", "reactor")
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
    assert 'command = ["git", "-C"' in src
