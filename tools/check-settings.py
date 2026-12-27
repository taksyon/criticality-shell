#!/usr/bin/env python3
# tools/check-settings.py
"""Settings from one source: config/Config.qml.

Config.qml holds every setting: its key, its type and its default, and in
the comment right over it (no blank line between) what it does, in
Markdown, as docs/config.md shows it. A comment at the end of a property's
line is for readers of the code only. From Config.qml come:

  assets/shell.default.json   every key at its default
  docs/config.md              the tables between "<!-- keys ... -->" and
                              "<!-- /keys -->"; the prose round them is
                              written by hand

modules/settings/Schema.qml is the settings window's layout: a field for
every key, with its control, label and help, and no default (the window
takes those from assets/shell.default.json). This checks that every key
has one field of a kind that fits its type, no field names a key that is not
there, and the Common page lists only settings that have a field.

  check-settings.py           exit 1 on anything stale or missing
  check-settings.py --write   write the two files first, then check

A key may stand outside the sections (hosts): its table's marker names
it, "<!-- keys hosts -->", and lists that one key.

A table's marker names the section it lists, "<!-- keys bar.clock -->",
and may name the keys it takes ("<!-- keys updates: collect purge -->";
the section's own table then leaves them out) or the heading of its third
column ("<!-- keys bar.status | What it shows -->"). A section's table
lists its keys in Config.qml's order, a group of keys inside it as dotted
names ("shapes.enabled"), unless the group has a table of its own. A group
in FOLDED is one row, from its own comment, its default an object. A
"| Key | Default |" table outside the marks fails, as it would be one no
check keeps.
"""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
CONFIG = root / "config/Config.qml"
SCHEMA = root / "modules/settings/Schema.qml"
DEFAULTS = root / "assets/shell.default.json"
DOCS = root / "docs/config.md"

# groups that are one row in docs/config.md, from the group's own comment;
# their keys have none
FOLDED = {"bar.sideSizes"}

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
        elif c in "\"'":
            quote = c
        elif text.startswith("//", i):
            return text[:i].rstrip()
        i += 1
    return text


def literal(text):
    text = text.strip()
    if text == "({})":
        return {}
    return json.loads(text)


class Node:
    """A key of Config.qml: a group (JsonObject) or a setting."""

    def __init__(self, path, kind, default=None, doc="", line=0):
        self.path, self.kind, self.default, self.doc, self.line = path, kind, default, doc, line
        self.children = []

    @property
    def name(self):
        return self.path.rsplit(".", 1)[-1]

    def leaves(self):
        for child in self.children:
            if child.kind == "JsonObject":
                yield from child.leaves()
            else:
                yield child

    def value(self):
        if self.kind != "JsonObject":
            return self.default
        return {child.name: child.value() for child in self.children}


def read_config():
    """The tree of JsonAdapter's properties in Config.qml."""
    lines = CONFIG.read_text().splitlines()
    top = Node("", "JsonObject")
    stack, comment, inside = [top], [], False
    for number, raw in enumerate(lines, 1):
        line = raw.strip()
        if not inside:
            inside = line == "JsonAdapter {"
            continue
        if line.startswith("//"):
            comment.append(line[2:].strip())
            continue
        doc = " ".join(part for part in comment if part)
        comment = []
        m = re.match(r"property JsonObject (\w+): JsonObject \{$", strip_comment(line))
        if m:
            parent = stack[-1]
            node = Node((parent.path + "." if parent.path else "") + m.group(1), "JsonObject", doc=doc, line=number)
            parent.children.append(node)
            stack.append(node)
            continue
        m = re.match(r"property ([\w<>]+) (\w+): (.+)$", strip_comment(line))
        if m:
            # (one of the adapter's own, outside every section: hosts)
            parent = stack[-1]
            path = (parent.path + "." if parent.path else "") + m.group(2)
            try:
                default = literal(m.group(3))
            except ValueError:
                problem(f"config/Config.qml:{number}: the default of {path} is not a JSON value: {m.group(3)}")
                default = None
            parent.children.append(Node(path, m.group(1), default, doc, number))
            continue
        if line == "}":
            if len(stack) == 1:
                break
            stack.pop()
    return top


def find(top, path):
    node = top
    for part in path.split("."):
        node = next((c for c in node.children if c.name == part), None)
        if node is None:
            return None
    return node


def check_aliases(top):
    """Config.<section> is an alias of each section of the adapter (and
    of each key outside the sections)."""
    aliases = re.findall(r"^    readonly property alias (\w+): adapter\.(\w+)$", CONFIG.read_text(), re.M)
    for name, target in aliases:
        if name != target or find(top, target) is None:
            problem(f"config/Config.qml: the alias {name} is not one of the adapter's sections")
    have = {name for name, _ in aliases}
    for section in top.children:
        if section.name not in have:
            problem(f"config/Config.qml:{section.line}: the section {section.name} has no "
                    f"`readonly property alias {section.name}: adapter.{section.name}`")


# ---- assets/shell.default.json ------------------------------------------------


def defaults_text(top):
    return json.dumps(top.value(), indent=4, ensure_ascii=False) + "\n"


# ---- modules/settings/Schema.qml -----------------------------------------------

HELPERS = {"sw": "switch", "ck": "check", "sp": "spin", "sl": "slider", "tx": "text", "ls": "list"}
# the kinds of field that can set a key of each type
KINDS = {
    "bool": {"switch", "check"},
    "int": {"spin", "slider", "dial", "combo"},
    "real": {"spin", "slider", "dial", "combo"},
    "string": {"text", "combo", "radio", "font"},
    "list<string>": {"list"},
    "list<int>": {"ints"},
    "var": {"map", "records", "json"},
}


def schema_fields():
    """[(key, kind, line)] of every field in Schema.qml: f("kind", "key", ...)
    and the helpers, xx("key", ...)."""
    text = SCHEMA.read_text()
    out = []
    for m in re.finditer(r'(?<![\w.])(?:f\("(\w+)", |(sw|ck|sp|sl|tx|ls)\()"([\w.]+)"', text):
        kind = m.group(1) or HELPERS[m.group(2)]
        out.append((m.group(3), kind, text.count("\n", 0, m.start()) + 1))
    return out


def check_schema(top):
    leaves = {leaf.path: leaf for leaf in top.leaves()}
    seen = {}
    for key, kind, line in schema_fields():
        if key in seen:
            problem(f"modules/settings/Schema.qml:{line}: a second field for {key} (the first at line {seen[key]})")
            continue
        seen[key] = line
        leaf = leaves.get(key)
        if leaf is None:
            problem(f"modules/settings/Schema.qml:{line}: no such setting in config/Config.qml: {key}")
        elif kind not in KINDS.get(leaf.kind, ()):
            problem(f"modules/settings/Schema.qml:{line}: a {kind} field for {key}, whose type in config/Config.qml is {leaf.kind}")
    for key, leaf in leaves.items():
        if key not in seen:
            problem(f"config/Config.qml:{leaf.line}: {key} has no field in modules/settings/Schema.qml")
    check_common(seen)
    return len(seen)


def check_common(fields):
    """The Common page names settings by key alone (Schema.common): each has
    a field, is there once, and is renamed only where it is listed."""
    text = SCHEMA.read_text()
    m = re.search(r"^    readonly property var common: \[$(.*?)^    \]$", text, re.M | re.S)
    if not m:
        problem("modules/settings/Schema.qml: no list of the Common page's settings (common)")
        return
    listed = [key for keys in re.findall(r"keys: \[(.*?)\]", m.group(1), re.S) for key in re.findall(r'"([^"]+)"', keys)]
    if not listed:
        problem("modules/settings/Schema.qml: the Common page has no settings")
    for key in dict.fromkeys(listed):
        if key not in fields:
            problem(f"modules/settings/Schema.qml: the Common page lists {key}, which has no field")
        if listed.count(key) > 1:
            problem(f"modules/settings/Schema.qml: the Common page lists {key} {listed.count(key)} times")
    for key in re.findall(r'^\s+"([\w.]+)": "', m.group(1), re.M):
        if key not in listed:
            problem(f"modules/settings/Schema.qml: the Common page renames {key}, which it does not list")


# ---- docs/config.md ------------------------------------------------------------

MARK = re.compile(r"^<!-- keys ([\w.]+)(?::([\w.\s]+?))?(?: \| (.+?))? -->$")
END = "<!-- /keys -->"


def code(text):
    """text as a code span in a table cell."""
    text = text.replace("|", "\\|")
    return f"`` {text} ``" if "`" in text else f"`{text}`"


def folded(node):
    """A group shown as one row (FOLDED)."""
    return node.path in FOLDED


def cell(text):
    """text for a table cell: a | not already escaped would end the cell,
    even in a code span."""
    return re.sub(r"(?<!\\)\|", r"\\|", text)


def doc_tables(top, text):
    """docs/config.md with its tables made again from Config.qml."""
    lines = text.split("\n")
    marks = []
    inside = None
    for i, line in enumerate(lines):
        if line == END:
            if inside is None:
                problem(f"docs/config.md:{i + 1}: {END} with no <!-- keys ... --> mark before it")
            inside = None
        elif inside is None and re.match(r"\| *Key *\| *Default *\|", line):
            problem(f"docs/config.md:{i + 1}: a table of keys outside the <!-- keys ... --> marks, "
                    "which no check keeps: give it a mark or take it out")
        m = MARK.match(line)
        if m:
            inside = i
            end = next((j for j in range(i + 1, len(lines)) if lines[j] == END or MARK.match(lines[j])), None)
            if end is None or lines[end] != END:
                problem(f"docs/config.md:{i + 1}: {line} has no {END} after it")
                continue
            keys = m.group(2).split() if m.group(2) else None
            marks.append((i, end, m.group(1), keys, m.group(3) or "What it does"))
    tabled = {prefix for _, _, prefix, keys, _ in marks if keys is None}
    listed = {}
    for _, _, prefix, keys, _ in marks:
        for key in keys or ():
            listed[prefix + "." + key] = prefix
    covered = {}

    def rows(node, prefix, keys):
        for child in node.children:
            if child.kind == "JsonObject" and child.path in tabled:
                continue
            if child.kind == "JsonObject" and not folded(child):
                yield from rows(child, prefix, keys)
                continue
            if keys is None and child.path in listed:
                continue
            if keys is not None and child.path not in keys:
                continue
            yield child

    out, at = [], 0
    for start, end, prefix, keys, column in marks:
        node = find(top, prefix)
        # a key outside the sections is a table of its one row
        alone = node is not None and node.kind != "JsonObject" and "." not in prefix
        if node is None or node.kind != "JsonObject" and not alone:
            problem(f"docs/config.md:{start + 1}: no section {prefix} in config/Config.qml")
            continue
        wanted = None
        if keys is not None:
            wanted = {prefix + "." + key for key in keys}
            for key in sorted(wanted):
                if find(top, key) is None:
                    problem(f"docs/config.md:{start + 1}: no setting {key} in config/Config.qml")
        table = [f"| Key | Default | {column} |", "|---|---|---|"]
        for row in [node] if alone else rows(node, prefix, wanted):
            if row.path in covered:
                problem(f"docs/config.md:{start + 1}: {row.path} is in the table at line {covered[row.path] + 1} too")
            covered[row.path] = start
            if not row.doc:
                problem(f"config/Config.qml:{row.line}: {row.path} has no comment over it for docs/config.md")
            name = row.path if alone else row.path[len(prefix) + 1:]
            table.append(f"| `{name}` | {code(json.dumps(row.value(), ensure_ascii=False))} | {cell(row.doc)} |")
        # (a blank line ends the table before the mark: a line that is not
        # blank would be read as one more row)
        out += lines[at:start + 1] + table + [""]
        at = end
    out += lines[at:]
    for path in sorted(FOLDED):
        node = find(top, path)
        if node is None or node.kind != "JsonObject":
            problem(f"tools/check-settings.py: FOLDED names {path}, which is no group in config/Config.qml")
        elif any(child.doc for child in node.children):
            problem(f"config/Config.qml:{node.line}: {path} is one row (FOLDED), so its keys take no comment")
    for section in top.children:
        if not any(path == section.path or path.startswith(section.path + ".") for path in covered):
            problem(f"docs/config.md: no table for the section {section.path} (<!-- keys {section.path} -->)")
            continue
        for leaf in section.leaves():
            parts = leaf.path.split(".")
            if not any(".".join(parts[:n]) in covered for n in range(1, len(parts) + 1)):
                problem(f"docs/config.md: {leaf.path} is in no table")
    return "\n".join(out)


# ---- all of it -------------------------------------------------------------------


def made(top):
    return {
        DEFAULTS: defaults_text(top),
        DOCS: doc_tables(top, DOCS.read_text()),
    }


def main():
    top = read_config()
    files = made(top)
    if "--write" in sys.argv and not problems:
        for path, text in files.items():
            if not path.exists() or path.read_text() != text:
                path.write_text(text)
                print(f"wrote {path.relative_to(root)}")
        # made again from what was written, it must come out the same
        files = made(top)
    stale = 0
    for path, text in files.items():
        if not path.exists() or path.read_text() != text:
            print(f"{path.relative_to(root)} is not made from config/Config.qml: run tools/check-settings.py --write")
            stale += 1
    check_aliases(top)
    fields = check_schema(top)
    for text in dict.fromkeys(problems):
        print(text)
    settings = sum(1 for _ in top.leaves())
    bad = len(dict.fromkeys(problems)) + stale
    print(f"{settings} settings, {fields} fields, {bad} differences")
    sys.exit(1 if bad else 0)


main()
