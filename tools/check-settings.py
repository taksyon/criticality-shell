#!/usr/bin/env python3
# tools/check-settings.py
"""Compare the settings window's schema with config/Config.qml.

Every key in Config.qml must have a field in modules/settings/Schema.qml
with the same default, and the other way round; and
assets/shell.default.json must hold exactly Config.qml's defaults. Exits 1
on a difference.

  check-settings.py --write   rewrite assets/shell.default.json from
                              Config.qml
"""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent


def norm(text):
    text = text.strip()
    if text == "({})":
        return {}
    try:
        return json.loads(text)
    except ValueError:
        return text


def config_keys():
    keys, stack = {}, []
    for line in (root / "config/Config.qml").read_text().splitlines():
        line = line.strip()
        m = re.match(r"property JsonObject (\w+): JsonObject \{", line)
        if m:
            stack.append(m.group(1))
            continue
        m = re.match(r"property [\w<>]+ (\w+): (.+)$", line)
        if m and stack:
            keys[".".join(stack + [m.group(1)])] = norm(m.group(2))
        elif line == "}" and stack:
            stack.pop()
    return keys


def default_at(text, i):
    """The JS literal starting at text[i]: a list, a string, or a bare word."""
    if text[i] == "[":
        depth, j, quote = 0, i, ""
        while True:
            c = text[j]
            if quote:
                if c == "\\":
                    j += 1
                elif c == quote:
                    quote = ""
            elif c == '"':
                quote = c
            elif c == "[":
                depth += 1
            elif c == "]":
                depth -= 1
                if depth == 0:
                    return text[i : j + 1]
            j += 1
    if text[i] == '"':
        return re.match(r'"(?:[^"\\]|\\.)*"', text[i:]).group(0)
    return re.match(r"[^,]+", text[i:]).group(0)


def schema_keys():
    text = (root / "modules/settings/Schema.qml").read_text()
    keys = {}
    # f("kind", "key", default, ...  or  xx("key", default, ...
    for m in re.finditer(r'\b(?:f\("\w+", |(?:sw|ck|sp|sl|tx|ls)\()"([\w.]+)", ', text):
        keys[m.group(1)] = norm(default_at(text, m.end()))
    return keys


def nested(keys):
    """{"a.b": 1} as {"a": {"b": 1}}, in Config.qml's order."""
    out = {}
    for key, value in keys.items():
        o = out
        parts = key.split(".")
        for part in parts[:-1]:
            o = o.setdefault(part, {})
        o[parts[-1]] = value
    return out


cfg, sch = config_keys(), schema_keys()
defaults = root / "assets/shell.default.json"
text = json.dumps(nested(cfg), indent=4, ensure_ascii=False) + "\n"
if "--write" in sys.argv:
    defaults.write_text(text)
    print(f"wrote {defaults.relative_to(root)}")
bad = 0
if not defaults.exists() or defaults.read_text() != text:
    print("assets/shell.default.json is not Config.qml's defaults: run with --write")
    bad += 1
for k in sorted(set(cfg) | set(sch)):
    if k not in sch:
        print(f"no field for {k}")
    elif k not in cfg:
        print(f"no such setting: {k}")
    elif cfg[k] != sch[k]:
        print(f"default differs for {k}: Config {cfg[k]!r}, Schema {sch[k]!r}")
    else:
        continue
    bad += 1
print(f"{len(cfg)} settings, {len(sch)} fields, {bad} differences")
sys.exit(1 if bad else 0)
