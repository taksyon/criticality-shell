#!/usr/bin/env python3
# tools/check-ipc.py
"""The IPC reference from one source: the QML's IpcHandlers.

docs/crit-shell.txt (what `crit-shell help` prints, and crit-shell(1)) lists
every IPC call under COMMANDS. That list is made from the IpcHandler blocks
of the QML (shell.qml, services/, modules/, components/, config/) and the
comments over their functions:

  R1  Every function of an IpcHandler is a line on the page. Its text is
      the comment right over it: the // lines just above the `function`,
      with no blank line between. The text is plain English as the page
      shows it, no Markdown, joined into one paragraph and wrapped here.
  R2  A function with no comment goes on the line of the function above
      it: "toggle|open|close", "pause|resume|reset". It must take the same
      arguments (the same names) as that one, or this fails. The first
      function of a handler must have a comment.
  R3  A note for readers of the code goes inside the function's body, at
      the end of a line, or over the IpcHandler: the comment over an
      IpcHandler is never read.
  R4  A line's call is made from the signature: the target, the names
      joined by "|", then " <param>" for each parameter. To change what a
      placeholder reads, rename the parameter in the QML, or start the
      comment with one <...> for each parameter: "// <grid|list> its keys
      as a grid or a list". One that holds a "|" lists the words to type
      and is shown bare ("apps view grid|list"); another is shown as
      written. A signature may run over more lines; one this cannot read,
      or a /* */ comment over a function, fails.
  R5  services/ShellApps.qml makes one handler for each app's `ipc:`. The
      comment right over an entry's `ipc: "x"` line is the text of that
      handler's first function (toggle); its other functions follow R2.
  R6  A function named show, wait, listen, prop or call fails unless its
      comment says "ipc call --": Quickshell's command line takes those
      words for its own (`ipc show`), so only "crit-shell ipc call --
      <target> show ..." reaches the function.
  R7  Each target is in one group of GROUPS below, in the page's order,
      unless it is in OFF_PAGE (OFF_PAGE_CALLS keeps single functions off).
      A target in HAND_KEPT keeps the lines
      written on the page by hand (see there): they must name every
      function of its handler, and every call they show (and every
      camelCase word on them) must be a function it has.
  R8  A target's lines come in its functions' source order.

The made part of the page runs from the blank line that ends COMMANDS's
first paragraph up to the next heading (KEYS). That paragraph, and the rest
of the page, are written by hand. The page has no marker lines: `crit-shell
help` prints the file as it is, and nix/package.nix turns its headings into
the man page's.

Every line of the page, written by hand or made, is no wider than WIDTH.

Every "ipc call <target> <function>" written in DOCS_REFS (on the page
outside the made part, the manuals, the hypr/ files, and every QML file's
comments and strings) must name a target and a function the QML has, and a
function of R6 must be written with "ipc call --".

  check-ipc.py           exit 1 on a stale page or any problem
The same list goes into assets/ipc.json as data (a section for each
target), which the shell shows on the second page of its cheatsheet.

  check-ipc.py --write   write docs/crit-shell.txt and assets/ipc.json
                         first (only when there are no problems), then
                         check
"""
import json
import re
import sys
import textwrap
from pathlib import Path

root = Path(__file__).resolve().parent.parent
PAGE = root / "docs/crit-shell.txt"
# the same list as data, for the shell's own card of it (the cheatsheet's
# second page, modules/cheatsheet/Cheatsheet.qml): made with the page
LIST = root / "assets/ipc.json"
# every .qml file under these
SOURCES = ("shell.qml", "services", "modules", "components", "config")
APPS = "services/ShellApps.qml"

# the rig's own probe (modules/rig/RigProbe.qml), made only in a rig, and
# the app's end of an app process's line to the core (services/CoreLink.qml)
OFF_PAGE = {"rig", "app"}
# single functions kept off it: the core's end of that line, which only an
# app can use (services/AppProcesses.qml)
OFF_PAGE_CALLS = {("app-host", "say")}
# Targets whose lines on the page are written by hand, not made from
# comments: the assistant's two (their handlers are in services/ShellState.qml),
# left as they are while the assistant branch (workflow-eta) is open, so
# the two branches don't edit the same lines. When it has merged: write
# each function's comment over it (the page's lines are the text to
# start from), take the targets out of here, and run --write.
HAND_KEPT = ("assistant", "assistant-window")
# Quickshell's own `ipc` words
RESERVED = ("show", "wait", "listen", "prop", "call")

# a line: the call at INDENT, its text at COLUMN, no wider than WIDTH.
# The page is also crit-shell(1) (nix/package.nix), whose layout puts 5
# more columns in front of every line with no reflow: 72 here is 77 there,
# inside an 80-column terminal.
INDENT, COLUMN, WIDTH = 4, 32, 72

# files whose "ipc call x y" must name a real call; skipped when missing
# (and, with them, every .qml file of SOURCES and every file under hypr/)
DOCS_REFS = ("docs/manual.md", "docs/config.md", "README.md", "docs/crit-shell.txt")
REF_DIRS = ("hypr",)
# the manual's "Adding an app" example
EXAMPLE_TARGETS = {"logbook"}

# the page's sections, in order, and the targets in each
GROUPS = [
    ("Panels", ["bar", "dashboard", "terminal", "controls", "apps", "notifs", "osd", "media", "lyrics", "panels"]),
    ("Launcher and tools", ["launcher", "tools", "bay", "emoji", "calc", "assistant", "assistant-window", "timer",
                            "stopwatch", "checklist", "handover", "cheatsheet", "ipcref", "switcher", "fuelmap", "settings", "network-window",
                            "bluetooth-window", "alarm-history", "grapher", "osk", "pick"]),
    ("Screen", ["screenshot", "record", "sharePicker", "brightness", "wallpaper", "colours"]),
    ("Session", ["lock", "keepAwake", "idle", "nightlight", "updates", "plant-room", "nix", "drives", "polkit",
                 "scroll"]),
    ("Screens and power", ["displays", "units", "calendar", "storage", "hardware", "ports", "sysmon", "pdf", "pictures", "gitconsole", "journal", "processes", "netmon", "perimeter",
                           "shiftlog", "files", "editor", "diff", "reader", "links", "spreadsheet", "maps", "mimic", "instruments", "alarm", "session", "vpn",
                           "tablet", "touchtest", "touch", "charge", "power"]),
    ("Alarms, messages and sounds", ["alarms", "lamps", "toast", "sounds"]),
    ("The log and the app processes", ["log", "app-host"]),
]

HEADING = re.compile(r"^[A-Z][A-Z ']*$")
FUNCTION = re.compile(r"^\s*function\s+(\w+)\s*\(([^)]*)\)\s*(?::\s*[\w<>.]+)?\s*\{")
FUNCTION_START = re.compile(r"^\s*function\b")
# a comment's leading placeholders (R4)
PLACEHOLDER = re.compile(r"^<([^<>]+)>\s*")
TARGET = re.compile(r"^\s*target:\s*(.+?)\s*;?$")
APP_IPC = re.compile(r'^\s*ipc:\s*"([^"]+)"')
REF = re.compile(r"ipc call (-- )?([a-z][\w-]*) (\w+)")

problems = []


def problem(text):
    problems.append(text)


def strip_comment(text):
    """text up to a // that is not in a string."""
    quote = ""
    i = 0
    while i < len(text):
        c = text[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = ""
        elif c in "\"'`":
            quote = c
        elif text.startswith("//", i):
            return text[:i].rstrip()
        i += 1
    return text


def blank(text):
    """text with every comment and the inside of every string turned to
    spaces (newlines kept, the quotes left), so that what is left can be
    counted for braces. A '' or "" string ends at the line's end."""
    out = list(text)
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if text.startswith("//", i):
            while i < n and text[i] != "\n":
                out[i] = " "
                i += 1
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = n if end < 0 else end + 2
            for k in range(i, end):
                if text[k] != "\n":
                    out[k] = " "
            i = end
            continue
        if c in "\"'`":
            i += 1
            while i < n and text[i] != c and (c == "`" or text[i] != "\n"):
                if text[i] == "\\" and i + 1 < n and text[i + 1] != "\n":
                    out[i] = out[i + 1] = " "
                    i += 2
                    continue
                if text[i] != "\n":
                    out[i] = " "
                i += 1
        i += 1
    return "".join(out)


class Fn:
    def __init__(self, name, params, doc, file, line):
        self.name, self.params, self.doc, self.file, self.line = name, params, doc, file, line


class Handler:
    def __init__(self, target, file, line, fns):
        self.target, self.file, self.line, self.fns = target, file, line, fns


def comment_over(raw, i):
    """The // lines right over line i (no blank line between), as one
    paragraph."""
    parts = []
    k = i - 1
    while k >= 0 and raw[k].strip().startswith("//"):
        parts.insert(0, raw[k].strip()[2:].strip())
        k -= 1
    return " ".join(p for p in parts if p)


def qml_files():
    for top in SOURCES:
        path = root / top
        if path.is_file():
            yield path
        elif path.is_dir():
            yield from sorted(path.rglob("*.qml"))


def read_handlers():
    """Every IpcHandler of the QML: [Handler], ShellApps' one made for
    each app."""
    out = []
    for path in qml_files():
        rel = str(path.relative_to(root))
        whole = path.read_text()
        if "IpcHandler" not in whole:
            continue
        raw = whole.split("\n")
        code = [strip_comment(line) for line in raw]
        # for braces and functions: no comments, no strings
        bare = blank(whole).split("\n")
        i = 0
        while i < len(code):
            m = re.search(r"\bIpcHandler\s*\{", bare[i])
            if not m:
                i += 1
                continue
            start = i
            depth = 1 + bare[i][m.end():].count("{") - bare[i][m.end():].count("}")
            target, fns = None, []
            j = i + 1
            while j < len(code) and depth > 0:
                if depth == 1 and FUNCTION_START.match(bare[j]):
                    # (its signature, over as many lines as it takes)
                    k = j
                    while k < len(bare) - 1 and k < j + 10 and "{" not in bare[k]:
                        k += 1
                    signature = " ".join(line.strip() for line in bare[j:k + 1])
                    f = FUNCTION.match(signature)
                    above = raw[j - 1].strip() if j else ""
                    if not f:
                        problem(f"{rel}:{j + 1}: an IpcHandler function whose signature this cannot read: "
                                "write it as function name(a: type, ...): type {")
                    elif above.endswith("*/") or above.startswith("*") or above.startswith("/*"):
                        problem(f"{rel}:{j + 1}: {f.group(1)} has a /* */ comment over it: write its line for "
                                "docs/crit-shell.txt as // lines")
                    else:
                        params = [p.split(":")[0].strip() for p in f.group(2).split(",") if p.strip()]
                        fns.append(Fn(f.group(1), params, comment_over(raw, j), rel, j + 1))
                if depth == 1:
                    t = TARGET.match(code[j])
                    if t:
                        target = t.group(1)
                depth += bare[j].count("{") - bare[j].count("}")
                j += 1
            i = j
            if target is None:
                problem(f"{rel}:{start + 1}: an IpcHandler with no target")
                continue
            literal = re.fullmatch(r'"([^"]+)"', target)
            if literal:
                out.append(Handler(literal.group(1), rel, start + 1, fns))
            elif rel == APPS:
                # one for each app's `ipc:`, its first function's text the
                # comment over that line (R5)
                for n, line in enumerate(code):
                    a = APP_IPC.match(line)
                    if not a:
                        continue
                    made = [Fn(fn.name, fn.params, fn.doc, rel, fn.line) for fn in fns]
                    if made:
                        made[0].doc, made[0].line = comment_over(raw, n), n + 1
                    out.append(Handler(a.group(1), rel, n + 1, made))
            else:
                problem(f"{rel}:{start + 1}: an IpcHandler whose target is not written out ({target})")
    return out


def entries(h):
    """A handler's lines: [(names, params, text)] (R1, R2)."""
    out = []
    for n, fn in enumerate(h.fns):
        if fn.doc:
            out.append(([fn.name], fn.params, fn.doc))
        elif n > 0 and not out:
            # (the first function's problem is told once)
            continue
        elif not out:
            if h.file == APPS and n == 0:
                problem(f"{fn.file}:{fn.line}: the app's ipc: \"{h.target}\" has no comment over it: "
                        "write its line for docs/crit-shell.txt there")
            else:
                problem(f"{fn.file}:{fn.line}: {h.target} {fn.name} is its handler's first function and has no "
                        "comment over it: write its line for docs/crit-shell.txt there")
        elif out[-1][1] != fn.params:
            problem(f"{fn.file}:{fn.line}: {h.target} {fn.name} has no comment, so it shares the line of "
                    f"{out[-1][0][-1]}, but its arguments ({', '.join(fn.params) or 'none'}) are not those "
                    f"({', '.join(out[-1][1]) or 'none'}): give it a comment of its own")
        else:
            out[-1][0].append(fn.name)
    for fn in h.fns:
        if fn.name in RESERVED and "ipc call --" not in fn.doc:
            problem(f"{fn.file}:{fn.line}: {h.target} {fn.name}: Quickshell's command line takes \"{fn.name}\" for "
                    "its own; name the function otherwise, or say in its comment that it is called with "
                    f"\"ipc call -- {h.target} {fn.name}\"")
    return out


def placeholders(params, text, where):
    """The placeholders of a call, and its text without the leading <...>
    that give them (R4)."""
    given = []
    while True:
        m = PLACEHOLDER.match(text)
        if not m:
            break
        given.append(m.group(1))
        text = text[m.end():]
    if not given:
        return [f"<{p}>" for p in params], text
    if len(given) != len(params):
        problem(f"{where}: its comment starts with {len(given)} placeholders for {len(params)} parameters "
                f"({', '.join(params) or 'none'}): give one for each, or none")
    if not text:
        problem(f"{where}: its comment has placeholders and no text after them")
    return [g if "|" in g else f"<{g}>" for g in given], text


def entry_lines(target, names, params, text, where):
    shown, text = placeholders(params, text, where)
    usage = f"{target} {'|'.join(names)}" + "".join(f" {p}" for p in shown)
    if len(usage) > WIDTH - INDENT:
        problem(f"{where}: \"{usage}\" is longer than a line: give the functions comments of their own")
    words = textwrap.wrap(text, WIDTH - COLUMN, break_long_words=False, break_on_hyphens=False) or [""]
    pad = " " * INDENT
    # (at least one space between the call and its text)
    if len(usage) < COLUMN - INDENT:
        lines = [pad + usage.ljust(COLUMN - INDENT) + words[0]]
        words = words[1:]
    else:
        lines = [pad + usage]
    lines += [" " * COLUMN + w for w in words]
    for line in lines:
        if len(line) > WIDTH:
            problem(f"{where}: a line of {target} {names[0]} is {len(line)} wide, over {WIDTH}: \"{line.strip()}\" "
                    "(a word too long to wrap): reword its comment")
    return lines


def region(lines):
    """(first, end): the made part of the page is lines[first:end]."""
    try:
        at = lines.index("COMMANDS")
    except ValueError:
        problem("docs/crit-shell.txt: no COMMANDS heading")
        return None
    first = next((i for i in range(at + 1, len(lines)) if not lines[i].strip()), None)
    if first is None:
        problem("docs/crit-shell.txt: COMMANDS has no blank line after its first paragraph")
        return None
    end = next((i for i in range(first + 1, len(lines)) if HEADING.match(lines[i])), None)
    if end is None:
        problem("docs/crit-shell.txt: no heading after COMMANDS")
        return None
    return first + 1, end


def hand_kept(lines, target):
    """The lines of the page that are target's: a line "    target ..." and
    the lines under it indented further."""
    out, inside = [], False
    for line in lines:
        if line.startswith(" " * INDENT + target + " "):
            out.append(line)
            inside = True
        elif inside and line.startswith(" " * (INDENT + 1)):
            out.append(line)
        else:
            inside = False
    return out


def make_page(text, handlers):
    """docs/crit-shell.txt with its COMMANDS list made again, and how many
    lines (calls) the list has."""
    lines = text.split("\n")
    span = region(lines)
    if span is None:
        return text, 0
    first, end = span
    old = lines[first:end]
    by_target = {}
    unknown = set(OFF_PAGE_CALLS)
    for h in handlers:
        unknown -= {(h.target, fn.name) for fn in h.fns}
        h = Handler(h.target, h.file, h.line, [fn for fn in h.fns if (h.target, fn.name) not in OFF_PAGE_CALLS])
        if h.target in by_target:
            other = by_target[h.target]
            problem(f"{h.file}:{h.line}: a second IpcHandler for {h.target} (the first: {other.file}:{other.line})")
            continue
        by_target[h.target] = h
    for t, name in sorted(unknown):
        problem(f"tools/check-ipc.py: OFF_PAGE_CALLS names {t} {name}, which no IpcHandler has")
    grouped = {}
    for group, targets in GROUPS:
        for t in targets:
            if t in grouped:
                problem(f"tools/check-ipc.py: {t} is in the groups {grouped[t]} and {group}")
            grouped[t] = group
            if t not in by_target:
                problem(f"tools/check-ipc.py: GROUPS names {t}, which no IpcHandler has")
            if t in OFF_PAGE:
                problem(f"tools/check-ipc.py: {t} is in OFF_PAGE and in the group {group}")
    for t in sorted(OFF_PAGE) + list(HAND_KEPT):
        if t not in by_target:
            problem(f"tools/check-ipc.py: {'OFF_PAGE' if t in OFF_PAGE else 'HAND_KEPT'} names {t}, which no "
                    "IpcHandler has")
    for t, h in by_target.items():
        if t not in grouped and t not in OFF_PAGE:
            problem(f"{h.file}:{h.line}: the IPC target {t} is in no group: give it its place in GROUPS in "
                    "tools/check-ipc.py")
            # (its lines are checked all the same)
            entries(h)
    body = []
    count = 0
    for group, targets in GROUPS:
        body.append("  " + group)
        for t in targets:
            h = by_target.get(t)
            if h is None:
                continue
            if t in HAND_KEPT:
                kept = hand_kept(old, t)
                if not kept:
                    problem(f"docs/crit-shell.txt: {t} is HAND_KEPT and has no lines on the page: write them there")
                words = set(re.findall(r"[A-Za-z]\w*", "\n".join(kept)))
                have = {fn.name for fn in h.fns}
                for line in kept:
                    if len(line) > WIDTH:
                        problem(f"docs/crit-shell.txt: a hand-kept line of {t} is {len(line)} wide, over {WIDTH}: "
                                f"\"{line.strip()}\"")
                    # the calls it shows, and the camelCase words (askCode)
                    named = []
                    if not line.startswith(" " * (INDENT + 1)):
                        named = re.match(r"[^ <]*", line[INDENT + len(t) + 1:]).group(0).split("|")
                    named += re.findall(r"\b[a-z]+[A-Z]\w*", line)
                    for name in named:
                        if name and name not in have:
                            problem(f"docs/crit-shell.txt: the hand-kept lines of {t} name {name}, which its "
                                    f"IpcHandler does not have: \"{line.strip()}\"")
                for fn in h.fns:
                    if kept and fn.name not in words:
                        problem(f"{fn.file}:{fn.line}: {t} {fn.name} is not on its hand-kept lines: write it in "
                                "docs/crit-shell.txt")
                    if fn.name in RESERVED and "ipc call --" not in "\n".join(kept):
                        problem(f"docs/crit-shell.txt: {t} {fn.name} is called with \"ipc call --\": say so there")
                body += kept
                count += sum(1 for line in kept if not line.startswith(" " * (INDENT + 1)))
                continue
            for names, params, doc in entries(h):
                body += entry_lines(t, names, params, doc, f"{h.file}:{h.line}")
                count += 1
        body.append("")
    return "\n".join(lines[:first] + body + lines[end:]), count


def make_list(page):
    """assets/ipc.json from the made part of the page: a section for each
    target, in the page's order, with its group and the group's number (the
    colour of its tab), and an item for each line: the call and its text."""
    lines = page.split("\n")
    span = region(lines)
    if span is None:
        return ""
    sections, group, tab = [], "", -1
    for line in lines[span[0]:span[1]]:
        if not line.strip():
            continue
        if not line.startswith(" " * INDENT):
            group, tab = line.strip(), tab + 1
        elif line.startswith(" " * (INDENT + 1)):
            item = sections[-1]["items"][-1]
            item["desc"] = (item["desc"] + " " + line.strip()).strip()
        else:
            # (the text starts at COLUMN, after one space at least; a call
            # too long for that has its text on the lines under it)
            call, desc = line.strip(), ""
            if len(line) > COLUMN and line[COLUMN - 1] == " ":
                call, desc = line[INDENT:COLUMN].strip(), line[COLUMN:]
            target = call.split(" ")[0]
            if not sections or sections[-1]["title"] != target:
                sections.append({"title": target, "group": group, "tab": tab, "kind": "ipc", "items": []})
            sections[-1]["items"].append({"call": call, "desc": desc.strip()})
    return json.dumps({"sections": sections}, indent=1, ensure_ascii=False) + "\n"


def check_refs(handlers, page):
    """Every "ipc call <target> <function>" in DOCS_REFS names a real one."""
    fns = {h.target: {fn.name for fn in h.fns} for h in handlers}
    paths = [root / rel for rel in DOCS_REFS]
    paths += list(qml_files())
    for top in REF_DIRS:
        if (root / top).is_dir():
            paths += sorted(p for p in (root / top).rglob("*") if p.is_file())
    for path in paths:
        rel = str(path.relative_to(root))
        if not path.exists():
            continue
        lines = path.read_text().split("\n")
        skip = range(0)
        if path == PAGE:
            span = region(page.split("\n"))
            if span:
                skip = range(*span)
        for n, line in enumerate(lines):
            if n in skip:
                continue
            for m in REF.finditer(line):
                dashes, target, fn = m.groups()
                if target in EXAMPLE_TARGETS:
                    continue
                if target not in fns:
                    problem(f"{rel}:{n + 1}: ipc call {target} {fn}: no IPC target {target}")
                elif fn not in fns[target]:
                    problem(f"{rel}:{n + 1}: ipc call {target} {fn}: {target} has no function {fn}")
                elif fn in RESERVED and not dashes:
                    problem(f"{rel}:{n + 1}: ipc call {target} {fn}: Quickshell takes \"{fn}\" for its own; "
                            f"write ipc call -- {target} {fn}")


def check_width(page):
    """The page's hand-written lines are no wider than WIDTH (the made
    ones are checked as they are made)."""
    lines = page.split("\n")
    span = region(lines)
    made = range(*span) if span else range(0)
    for n, line in enumerate(lines):
        if n not in made and len(line) > WIDTH:
            problem(f"docs/crit-shell.txt:{n + 1}: {len(line)} wide, over {WIDTH} (the man page adds 5): wrap it")


def main():
    handlers = read_handlers()
    text = PAGE.read_text()
    made, count = make_page(text, handlers)
    if "--write" in sys.argv and not problems:
        if made != text:
            PAGE.write_text(made)
            print(f"wrote {PAGE.relative_to(root)}")
        # made again from what was written, it must come out the same
        text = PAGE.read_text()
        made, count = make_page(text, handlers)
        if not LIST.exists() or LIST.read_text() != make_list(made):
            LIST.write_text(make_list(made))
            print(f"wrote {LIST.relative_to(root)}")
    stale = 0
    if made != text:
        print(f"{PAGE.relative_to(root)} is not made from the QML's IpcHandlers: run tools/check-ipc.py --write")
        stale = 1
    elif not LIST.exists() or LIST.read_text() != make_list(made):
        print(f"{LIST.relative_to(root)} is not made from {PAGE.relative_to(root)}: run tools/check-ipc.py --write")
        stale = 1
    check_refs(handlers, text)
    check_width(text)
    for line in dict.fromkeys(problems):
        print(line)
    functions = sum(len(h.fns) for h in handlers)
    bad = len(dict.fromkeys(problems)) + stale
    print(f"{len(handlers)} targets, {functions} functions, {count} lines, {bad} differences")
    sys.exit(1 if bad else 0)


main()
