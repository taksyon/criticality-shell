#!/usr/bin/env python3
# modules/editor/python_docs.py
"""What Python itself says of a name of its standard library, for the
editor's hover card (plugin/src/pythondocs.h).

    python3 -I -S -B python_docs.py NAME        ("math.pi", "builtins.len")

It prints one JSON object: {"text": Markdown, "source": "Python 3.13, math",
"constant": true or false}, or {} for a name it does not know.

Only modules of the standard library are imported (sys.stdlib_module_names),
and never one that does something when it is (antigravity opens a browser).
-I and -S keep the folder it runs in, PYTHONPATH and every site package off
its path, so nothing of the user's project is ever run.
"""

import importlib
import inspect
import json
import re
import sys

# what importing them does, or prints
NEVER = {"antigravity", "this", "idlelib", "turtledemo", "turtle", "test", "__main__", "lib2to3", "tkinter", "site", "sitecustomize", "usercustomize"}
MOST = 1600


def find(name):
    """(the object, its module, the name within it), or None."""
    parts = name.split(".")
    if parts[0] in NEVER or parts[0] not in sys.stdlib_module_names or any(p.startswith("__main") for p in parts):
        return None
    module = importlib.import_module(parts[0])
    k = 1
    while k < len(parts) and not hasattr(module, parts[k]):
        try:
            module = importlib.import_module(".".join(parts[: k + 1]))
        except ImportError:
            return None
        k += 1
    thing = module
    for p in parts[k:]:
        try:
            thing = inspect.getattr_static(thing, p) if inspect.isclass(thing) else getattr(thing, p)
        except AttributeError:
            return None
        if isinstance(thing, (staticmethod, classmethod)):
            thing = thing.__func__
        if inspect.ismodule(thing):
            module = thing
    return thing, module, parts[k:]


def signature(thing, name):
    try:
        return name + str(inspect.signature(thing))
    except (ValueError, TypeError):
        return ""


def markdown(doc):
    """A docstring as Markdown: its paragraphs, and what is indented or a
    session (>>>) as written."""
    out, size, plain = [], 0, False
    for part in re.split(r"\n\s*\n", inspect.cleandoc(doc)):
        lines = part.split("\n")
        if any(ln.startswith((" ", "\t", ">>>", "...")) for ln in lines):
            session = ">>>" in part
            text = ("```python\n" if session else "```text\n") + part + "\n```"
            # (one block for what runs on after an empty line)
            if plain and not session and size + len(part) <= MOST:
                out[-1] = out[-1][:-4] + "\n\n" + part + "\n```"
                size += len(part)
                continue
            plain = not session
        else:
            plain = False
            # ``code`` is as written, and no letter of the rest is a mark
            text = "".join(
                "`" + p[2:-2] + "`" if k % 2 else re.sub(r"([\\`*_\[\]<>#|~])", r"\\\1", p)
                for k, p in enumerate(re.split(r"(``[^`]+``)", part))
            )
        if out and size + len(text) > MOST:
            out.append("…")
            break
        size += len(text)
        out.append(text)
    return "\n\n".join(out)


def main():
    found = find(sys.argv[1])
    if not found:
        return {}
    thing, module, inner = found
    name = sys.argv[1].removeprefix("builtins.")
    constant = False
    if inspect.ismodule(thing):
        head = "import " + thing.__name__
    elif inspect.isclass(thing):
        head = "class " + (signature(thing, name) or name)
    elif callable(thing) or inspect.isdatadescriptor(thing):
        head = signature(thing, name) or name
    else:
        value = repr(thing)
        constant = True
        head = "%s: %s = %s" % (name, type(thing).__name__, value if len(value) <= 160 else value[:160] + "…")
    # (a constant's docstring is its type's)
    doc = "" if constant else inspect.getdoc(thing) or ""
    # the first lines of some are the signature: said once
    if not constant and head in (name, "class " + name) and doc:
        first, _, rest = doc.partition("\n\n")
        if first.startswith(name.split(".")[-1] + "(") and len(first) < 400:
            head = first
            doc = rest
    where = module.__name__
    text = "```python\n" + head + "\n```"
    if doc:
        text += "\n\n" + markdown(doc)
    source = "Python %d.%d" % sys.version_info[:2]
    return {"text": text, "source": source if where == "builtins" else source + " · " + where, "constant": constant}


if __name__ == "__main__":
    # what a module prints as it is imported is not the answer
    out, sys.stdout = sys.stdout, sys.stderr
    try:
        said = main()
    except Exception:
        said = {}
    json.dump(said, out)
