# tools/rig/checks/check_editor_hover.py
"""The editor's hover card says what a word is, in each language: what the
language's server says (the real ones' answers, recorded in
hover/answers.json, given back by a stand-in), laid out alike whichever
server it is, and from the shell's own docs (assets/docs, python's own)
where the server says nothing or there is none: keywords, None and nullptr,
JavaScript and Qt's types in QML. The server is asked when it can answer;
the pointer can go onto the card, which scrolls; Ctrl+I and Vim's K bring it
at the cursor; the server that is missing is named once. pylsp is told
which Python the project's is, so that the libraries in its virtual
environment have cards too. A word in a card's
code has a card of its own over it, and so on (hover/nested.py)."""

import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "hover"))
import nested  # noqa: E402
from record import PROJECT, SAMPLES, place  # noqa: E402

from rig import REPO, static  # noqa: E402

RIG = {"group": "editor-hover", "timeout": 240, "config": {"editor": {"restore": False, "vim": False, "tree": False}}}

PANE = "Procedures.pane"
BUF = PANE + ".buffer"
EDIT = BUF + ".edit"
CARD = PANE + ".hoverCard"
SERVER = os.path.join(HERE, "hover", "server.py")
LOOK = """(function() {
    const c = %s;
    if (!c || !c.visible) return null;
    const out = {prose: [], code: [], html: [], source: c.source ?? '', waits: c.waits ?? '', note: c.note ?? '', w: c.width, h: c.height, x: c.x, y: c.y, longer: c.longer};
    const walk = it => {
        if (it.objectName === 'word') {
            out.prose.push(it.getText ? it.getText(0, it.length) : it.text);
        }
        if (it.objectName === 'wordCode') { out.code.push(it.written ?? it.text); out.html.push(it.text); }
        const kids = it.children || [];
        for (let i = 0; i < kids.length; i++) walk(kids[i]);
    };
    walk(c);
    return out;
})()""" % CARD


def _js(v):
    return json.dumps(v)


def _log(rig, lang):
    return os.path.join(rig.dir, "hover-%s.log" % lang)


def _asked(rig, lang):
    try:
        with open(_log(rig, lang)) as f:
            return f.read().split("\n")[:-1]
    except OSError:
        return []


def _open(rig, lang, server=True, options="", text=None):
    """The language's sample open in the editor, its server the stand-in
    (True), one that is not installed (False) or none ("")."""
    folder = os.path.join(rig.home, "hover", lang)
    name = SAMPLES[lang][0]
    path = os.path.join(folder, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    # (a project of its own, or its root is the home)
    os.makedirs(os.path.join(folder, ".git"), exist_ok=True)
    for n, t in [(name, text or SAMPLES[lang][1])] + ([PROJECT[lang]] if lang in PROJECT else []):
        with open(os.path.join(folder, n), "w") as f:
            f.write(t)
    if os.path.exists(_log(rig, lang)):
        os.remove(_log(rig, lang))
    command = "%s %s %s %s %s" % (sys.executable, SERVER, lang, _log(rig, lang), options) if server is True else "no-such-server-here" if server is False else ""
    rig.write_config({"editor": {"lsp": True, "servers": {lang: command}, "formatters": {lang: ""}}})
    rig.wait_probe("Config.editor.servers[%s] ?? null" % _js(lang), command, 10)
    if server is True:
        assert rig.probe("EditorTrust.trust(%s)" % _js(folder)) is True
    rig.ipc("editor", "open", path)
    rig.wait_probe("(%s?.doc.path ?? '') === %s && Procedures.windowOpen" % (BUF, _js(path)), True, 15)
    rig.wait_probe(BUF + ".doc.languageId", lang, 5)
    return path


def _connected(rig):
    rig.wait_probe(BUF + ".assist.connected", True, 15)


def _close(rig, lang):
    rig.probe("%s.closeHover()" % PANE)
    rig.probe("%s.closeBuffer(0, true)" % PANE)
    rig.probe("Procedures.servers.restart(%s)" % _js(lang))


def _ask(rig, pos, keyed=True, wait=True):
    """The card asked for at a place; what it shows once nothing more is
    waited for."""
    rig.probe("%s.closeHover()" % PANE)
    rig.probe("%s.hoverAt(%s, %d, %s)" % (PANE, BUF, pos, _js(keyed)))
    if not wait:
        return None
    return rig.wait_for(lambda: (lambda c: c if c and c["waits"] == "" else None)(rig.probe(LOOK)), 12, what="the hover card")


def _word(rig, lang, word):
    return _ask(rig, place(SAMPLES[lang][1], word))


def _tells(card, code, *prose):
    """The card's signature holds `code`, its words each of `prose`."""
    said = "\n".join(card["prose"])
    assert card["code"] and code in card["code"][0], "%r is not in the signature: %r" % (code, card)
    for p in prose:
        assert p in said, "%r is not in the words: %r" % (p, card)
    assert "```" not in said and "](" not in said and "###" not in said and "@param" not in said, "marks left in the words: %r" % said


def check_hover_python(rig):
    """pylsp's answers; None and math.pi, which it has nothing or the wrong
    thing for, from the shell and from python itself."""
    _open(rig, "python")
    try:
        _connected(rig)
        _tells(_word(rig, "python", "len"), "len(obj: Sized, /) -> int", "Return the number of items in a container.")
        _tells(_word(rig, "python", "enumerate"), "enumerate(iterable", "Return an enumerate object.")
        _tells(_word(rig, "python", "None"), "None", "no value")
        pi = _word(rig, "python", "pi")
        _tells(pi, "math.pi: float = 3.14159")
        assert "Convert a string" not in str(pi), "math.pi has the words of the type float: %r" % pi
        # (a signature with no words: python's own go under it)
        _tells(_word(rig, "python", "join"), "join(path", "Join two or more pathname components")
        assert "span" in _word(rig, "python", "len")["html"][0], "the signature has no colours"
    finally:
        _close(rig, "python")


LIBRARY = '''"""A library in the project's virtual environment."""


def scram(rods: int, fast: bool = True) -> str:
    """Drive every control rod in at once."""
    return "SCRAM %d" % rods
'''
USES = "import json\n\nfrom reactorlib import scram\n\nprint(json.dumps(scram(3)))\n"


def _python_project(rig, name, venv):
    """A Python project that uses a library, which is in its virtual
    environment (`venv`: the folder's name) or nowhere: its folder and file."""
    folder = os.path.join(rig.home, "hover", name)
    os.makedirs(os.path.join(folder, ".git"), exist_ok=True)
    if venv:
        lib = os.path.join(folder, venv, "lib", "python%d.%d" % sys.version_info[:2], "site-packages", "reactorlib")
        os.makedirs(lib, exist_ok=True)
        os.makedirs(os.path.join(folder, venv, "bin"), exist_ok=True)
        with open(os.path.join(folder, venv, "pyvenv.cfg"), "w") as f:
            f.write("home = %s\ninclude-system-site-packages = false\nversion = %d.%d.%d\n" % ((os.path.dirname(sys.executable),) + sys.version_info[:3]))
        if not os.path.exists(os.path.join(folder, venv, "bin", "python")):
            os.symlink(sys.executable, os.path.join(folder, venv, "bin", "python"))
        with open(os.path.join(lib, "__init__.py"), "w") as f:
            f.write(LIBRARY)
    path = os.path.join(folder, "main.py")
    with open(path, "w") as f:
        f.write(USES)
    return folder, path


def _python_with(rig, command, folder, path):
    rig.write_config({"editor": {"lsp": True, "servers": {"python": command}, "formatters": {"python": ""}}})
    rig.wait_probe("Config.editor.servers.python ?? null", command, 10)
    assert rig.probe("EditorTrust.trust(%s)" % _js(folder)) is True
    rig.ipc("editor", "open", path)
    rig.wait_probe("(%s?.doc.path ?? '') === %s && Procedures.windowOpen" % (BUF, _js(path)), True, 15)
    _connected(rig)


def check_pylsp_is_told_the_projects_python(rig):
    """pylsp looks names up in the Python it runs in, which has none of
    what a project installed: it is named the project's virtual environment
    (pylsp.plugins.jedi.environment), and with none in the project folder
    the python3 on PATH (plugin/src/serversetup.h). A stand-in by pylsp's
    name writes down what it was told."""
    stand_in = os.path.join(HERE, "hover", "pylsp")
    try:
        for name, venv in (("venv-dot", ".venv"), ("venv-plain", "venv"), ("venv-none", "")):
            folder, path = _python_project(rig, name, venv)
            log = os.path.join(rig.dir, "pylsp-%s.json" % name)
            _python_with(rig, "%s %s" % (stand_in, log), folder, path)
            with open(log) as f:
                told = json.load(f)
            env = (((told or {}).get("pylsp") or {}).get("plugins") or {}).get("jedi", {}).get("environment")
            if venv:
                assert env == os.path.join(folder, venv), "pylsp was not told of %s: %r" % (venv, told)
            else:
                assert env and os.path.basename(env) == "python3" and os.path.isabs(env), "pylsp was not told of the python3 on PATH: %r" % (told,)
            card = _ask(rig, USES.index("scram(3)") + 1)
            assert env in " ".join(card["prose"] + card["code"]), card
            rig.probe("%s.closeHover()" % PANE)
            rig.probe("%s.closeBuffer(0, true)" % PANE)
        # (a folder that only looks like one is not taken for one)
        folder, path = _python_project(rig, "venv-not", "")
        os.makedirs(os.path.join(folder, ".venv", "bin"))
        log = os.path.join(rig.dir, "pylsp-not.json")
        _python_with(rig, "%s %s" % (stand_in, log), folder, path)
        with open(log) as f:
            assert ".venv" not in json.dumps(json.load(f)), "a folder with no pyvenv.cfg was taken for an environment"
    finally:
        _close(rig, "python")


def check_a_library_of_the_virtual_environment_has_a_card(rig):
    """The real pylsp, where it is installed: a name imported from a
    library in the project's virtual environment has a card with its
    signature and its words, as one of the standard library has."""
    import shutil
    from rig import Skip
    if not shutil.which("pylsp"):
        raise Skip("no pylsp here")
    folder, path = _python_project(rig, "venv-real", ".venv")
    try:
        _python_with(rig, "pylsp", folder, path)
        _tells(_ask(rig, USES.index("dumps") + 1, keyed=False), "dumps(obj", "Serialize")
        _tells(_ask(rig, USES.index("scram(3)") + 1, keyed=False), "scram(rods: int, fast: bool=True) -> str", "Drive every control rod in at once.")
        _tells(_ask(rig, USES.index("scram") + 1, keyed=False), "scram(rods: int", "Drive every control rod")
        module = _ask(rig, USES.index("reactorlib") + 1, keyed=False)
        assert "A library in the project's virtual environment." in " ".join(module["prose"]), module
    finally:
        _close(rig, "python")


def check_hover_cpp(rig):
    """clangd's: the signature first, the header in the small print, no
    doxygen marks; nullptr and return from the shell."""
    _open(rig, "cpp")
    try:
        _connected(rig)
        sort = _word(rig, "cpp", "sort@main")
        _tells(sort, "inline void sort<", "Sort the elements of a sequence.", "An iterator.")
        assert sort["source"] == "<algorithm>", sort["source"]
        vector = _word(rig, "cpp", "vector@main")
        _tells(vector, "class vector<int", "A standard container")
        assert "requirements of a container, a reversible container" in "".join(vector["prose"]), "a sentence is broken where the source's line ended: %r" % vector["prose"]
        assert "@" not in "".join(vector["prose"]) and "<a href" not in "".join(vector["prose"]), vector["prose"]
        _tells(_word(rig, "cpp", "INT_MAX"), "#define INT_MAX", "2147483647")
        _tells(_word(rig, "cpp", "nullptr"), "nullptr", "null pointer constant", "Since C++11")
        _tells(_word(rig, "cpp", "return"), "return value;", "gives the value to its caller")
    finally:
        _close(rig, "cpp")


def check_hover_java(rig):
    """jdtls's (the editor's own server for Java): a method, a constant;
    a keyword from the shell."""
    _open(rig, "java")
    try:
        assert "jdtls" in rig.probe("Procedures.servers.builtInServers().java ?? ''"), "no server for Java in the table"
        _connected(rig)
        most = _word(rig, "java", "max")
        _tells(most, "int java.lang.Math.max(int a, int b)", "Returns the greater of two int values", "an argument.")
        assert most["source"].startswith("Java ") and "java.base" in most["source"], most["source"]
        assert "Source:" not in "".join(most["prose"])
        _tells(_word(rig, "java", "PI"), "double PI = 3.14159")
        _tells(_word(rig, "java", "synchronized"), "synchronized (lock)", "One thread at a time")
    finally:
        _close(rig, "java")


def check_hover_rust(rig):
    """rust-analyzer's: the module in the small print; match and i32,
    which it says nothing about, from the shell. A long one scrolls: by a
    page with the same key again, and round to the top."""
    _open(rig, "rust")
    try:
        _connected(rig)
        made = _word(rig, "rust", "with_capacity")
        _tells(made, "pub const fn with_capacity(capacity: usize) -> Self", "Constructs a new, empty")
        assert made["source"] == "alloc::vec::Vec", made["source"]
        _tells(_word(rig, "rust", "i32"), "i32", "The 32-bit signed integer type.")
        _tells(_word(rig, "rust", "match"), "match", "Control flow based on pattern matching.")
        assert "[RefCell]" not in str(_word(rig, "rust", "drop")["prose"]), "a link rust-analyzer could not follow is left as one"
        long = _word(rig, "rust", "Vec")
        assert long["longer"], "Vec's docs fit: %r" % long["h"]
        pos = place(SAMPLES["rust"][1], "Vec")
        seen = []
        for _ in range(12):
            rig.probe("%s.hoverAt(%s, %d, true)" % (PANE, BUF, pos))
            seen.append(rig.probe("root.find(%s, 'objectName', 'hoverText').contentY" % CARD))
            if seen[-1] == 0:
                break
        assert len(seen) > 1 and seen[0] > 0 and seen[-1] == 0 and seen[:-1] == sorted(seen[:-1]), "paging: %r" % seen
    finally:
        _close(rig, "rust")


def check_rust_links_lead_somewhere(rig):
    """rust-analyzer's links into the standard library's docs: it makes them
    from where a thing is written, so one in six led to no page (derive's
    to the Reference was .../core/macros/reference/attributes/derive.html).
    The card has them put right: every kind in hover/rust_links.json, the
    ones that were right left alone, and derive's on the card itself."""
    with open(os.path.join(HERE, "hover", "rust_links.json")) as f:
        links = json.load(f)["links"]
    given = sorted(links)
    _open(rig, "rust")
    try:
        _connected(rig)
        # (with a place on the page after it, which stays)
        got = rig.probe("%s.map(u => %s.assist.tidiedHover('See [the page](' + u + '#a-place) and <' + u + '>.', 'rust'))" % (json.dumps(given), BUF))
        wrong = [(u, g) for u, g in zip(given, got) if g != "See [the page](%s#a-place) and <%s>." % (links[u], links[u])]
        assert not wrong, "%d of %d links are not as rust_links.json has them, the first: %r" % (len(wrong), len(given), wrong[0])
        # (another language's are nobody's to change)
        other = "https://doc.rust-lang.org/stable/core/macros/reference/attributes/derive.html"
        assert other in rig.probe("%s.assist.tidiedHover(%s, 'python')" % (BUF, _js("[x](%s)" % other)))
        card = _word(rig, "rust", "derive")
        _tells(card, "macro derive", "Attribute macro used to apply derive macros.")
        text = rig.probe("%s.text" % CARD)
        assert "(https://doc.rust-lang.org/stable/reference/attributes/derive.html)" in text and "core/macros/reference" not in text, "derive's link on the card: %r" % text
        return "%d links, %d of them put right" % (len(given), sum(1 for u in given if links[u] != u))
    finally:
        _close(rig, "rust")


def check_hover_javascript(rig):
    """deno's; typeof and NaN's words from the shell."""
    _open(rig, "javascript")
    try:
        _connected(rig)
        _tells(_word(rig, "javascript", "map"), "Array<number>.map", "Calls a defined callback function", "thisArg")
        _tells(_word(rig, "javascript", "typeof"), "typeof value", "The kind of a value")
        _tells(_word(rig, "javascript", "NaN@isNaN"), "var NaN: number", "Not a number")
    finally:
        _close(rig, "javascript")


# language: (its server's words: the word, in the signature, in the words),
# (the shell's own, which the server says nothing of), places in the sample
# where a keyword is only a word: the text it is in, how far in
OTHERS = {
    "nix": (
        [("map", "builtins.map f list", "Apply the function"), ("true", "builtins.true", "Primitive value.")],
        [("let", "let name = value; in expression", "refer to each other"), ("inherit", "inherit (set) name;", "Copies names"), ("rec", "rec {", "refer to each other"),
         ("if@greeting", "if condition then a else b", "One of two values"), ("with@names", "with set; expression", "into scope"), ("or@names", "set.path or default", "missing"),
         ("assert", "assert condition; expression", "stops with an error")],
        [("with and let", 0), ("let ${", 0), ("on-if =", 3), ('"if"', 1)]),
    "lua": (
        [("print", "function print(...any)", "Receives any number of arguments"), ("format", "function string.format", "formatted version")],
        [("local", "local name = value", "only in its block"), ("for", "for i = first, last, step", "Counts from"), ("nil", "nil", "No value"), ("goto", "goto name", "Since Lua 5.2"), ("not", "not a", "count as true")],
        [("while in a", 0), ("repeat]]", 0)]),
    "go": (
        [("append", "func append(slice []Type", "appends elements"), ("Println", "func fmt.Println(", "default formats")],
        [("defer@raw", "defer call()", "when the function returns"), ("select", "select {", "several channel operations"), ("range", "range x", "Goes over"), ("go@error", "go call()", "goroutine"),
         ("package", "package name", "makes a program"), ("chan", "chan error", "hand each other values")],
        [("defer in a raw", 0)]),
    "shellscript": (
        [("export", "export [-fn]", "Set export attribute"), ("shift", "shift [n]", "Shift positional parameters.")],
        [("in@for f", "for name in words", "Comes before the words"), ("do", "do commands; done", "Begins the body"), ("done", "done", "Ends a loop"), ("-f", "-f path", "regular file"),
         ("-gt", "a -gt b", "greater"), ("IFS", "IFS=", "split text into words"), ("PATH", "PATH=folder", "looked for")],
        [("for and while", 0), ("if \"is it", 0), ("while in a heredoc", 0), ("or for\"", 3)]),
    "cmake": (
        [("add_library", "add_library(<name>", "Add a library to the project"), ("set", "set(<variable> <value>...", "Set a normal, cache, or environment variable")],
        [("IF", "if(condition)", "Runs the commands when"), ("AND", "a AND b", "True when both are"), ("foreach@IF", "foreach(item IN LISTS list)", "once for each item"),
         ("STATUS", "message(STATUS", "A line of news"), ("PRIVATE", "PRIVATE", "For the target itself"), ("WIN32", "WIN32", "building for Windows")],
        [("foreach in a", 0), ("if ${n}", 0)]),
    "csharp": (
        [("Add", "void List<int>.Add(int item)", "end of the System.Collections.Generic.List."), ("WriteLine", "void Console.WriteLine(string? value)", "standard output stream"),
         ("var", "List<int>", "strongly typed list")],
        [("foreach@list", "foreach (var item in items)", "once for each item"), ("record", "record Name(", "Since C# 9"), ("await", "await task", "until the task is done"), ("null", "null", "No object"),
         ("using", "using Namespace;", "namespace's types"), ("sealed", "sealed class Name", "no other can be made from")],
        [("foreach and string", 0), ("return {", 0), ("while\")", 0), ("if\")", 0), ("select =", 0)]),
    "vb": (
        [],
        [("Dim", "Dim name As Type", "Declares a variable"), ("Add", "List(Of T).Add(item As T)", "end of the List"), ("WriteLine", "Console.WriteLine(value As String)", "standard output"),
         ("Max", "Math.Max(val1 As ", "larger of two"), ("if@AppendLine", "If condition Then", "condition is true"), ("AndAlso", "a AndAlso b", "not worked out"), ("Nothing", "Nothing", "No object"),
         ("MsgBox", "Interaction.MsgBox(Prompt As Object", "dialog box"), ("Mid", "Strings.Mid(str As String, Start As Integer)", "all the characters"), ("vbCrLf", "Constants.vbCrLf", "linefeed"),
         ("StringBuilder", "StringBuilder", "mutable string"), ("CInt", "CInt(value)", "Converts to Integer")],
        [("For and Next", 0), ("While {", 0), ("If\"\" twice", 0), ("Then\" &", 0)]),
    "sql": (
        [],
        [("SELECT", "SELECT columns FROM table", "Reads rows"), ("count", "COUNT(*)", "How many rows"), ("coalesce", "COALESCE(a, b, ...)", "not NULL"), ("left@orders", "a LEFT JOIN b", "Every row of the left table"),
         ("IS", "a IS NULL", "which = cannot"), ("GROUP", "GROUP BY column", "Makes one row")],
        [("select in a", 0), ("from here", 0), ("left IS", 0)]),
}


def _others(rig, lang):
    theirs, own, plain = OTHERS[lang]
    text = SAMPLES[lang][1]
    wrong, count = [], 0
    # the server's words with it, the shell's own both with it and without
    for server in ([True] if theirs else []) + [""]:
        _open(rig, lang, server)
        try:
            if server is True:
                _connected(rig)
            for word, code, prose in own + (theirs if server is True else []):
                count += 1
                try:
                    # (gopls writes the channel's own type out)
                    _tells(_word(rig, lang, word), code if server is True or word != "chan" else "chan T", prose)
                except AssertionError as e:
                    wrong.append("%s, %s: %s" % (word, "with the server" if server is True else "no server", e))
            if server is True:
                continue
            for here, by in plain:
                _ask(rig, text.index(here) + by, wait=False)
                rig.settle(0.9)
                card = rig.probe(LOOK)
                if card is not None and (card["code"] or card["prose"]):
                    wrong.append("%r is only a word, and has docs: %r" % (here, card))
        finally:
            _close(rig, lang)
    assert not wrong, "\n".join(wrong)
    return "%d cards" % count


def check_hover_nix(rig):
    """nil's builtins, their type under the signature; keywords from the
    shell, not in a string or a comment, nor as a part of a name."""
    return _others(rig, "nix")


def check_hover_lua(rig):
    return _others(rig, "lua")


def check_hover_go(rig):
    """gopls's; keywords from the shell, under a type gopls writes out."""
    return _others(rig, "go")


def check_hover_shell(rig):
    """bash-language-server's help pages laid out as prose and a table;
    the words of a loop, tests and variables from the shell, and only where
    they are the shell's (echo if, a here document)."""
    out = _others(rig, "shellscript")
    _open(rig, "shellscript")
    try:
        _connected(rig)
        card = _word(rig, "shellscript", "export")
        assert len(card["code"]) == 2 and "refer to shell functions" in card["code"][1], "the options are not a table of their own: %r" % card
        assert "Marks each NAME" in "".join(card["prose"]), card
    finally:
        _close(rig, "shellscript")
    return out


def check_hover_cmake(rig):
    """neocmakelsp's (the editor's own server for CMake), its manual's
    markup read; keywords, conditions and variables from the shell."""
    assert "neocmakelsp" in rig.probe("Procedures.servers.builtInServers().cmake ?? ''"), "the server in the table"
    out = _others(rig, "cmake")
    _open(rig, "cmake")
    try:
        _connected(rig)
        for word in ("project", "add_library", "set", "message"):
            said = "".join(_word(rig, "cmake", word)["prose"])
            assert not re.search(r"(^|\s)\.\. ", said) and "^^^" not in said and ":command:" not in said and "``" not in said, "%s has marks of the manual's: %r" % (word, said)
    finally:
        _close(rig, "cmake")
    return out


def check_hover_csharp(rig):
    """csharp-ls's; the language's words from the shell, those that are
    words only in some places (record, select) only there; and .NET's own
    docs with no server."""
    out = _others(rig, "csharp")
    _open(rig, "csharp", "")
    try:
        _tells(_word(rig, "csharp", "Add"), "List<T>.Add(T item)", "end of the List")
        write = _word(rig, "csharp", "WriteLine")
        _tells(write, "Console.WriteLine(string value)", "more forms")
        assert write["source"] == ".NET, System", write["source"]
        _tells(_word(rig, "csharp", "Delay"), "Task.Delay(int millisecondsDelay)", "Returns:")
    finally:
        _close(rig, "csharp")
    return out


def check_hover_vb(rig):
    """No server: the words in any case, .NET's types and members as Visual
    Basic writes them, and its own functions."""
    return _others(rig, "vb")


def check_hover_sql(rig):
    """No server: in any case, a function only when called, a column's name
    never."""
    return _others(rig, "sql")


# (the word, in the signature, in the words, the source): what qmlls says
# is a type's first sentence, and "" for the rest
QML = [
    ("Rectangle", "Rectangle : Item", "Paints a filled rectangle", "QtQuick"),
    ("width", "width : real", "position and size", "Qt 6"),
    ("rgba", "rgba(real red, real green, real blue, real alpha)", "Returns a color", "Qt 6"),
    ("fill@anchors", "anchors.fill : Item", "Anchors", "Item"),
    ("qsTr", "qsTr(string sourceText", "translated version", "Qt 6"),
    ("max", "Math.max(...values: number[]): number", "Returns the larger", "JavaScript"),
    ("PI", "Math.PI: number", "ratio of the circumference", "JavaScript"),
    ("horizontalAlignment", "horizontalAlignment : enumeration", "alignment of the text", "Text"),
    ("AlignHCenter", "Text.AlignHCenter", "A value of horizontalAlignment", "Text"),
    ("fillWidth", "Layout.fillWidth : bool", "as wide as possible", "Layout"),
    ("onTextChanged", "text : string", "Called each time text changes.", "Text"),
    ("onTriggered", "triggered()", "emitted when the Timer times out", "Timer"),
    ("interval", "interval : int", "in milliseconds", "Timer"),
    ("log", "console.log(...data: any[]): void", "to the log", "JavaScript"),
    ("stringify", "JSON.stringify(value: any", "Converts a JavaScript value", "JavaScript"),
    ("map@JSON", "Array.map<U>", "Calls a defined callback function", "JavaScript"),
    ("width@JSON", "width : real", "position and size", "Qt 6"),
    ("parseInt", "parseInt(string: string", "Converts a string to an integer", "JavaScript"),
    ("split", "String.split(", "Split a string into substrings", "JavaScript"),
    ("Map", "new Map()", "", "JavaScript"),
    ("typeof", "typeof value", "The kind of a value", "JavaScript"),
    ("undefined", "undefined", "No value", "JavaScript"),
    ("forceActiveFocus", "void forceActiveFocus()", "Forces active focus on the item", "Item"),
    ("count", "property int count: 0", "", "this file"),
]


def _qml(rig, server):
    _open(rig, "qml", server)
    try:
        if server is True:
            _connected(rig)
        wrong = []
        for word, code, prose, source in QML:
            try:
                card = _word(rig, "qml", word)
                _tells(card, code, prose)
                assert source in card["source"], "the source is %r" % card["source"]
            except AssertionError as e:
                wrong.append("%s: %s" % (word, e))
        assert not wrong, "\n".join(wrong)
        # a word in a comment is only a word
        at = SAMPLES["qml"][1].index("width and Math")
        _ask(rig, at, wait=False)
        rig.settle(1.2)
        card = rig.probe(LOOK)
        assert card is None or not card["code"] and not card["prose"], "a comment's word has docs: %r" % card
        # what QML's engine lacks is said (it has flat or not: asked of it)
        has = rig.probe("typeof [].flat === 'function'")
        flat = "".join(_word(rig, "qml", "flat")["prose"])
        assert ("Not in QML" in flat) == (not has), "[].flat is %s here, the card says %r" % ("there" if has else "not there", flat)
    finally:
        _close(rig, "qml")
    return "%d words" % len(QML)


def check_hover_qml_with_qmlls(rig):
    """JavaScript's built-ins, Qt's types, properties, signals and values
    in a QML file, over what qmlls says."""
    return _qml(rig, True)


def check_hover_qml_with_no_server(rig):
    return _qml(rig, "")


def check_hover_without_a_server(rig):
    """No server installed: the shell's own docs and python's; the missing
    server named with where it is had, once, and again only to a key's
    asking for what nothing here knows."""
    rig.probe("%s && 'hinted' in %s ? (%s.hinted = []) : null" % (PANE, PANE, PANE))
    # (what a user's project could put in the way is not run)
    folder = os.path.join(rig.home, "hover", "python")
    os.makedirs(folder, exist_ok=True)
    ran = os.path.join(rig.dir, "ran-the-users-module")
    trap = os.path.join(folder, "math.py")
    with open(trap, "w") as f:
        f.write("open(%r, 'w')\n" % ran)
    with open(os.path.join(folder, "collections.py"), "w") as f:
        f.write("open(%r, 'w')\n" % ran)
    _open(rig, "python", False)
    try:
        first = _word(rig, "python", "len")
        _tells(first, "len(obj, /)", "Return the number of items in a container.")
        assert first["source"].startswith("Python 3"), first["source"]
        assert "no-such-server-here" in first["note"] and "isn't installed" in first["note"], first["note"]
        second = _word(rig, "python", "sqrt")
        _tells(second, "math.sqrt(x, /)", "Return the square root of x.")
        assert second["note"] == "", "named twice: %r" % second["note"]
        _tells(_word(rig, "python", "split"), "str.split(", "Return a list of the substrings")
        _tells(_word(rig, "python", "OrderedDict"), "collections.OrderedDict", "remembers insertion order")
        _tells(_word(rig, "python", "join"), "os.path.join(a, *p)", "Join two or more pathname components")
        assert not os.path.exists(ran), "a module of the user's folder was run"
        # a name of the file's own: the card has only who would know
        own = _ask(rig, SAMPLES["python"][1].index("s = "))
        assert not own["code"] and "isn't installed" in own["note"], own
    finally:
        os.remove(trap)
        os.remove(os.path.join(folder, "collections.py"))
        _close(rig, "python")
    _open(rig, "java", False)
    try:
        card = _word(rig, "java", "synchronized")
        _tells(card, "synchronized (lock)", "One thread at a time")
        # (a command of the user's own is not in the packages' table)
        assert "nixpkgs" not in card["note"], card["note"]
        rig.write_config({"editor": {"servers": {"java": "jdtls"}}})
        rig.wait_probe("Procedures.servers.packageFor('java')", lambda t: "nixpkgs: jdt-language-server" in t, 5)
    finally:
        _close(rig, "java")


def check_hover_waits_for_the_server(rig):
    """Asked while the server starts, then while it reads the project and
    says null: the shell's words at once with what is waited for, and the
    server's when it can say them, with no second asking."""
    _open(rig, "rust", True, "--slow 1.5 --busy 1.5")
    try:
        _ask(rig, place(SAMPLES["rust"][1], "i32"), wait=False)
        early = rig.wait_for(lambda: rig.probe(LOOK), 3, what="a card before the server is up")
        assert early["waits"] != "", "nothing is said of the wait: %r" % early
        _ask(rig, place(SAMPLES["rust"][1], "with_capacity"), wait=False)
        rig.wait_for(lambda: "Indexing" in (rig.probe(LOOK) or {}).get("waits", ""), 6, what="the server's progress on the card")
        card = rig.wait_for(lambda: (lambda c: c if c and c["waits"] == "" else None)(rig.probe(LOOK)), 8, what="the server's words")
        _tells(card, "pub const fn with_capacity", "Constructs a new, empty")
        asked = _asked(rig, "rust")
        assert "with_capacity null" in asked and asked[-1] == "with_capacity said", asked
    finally:
        _close(rig, "rust")


def check_hover_does_not_wait_for_a_slow_server(rig):
    """A server that has long been ready and takes its time over a hover:
    python's own docs, and the shell's, are on the card meanwhile, with who
    is still asked; what the server says then takes their place."""
    # (longer than any wait here: it says nothing)
    _open(rig, "python", True, "--hold 60")
    try:
        _connected(rig)
        # past the first seconds, in which a server counts as still reading
        rig.settle(5.5)
        for word, code, prose in (("len", "len(obj, /)", "Return the number of items in a container."), ("pi", "math.pi: float = 3.14159", "")):
            _ask(rig, place(SAMPLES["python"][1], word), wait=False)
            card = rig.wait_for(lambda: (lambda c: c if c and c["code"] else None)(rig.probe(LOOK)), 6, what="python's own docs of %s" % word)
            _tells(card, code, prose)
            assert card["waits"].startswith("asking "), "nothing is said of the wait: %r" % card
        asked = _asked(rig, "python")
        assert asked == ["len said", "pi said"], asked
    finally:
        _close(rig, "python")
    _open(rig, "python", True, "--hold 4")
    try:
        _connected(rig)
        rig.settle(5.5)
        start = time.monotonic()
        _ask(rig, place(SAMPLES["python"][1], "len"), wait=False)
        card = rig.wait_for(lambda: (lambda c: c if c and c["code"] else None)(rig.probe(LOOK)), 6, what="docs before the server's")
        assert card["waits"] != "" or time.monotonic() - start > 4, "the card is done before the server answered: %r" % card
        card = rig.wait_for(lambda: (lambda c: c if c and c["waits"] == "" else None)(rig.probe(LOOK)), 8, what="the server's words")
        _tells(card, "len(obj: Sized, /) -> int", "Return the number of items in a container.")
    finally:
        _close(rig, "python")


def _screen(rig, pos):
    """The middle of the character at `pos`, on the screen."""
    rect = rig.wait_for(lambda: next((w["rect"] for w in rig.windows() if w["title"] == "Procedures"), None), 5, what="the window")
    x, y = rig.probe("(function() { const r = %s.positionToRectangle(%d), n = %s.positionToRectangle(%d); const p = %s.mapToItem(null, (r.x + n.x) / 2, r.y + r.height / 2); return [p.x, p.y]; })()" % (EDIT, pos, EDIT, pos + 1, EDIT))
    return rect[0] + x, rect[1] + y


def check_hover_by_pointer_and_keys(rig):
    """The pointer resting on a word brings the card, which stays while the
    pointer goes onto it, is scrolled by the wheel there and goes when it
    leaves; a word left before the answer brings none. Ctrl+I at a word's
    end, and Vim's K, bring it at the cursor, and do not take the keys."""
    text = SAMPLES["rust"][1]
    _open(rig, "rust")
    try:
        _connected(rig)
        x, y = _screen(rig, place(text, "Vec") + 1)
        rig.click(x, y)
        rig.move(x + 2, y)
        card = rig.wait_for(lambda: rig.probe(LOOK), 5, what="the card for the pointer")
        _tells(card, "pub struct Vec")
        # onto the card, straight, and there longer than it waits to go
        left, top, _, _ = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
        cx, cy = rig.probe("(function() { const p = %s.mapToItem(null, 60, %s.height / 2); return [p.x, p.y]; })()" % (CARD, CARD))
        rig.move(left + cx, top + cy)
        rig.settle(1.4)
        still = rig.probe(LOOK)
        assert still and still["code"] == card["code"], "on the card, it is %r" % still
        rig.wheel(3)
        rig.wait_for(lambda: rig.probe("root.find(%s, 'objectName', 'hoverText').contentY" % CARD) > 0, 3, what="the card scrolled by the wheel")
        assert rig.probe("%s.flick.contentY" % BUF) == 0, "the text scrolled under the card"
        # off it, to the last line
        rig.move(*_screen(rig, len(text) - 2))
        rig.wait_for(lambda: rig.probe(LOOK) is None, 4, what="the card gone")

        # the keys: at the word's end
        end = place(text, "drop") + 4
        rig.probe("%s.cursorPosition = %d" % (EDIT, end))
        rig.key("ctrl+i")
        _tells(rig.wait_for(lambda: rig.probe(LOOK), 5, what="Ctrl+I's card"), "pub const fn drop<T>(_x: T)")
        rig.key("Escape")
        rig.wait_for(lambda: rig.probe(LOOK) is None, 3, what="Escape putting the card away")
        assert rig.probe("Procedures.windowOpen") is True
        # a letter with the card up is typed, and puts it away
        rig.key("ctrl+i")
        rig.wait_for(lambda: rig.probe(LOOK), 5, what="the card again")
        rig.key("x")
        rig.wait_probe(EDIT + ".text", text[:end] + "x" + text[end:], 3)
        rig.wait_for(lambda: rig.probe(LOOK) is None, 3, what="typing putting the card away")
        rig.key("ctrl+z")
        rig.wait_probe(EDIT + ".text", text, 3)

        rig.write_config({"editor": {"vim": True}})
        rig.wait_probe(BUF + ".vim !== null", True, 5)
        rig.probe("%s.cursorPosition = %d" % (EDIT, place(text, "drop")))
        # (typed: wtype reads the name of a key as a small letter)
        rig.type("K")
        _tells(rig.wait_for(lambda: rig.probe(LOOK), 5, what="K's card"), "pub const fn drop<T>(_x: T)")
        assert rig.probe(EDIT + ".text") == text, "K was typed"
    finally:
        rig.write_config({"editor": {"vim": False}})
        _close(rig, "rust")


STACK = PANE + ".hoverStack"


def _card(n):
    """The hover card `n` up (0: the first) as an expression."""
    return "%s.cardAt(%d)" % (STACK, n)


def _said(rig, n):
    """What card `n` says, or None: {code, prose, source}."""
    return rig.probe("""(function() {
        const c = %s, out = {code: [], prose: [], source: c?.source ?? '', waits: c?.waits ?? ''};
        if (!c || !c.visible) return null;
        const walk = it => {
            if (it.objectName === 'word') out.prose.push(it.getText(0, it.length));
            if (it.objectName === 'wordCode') out.code.push(it.written);
            for (const k of it.children ?? []) walk(k);
        };
        walk(c);
        return out;
    })()""" % _card(n))


def _on_card(rig, n, word, nth=0, part="wordCode"):
    """The middle of the `nth` place a word has in card `n`'s code (or its
    prose), on the screen."""
    at = rig.probe("""(function() {
        const hits = [];
        const walk = it => {
            if (it.objectName === '%s') {
                const t = it.getText(0, it.length), re = new RegExp('\\\\b%s\\\\b', 'g');
                for (let m; (m = re.exec(t));) {
                    const a = it.positionToRectangle(m.index), z = it.positionToRectangle(m.index + m[0].length);
                    hits.push(it.mapToItem(null, (a.x + (z.y === a.y ? z.x : a.x + 8)) / 2, a.y + a.height / 2));
                }
            }
            for (const k of it.children ?? []) walk(k);
        };
        walk(%s);
        const p = hits[%d];
        return p ? [p.x, p.y] : null;
    })()""" % (part, word, _card(n), nth))
    assert at, "no %s on card %d: %r" % (word, n, _said(rig, n))
    rect = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
    return rect[0] + at[0], rect[1] + at[1]


def _rest(rig, at):
    """The pointer brought to a place and left there."""
    rig.move(at[0] - 3, at[1] + 1)
    rig.settle(0.05)
    rig.move(*at)


def _depth(rig, n, what, timeout=4):
    return rig.wait_for(lambda: rig.probe(STACK + ".depth") == n and (n == 0 or rig.probe(_card(n) + " !== null")), timeout, what=what)


def _nested(rig):
    """The two files of hover/nested.py open on its server; its log."""
    folder = os.path.join(rig.home, "nested")
    os.makedirs(os.path.join(folder, ".git"), exist_ok=True)
    for name, text in nested.FILES.items():
        with open(os.path.join(folder, name), "w") as f:
            f.write(text)
    log = os.path.join(rig.dir, "nested.log")
    if os.path.exists(log):
        os.remove(log)
    rig.write_config({"editor": {"lsp": True, "servers": {"cpp": "%s %s %s" % (sys.executable, os.path.join(HERE, "hover", "nested.py"), log)}, "formatters": {"cpp": ""}}})
    rig.wait_probe("(Config.editor.servers.cpp ?? '').includes('nested.py')", True, 10)
    assert rig.probe("EditorTrust.trust(%s)" % _js(folder)) is True
    rig.ipc("editor", "open", os.path.join(folder, "main.cpp"))
    rig.wait_probe("(%s?.doc.path ?? '') === %s && Procedures.windowOpen" % (BUF, _js(os.path.join(folder, "main.cpp"))), True, 15)
    _connected(rig)
    rig.settle(0.5)

    def told():
        with open(log) as f:
            return f.read().split("\n")[:-1]
    return folder, told


def check_a_word_on_the_card_has_a_card(rig):
    """The pointer resting on a type in a card's signature brings a card
    that says what that is, over the first, and a word on that one another;
    the word is asked about where the name the card is of is declared, in
    the declaration and nowhere else, in a file opened on the server for it.
    The cards stay while the pointer is on the topmost, those over the one it
    goes back to go, Escape takes the topmost first; with the pointer off
    them all go, and the file is closed on the server."""
    folder, told = _nested(rig)
    mark = rig.mark()
    try:
        off = _screen(rig, len(nested.MAIN) - 2)
        nowhere = (off[0] + 900, off[1] + 500)
        make = _screen(rig, nested.MAIN.index("make(") + 1)
        declared = nested.HEADER.count("\n", 0, nested.HEADER.index("Pump make"))
        rig.click(*off)

        def first():
            _rest(rig, make)
            return rig.wait_for(lambda: _said(rig, 0), 5, what="the first card")

        _tells(first(), "Pump make(const Core &core, int many)", "Takes the pump out")
        _rest(rig, _on_card(rig, 0, "Core"))
        _depth(rig, 1, "a card for Core")
        _tells(_said(rig, 1), "struct Core {", "What the rods go in.")
        assert told()[-3:] == ["where main.cpp:5 make", "open core.h", "what core.h:%d Core" % declared], told()
        rig.shot("hover-nested-1")
        # a word in that one's code: a field's type, from the struct's body
        _rest(rig, _on_card(rig, 1, "Pump"))
        _depth(rig, 2, "a card for Pump")
        _tells(_said(rig, 2), "struct Pump {", "Moves the water.")
        body = nested.HEADER.count("\n", 0, nested.HEADER.index("Pump pump;"))
        assert told()[-2:] == ["where core.h:%d Core" % declared, "what core.h:%d Pump" % body], told()
        # a keyword, from the shell's own docs
        _rest(rig, _on_card(rig, 2, "int"))
        _depth(rig, 3, "a card for int")
        _tells(_said(rig, 3), "int", "signed integer")
        rig.settle(0.3)
        rig.shot("hover-nested-3")
        # longer than a card waits to go: they are all there
        rig.settle(1.2)
        assert rig.probe(STACK + ".depth") == 3 and _said(rig, 0), "the cards under it went"
        for n in range(1, 4):
            x, y, w, h, pw, ph = rig.probe("(c => { const p = c.mapToItem(%s, 0, 0); return [p.x, p.y, c.width, c.height, %s.width, %s.height]; })(%s)" % (STACK, STACK, STACK, _card(n)))
            assert x >= 0 and y >= 0 and x + w <= pw + 1 and y + h <= ph + 1, "card %d is off the page: %r" % (n, (x, y, w, h, pw, ph))
        # Escape: one at a time, the rest there to be read till the pointer
        # moves, and what then lies under it not asked about
        for n in (2, 1, 0):
            rig.key("Escape")
            _depth(rig, n, "Escape putting away card %d" % (n + 1), 2)
        rig.settle(1)
        assert _said(rig, 0) and rig.probe(STACK + ".depth") == 0, "after Escape: %r" % rig.probe(STACK + ".depth")
        rig.move(*nowhere)
        rig.wait_for(lambda: _said(rig, 0) is None, 4, what="the first gone, the pointer off it")

        # back on the first card, clear of the word: the one over it goes
        first()
        _rest(rig, _on_card(rig, 0, "Core"))
        _depth(rig, 1, "the card for Core again")
        _rest(rig, _on_card(rig, 1, "Pump"))
        _depth(rig, 2, "the card for Pump again")
        rig.move(*_on_card(rig, 0, "Takes", part="word"))
        if rig.probe(STACK + ".level()") != 0:
            # (a card lies there: the far corner of the first)
            x, y = rig.probe("(c => { const p = c.mapToItem(null, c.width - 6, 6); return [p.x, p.y]; })(%s)" % _card(0))
            rect = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
            rig.move(rect[0] + x, rect[1] + y)
        rig.wait_probe(STACK + ".level()", 0, 2)
        _depth(rig, 0, "the cards over the first going", 3)
        assert _said(rig, 0), "the first went with them"
        # off them all, and the file is not kept open
        rig.move(*off)
        rig.wait_for(lambda: _said(rig, 0) is None, 4, what="the cards gone")
        rig.wait_for(lambda: told().count("close core.h") == told().count("open core.h") > 0, 3, what="core.h closed on the server (%r)" % told())

        # opened in a tab while a card has it open: once at a time
        first()
        _rest(rig, _on_card(rig, 0, "Core"))
        _depth(rig, 1, "the card for Core")
        rig.ipc("editor", "open", os.path.join(folder, "core.h"))
        rig.wait_probe(BUF + ".doc.path", os.path.join(folder, "core.h"), 5)
        rig.wait_for(lambda: told()[-1] == "open core.h", 5, what="core.h open for its tab (%r)" % told()[-3:])
        assert _said(rig, 0) is None and not [t for t in told() if t.startswith("again")], told()
        # and with its tab open, its own text is what is asked about
        rig.probe("%s.select(0)" % PANE)
        rig.wait_probe(BUF + ".name", "main.cpp", 5)
        rig.move(*off)
        opened = told().count("open core.h")
        first()
        _rest(rig, _on_card(rig, 0, "Core"))
        _depth(rig, 1, "the card for Core, from the tab's text")
        assert told().count("open core.h") == opened and not [t for t in told() if t.startswith("again")], told()
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(p => { p.closeHover(); while (p.buffers.length) p.closeBuffer(0, true); return true; })(%s)" % PANE)
        rig.probe("Procedures.servers.restart('cpp')")


def check_a_card_that_waits_says_when_it_no_longer_does(rig):
    """A card over the card that has the shell's own words and waits for the
    server's: it stops saying so when a word on it is asked about, which
    takes the question's place, and when the server ends unanswered."""
    _nested(rig)
    do = os.path.join(rig.dir, "nested.log.int")
    try:
        off = _screen(rig, len(nested.MAIN) - 2)
        make = _screen(rig, nested.MAIN.index("make(") + 1)
        rig.click(*off)
        # (past the first seconds, in which a server counts as still reading)
        rig.settle(5)
        for what in ("hold", "die"):
            with open(do, "w") as f:
                f.write(what)
            _rest(rig, make)
            rig.wait_for(lambda: _said(rig, 0), 5, what="the first card")
            _rest(rig, _on_card(rig, 0, "int"))
            _depth(rig, 1, "a card for int")
            card = _said(rig, 1)
            assert card["waits"].startswith("asking "), "nothing is said of the wait: %r" % card
            if what == "hold":
                x, y = rig.probe("(c => { const p = c.mapToItem(null, c.width / 2, c.height / 2); return [p.x, p.y]; })(%s)" % _card(1))
                rect = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
                rig.move(rect[0] + x, rect[1] + y)
                rig.wait_probe(STACK + ".level()", 1, 3)
                rig.probe("(s => { s.rested(1, {code: 'Rod x', pos: 1, lang: 'cpp', kind: 'inline', plain: false}, s.cardAt(1), Qt.rect(20, 10, 20, 12)); return 1; })(%s)" % STACK)
            rig.wait_for(lambda: (_said(rig, 1) or {}).get("waits") == "", 6, what="the card to say it waits no more (%s: %r)" % (what, _said(rig, 1)))
            _tells(_said(rig, 1), "int", "signed integer")
            rig.move(*off)
            rig.wait_for(lambda: _said(rig, 0) is None, 4, what="the cards gone")
    finally:
        os.remove(do)
        rig.probe("(p => { p.closeHover(); while (p.buffers.length) p.closeBuffer(0, true); return true; })(%s)" % PANE)
        rig.probe("Procedures.servers.restart('cpp')")


def check_a_word_not_known_for_sure_has_none(rig):
    """A word the declaration has twice, of two kinds the card does not tell
    apart, one that is not in it, and the name the card is of bring no card
    and are not asked about; inline code in the words is held to the same,
    and has the shell's own docs."""
    _, told = _nested(rig)
    try:
        off = _screen(rig, len(nested.MAIN) - 2)
        rig.click(*off)
        # by the key: the first card stays, whatever the pointer does
        end = nested.MAIN.index("mix(")
        rig.probe("%s.cursorPosition = %d" % (EDIT, end))
        rig.key("ctrl+i")
        _tells(rig.wait_for(lambda: _said(rig, 0), 5, what="Ctrl+I's card"), "void mix(Kind, Kind)")
        for word in ("Kind", "mix"):
            _rest(rig, _on_card(rig, 0, word))
            rig.settle(1.4)
            assert rig.probe(STACK + ".depth") == 0, "%s has a card: %r" % (word, _said(rig, 1))
        assert not [t for t in told() if t.startswith("what") and t.endswith("Kind")], told()
        assert "where main.cpp:6 mix" in told(), "it was not looked for: %r" % told()
        rig.key("Escape")
        rig.wait_for(lambda: _said(rig, 0) is None, 3, what="Escape")

        rig.probe("%s.cursorPosition = %d" % (EDIT, nested.MAIN.index("make(")))
        rig.key("ctrl+i")
        rig.wait_for(lambda: _said(rig, 0), 5, what="make's card")
        _rest(rig, _on_card(rig, 0, "Rod", part="word"))
        rig.settle(1.4)
        assert rig.probe(STACK + ".depth") == 0, "a word that is not in the declaration has a card: %r" % _said(rig, 1)
        # (the words themselves are no code)
        _rest(rig, _on_card(rig, 0, "or", part="word"))
        rig.settle(1.2)
        assert rig.probe(STACK + ".depth") == 0, "a word of the prose has a card: %r" % _said(rig, 1)
        _rest(rig, _on_card(rig, 0, "nullptr", part="word"))
        _depth(rig, 1, "a card for nullptr")
        _tells(_said(rig, 1), "nullptr", "null pointer constant")
        _rest(rig, _on_card(rig, 0, "Core", part="word"))
        rig.wait_for(lambda: "struct Core" in "".join((_said(rig, 1) or {}).get("code", [])), 4, what="a card for the parameter's type")
        # off both, over no text: the one over it goes, the key's stays
        rig.move(off[0] + 900, off[1] + 500)
        _depth(rig, 0, "the card over it gone", 3)
        rig.settle(0.8)
        assert _said(rig, 0), "the key's card went with the pointer"
    finally:
        rig.probe("(p => { p.closeHover(); while (p.buffers.length) p.closeBuffer(0, true); return true; })(%s)" % PANE)
        rig.probe("Procedures.servers.restart('cpp')")


def check_a_word_on_the_shells_own_card(rig):
    """With no server: a type on a card of Qt's docs, a primitive on one of
    Rust's words (the stand-in, which can't say where a name is declared)."""
    _open(rig, "qml", "")
    try:
        _word(rig, "qml", "Rectangle")
        _rest(rig, _on_card(rig, 0, "Item"))
        _depth(rig, 1, "a card for Item")
        _tells(_said(rig, 1), "Item : QtObject", "visual")
    finally:
        _close(rig, "qml")
    _open(rig, "rust")
    try:
        _connected(rig)
        _word(rig, "rust", "with_capacity")
        _rest(rig, _on_card(rig, 0, "usize"))
        _depth(rig, 1, "a card for usize")
        _tells(_said(rig, 1), "usize", "pointer-sized")
        # its own words name another: scrolled under it, that one goes
        rig.probe("root.find(%s, 'objectName', 'hoverText').contentY = 4" % CARD)
        _depth(rig, 0, "the card over a scrolled one gone", 2)
    finally:
        _close(rig, "rust")


LINK_AT = """(function() {
    const c = %s;
    let hit = null;
    const walk = it => {
        if (hit || !it || it.visible === false) return;
        if (it.linkAt)
            for (let y = 2; y < it.height && !hit; y += 4)
                for (let x = 1; x < it.width && !hit; x += 4)
                    if (it.linkAt(x, y) === %s) { const p = it.mapToItem(null, x + 3, y + 2); hit = [p.x, p.y]; }
        const kids = it.children || [];
        for (let i = 0; i < kids.length; i++) walk(kids[i]);
    };
    walk(c);
    return hit;
})()"""


def check_links_on_the_card(rig):
    """A click on a link: a web address opens in the browser, from the words,
    from code and from a fault's words alike; a file that is there opens in a
    tab, at its line, relative or whole, and its folder starts nothing; a
    folder is gone to. A server's own commands, a mail address and a program
    are never run."""
    folder = os.path.join(rig.home, "links")
    os.makedirs(os.path.join(folder, "sub"), exist_ok=True)
    os.makedirs(os.path.join(folder, ".git"), exist_ok=True)
    path, other, tool = (os.path.join(folder, n) for n in ("a.py", "sub/b.py", "sub/run.sh"))
    ran = os.path.join(folder, "ran")
    for f, t in ((path, "import os\nprint(os)\n"), (other, "1\n2\n3\n4\n"), (tool, "#!/bin/sh\ntouch %s\n" % ran)):
        with open(f, "w") as out:
            out.write(t)
    os.chmod(tool, 0o755)
    words = "\n".join([
        "```python",
        "see(https://code.example/z?a=1&b=2)  # https://code.example/y.",
        "```",
        "A [web](https://web.example/x) page, `https://ticks.example/k` and https://bare.example/y. Then [file](file://%s#L3)," % other,
        "[rel](sub/b.py#L2), sub/b.py:4 and [tool](file://%s)." % tool,
        "[run](command:foo?x), [mail](mailto:a@b.example), [vs](vscode://file/x), [folder](file://%s/sub)." % folder,
    ])
    fault = "too many <args> & more\nsee https://fault.example/lints#many for why"
    show = "(p => { const b = p.buffers.find(x => x.path === %s); p.select(p.buffers.indexOf(b)); p.closeHover(); p.hoverBuffer = b; p.hoverPos = 8; p.hoverKeyed = true; p.present(b, 8, {text: %s, markdown: true, source: '', waits: ''}); p.hoverCard.faults = [{severity: 2, message: %s, source: 'lint', code: 'x'}]; return true; })(%s)" % (
        _js(path), _js(words), _js(fault), PANE)
    rig.write_config({"editor": {"lsp": False}})
    mark = rig.mark()
    try:
        rig.ipc("editor", "open", path)
        rig.wait_probe("(%s?.doc.path ?? '') === %s && Procedures.windowOpen" % (BUF, _js(path)), True, 15)
        rig.settle(1)
        rect = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
        rig.click(rect[0] + rect[2] // 2, rect[1] + rect[3] * 3 // 4)

        def click(link):
            rig.probe(show)
            at = rig.wait_for(lambda: rig.probe(LINK_AT % (CARD, _js(link))), 5, what="the link " + link)
            rig.settle(0.2)
            at = rig.probe(LINK_AT % (CARD, _js(link)))
            before = len(rig.stub_calls())
            rig.click(rect[0] + at[0], rect[1] + at[1])
            return before

        said = rig.probe(show) and rig.wait_for(lambda: rig.probe("root.find(%s, 'objectName', 'faultWords')?.linked" % CARD), 3, what="the fault's words")
        assert "&lt;args&gt; &amp; more" in said, said
        if os.environ.get("RIG_KEEP_SHOTS") == "1":
            rig.settle(0.5)
            rig.shot("hover-links")
        for url in ("https://web.example/x", "https://ticks.example/k", "https://bare.example/y", "https://code.example/z?a=1&b=2", "https://code.example/y", "https://fault.example/lints#many"):
            n = click(url)
            rig.wait_for(lambda: len(rig.stub_calls()) > n, 5, what=url + " opened")
            got = rig.stub_calls()[n:]
            assert [(c["cmd"], c["args"]) for c in got] == [("xdg-open", [url])], got
            rig.wait_for(lambda: rig.probe(LOOK) is None, 3, what="the card gone")
        for link, line in (("file://%s#L3" % other, 2), ("file://%s#L2" % other, 1), ("file://%s#L4" % other, 3)):
            n = click(link)
            rig.wait_probe("[%s.path, %s.line]" % (BUF, BUF), [other, line], 5)
            assert rig.stub_calls()[n:] == []
        # a program is read into a tab, not run
        n = click("file://" + tool)
        rig.wait_probe(BUF + ".path", tool, 5)
        for link in ("command:foo?x", "mailto:a@b.example", "vscode://file/x"):
            n = click(link)
            rig.settle(0.5)
            assert rig.probe(LOOK) is not None and rig.probe(BUF + ".path") == path, "%s did something" % link
            assert rig.stub_calls()[n:] == [], rig.stub_calls()[n:]
        n = click("file://%s/sub" % folder)
        rig.wait_probe("Procedures.root", folder + "/sub", 5)
        assert rig.stub_calls()[n:] == [] and not os.path.exists(ran), "a link ran something"
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(p => { p.closeHover(); while (p.buffers.length) p.closeBuffer(0, true); p.treeShown = false; return true; })(%s)" % PANE)
        rig.write_config({"editor": {"lsp": True}})


def check_hover_card_fits_a_small_window(rig):
    """In a small window, at text scale 1 and 1.2: the card is within the
    page, clear of the line it is about, its bar in its right margin. A link
    in it to a place in a file is followed."""
    text = SAMPLES["rust"][1]
    _open(rig, "rust")
    try:
        _connected(rig)
        rig.swaymsg('[title="^Procedures$"] floating enable')
        for scale in (1.0, 1.2):
            rig.probe("Config.appearance.fontScale = %r" % scale)
            rig.settle(0.5)
            rig.swaymsg('[title="^Procedures$"] resize set 620 460')
            rig.wait_probe(PANE + ".width < 640", True, 5)
            for word in ("HashMap@main", "Vec", "drop"):
                _word(rig, "rust", word)
                rig.settle(0.3)
                got = rig.probe("""(function() {
                    const c = %s, e = %s, r = e.positionToRectangle(%d), at = e.mapToItem(c.parent, r.x, r.y), f = root.find(c, 'objectName', 'hoverText');
                    const bar = c.children.find(k => k.orientation === Qt.Vertical && k.position !== undefined);
                    return {x: c.x, y: c.y, w: c.width, h: c.height, pw: c.parent.width, ph: c.parent.height, top: at.y, bottom: at.y + r.height, longer: c.longer, bar: bar ? bar.x : -1, words: f.contentItem.children[0].width, room: f.width};
                })()""" % (CARD, EDIT, place(text, word)))
                rig.shot("small-%s-%s" % (scale, word))
                assert got["x"] >= 0 and got["y"] >= 0 and got["x"] + got["w"] <= got["pw"] + 1 and got["y"] + got["h"] <= got["ph"] + 1, "off the page: %r" % got
                assert got["y"] + got["h"] <= got["top"] + 1 or got["y"] >= got["bottom"] - 1, "over its own word: %r" % got
                assert got["words"] <= got["room"] + 1, "wider than the card: %r" % got
                assert not got["longer"] or got["bar"] > got["w"] - 20 * scale, "the bar is over the words: %r" % got
        # a link to the third line of the project's file
        toml = os.path.join(rig.home, "hover", "rust", "Cargo.toml")
        rig.probe("%s.showHover(%s, %s.hoverPos, {text: %s, markdown: true, source: '', waits: '', word: 'x'})" % (PANE, BUF, PANE, _js("[here](file://%s#3)" % toml)))
        rig.settle(0.3)
        x, y = rig.probe("(function() { const w = root.find(%s, 'objectName', 'word'), r = w.positionToRectangle(2), p = w.mapToItem(null, r.x, r.y + r.height / 2); return [p.x, p.y]; })()" % CARD)
        left, top, _, _ = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
        rig.click(left + x, top + y)
        rig.wait_probe(BUF + ".doc.path", toml, 5)
        rig.wait_probe("%s.text.substring(0, %s.cursorPosition).split('\\n').length" % (EDIT, EDIT), 3, 3)
        rig.probe("%s.closeBuffer(1, true)" % PANE)
    finally:
        rig.probe("Config.appearance.fontScale = 1")
        rig.swaymsg('[title="^Procedures$"] floating disable')
        _close(rig, "rust")


@static
def check_docs_tables_are_whole():
    """Every line of assets/docs/*.tsv has its five fields, each table its
    licence, and python_docs.py answers for the standard library alone."""
    folder = os.path.join(REPO, "assets", "docs")
    counts = {}
    for name in sorted(n for n in os.listdir(folder) if n.endswith(".tsv")):
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            lines = f.read().split("\n")
        assert lines[0] == "# assets/docs/" + name and ("icense" in "".join(lines[:4]) or name == "words.tsv"), lines[:4]
        rows = [ln for ln in lines if ln and not ln.startswith("#")]
        bad = [ln[:80] for ln in rows if ln.count("\t") != 4]
        assert not bad, "%s: %r" % (name, bad[:3])
        if name == "words.tsv":
            tongues = {"c", "cpp", "java", "js", "python", "qml", "nix", "lua", "go", "sh", "cmake", "sql", "cs", "vb", "rust"}
            strange = [ln[:60] for ln in rows if not set(ln.split(":")[0].split(",")) <= tongues]
            assert not strange, "words of no language the editor asks for: %r" % strange[:3]
            keys = ["%s:%s" % (tongue, ln.split("\t")[0].split(":", 1)[1]) for ln in rows for tongue in ln.split(":")[0].split(",")]
            twice = sorted(k for k in set(keys) if keys.count(k) > 1)
            assert not twice, "said twice: %r" % twice
        counts[name] = len(rows)
    size = sum(os.path.getsize(os.path.join(folder, n)) for n in os.listdir(folder))
    assert size < 3200000, "assets/docs is %d bytes" % size

    def python(name):
        done = subprocess.run([sys.executable, "-I", "-S", "-B", os.path.join(REPO, "modules/editor/python_docs.py"), name], cwd="/", capture_output=True, text=True, timeout=20, check=True)
        return json.loads(done.stdout)

    assert python("math.pi")["constant"] is True
    assert "Return the number of items" in python("builtins.len")["text"]
    for name in ("antigravity", "this", "PIL.Image", "no.such.name", "json.__main__"):
        assert python(name) == {}, "%s was looked up" % name
    return ", ".join("%s %d" % c for c in counts.items()) + ", %d KB" % (size // 1000)


# one still being written
UNCLOSED = """macro_rules! open {
    ($x:expr) => { $x };

fn main() {
    let a = 3 + 4;
}
"""
MACROS = """// hover the parts
#[macro_export]
macro_rules! maxi {
    // one: itself
    ($x:expr) => { $x };
    ($first:expr, $($rest:ident),+ $(,)?) => {{
        let a = $first;
        let b = $crate::maxi!($($rest),+);
        println!("a $( b )+ => {}", a);
        if a > b { a } else { b }
    }};
    [$( [$($deep:tt)*] )&&*] => ( $( $($deep)* )* );
}

macro_rules! vec { () => { 1 }; }
macro_rules! tight { ($t:expr$(, $u:ty)?) => { $t }; }

fn main() {
    let a = 3 + 4;
    let same = a != 7;
    println!("{}", maxi!(1, 2));
    let v = vec!();
    assert_eq!(v, 1);
    match a { _ => {} }
}
"""


def check_the_parts_of_a_rust_macro(rig):
    """Inside a macro_rules! rust-analyzer says nothing, so the shell does:
    macro_rules itself, a fragment and what it takes, a metavariable where
    it is put in, $crate, a repetition from any of its marks (its
    separator and operator read right), the arrow and the brackets; a
    standard macro and the keywords in there too. Outside of one the same
    marks say nothing, after one not closed yet either, and a macro the
    file makes itself is not std's."""
    at = lambda s, off=0, of="": MACROS.index(s, MACROS.index(of) if of else 0) + off
    mark = rig.mark()
    # (none is there for the marks: what a card says, or None)
    def says(pos):
        rig.probe("%s.closeHover()" % PANE)
        rig.probe("%s.hoverAt(%s, %d, false)" % (PANE, BUF, pos))
        rig.settle(0.35)
        return rig.probe(LOOK)

    def tells(pos, code, *words):
        card = rig.wait_for(lambda: says(pos), 8, what="a card for %r" % MACROS[pos:pos + 12])
        said = " ".join(" ".join(card["prose"]).split())
        assert any(code in c for c in card["code"]), "%r: %r" % (MACROS[pos:pos + 12], card)
        for w in words:
            assert w in said, "%r says %r, not %r" % (MACROS[pos:pos + 12], said, w)
        assert card["source"] == "Rust", card["source"]
        return said

    _open(rig, "rust", "", text=MACROS)
    try:
        # (off the text: a word under the pointer has a card too)
        x, y, w, h = next(w["rect"] for w in rig.windows() if w["title"] == "Procedures")
        rig.move(x + w - 3, y + h - 3)
        rig.settle(0.6)
        tells(at("macro_export"), "#[macro_export]", "public")
        tells(at("macro_rules"), "macro_rules! name {", "the first whose pattern fits")
        for off in (0, 2, 3, 5):
            tells(at("$x:expr", off), "$x:expr", "Takes an expression")
        tells(at("{ $x }", 2), "$x:expr", "Put in here", "Takes an expression")
        rest = tells(at("$rest:ident"), "$rest:ident", "taken in a repetition", "Takes an identifier")
        assert "deep)" not in rest, rest
        assert "repetition" not in tells(at("ident),+"), "$rest:ident", "Takes an identifier")
        tells(at("$rest", of="$crate"), "$rest:ident", "Put in here", "taken in a repetition")
        tells(at("$deep)*", of="=> ( "), "$deep:tt", "2 deep", "token tree")
        for off in (0, 1, 13, 14, 15):
            tells(at("$($rest:ident),+", off), "$($rest:ident),+", "one time or more", "With , between")
        tells(at("$($rest),+", 9), "$($rest),+", "one time or more")
        tells(at("$(,)?", 4), "$(,)?", "A comma, or none")
        tells(at("$( [", 0), "$( [$($deep:tt)*] )&&*", "any number of times", "With && between")
        tells(at("$( $(", 0), "$( $($deep)* )*", "any number of times")
        tells(at("=>"), "(pattern) =>", "before it")
        tells(at("=> {{", 3), "=> {", "a second pair is needed")
        tells(at("($x:expr)"), "(pattern) =>", "are not part of it")
        tells(at("$crate"), "$crate::", "defined in")
        tells(at("println"), "macro_rules! println {", "standard output")
        tells(at("let a"), "let", "Bind a value to a variable")
        tells(at("assert_eq"), "macro_rules! assert_eq {", "equal to each other")
        # a repetition begun right after a fragment
        for off in (0, 3, 6):
            tells(at("$t:expr$(", off), "$t:expr", "Takes an expression")
        tells(at("$(, $u"), "$(, $u:ty)?", "once, or not at all")
        rig.shot("hover-macro")
        # an inner { is a block, and what is in a string or a comment, and
        # the same marks outside of a macro, are nothing
        for pos in (at("{{", 1), at("$( b )"), at("+ 4"), at("=> {} }"), at("one: itself"), at("!= 7"), at("vec!()"), at("same")):
            assert says(pos) is None, "%r: %r" % (MACROS[pos:pos + 12], says(pos))
        rig.probe("(%s.doc.replaceRange(0, %d, %s), 1)" % (BUF, len(MACROS), _js(UNCLOSED)))
        rig.wait_probe(EDIT + ".text === " + _js(UNCLOSED), True, 3)
        tells(UNCLOSED.index("$x:expr"), "$x:expr", "Takes an expression")
        for s in ("() {", "{\n    let", "+ 4", "}\n"):
            pos = UNCLOSED.rindex(s)
            assert says(pos) is None, "%r after a macro not closed: %r" % (s, says(pos))
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _close(rig, "rust")
