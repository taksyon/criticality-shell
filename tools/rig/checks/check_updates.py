# tools/rig/checks/check_updates.py
"""The update status: a submodule of the flake with commits since the
switch is listed by their titles, on the panel's readout and over IPC."""

import os
import shutil
import subprocess
import tempfile
import time

from rig import Skip

RIG = {"group": "updates", "timeout": 120}

P = "root.panel('popouts', '')"
# pkgs/part's commits since the switch, the newest first, as the readout
# lists them; the second is a merge, the fourth has a tab in its title.
# All were written long before the switch: the submodule came to them
# after it.
TITLES = ["gauge: read in bar", "Merge branch 'valve'", "valve: a second seat", "pump:\tprime before the start",
          "pump: a guard on the belt"]
# pkgs/spare's: a clone made since the switch, of commits made since
SPARE = ["spare: a second pump", "spare: the crate"]
# the readout's lines as they are drawn: text, bold, colour
LINES = """(function(v) {
    const out = [];
    for (const t of v.contentItem.children[0].children)
        if (t.text !== undefined)
            out.push([t.text, t.font.weight >= 700, String(t.color)]);
    return {lines: out, tall: v.contentHeight, high: v.height, y: v.contentY};
})(root.find(%s, 'objectName', 'updateWhy'))""" % P
YEAR = 31000000


def scratch_flake(top):
    """A flake's repository under `top` with three submodules.
    pkgs/part was cloned a year ago at its first commit (so its reflog
    says where it stood at any switch of this machine's), and has since
    been brought up to five more commits, every one written two years
    ago. pkgs/spare is a clone made after any switch, of two commits made
    after it. pkgs/gone is not checked out."""
    env = {k: v for k, v in os.environ.items() if k not in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")}
    env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull)
    now = int(time.time())

    def git(cwd, when, *args):
        stamp = "@%d +0000" % when
        subprocess.run(["git", "-c", "user.name=rig", "-c", "user.email=rig@example.invalid", "-c", "protocol.file.allow=always",
                        "-c", "init.defaultBranch=main", "-c", "commit.gpgsign=false", *args], cwd=cwd, check=True,
                       env=dict(env, GIT_AUTHOR_DATE=stamp, GIT_COMMITTER_DATE=stamp), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def commit(cwd, when, name, title):
        with open(os.path.join(cwd, name), "a") as f:
            f.write(title + "\n")
        git(cwd, when, "add", name)
        git(cwd, when, "commit", "-m", title)

    part, spare, gone, flake = (os.path.join(top, n) for n in ("part", "spare", "gone", "flake"))
    for d in (part, spare, gone, flake):
        os.makedirs(d)
    old, soon = now - 2 * YEAR, now + 3600
    git(part, old, "init", "-q")
    commit(part, old, "plant", "plant: the first stone")
    git(gone, old, "init", "-q")
    commit(gone, old, "gone", "gone: never fetched")
    git(spare, soon, "init", "-q")
    commit(spare, soon + 10, "crate", SPARE[1])
    commit(spare, soon + 20, "pump", SPARE[0])
    # the flake, a year ago, with pkgs/part at its first commit
    git(flake, now - YEAR, "init", "-q")
    with open(os.path.join(flake, "flake.lock"), "w") as f:
        f.write('{"nodes": {"root": {}}, "root": "root", "version": 7}\n')
    git(flake, now - YEAR, "add", "flake.lock")
    git(flake, now - YEAR, "submodule", "-q", "add", part, "pkgs/part")
    git(flake, now - YEAR, "submodule", "-q", "add", gone, "pkgs/gone")
    git(flake, now - YEAR, "commit", "-q", "-m", "the plant")
    git(flake, now - YEAR, "submodule", "-q", "deinit", "-f", "pkgs/gone")
    # written two years ago, come to now
    commit(part, old + 100, "pump", TITLES[4])
    commit(part, old + 200, "pump", TITLES[3])
    git(part, old + 300, "checkout", "-q", "-b", "valve")
    commit(part, old + 300, "valve", TITLES[2])
    git(part, old + 400, "checkout", "-q", "main")
    git(part, old + 400, "merge", "-q", "--no-ff", "-m", TITLES[1], "valve")
    commit(part, old + 500, "gauge", TITLES[0])
    git(os.path.join(flake, "pkgs/part"), soon, "pull", "-q", "--ff-only")
    git(flake, soon, "submodule", "-q", "add", spare, "pkgs/spare")
    # (the flake's own newest commit is since the switch too: what git
    # would answer with, asked inside the empty pkgs/gone)
    git(flake, soon, "commit", "-q", "-m", "flake: a spare")
    return flake


def check_submodule_commits_are_listed(rig):
    """A submodule of the flake with commits since the switch is not one
    line that says "new commits": the panel's readout has its name and how
    many, then their titles, the newest first, a merge among them told
    apart; the readout scrolls when that is more than its six lines, and
    `updates status` prints the same. What is new is what the submodule
    has come to since the switch, by its reflog, however old the commits;
    a clone newer than the switch goes by the commits' own times; a
    submodule not checked out is not listed."""
    if rig.probe("Updates.nixos") is not True:
        rig.probe("Updates.check()")
        rig.wait_probe("Updates.checked && !Updates.checking", True, 20)
        if rig.probe("Updates.nixos") is not True:
            raise Skip("not a NixOS system: the update status checks nothing here")
    before = rig.read_config().get("updates", {}).get("flake", "")
    top = tempfile.mkdtemp(prefix="crit-rig-updates-")
    try:
        flake = scratch_flake(top)
        rig.write_config({"updates": {"flake": flake}})
        rig.wait_probe("Updates.flake", flake, 5)
        rig.probe("Updates.check()")
        rig.wait_probe("Updates.commits.length === 2 && !Updates.checking", True, 20)
        part, spare = rig.probe("Updates.commits")
        assert part["repo"] == "pkgs/part" and part["count"] == 5, part
        # (the tab in a title is a space on the readout)
        assert [t["text"] for t in part["titles"]] == [t.replace("\t", " ") for t in TITLES], part
        assert [t["merge"] for t in part["titles"]] == [False, True, False, False, False], part
        assert spare == {"repo": "pkgs/spare", "count": 2, "titles": [{"text": t, "merge": False} for t in SPARE]}, spare
        # the lock and two submodules changed; .gitmodules is git's own,
        # and pkgs/gone is not checked out
        files = rig.probe("Updates.changedFiles")
        assert sorted(files) == ["flake.lock", "pkgs/part (new commits)", "pkgs/spare (new commits)"], files
        assert rig.probe("[Updates.changed, Updates.pending]") == [3, True], rig.probe("Updates.changed")
        said = rig.ipc("updates", "status")
        assert "pkgs/part (5 new commits)" in said and "pkgs/spare (2 new commits)" in said and "(new commits)" not in said, said
        assert "gone" not in said and "flake: a spare" not in said, said
        assert sorted(l.strip() for l in said.splitlines() if l.startswith("      ")) == sorted([t.replace("\t", " ") for t in TITLES] + SPARE), said
        # the panel's readout
        rig.ipc("bar", "open", "updates")
        rig.wait_probe("%s.current === 'updates' && %s.reveal > 0.99" % (P, P), True, 5)
        rig.wait_for(lambda: len(rig.probe(LINES)["lines"]) >= 11, 5, what="the readout's lines (%r)" % (rig.probe(LINES),))
        r = rig.probe(LINES)
        texts = [l[0] for l in r["lines"]]
        head = texts.index("pkgs/part · 5 COMMITS")
        assert texts[head + 1:head + 6] == [t.replace("\t", " ") for t in TITLES], texts
        assert r["lines"][head][1] is True and not any(l[1] for l in r["lines"][head + 1:head + 6]), r
        other = texts.index("pkgs/spare · 2 COMMITS")
        assert texts[other + 1:other + 3] == SPARE, texts
        # the merge is told apart by its colour, and by that alone
        colours = [l[2] for l in r["lines"][head + 1:head + 6]]
        assert colours[1] != colours[0] and len(set(colours)) == 2, colours
        # more than its six lines: it scrolls to the last of them
        assert r["tall"] > r["high"] + 1 and r["y"] == 0, r
        at = rig.spot("objectName", "updateWhy", top=P)
        rig.move(*at)
        rig.wheel(8)
        rig.wait_for(lambda: abs(rig.probe(LINES)["y"] - (rig.probe(LINES)["tall"] - rig.probe(LINES)["high"])) <= 1, 5,
                     what="the readout at its end (%r)" % (rig.probe(LINES),))
    finally:
        rig.write_config({"updates": {"flake": before}})
        rig.ipc("bar", "close")
        rig.move(900, 600)
        shutil.rmtree(top, ignore_errors=True)
    rig.wait_probe("Config.updates.flake", before, 5)
    rig.probe("Updates.check()")
    rig.wait_probe("Updates.commits.some(c => c.repo === 'pkgs/part')", False, 20)


def check_edit_opens_the_flake_file(rig):
    """The panel's EDIT key opens flake.nix in the flake's directory with
    the desktop's app for it and lets the panel go; updates.flakeFile
    names another, by its whole path or from that directory; one that is
    not there is said and not opened."""
    before = rig.read_config().get("updates", {})
    top = tempfile.mkdtemp(prefix="crit-rig-flake-")
    opened = lambda: [c["args"] for c in rig.stub_calls("xdg-open")]  # noqa: E731
    toasts = lambda: rig.probe("Toasts.toasts.map(t => t.title ?? '')")  # noqa: E731
    try:
        for name in ("flake.nix", "plant.nix"):
            with open(os.path.join(top, name), "w") as f:
                f.write("{ }\n")
        rig.write_config({"updates": {"flake": top, "flakeFile": ""}})
        rig.wait_probe("Updates.flakeFile", os.path.join(top, "flake.nix"), 5)
        n = len(opened())
        rig.ipc("bar", "open", "updates")
        rig.wait_probe("%s.current === 'updates' && %s.reveal > 0.99" % (P, P), True, 5)
        rig.shot("updates-edit")
        rig.click(*rig.spot("objectName", "updateEdit", top=P))
        rig.wait_for(lambda: opened()[n:] == [[os.path.join(top, "flake.nix")]], 5, what="flake.nix opened (%r)" % opened()[n:])
        rig.wait_probe("%s.reveal" % P, 0, 5)
        # another file, from the flake's directory; then one not there
        rig.write_config({"updates": {"flake": top, "flakeFile": "plant.nix"}})
        rig.wait_probe("Updates.flakeFile", os.path.join(top, "plant.nix"), 5)
        rig.ipc("updates", "edit")
        rig.wait_for(lambda: opened()[n + 1:] == [[os.path.join(top, "plant.nix")]], 5, what="plant.nix opened (%r)" % opened()[n:])
        gone = os.path.join(top, "gone.nix")
        rig.write_config({"updates": {"flake": top, "flakeFile": gone}})
        rig.wait_probe("Updates.flakeFile", gone, 5)
        rig.ipc("updates", "edit")
        rig.wait_for(lambda: "No flake file" in toasts(), 5, what="a toast (%r)" % (toasts(),))
        assert len(opened()) == n + 2, opened()[n:]
    finally:
        rig.write_config({"updates": {"flake": before.get("flake", ""), "flakeFile": before.get("flakeFile", "")}})
        rig.ipc("bar", "close")
        rig.move(900, 600)
        shutil.rmtree(top, ignore_errors=True)
