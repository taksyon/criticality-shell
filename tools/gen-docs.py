#!/usr/bin/env python3
# tools/gen-docs.py
"""Build assets/docs/*.tsv, the words the editor's hover card has of its
own for what a language server says nothing about (plugin/src/worddocs.h).

    tools/gen-docs.py qml QCH_DIR > assets/docs/qml.tsv
    tools/gen-docs.py js TYPESCRIPT_LIB_DIR > assets/docs/js.tsv
    tools/gen-docs.py rust RUST_LIBRARY_DIR > assets/docs/rust.tsv
    tools/gen-docs.py dotnet DOTNET_REF_DIR > assets/docs/dotnet.tsv

QCH_DIR holds the .qch files of Qt's documentation (the qtqml, qtqmlcore,
qtqmlmodels, qtqmlworkerscript, qtqmlxmllistmodel, qtquick,
qtquickcontrols and qtquickdialogs archives of a Qt release).
TYPESCRIPT_LIB_DIR holds TypeScript's lib.es*.d.ts (nixpkgs: typescript).
RUST_LIBRARY_DIR is a toolchain's lib/rustlib/src/rust/library (the
rust-src component). DOTNET_REF_DIR is a .NET SDK's
packs/Microsoft.NETCore.App.Ref/VERSION/ref/netVERSION, which has the
reference documentation as XML.

Each entry keeps the start of the source's own text (its first paragraphs,
one short example, a table of values), not the whole page, so the tables
stay small. assets/docs/README.md has where each comes from and its
licence. words.tsv, beside them, is written by hand.

Output, UTF-8, one line each, after lines of `#`:
    <key>\\t<kind>\\t<of>\\t<signature>\\t<Markdown>
key: a name, or owner.name. kind: type, value (a value type, a keyword or a
constant), property, attached, signal, method, enum. of: for a QML type
"module:base", for a JavaScript one the type its members are under, for a
.NET one its namespace and, after a colon, how many more forms it has, else
the version of the language that has it ("" from the start). In signature
and Markdown a newline is \\n and a backslash \\\\. Markdown of "=" is the line
before's.
"""

import html
import re
import sqlite3
import sys
import zlib
from html.parser import HTMLParser
from pathlib import Path

# the letters of prose an entry keeps, and the lines of its one example
LEAD = 560
CODE_LINES = 12
ROWS = 16


def field(s):
    return s.replace("\\", "\\\\").replace("\t", "    ").replace("\n", "\\n")


def entry(key, kind, of, signature, doc):
    return "\t".join((key, kind, of, field(signature.strip()), field(doc.strip())))


def lead(md, most=LEAD):
    """The start of a Markdown text: whole paragraphs while they fit (one
    at least), at most one example, and nothing from its first heading on."""
    out, size, code = [], 0, False
    for part in re.split(r"\n\s*\n(?=(?:[^`]|`(?!``)|```[\s\S]*?```)*$)", md.strip()):
        part = part.strip("\n")
        if not part.strip():
            continue
        if part.startswith("#"):
            break
        if part.startswith("```"):
            if code or part.count("\n") - 1 > CODE_LINES or size > most:
                # an example left out takes the "for example:" before it too
                if out and out[-1].endswith(":"):
                    out.pop()
                if size > most:
                    break
                continue
            code = True
            out.append(part)
            continue
        if out and size + len(part) > most:
            break
        out.append(part)
        size += len(part)
    if out and out[-1].endswith(":") and len(out) > 1:
        out.pop()
    return "\n\n".join(out)


# ---- QML ---------------------------------------------------------------------

BLOCKS = {"p", "ul", "ol", "table", "pre", "h2", "h3", "h4", "div"}


class ToMarkdown(HTMLParser):
    """qdoc's HTML as Markdown: paragraphs, code, lists, tables of values
    (a list here), emphasis. Links are their words."""

    def __init__(self):
        super().__init__()
        self.out = []
        self.words = ""
        self.pre = self.cell = None
        self.skip = 0
        self.lists = 0
        self.row = []
        self.rows = 0
        self.head = False

    def flush(self):
        words = re.sub(r"[ \t\n\xa0]+", " ", self.words).strip()
        self.words = ""
        return words

    def paragraph(self):
        words = self.flush()
        if words:
            self.out.append(("* " if self.lists else "") + words)

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag in ("svg", "style", "script"):
            self.skip += 1
        elif tag == "pre":
            self.paragraph()
            self.pre = ""
        elif self.pre is not None:
            return
        elif tag in ("p", "h2", "h3", "h4", "li") and self.cell is None:
            self.paragraph()
            if tag in ("h2", "h3", "h4"):
                self.words = "#### "
        elif tag in ("ul", "ol"):
            self.paragraph()
            self.lists += 1
        elif tag == "tr":
            self.row, self.head = [], False
        elif tag in ("td", "th"):
            self.paragraph()
            self.cell = True
            self.head = self.head or tag == "th"
        elif tag == "code":
            self.words += "`"
        elif tag == "b":
            self.words += "**"
        elif tag == "i":
            self.words += "*"
        elif tag == "br":
            self.words += " "
        elif tag == "img":
            self.words += ""

    def handle_endtag(self, tag):
        if tag in ("svg", "style", "script"):
            self.skip = max(0, self.skip - 1)
        elif tag == "pre" and self.pre is not None:
            lines = [ln.rstrip() for ln in self.pre.strip("\n").split("\n")]
            pad = min((len(ln) - len(ln.lstrip()) for ln in lines if ln.strip()), default=0)
            self.out.append("```qml\n" + "\n".join(ln[pad:] for ln in lines) + "\n```")
            self.pre = None
        elif self.pre is not None:
            return
        elif tag in ("p", "li", "h2", "h3", "h4") and self.cell is None:
            self.paragraph()
        elif tag in ("ul", "ol"):
            self.paragraph()
            self.lists = max(0, self.lists - 1)
        elif tag in ("td", "th"):
            self.row.append(self.flush())
            self.cell = None
        elif tag == "tr":
            row = [c for c in self.row if c]
            # (a picture or an example with its caption is no value)
            if row and row[0].startswith("`") and not self.head and self.rows < ROWS:
                self.rows += 1
                said = " ".join(row[1:]).lstrip("- ")
                self.out.append("* " + row[0] + (": " + said if said else ""))
        elif tag == "code":
            self.words += "`"
        elif tag == "b":
            self.words = self.words.rstrip() + "** "
        elif tag == "i":
            self.words += "*"

    def handle_data(self, data):
        if self.skip:
            return
        if self.pre is not None:
            self.pre += data
        else:
            # (a letter Markdown would take for a mark)
            self.words += data if self.words.count("`") % 2 else re.sub(r"([\\*_\[\]])", r"\\\1", data)


def markdown(fragment):
    p = ToMarkdown()
    p.feed(re.sub(r"<!--.*?-->", "", fragment, flags=re.S))
    p.paragraph()
    out = []
    for part in p.out:
        if part.startswith("**See also"):
            continue
        # one list, not a paragraph each
        if part.startswith("* ") and out and out[-1].split("\n")[-1].startswith("* "):
            out[-1] += "\n" + part
        else:
            out.append(part)
    return "\n\n".join(out)


def bare(fragment):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]*>", "", fragment))).strip()


MEMBER = re.compile(r'<h3 class="fn qml-member qml-([a-z-]+)[^"]*"[^>]*id="([^"]+)"[^>]*>(.*?)</h3>', re.S)
KINDS = {"property": "property", "attached-property": "attached", "signal": "signal", "attached-signal": "attached",
         "signal-handler": "signal", "method": "method", "attached-method": "attached"}
# the archives read: what a QML file most often imports
QCH = ["qtqml", "qtquick", "qtqmlmodels", "qtqmlcore", "qtqmlworkerscript", "qtqmlxmllistmodel", "qtquickcontrols", "qtquickdialogs"]
JS_OBJECTS = {"Date", "Number", "XMLHttpRequest"}


def qml(folder):
    lines = []
    version = ""
    for name in QCH:
        db = sqlite3.connect("file:%s?mode=ro&immutable=1" % (Path(folder) / (name + ".qch")), uri=True)
        pages = db.execute("select f.Name, f.Title, d.Data from FileNameTable f join FileDataTable d on f.FileId = d.Id where f.Name like 'qml-%' order by f.Name")
        for page, title, data in pages:
            if re.search(r"-(members|obsolete)\.html$", page):
                continue
            title = html.unescape(title)
            m = re.match(r"(\S+) QML (Value )?Type\b", title)
            js = re.match(r"The (\w+) JavaScript Object", title)
            if not m and not (js and js.group(1) in JS_OBJECTS):
                continue
            text = zlib.decompress(data[4:]).decode()
            version = version or (re.search(r"Qt (6\.\d+)", title) or [None, ""])[1]
            owner = (m or js).group(1)
            module = re.search(r"import ([A-Z][\w.]*)", text.split("<h2", 1)[0].replace("\xa0", " "))
            module = module.group(1) if module else ""
            base = re.search(r"Inherits:</td>.*?<a [^>]*>([\w.]+)</a>", text, re.S)
            brief = re.search(r"-brief -->\s*<p>(.*?)(?:<a href=\"#details\">|</p>)", text, re.S)
            details = re.search(r"-description -->(.*?)<!-- @@@", text, re.S)
            said = markdown(brief.group(1)) if brief else ""
            more = markdown(re.sub(r'<h2 id="details">.*?</h2>', "", details.group(1), flags=re.S)) if details else ""
            doc = lead((said + "\n\n" + more).strip())
            if js:
                # (JavaScript's own part is js.tsv's: here is what Qt adds)
                if owner == "XMLHttpRequest":
                    lines.append(entry(owner, "type", "QtQml:", owner, lead(more or said)))
            else:
                value = bool(m.group(2))
                lines.append(entry(owner, "value" if value else "type", module + ":" + (base.group(1) if base else ""), owner, doc))
            # each member's heading(s), and the words after them up to the
            # next member's mark (a group of properties shares them)
            for block in re.split(r"<!-- \$\$\$", text)[1:]:
                heads = list(MEMBER.finditer(block))
                if not heads:
                    continue
                body = lead(markdown(block[heads[-1].end():].split("<!-- @@@", 1)[0]))
                for h in heads:
                    kind = KINDS.get(h.group(1))
                    member = re.sub(r"-(?:attached-)?(?:prop|method|signal|signal-handler)(?:-\d+)?$", "", h.group(2))
                    if not kind or not re.fullmatch(r"[\w.]+", member):
                        continue
                    member = re.sub(r"^%s\." % re.escape(owner), "", member)
                    since = re.search(r"\[since ([^\]]+)\]", bare(h.group(3)))
                    sig = re.sub(r"\s*\[since [^\]]+\]\s*", " ", bare(h.group(3))).strip()
                    if sig.endswith(" [attached]"):
                        kind, sig = "attached", sig[:-len(" [attached]")]
                    lines.append(entry(owner + "." + member, kind, since.group(1) if since else "", sig, body))
    head = ["# assets/docs/qml.tsv", "# Made by tools/gen-docs.py from the documentation of Qt %s: Copyright The Qt Company Ltd," % version,
            "# GNU Free Documentation License 1.3 (README.md here). Excerpts: the start of each text."]
    seen, out = set(), []
    for ln in lines:
        k = tuple(ln.split("\t")[:3])
        # (overloads: the first one's words, every one's signature)
        if k in seen:
            i = next(i for i, o in enumerate(out) if tuple(o.split("\t")[:3]) == k)
            old, new = out[i].split("\t"), ln.split("\t")
            if new[3] not in old[3].split("\\n") and old[3].count("\\n") < 3:
                old[3] += "\\n" + new[3]
                out[i] = "\t".join(old)
            continue
        seen.add(k)
        out.append(ln)
    # a group of properties shares its words: said once
    last = ""
    for i, ln in enumerate(out):
        rest, _, doc = ln.rpartition("\t")
        if doc and doc == last:
            out[i] = rest + "\t="
        last = doc
    return head + out


# ---- JavaScript --------------------------------------------------------------

TYPED = {"Int8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array", "Int32Array", "Uint32Array", "Float32Array", "Float64Array", "BigInt64Array", "BigUint64Array", "Float16Array"}
SKIP = {"ReadonlyArray", "Intl"}


def jsdoc(raw):
    text = "\n".join(re.sub(r"^\s*\*? ?", "", ln) for ln in raw.strip()[3:-2].split("\n")).strip()
    text = re.sub(r"\{@link(?:code)?\s+([^}|]+?)(?:\s*\|\s*([^}]+))?\}", lambda m: "`%s`" % (m.group(2) or m.group(1)), text)
    head, *tags = re.split(r"^@", text, flags=re.M)
    out, args = [re.sub(r"\n(?![\n*-])", " ", head).strip()], []
    for tag in tags:
        name, _, said = tag.partition(" ")
        said = said.strip()
        flat = re.sub(r"\s*\n\s*", " ", said)
        if name == "param":
            word, _, rest = flat.partition(" ")
            if rest:
                args.append("* `%s`: %s" % (word, rest.lstrip("- ")))
        elif name in ("returns", "return") and flat:
            args.append("* returns " + (flat[0].lower() + flat[1:] if flat[1:2].islower() else flat))
        elif name == "throws" and flat:
            args.append("* throws " + re.sub(r"^\{(\w+)\}", r"`\1`", flat))
        elif name == "deprecated":
            out.insert(0, "**Deprecated.** " + flat)
    if args:
        out.append("\n".join(args))
    return "\n\n".join(p for p in out if p)


def statements(body):
    """[(comment, declaration)] of an interface's body or a file."""
    i, comment, n = 0, "", len(body)
    while i < n:
        if body[i].isspace() or body[i] == ";":
            i += 1
            continue
        if body.startswith("/*", i):
            end = body.index("*/", i) + 2
            comment = body[i:end] if body.startswith("/**", i) else ""
            i = end
            continue
        if body.startswith("//", i):
            i = (body.find("\n", i) + 1) or n
            continue
        start, depth = i, 0
        while i < n:
            c = body[i]
            if body.startswith("/*", i):
                i = body.index("*/", i) + 2
                continue
            if c in "({[":
                depth += 1
            elif c in ")}]":
                depth -= 1
                if depth == 0 and c == "}" and re.match(r"\s*(?:export |declare )*(?:interface|namespace|class)\b", body[start:]):
                    i += 1
                    break
            elif c == ";" and depth == 0:
                break
            i += 1
        yield comment, body[start:i].strip()
        comment = ""


def js(folder):
    entries, order, globals_ = {}, [], set()
    texts = []
    for path in sorted(Path(folder).glob("lib.es*.d.ts"), key=lambda p: (p.name != "lib.es5.d.ts", p.name)):
        v = re.match(r"lib\.(es\d+|esnext)\b", path.name).group(1)
        if v in ("esnext", "es6") or ".intl." in path.name:
            continue
        texts.append(("" if v == "es5" else v.upper(), path.read_text()))
    for _, text in texts:
        globals_ |= set(re.findall(r"^declare var (\w+)", text, re.M))

    def add(key, kind, of, sig, doc):
        sig = re.sub(r"\s+", " ", re.sub(r"/\*.*?\*/", "", sig, flags=re.S)).strip()
        e = entries.get(key)
        if e is None:
            entries[key] = [kind, of, [sig] if sig else [], doc]
            order.append(key)
            return
        if sig and sig not in e[2] and len(e[2]) < 3:
            e[2].append(sig)
        e[3] = e[3] or doc

    def members(owner, body, since, static):
        for comment, d in statements(body):
            m = re.match(r"(?:readonly |get |set |function |const |var )*(\w+|\[Symbol\.\w+\])\??\s*([(<:])", d)
            if d.startswith(("new ", "new(", "(", "<", "{")):
                if static and d.startswith("new"):
                    add(owner, "type", since, re.sub(r"^new\s*", "new " + owner, d), "")
                continue
            if not m or m.group(1) == "prototype" or m.group(1).startswith("["):
                continue
            name = m.group(1)
            sig = re.sub(r"^(?:readonly |function |const |var )+", "", d)
            add(owner + "." + name, "property" if m.group(2) == ":" else "method", since,
                (owner + "." if static else "") + sig, jsdoc(comment) if comment else "")

    for since, text in texts:
        for comment, d in statements(text):
            m = re.match(r"(?:declare )?(interface|namespace|class|var|function|const)\s+(\w+)", d)
            if not m:
                continue
            what, name = m.groups()
            doc = jsdoc(comment) if comment else ""
            if what == "function":
                add(name, "method", since, re.sub(r"^declare function ", "", d), doc)
            elif what in ("var", "const"):
                if name in TYPED | SKIP:
                    if name in TYPED:
                        add(name, "type", since + ":Uint8Array", "", doc)
                    continue
                inner = re.search(r":\s*\{(.*)\}$", d, re.S)
                kind = "value" if re.search(r": (number|undefined)$", d) else "type"
                add(name, kind, since, d.replace("declare var ", "") if kind == "value" else "", doc)
                if inner:
                    members(name, inner.group(1), since, True)
            else:
                static = name.endswith("Constructor") or what == "namespace"
                owner = re.sub(r"Constructor$", "", name)
                owner = {"CallableFunction": "Function", "NewableFunction": "", "ReadonlyMap": "", "ReadonlySet": ""}.get(owner, owner)
                if not owner or owner in TYPED | SKIP or (owner not in globals_ and what != "namespace" and owner not in ("Generator", "Iterator")):
                    continue
                if not static or what == "namespace":
                    add(owner, "type", since, "", doc)
                members(owner, d[d.index("{") + 1:d.rindex("}")], since, static)
    out = ["# assets/docs/js.tsv", "# Made by tools/gen-docs.py from TypeScript's lib.es*.d.ts: Copyright (c) Microsoft Corporation,",
           "# Apache License 2.0 (README.md here). The words are its own, laid out anew."]
    for key in order:
        kind, of, sigs, doc = entries[key]
        if key.split(".")[0] in SKIP:
            continue
        out.append(entry(key, kind, of, "\n".join(sigs), lead(doc, 900)))
    return out


# ---- Rust --------------------------------------------------------------------


def rust(folder):
    out = ["# assets/docs/rust.tsv", "# Made by tools/gen-docs.py from the Rust standard library's keyword_docs.rs and primitive_docs.rs:",
           "# Copyright (c) The Rust Project Contributors, MIT or Apache License 2.0 (README.md here). Excerpts.",
           "# (name!: a macro of its own, from core's, alloc's and std's macros.rs)"]
    core = Path(folder) / "core/src"
    for name, mark in (("keyword_docs.rs", r'#\[doc\(keyword = "([^"]+)"\)\]'), ("primitive_docs.rs", r'#\[rustc_doc_primitive = "([^"]+)"\]')):
        text = (core / name).read_text()
        parts = re.split(mark, text)[1:]
        for word, body in zip(parts[::2], parts[1::2]):
            if not re.fullmatch(r"\w+", word):
                continue
            out.append(entry(word, "value" if name.startswith("keyword") else "type", "", word, lead(rust_words(body), 900)))
    # (std's own println and panic last: a name twice is std's)
    macros = {}
    for source in ("core/src/macros/mod.rs", "alloc/src/macros.rs", "std/src/macros.rs", "std/src/thread/local.rs"):
        macros.update(rust_macros((Path(folder) / source).read_text()))
    return out + [macros[name] for name in sorted(macros)]


def rust_words(comment):
    """The Markdown of a run of `///` lines."""
    md = "\n".join(ln[4:] if ln.startswith("/// ") else "" for ln in comment.split("\n") if ln.startswith("///"))
    links = dict(re.findall(r"^\[([^\]]+)\]: (\S+)", md, re.M))
    md = re.sub(r"^\[[^\]]+\]: .*$", "", md, flags=re.M)
    md = re.sub(r"\[([^\]]+)\]\[[^\]]*\]", r"\1", md)
    md = re.sub(r"\[([^\]]+)\]\((?!http)[^)]*\)", r"\1", md)
    md = re.sub(r"\[([^\]]+)\](?!\()", lambda m: m.group(1) if m.group(1) in links or m.group(1).startswith("`") else m.group(0), md)

    def example(m):
        kept = [ln for ln in m.group(2).split("\n") if not re.match(r"\s*#($| )", ln)]
        return "```rust\n" + "\n".join(kept).strip("\n") + "\n```"

    md = re.sub(r"```([\w,]*)\n([\s\S]*?)\n```", example, md)
    # (a paragraph of only a link to the module's page)
    return re.sub(r"^\*See also .*\*$", "", md, flags=re.M)


def rust_macros(text):
    """{name: line} of a file's stable macros that are to be used: what each
    takes (its arms' patterns, as rustdoc writes them) and its own words."""
    found = {}
    comment, attributes, open_brackets = [], [], 0
    lines = text.split("\n")
    for i, raw in enumerate(lines):
        ln = raw.strip()
        if ln.startswith("///"):
            comment.append(ln)
        elif open_brackets > 0 or ln.startswith("#["):
            # (an attribute may take several lines)
            attributes.append(ln)
            open_brackets += len(re.findall(r"[(\[]", ln)) - len(re.findall(r"[)\]]", ln))
        elif m := re.match(r"macro_rules! (\w+) \{", ln):
            said = "\n".join(attributes)
            if comment and "#[macro_export" in said and not re.search(r"#\[(unstable|deprecated|doc\(hidden)", said):
                found[m.group(1)] = entry(m.group(1) + "!", "macro", "", rust_arms(m.group(1), lines[i + 1:]), lead(rust_words("\n".join(comment)), 900))
            comment, attributes = [], []
        elif not ln.startswith("//"):
            comment, attributes = [], []
    return found


def rust_arms(name, lines):
    """What a macro takes: the patterns of its arms, four at most, but for
    those of its own use (@name)."""
    arms, depth = [], 0
    for ln in lines:
        if depth == 0 and ln.strip().startswith("}"):
            break
        arm = re.match(r"\s*(\(.*\)|\[.*\]) => ", ln)
        if depth == 0 and arm and "@" not in arm.group(1):
            arms.append(arm.group(1))
        depth += len(re.findall(r"[({\[]", ln)) - len(re.findall(r"[)}\]]", ln))
    return "macro_rules! %s {\n%s\n}" % (name, "\n".join("    %s => { ... };" % a for a in arms[:4])) if arms else name + "!"


# ---- .NET --------------------------------------------------------------------

# the namespaces whose members are kept; of the others, the types alone
MEMBERS = """System System.Collections System.Collections.Concurrent System.Collections.Generic
System.Collections.ObjectModel System.Diagnostics System.Globalization System.IO System.Linq System.Net.Http
System.Text System.Text.Json System.Text.RegularExpressions System.Threading System.Threading.Tasks
System.Xml.Linq Microsoft.VisualBasic""".split()
# the namespaces nobody writes by hand
LEFT_OUT = re.compile(r"System\.(Reflection\.(Metadata|Emit|PortableExecutable)|Runtime\.(Intrinsics|InteropServices)|Xml\.(Schema|Serialization)|"
                      r"Security\.AccessControl|ComponentModel\.Design|Data\.SqlTypes|Transactions|Diagnostics\.(Tracing|SymbolStore))\b|"
                      r"Microsoft\.(Win32\.SafeHandles|VisualBasic\.CompilerServices)|.*\.(Marshalling|JSType|ComTypes)\b")
# numbers have the same hundred members each: these are the ones used
NUMBERS = "SByte Byte Int16 UInt16 Int32 UInt32 Int64 UInt64 Int128 UInt128 IntPtr UIntPtr Half Single Double Decimal".split()
OF_NUMBERS = "Parse TryParse MaxValue MinValue NaN Epsilon PositiveInfinity NegativeInfinity IsNaN IsInfinity IsFinite Round Floor Ceiling Truncate Zero One".split()
# of these namespaces, the types whose members are kept
ONLY = {
    "System.Globalization": "CultureInfo DateTimeStyles NumberStyles NumberFormatInfo DateTimeFormatInfo".split(),
    "System.Diagnostics": "Process ProcessStartInfo Stopwatch Debug Debugger Trace FileVersionInfo".split(),
    "System.Text.RegularExpressions": "Regex RegexOptions Match MatchCollection Group GroupCollection Capture".split(),
}
OF_ALL = "Equals GetHashCode ToString GetType CompareTo ReferenceEquals GetTypeCode MemberwiseClone Finalize".split()


def dotnet_words(node, most):
    """The words of a summary: references by their short name."""
    def short(cref):
        name = cref.partition(":")[2].partition("(")[0]
        parts = [re.sub(r"`+\d+", "", p) for p in name.split(".")]
        return ".".join(parts[-2:] if cref[:1] in "MPFE" and parts[-1] != "#ctor" else [p for p in parts if p != "#ctor"][-1:])

    out = []

    def walk(n):
        if n.tag in ("see", "seealso"):
            word = n.get("langword") or (short(n.get("cref")) if n.get("cref") else "")
            out.append("`%s`" % word if word else plain("".join(n.itertext())))
        elif n.tag in ("paramref", "typeparamref"):
            out.append("`%s`" % n.get("name"))
        elif n.tag in ("c", "code"):
            out.append("`%s`" % " ".join("".join(n.itertext()).replace("`", "").split()))
        else:
            out.append(plain(n.text or ""))
            for child in n:
                # (a table's heads: Constant, Value)
                if child.tag == "listheader":
                    continue
                walk(child)
                out.append(plain(child.tail or ""))
            if n.tag in ("para", "term", "br"):
                out.append(" ")
            elif n.tag == "item":
                out.append(", ")

    def plain(words):
        return re.sub(r"([\\*_<\[`])", r"\\\1", words)

    if node is None:
        return ""
    walk(node)
    words = " ".join("".join(out).split()).replace(" , ", ", ").rstrip(", ")
    if len(words) <= most:
        return words
    cut = words.rfind(". ", 0, most)
    return words[:cut + 1] if cut > 40 else words[:words.rfind(" ", 0, most)].rstrip(",;:") + " ..."


def dotnet_type(written, outer, inner):
    """System.Func{`0,System.Boolean}[] as Func<T, Boolean>[]"""
    def name(m):
        names = inner if m.group(1) == "``" else outer
        k = int(m.group(2))
        return names[k] if k < len(names) else "T"

    out = re.sub(r"(``|`)(\d+)", name, written)
    out = re.sub(r"[\w.]*\.(\w+)", r"\1", out)
    out = out.replace("{", "<").replace("}", ">").replace(",", ", ")
    out = re.sub(r"\[[0:, ]+\]", lambda m: "[%s]" % ("," * m.group(0).count(",")), out)
    return "ref " + out[:-1] if out.endswith("@") else out


def dotnet(folder):
    import xml.etree.ElementTree as ET
    members = {}
    for path in sorted(Path(folder).glob("*.xml")):
        for m in ET.parse(path).getroot().iter("member"):
            members.setdefault(m.get("name"), m)
    types = {n[2:] for n in members if n.startswith("T:")}
    parameters = {t: [p.get("name") for p in members["T:" + t].findall("typeparam")] for t in types}

    def space(full):
        at = full
        while at in types or re.sub(r"`\d+$", "", at) in types:
            at = at.rpartition(".")[0]
        return at

    # short name: its forms (Task, Task<TResult>), the plainest first
    found = {}
    for full in types:
        of = space(full)
        if not of or LEFT_OUT.match(of) or full.endswith("Attribute") and of not in MEMBERS:
            continue
        name = re.sub(r"`\d+", "", full.rpartition(".")[2])
        found.setdefault((MEMBERS.index(of) if of in MEMBERS else 99, of, name), []).append(full)
    rows, taken = [], set()
    for (_, of, name), forms in sorted(found.items()):
        forms.sort(key=lambda f: (len(parameters[f]), f))
        written = []
        for f in forms[:3]:
            p = parameters[f]
            form = name + ("<%s>" % ", ".join(p) if p else "")
            if form not in written:
                written.append(form)
        doc = dotnet_words(members["T:" + forms[0]].find("summary"), 360)
        if doc:
            rows.append((name, "type", of + (":%d" % (len(forms) - 3) if len(forms) > 3 else ""), "\n".join(written), doc))
    # a member is under its type's short name; of two types of one name
    # the first namespace's has it
    owners = {}
    for (_, of, name), forms in sorted(found.items()):
        if of in MEMBERS and name in ONLY.get(of, [name]) and name not in taken and not name.endswith(("Exception", "Attribute")):
            taken.add(name)
            for f in forms:
                owners[f] = (of, name)
    forms = {}
    for key, m in members.items():
        head, _, args = key[2:].partition("(")
        owner, _, name = head.rpartition(".")
        if key[0] not in "MPFE" or owner not in owners or "#" in name or name.startswith("op_"):
            continue
        name, _, arity = name.partition("``")
        of, short = owners[owner]
        if short in NUMBERS and name not in OF_NUMBERS or name in OF_ALL and short not in ("Object", "String"):
            continue
        forms.setdefault((short, name), []).append((owner, key, args.rpartition(")")[0], m, of))
    kinds = {"M": "method", "P": "property", "F": "value", "E": "signal"}
    for (short, name), all_ in sorted(forms.items()):
        def rank(form):
            owner, key, args, m, _ = form
            n = len(m.findall("param"))
            # the plainest, but WriteLine(value) before WriteLine(); text
            # before other types
            return (n == 0 and name.startswith("Write"), n, "System.String" not in args, "ReadOnlySpan" in args, len(args), key)

        owner, key, args, m, of = min(all_, key=rank)
        outer = parameters[owner]
        inner = [p.get("name") for p in m.findall("typeparam")]
        signature = name
        if key[0] == "M":
            split = [a for a in re.split(r",(?![^{\[]*[}\]])", args) if a]
            # (a generic argument within one: split by hand)
            if len(split) != len(m.findall("param")):
                split, depth = [""], 0
                for c in args:
                    depth += (c in "{[") - (c in "}]")
                    if c == "," and depth == 0:
                        split.append("")
                    else:
                        split[-1] += c
            named = ["%s: %s" % (p.get("name"), dotnet_type(a, outer, inner)) for p, a in zip(m.findall("param"), split)]
            signature += ("<%s>" % ", ".join(inner) if inner else "") + "(" + "; ".join(named) + ")"
        elif args:
            signature += "[]"
        doc = dotnet_words(m.find("summary"), 300)
        gives = dotnet_words(m.find("returns"), 160) if key[0] == "M" else ""
        if gives:
            doc += "\n\nReturns: " + gives
        if doc:
            rows.append((short + "." + name, kinds[key[0]], of + (":%d" % (len(all_) - 1) if len(all_) > 1 else ""), signature, doc))
    version = re.search(r"net(\d+)", Path(folder).name)
    out = ["# assets/docs/dotnet.tsv",
           "# Made by tools/gen-docs.py from the reference documentation of .NET %s: Copyright (c) .NET Foundation and" % (version.group(1) if version else ""),
           "# Contributors, MIT License (README.md here). Excerpts: the start of each text."]
    before = None
    for row in rows:
        out.append(entry(*row[:4], row[4] if row[4] != before else "="))
        before = row[4]
    return out


def main():
    makers = {"qml": qml, "js": js, "rust": rust, "dotnet": dotnet}
    if len(sys.argv) != 3 or sys.argv[1] not in makers:
        sys.exit(__doc__)
    print("\n".join(makers[sys.argv[1]](sys.argv[2])))


if __name__ == "__main__":
    main()
