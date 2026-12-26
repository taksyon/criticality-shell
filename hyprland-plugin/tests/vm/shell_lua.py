# hyprland-plugin/tests/vm/shell_lua.py
# The Lua the shell sends Hyprland for its shaped windows, out of
# services/Hypr.qml itself, so that the VM runs what the shell would send
# and not a copy that can fall behind. Takes the few functions and bindings
# by name, drops QML's type annotations and has a JavaScript engine say
# what they come to:
#   shell_lua.py Hypr.qml > shell.js; qjs --std shell.js > shell.json
# In the strings @ADDRESS@ and @SPEC@ stand for the window and the shape.
import re
import sys

src = open(sys.argv[1]).read()


def braces(at):
    """The text from the { at or after `at` to its matching }. Template
    strings hold balanced braces here, so counting is enough."""
    i = src.index("{", at)
    depth = 0
    for j in range(i, len(src)):
        depth += {"{": 1, "}": -1}.get(src[j], 0)
        if depth == 0:
            return src[i:j + 1]
    raise SystemExit("unbalanced braces after %d" % at)


def function(name):
    m = re.search(r"^    function %s\(([^)]*)\): \w+ \{" % name, src, re.M)
    if not m:
        raise SystemExit("no function %s in %s" % (name, sys.argv[1]))
    args = ", ".join(a.split(":")[0].strip() for a in m.group(1).split(",") if a.strip())
    return "function %s(%s) %s" % (name, args, braces(m.end() - 1))


def binding(name):
    m = re.search(r"^    readonly property string %s: \{" % name, src, re.M)
    if not m:
        raise SystemExit("no binding %s in %s" % (name, sys.argv[1]))
    return "function %s() %s" % (name, braces(m.end() - 1))


tag = re.search(r'readonly property string plateTag: ("[^"]+")', src).group(1)
probe = re.search(r'id: shapeProbe\n\s*command: \["hyprctl", "eval", ("(?:[^"\\]|\\.)*")\]', src).group(1)
print("\n".join([
    "const plateTag = %s;" % tag,
    "const shapes = { enabled: true, border: true, passThrough: true, darkroom: true, plates: true, tiled: true };",
    "const Config = { windows: { shapes: shapes } };",
    function("lua"), function("plateTagLua"), function("plateShapeLua"), function("plateClearLua"), binding("shapeLua"),
    "const out = { probe: %s, options: shapeLua() };" % probe,
    "shapes.tiled = false;",
    "out.untiled = shapeLua();",
    'out.set = plateShapeLua("@ADDRESS@", "@SPEC@");',
    'out.clear = plateClearLua("@ADDRESS@");',
    "console.log(JSON.stringify(out));",
]))
