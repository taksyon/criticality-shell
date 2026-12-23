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
  docs/manual.md              the keys and defaults of the shell.json under
                              "<!-- defaults ... -->" (its comments are
                              written by hand and kept)

modules/settings/Schema.qml is the settings window's layout: a field for
every key, with its control, label and help, and no default (the window
takes those from assets/shell.default.json). This checks that every key
has one field of a kind that fits its type, and no field names a key that
is not there.

  check-settings.py           exit 1 on anything stale or missing
  check-settings.py --write   write the three files first, then check

A table's marker names the section it lists, "<!-- keys bar.clock -->",
and may name the keys it takes ("<!-- keys updates: collect purge -->";
the section's own table then leaves them out) or the heading of its third
column ("<!-- keys bar.status | What it shows -->"). A section's table
lists its keys in Config.qml's order, a group of keys inside it as dotted
names ("shapes.enabled"), unless the group has a table of its own; a group
with a comment of its own and none on its keys is one row, its default an
object (bar.sideSizes).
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
MANUAL = root / "docs/manual.md"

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
        if m and len(stack) > 1:
            parent = stack[-1]
            path = parent.path + "." + m.group(2)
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
    """Config.<section> is an alias of each section of the adapter."""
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
    return len(seen)


# ---- docs/config.md ------------------------------------------------------------

MARK = re.compile(r"^<!-- keys ([\w.]+)(?::([\w.\s]+?))?(?: \| (.+?))? -->$")
END = "<!-- /keys -->"


def code(text):
    """text as a code span in a table cell."""
    text = text.replace("|", "\\|")
    return f"`` {text} ``" if "`" in text else f"`{text}`"


def folded(node):
    """A group shown as one row: it has a comment and its keys have none."""
    return bool(node.doc) and not any(child.doc for child in node.children)


def doc_tables(top, text):
    """docs/config.md with its tables made again from Config.qml."""
    lines = text.split("\n")
    marks = []
    for i, line in enumerate(lines):
        m = MARK.match(line)
        if m:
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
        if node is None or node.kind != "JsonObject":
            problem(f"docs/config.md:{start + 1}: no section {prefix} in config/Config.qml")
            continue
        wanted = None
        if keys is not None:
            wanted = {prefix + "." + key for key in keys}
            for key in sorted(wanted):
                if find(top, key) is None:
                    problem(f"docs/config.md:{start + 1}: no setting {key} in config/Config.qml")
        table = [f"| Key | Default | {column} |", "|---|---|---|"]
        for row in rows(node, prefix, wanted):
            if row.path in covered:
                problem(f"docs/config.md:{start + 1}: {row.path} is in the table at line {covered[row.path] + 1} too")
            covered[row.path] = start
            if not row.doc:
                problem(f"config/Config.qml:{row.line}: {row.path} has no comment over it for docs/config.md")
            name = row.path[len(prefix) + 1:]
            table.append(f"| `{name}` | {code(json.dumps(row.value(), ensure_ascii=False))} | {row.doc} |")
        # (a blank line ends the table before the mark: a line that is not
        # blank would be read as one more row)
        out += lines[at:start + 1] + table + [""]
        at = end
    out += lines[at:]
    for section in top.children:
        if not any(path == section.path or path.startswith(section.path + ".") for path in covered):
            problem(f"docs/config.md: no table for the section {section.path} (<!-- keys {section.path} -->)")
            continue
        for leaf in section.leaves():
            parts = leaf.path.split(".")
            if not any(".".join(parts[:n]) in covered for n in range(1, len(parts) + 1)):
                problem(f"docs/config.md: {leaf.path} is in no table")
    return "\n".join(out)


# ---- docs/manual.md: the shell.json at its defaults -----------------------------


class Obj:
    """An object of the manual's JSONC: members [(key, key at, value at,
    value end, value)], and where its } is."""

    def __init__(self):
        self.members, self.close = [], 0

    def py(self):
        return {k: (v.py() if isinstance(v, Obj) else v) for k, _, _, _, v in self.members}


class Jsonc:
    def __init__(self, text):
        self.text, self.i = text, 0

    def space(self):
        t = self.text
        while self.i < len(t):
            if t[self.i] in " \t\r\n,":
                self.i += 1
            elif t.startswith("//", self.i):
                self.i = t.find("\n", self.i) if "\n" in t[self.i:] else len(t)
            else:
                return

    def value(self):
        self.space()
        t, i = self.text, self.i
        if t[i] == "{":
            obj = Obj()
            self.i += 1
            while True:
                self.space()
                if t[self.i] == "}":
                    obj.close = self.i
                    self.i += 1
                    return obj
                key_at = self.i
                key = self.value()
                self.space()
                assert t[self.i] == ":", f"':' expected at {self.i}"
                self.i += 1
                self.space()
                at = self.i
                v = self.value()
                obj.members.append((key, key_at, at, self.i, v))
        if t[i] == "[":
            out = []
            self.i += 1
            while True:
                self.space()
                if t[self.i] == "]":
                    self.i += 1
                    return out
                v = self.value()
                out.append(v.py() if isinstance(v, Obj) else v)
        if t[i] == '"':
            m = re.compile(r'"(?:[^"\\]|\\.)*"').match(t, i)
            self.i = m.end()
            return json.loads(m.group(0))
        m = re.compile(r"-?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?|true|false|null").match(t, i)
        assert m, f"a value expected at {i}: {t[i:i + 20]!r}"
        self.i = m.end()
        return json.loads(m.group(0))


def same(a, b):
    """Equal, and of the same JSON type (1 is not true)."""
    if isinstance(a, bool) or isinstance(b, bool):
        return type(a) is type(b) and a == b
    if isinstance(a, dict) and isinstance(b, dict):
        return list(a) == list(b) and all(same(a[k], b[k]) for k in a)
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return a == b
    return type(a) is type(b) and a == b


def jsonc_value(value, indent):
    """A value as the manual writes it: objects over lines, the rest inline."""
    if isinstance(value, dict) and value:
        inner = indent + "  "
        items = [f'{inner}"{k}": {jsonc_value(v, inner)}' for k, v in value.items()]
        return "{\n" + ",\n".join(items) + "\n" + indent + "}"
    return json.dumps(value, ensure_ascii=False)


def manual_block(top, text):
    """docs/manual.md with the keys and values of its defaults block made
    from Config.qml, the comments and layout kept."""
    m = re.search(r"^<!-- defaults[^\n]*-->\n```jsonc\n", text, re.M)
    if not m:
        problem("docs/manual.md: no <!-- defaults --> line over a ```jsonc block")
        return text
    start = m.end() - 1
    end = text.index("\n```", start)
    block = text[start:end + 1]
    try:
        tree = Jsonc(block).value()
    except (AssertionError, IndexError, ValueError) as e:
        problem(f"docs/manual.md: the defaults block is not JSONC: {e}")
        return text
    edits = []

    def line_of(i):
        return block.rfind("\n", 0, i) + 1, block.find("\n", i)

    def sync(node, obj, path):
        names = [c.name for c in node.children]
        for key, *_ in obj.members:
            if key not in names:
                problem(f"docs/manual.md: the defaults block has {path}{key}, which is no setting: take it out")
        have = {mem[0]: mem for mem in obj.members}
        for n, child in enumerate(node.children):
            mem = have.get(child.name)
            if mem is not None:
                _, _, at, stop, v = mem
                if child.kind == "JsonObject" and isinstance(v, Obj):
                    sync(child, v, path + child.name + ".")
                elif not same(v.py() if isinstance(v, Obj) else v, child.value()):
                    edits.append((at, stop, json.dumps(child.value(), ensure_ascii=False)))
                continue
            before = [have[c.name] for c in node.children[:n] if c.name in have]
            if before:
                prev = before[-1]
                line_start, line_end = line_of(prev[3])
                indent = re.match(r" *", block[line_start:]).group(0)
                if obj.close < line_end or line_end < 0:
                    # the object closes on this line: in it, after the key before
                    edits.append((prev[3], prev[3], f", \"{child.name}\": {json.dumps(child.value(), ensure_ascii=False)}"))
                    continue
                # after the last member of this object on that line
                last = [mem for mem in obj.members if line_start <= mem[3] <= line_end][-1]
                text_ = f'"{child.name}": {jsonc_value(child.value(), indent)}'
                if last is obj.members[-1]:
                    edits.append((last[3], last[3], ","))
                    edits.append((line_end, line_end, "\n" + indent + text_))
                else:
                    edits.append((line_end, line_end, "\n" + indent + text_ + ","))
            elif obj.members:
                first = obj.members[0]
                line_start, _ = line_of(first[1])
                indent = re.match(r" *", block[line_start:]).group(0)
                edits.append((first[1], first[1], f'"{child.name}": {jsonc_value(child.value(), indent)},\n' + indent))
            else:
                line_start, _ = line_of(obj.close)
                indent = re.match(r" *", block[line_start:]).group(0)
                edits.append((obj.close, obj.close, f' "{child.name}": {json.dumps(child.value(), ensure_ascii=False)} '))

    sync(top, tree, "")
    for at, stop, new in sorted(edits, key=lambda e: (e[0], e[1]), reverse=True):
        block = block[:at] + new + block[stop:]
    return text[:start] + block + text[end + 1:]


# ---- all of it -------------------------------------------------------------------


def made(top):
    return {
        DEFAULTS: defaults_text(top),
        DOCS: doc_tables(top, DOCS.read_text()),
        MANUAL: manual_block(top, MANUAL.read_text()),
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
