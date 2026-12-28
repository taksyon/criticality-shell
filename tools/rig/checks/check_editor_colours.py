# tools/rig/checks/check_editor_colours.py
"""The editor's syntax colours: the names of functions, where they are defined
and called, in every language with rules for it (plugin/src/codefunctions.h),
and nothing else in their colour"""

import os

RIG = {"group": "editor-colours"}

BUF = "Procedures.pane.buffer"

# «» round what the colour of a function belongs on (QML's `signal` has it as
# one of the language's extensions, and the parser's own)
SAMPLES = {
    "a.cpp": """\
int «helper»(const Foo &a); // not(this)
void Foo::«method»(int b) const {
    auto x = «helper»(b) + ptr->«other»<int>(2) + sizeof(b);
    if (x) return (x);
    auto «f» = [this](int a) { return a < b && c > (d); };
    "str(2)"; /* one(1)
    two(2) */ «three» (3);
}
""",
    "a.py": """\
def «func»(a, b):
    «foo»(b).«bar»(3); os.path.«join»(a); handlers[k](a)
    return x  # call(1)
class K(Base):
    async def «m»(self): self.«m»("no(1)")
""",
    "a.go": """\
func «main»() { fmt.«Println»("x()"); «g»[int](2); list[i](3) }
func (r *T) «Method»(a int) error { return r.«Other»(a) }
""",
    "a.rs": """\
fn «main»() { «foo»(1); a.«b»::<T>(2); Vec::<u8>::«new»(); }
struct Point(i32);
""",
    "a.js": """\
const «f» = (x) => «g»(x); const n = (1 + 2);
let o = { «run»: function() {}, size: 3 };
if (a) { while (b) {} }
""",
    "a.qml": """\
Item {
    «signal» «took»(string a)
    onClicked: mouse => «go»(mouse.x)
}
""",
    "a.lua": """\
function M.«run»(b) self:«z»(b) end
«foo» "x"
""",
    "a.nix": """\
{ lib, pkgs, ... }:
let
  «mk» = name: lib.«mkIf» (a == b) («foo» name);
in {
  packages = with pkgs; [ vim git ];
  z = pkgs.«callPackage» ./x.nix { };
}
""",
    "a.php": """\
<p>Some text(s) here</p>
<?php function «foo»($a) { return «bar»($a) + $x->«m»(1); } ?>
""",
    "a.sql": """\
INSERT INTO t (a, b) VALUES (1);
SELECT «my_fn»(b) FROM t;
""",
    "a.md": """\
Some text(s) and foo(bar).
""",
}


def check_functions_are_coloured(rig):
    """Function names have the scheme's colour for them at definitions and
    calls in ten languages; keywords, comments, strings, indexes,
    lists and prose do not. A line typed is coloured as it is typed."""
    folder = os.path.join(rig.home, "colours")
    os.makedirs(folder, exist_ok=True)
    for name, text in SAMPLES.items():
        with open(os.path.join(folder, name), "w") as f:
            f.write(text.replace("«", "").replace("»", ""))

    def marked(line, text):
        """The line as drawn, with «» round what is in a function's colour."""
        spans = rig.probe("%s.doc.formatsOf(%d).filter(f => Qt.colorEqual(f.colour, Procedures.pane.ink.fn)).map(f => [f.start, f.length])" % (BUF, line))
        lit = {i for start, length in spans for i in range(start, start + length)}
        out = ""
        for i, c in enumerate(text):
            out += ("«" if i in lit and i - 1 not in lit else "") + c + ("»" if i in lit and i + 1 not in lit else "")
        return out

    try:
        for name, text in SAMPLES.items():
            path = os.path.join(folder, name)
            rig.ipc("editor", "open", path)
            rig.wait_probe("Procedures.pane?.buffer?.path ?? ''", path, 15)
            rig.wait_probe("%s.doc.highlighting" % BUF, True, 5)
            rig.settle(0.3)
            if name == "a.cpp":
                rig.shot("functions")
            got = [marked(n, line.replace("«", "").replace("»", "")) for n, line in enumerate(text.splitlines())]
            assert got == text.splitlines(), "%s: %s" % (name, [pair for pair in zip(got, text.splitlines()) if pair[0] != pair[1]])
        # typed into the last C++ line, letter by letter as a key does it
        path = os.path.join(folder, "a.cpp")
        rig.ipc("editor", "open", path)
        rig.wait_probe("Procedures.pane?.buffer?.path ?? ''", path, 15)
        rig.probe("(e => { for (const c of 'typed') e.insert(e.length, c); return true; })(%s.edit)" % BUF)
        line = len(SAMPLES["a.cpp"].splitlines())
        assert marked(line, "typed") == "typed"
        rig.probe("(e => { e.insert(e.length, '('); return true; })(%s.edit)" % BUF)
        assert marked(line, "typed(") == "«typed»(", marked(line, "typed(")
    finally:
        rig.probe("(Procedures.pane?.buffer?.doc.discardRecovery(), true)")
        rig.ipc("editor", "close")
