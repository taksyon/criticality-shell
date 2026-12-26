#!/usr/bin/env python3
# tools/check-map.py
"""The map of the tree from one source: the files' own header comments.

docs/map.md says, for every source file git tracks, what it is: one line
each, by directory. It is for finding the file a thing lives in without a
search (CLAUDE.md says how the tree is laid out and points here). It is
made from the files themselves:

  R1  A QML file's line is the first sentence of the comment right over
      its root object (the // lines after the imports).
  R2  A C++ class is one line, from the comment over the first class or
      struct of its header; the .cpp beside a header has no line of its
      own. A file with no header beside it is read as R4.
  R3  A Python file's line is the first sentence of its docstring.
  R4  Any other file (Lua, shell, Nix, C, JavaScript, QML with no root
      comment) gives the first sentence of the comment at its top, after
      the line with its path and any SPDX line; or, with none there, of
      its first comment (the one under its imports).
  R5  A QML file under services/, components/ or modules/ with no sentence
      to give fails: write the comment.

It also lists the IPC targets with the file each is handled in, since a
target is seldom in a file of its own name.

    tools/check-map.py            fails if docs/map.md is not what this makes
    tools/check-map.py --write    makes it

Only the standard library. Nothing here counts lines or holds a line
number, so the page changes only when a file comes, goes or is described
anew."""

import pathlib
import re
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parent.parent
PAGE = root / "docs" / "map.md"
WIDTH = 150

# the directories of the page, in its order, each with a word on what is in
# it; a directory under one of these is a section of its own
SECTIONS = (
    ("", "The top of the tree"),
    ("config", "Settings as read (Config), the design tokens (Tokens) and the defaults"),
    ("services", "Singletons: state, system access and the IPC, with nothing drawn"),
    ("components", "Drawn parts shared by the modules: plates, text, keys, motion"),
    ("modules", "What is on screen, a directory to a panel, window or part of the frame"),
    ("apps", "Roots of app processes: an app as a Quickshell instance of its own (docs/dev/app-processes.md)"),
    ("plugin", "The C++ QML module `Criticality`: what QML should not compute"),
    ("helper", "Small privileged programs the shell runs"),
    ("hypr", "The Hyprland side: the Lua the user's config requires"),
    ("hyprland-plugin", "The shell's own Hyprland plugin (SCRAM close, focus and palm guards)"),
    ("nix", "The package, the NixOS and Home Manager modules, the rig's shell"),
    ("packaging", "Other distributions' packages"),
    ("tools", "Generators, the checks of the generated pages, the test rig"),
)
SOURCE = (".qml", ".h", ".hpp", ".cpp", ".c", ".py", ".lua", ".sh", ".nix", ".js", ".frag", ".vert")
# what is made, bundled or a picture, and so has no line
SKIP = ("assets/", "docs/", "build/", "plugin/protocols/", "hyprland-plugin/tests/tools/example/")
NEEDS_COMMENT = ("services/", "components/", "modules/")

problems = []


def tracked():
    """The source files git tracks, and those made and not yet added (the
    page is of the tree). Outside a git checkout (a copy in a build), the
    files on disk. A link is no file of its own (an app process's services
    folder, apps/, is links to files listed where they are)."""
    def keep(names):
        return [f for f in names if f.endswith(SOURCE) and not f.startswith(SKIP) and (root / f).is_file()
                and not (root / f).is_symlink()]

    try:
        run = lambda *args: subprocess.run(["git"] + list(args), cwd=root, stdout=subprocess.PIPE,
                                           stderr=subprocess.DEVNULL, text=True, check=True).stdout.split("\n")
        return sorted(set(keep(run("ls-files") + run("ls-files", "--others", "--exclude-standard"))))
    except (OSError, subprocess.CalledProcessError):
        names = [str(f.relative_to(root)) for f in root.rglob("*") if "__pycache__" not in f.parts
                 and not any(part.startswith((".", "result")) for part in f.relative_to(root).parts)]
        return sorted(set(keep(names)))


def sentence(text):
    """The first sentence of `text`, on one line, no wider than WIDTH."""
    text = re.sub(r"\s+", " ", text).strip()
    if not text:
        return ""
    # a full stop ends it, unless it is inside a name (a.b) or an "e.g."
    m = re.search(r"(?<!e\.g)(?<!i\.e)(?<!\bvs)(?<!\betc)\.(?=\s|$)", text)
    if m:
        text = text[:m.start()]
    if len(text) > WIDTH:
        text = text[:WIDTH].rsplit(" ", 1)[0].rstrip(",;:(") + " ..."
    return text.replace("|", "\\|")


def block_above(lines, at, mark):
    """The comment lines right over line `at`, with no blank between."""
    got = []
    n = at - 1
    while n >= 0 and lines[n].strip().startswith(mark):
        got.append(lines[n].strip()[len(mark):].strip())
        n -= 1
    return " ".join(reversed(got))


def top_comment(lines, mark):
    """The comment at the top of a file, without the line of its path,
    a shebang or an SPDX line."""
    got = []
    for line in lines[:60]:
        s = line.strip()
        if s.startswith("#!") or (not got and not s):
            continue
        if not s.startswith(mark):
            break
        body = s[len(mark):].strip()
        if "SPDX-License-Identifier" in body or re.fullmatch(r"[\w./-]+\.\w+", body) or s.startswith("//@"):
            continue
        if not body and got:
            break
        if body:
            got.append(body)
    return " ".join(got)


def first_block(lines, mark):
    """The first comment of a file that is more than the line of its path:
    the one under its imports or includes, where the top has none."""
    got = []
    for line in lines[:80]:
        s = line.strip()
        if s.startswith(mark) and not s.startswith("//@"):
            body = s[len(mark):].strip()
            if "SPDX-License-Identifier" in body or re.fullmatch(r"[\w./-]+\.\w+", body):
                continue
            if body:
                got.append(body)
            elif got:
                break
        elif got:
            break
    return " ".join(got)


def describe(path):
    lines = (root / path).read_text(errors="replace").split("\n")
    if path.endswith(".qml"):
        for n, line in enumerate(lines):
            if re.match(r"[A-Z][\w.]*\s*\{", line):
                found = sentence(block_above(lines, n, "//"))
                if found:
                    return found
                break
        return sentence(top_comment(lines, "//") or first_block(lines, "//"))
    if path.endswith((".h", ".hpp")):
        for n, line in enumerate(lines):
            if re.match(r"(class|struct)\s+\w+[^;]*$", line):
                found = sentence(block_above(lines, n, "//"))
                if found:
                    return found
        return sentence(top_comment(lines, "//") or first_block(lines, "//"))
    if path.endswith(".py"):
        text = "\n".join(lines)
        m = re.search(r'^(?:#[^\n]*\n|\s*\n)*(?:r?"""|\'\'\')(.*?)(?:"""|\'\'\')', text, re.S)
        return sentence(m.group(1).split("\n\n")[0]) if m else sentence(top_comment(lines, "#"))
    if path.endswith(".lua"):
        return sentence(top_comment(lines, "--"))
    if path.endswith((".sh", ".nix")):
        return sentence(top_comment(lines, "#") or first_block(lines, "#"))
    return sentence(top_comment(lines, "//") or first_block(lines, "//"))


def ipc_targets(files):
    """(target, file) for every IpcHandler, and each app's `ipc:` of
    services/ShellApps.qml."""
    out = []
    for path in files:
        if not path.endswith(".qml"):
            continue
        text = (root / path).read_text(errors="replace")
        for m in re.finditer(r"IpcHandler\s*\{(.*?)\n\s*function ", text, re.S):
            t = re.search(r'target:\s*"([^"]+)"', m.group(1))
            if t:
                out.append((t.group(1), path))
        if path == "services/ShellApps.qml":
            out += [(t, path) for t in re.findall(r'^\s*ipc:\s*"([^"]+)"', text, re.M)]
    return sorted(set(out))


def make_page(files):
    by_dir = {}
    for path in files:
        if path.endswith(".cpp") and any((root / (path[:-4] + ext)).is_file() for ext in (".h", ".hpp")):
            continue
        said = describe(path)
        if not said and path.startswith(NEEDS_COMMENT) and path.endswith(".qml"):
            problems.append(f"{path}: no comment over its root object to make its line from (R5)")
        d = path.rsplit("/", 1)[0] if "/" in path else ""
        by_dir.setdefault(d, []).append((path.rsplit("/", 1)[-1], said))
    out = ["<!-- docs/map.md -->", "# Map of the tree", "",
           "Made by `tools/check-map.py --write` from the files' own header comments: do",
           "not edit it by hand. One line a source file, by directory, then the IPC",
           "targets with the file each is handled in. `CLAUDE.md` says how the tree is",
           "laid out; `grep -i <word> docs/map.md` finds the file a thing lives in.", ""]
    count = 0
    for top, about in SECTIONS:
        dirs = sorted(d for d in by_dir if d == top or (top and d.startswith(top + "/")))
        if not dirs:
            continue
        out += [f"## {top or '(top)'}", "", about + ".", ""]
        for d in dirs:
            if d != top:
                out += [f"### {d}", ""]
            for name, said in sorted(by_dir[d], key=lambda e: e[0].lower()):
                out.append(f"- `{name}`: {said}" if said else f"- `{name}`")
                count += 1
            out.append("")
    known = tuple(t for t, _ in SECTIONS if t)
    stray = sorted(d for d in by_dir if d and not d.startswith(known) and d.split("/")[0] not in known)
    for d in stray:
        problems.append(f"{d}/: a directory tools/check-map.py's SECTIONS does not know: add it")
    targets = ipc_targets(files)
    out += ["## IPC targets", "", "`crit-shell ipc call <target> <function>`; `docs/crit-shell.txt` has every",
            "function. Where each target is handled:", ""]
    where = {}
    for t, path in targets:
        where.setdefault(path, []).append(t)
    for path in sorted(where):
        out.append(f"- `{path}`: {', '.join(sorted(where[path]))}")
    out.append("")
    return "\n".join(out), count, len(targets)


def main():
    files = tracked()
    made, count, targets = make_page(files)
    text = PAGE.read_text() if PAGE.is_file() else ""
    if "--write" in sys.argv and not problems and made != text:
        PAGE.write_text(made)
        print(f"wrote {PAGE.relative_to(root)}")
        text = made
    stale = 0
    if made != text:
        print(f"{PAGE.relative_to(root)} is not made from the tree: run tools/check-map.py --write")
        stale = 1
    for line in dict.fromkeys(problems):
        print(line)
    bad = len(dict.fromkeys(problems)) + stale
    print(f"{count} files, {targets} targets, {bad} differences")
    sys.exit(1 if bad else 0)


main()
