# tools/rig/checks/check_format.py
"""How the shell writes a size and a path (config/Format.qml): what each
part of it shows, held against the function it had of its own before there
was one for all, over many sizes, and by a table to read; the home folder as
~ and no other; the same in the apps' own processes; and no part of the
shell with a function of its own for either again."""

import json
import os
import re
import subprocess
import sys

from rig import REPO, static

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_app_process as ground  # noqa: E402
import check_editor_process as editor  # noqa: E402

RIG = {"group": "format", "config": {"editor": {"ownProcess": True}}}

# each part's own function, as it was: what it is called by now, and the
# old one's text
LOOP = """
    let i = 0;
    while (n >= base && i < u.length - 1) {
        n /= base;
        i++;
    }
"""
DISK = """n => {
    const base = 1000, u = ["B", "KB", "MB", "GB", "TB"];
    if (!(n > 0))
        return %s;
""" + LOOP + """
    return (n >= 100 || i === 0 ? Math.round(n) : n.toFixed(1)) + " " + u[i];
}"""
OLD = {
    "Drives.size": DISK % '""',
    "NixStore.size": DISK % '"0 B"',
    "Storage.size": "k => (%s)(k * 1024)" % (DISK % '"0 B"'),
    "Files.size": """n => {
    const base = 1024, u = ["B", "K", "M", "G", "T"];
""" + LOOP + """
    return (i === 0 ? n : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i];
}""",
    "root.made[root.made.length - 1].bytes": """n => {
    const base = 1024, u = ["B", "KiB", "MiB", "GiB", "TiB"];
""" + LOOP + """
    return (n >= 100 || i === 0 ? Math.round(n) : n.toFixed(1)) + " " + u[i];
}""",
    "Channels.bytes": """b => {
    const gib = 1024 * 1024 * 1024;
    return b >= gib ? (b / gib).toFixed(b >= 10 * gib ? 0 : 1) + "G" : Math.round(b / (1024 * 1024)) + "M";
}""",
    "Processes.bytes": """b => {
    const gib = 1024 * 1024 * 1024;
    return b >= gib ? (b / gib).toFixed(b >= 10 * gib ? 0 : 1) + "G" : b >= 1024 * 1024 ? Math.round(b / (1024 * 1024)) + "M" : Math.round(b / 1024) + "K";
}""",
    "NetMon.bytes": """b => {
    const k = 1024;
    return b >= k * k * k ? (b / (k * k * k)).toFixed(1) + "G" : b >= k * k ? (b / (k * k)).toFixed(1) + "M" : b >= k ? Math.round(b / k) + "K" : Math.round(b) + "B";
}""",
}

# (a rate is no whole number of bytes, a file's size always is)
WHOLE = ("Files.size", "Drives.size", "NixStore.size", "Storage.size")


# From nothing to a few PB: round every place where a unit, a tenth or a
# rounding changes, and a scatter over the rest. (Made in the shell: a list
# this long would not go through one ipc call whole.)
SIZES = """(whole => {
    const out = [0, 1, 0.4, 0.5, 0.6, 1.5, 512, 7e15];
    for (const base of [1000, 1024])
        for (let unit = base, p = 1; p < 6; p++, unit *= base)
            for (const by of [0.5, 0.95, 0.9994, 0.9995, 1, 1.04, 1.05, 1.25, 9.94, 9.95, 9.96, 10, 10.5, 99.4, 99.94, 99.95, 100, 100.5, 999.4, 999.5, 999.95])
                out.push(unit * by, Math.round(unit * by) - 1, Math.round(unit * by) + 1);
    for (let i = 0; i < 1500; i++)
        out.push(Math.pow(10, i * 15.8 / 1500));
    return whole ? out.map(Math.round) : out;
})"""


def check_sizes_are_written_as_before(rig):
    """Every part of the shell with a function for sizes writes each as it
    did with its own: the disks' in 1000s, memory's, the network's and the
    file manager's in 1024s."""
    rig.probe("root.make('import qs.modules.dashboard; PerformancePage { visible: false }') && 0")
    for now, old in OLD.items():
        n, apart = rig.probe("(function(old, all) { return [all.length, all.map(n => [n, old(n), %s(n)]).filter(r => r[1] !== r[2]).slice(0, 5)]; })(%s, %s(%s))"
                             % (now, old, SIZES, json.dumps(now in WHOLE)))
        assert n > 2000 and apart == [], "%s, of %d: [size, before, now] %s" % (now, n, apart)
    return "%d functions, %d sizes each" % (len(OLD), n)


def check_ways_to_write_a_size(rig):
    """The ways there are, a line each: the long and the short form of a
    file's size and of memory's, the network's, and the file manager's."""
    sizes = [0, 999, 1000, 1024, 1500, 12345, 3400000, 734003200, 1288490189, 2500000000000]
    want = {
        "disk": ["0 B", "999 B", "1.0 KB", "1.0 KB", "1.5 KB", "12.3 KB", "3.4 MB", "734 MB", "1.3 GB", "2.5 TB"],
        "diskShort": ["0B", "999B", "1.0K", "1.0K", "1.5K", "12K", "3.4M", "734M", "1.3G", "2.5T"],
        "memory": ["0 B", "999 B", "1000 B", "1.0 KiB", "1.5 KiB", "12.1 KiB", "3.2 MiB", "700 MiB", "1.2 GiB", "2.3 TiB"],
        "memoryShort": ["0B", "999B", "1000B", "1K", "1K", "12K", "3M", "700M", "1.2G", "2328G"],
        "traffic": ["0B", "999B", "1000B", "1K", "1K", "12K", "3.2M", "700.0M", "1.2G", "2328.3G"],
        "fuel": ["0 B", "999 B", "1000 B", "1.0 K", "1.5 K", "12 K", "3.2 M", "700 M", "1.2 G", "2.3 T"],
    }
    for way, lines in want.items():
        got = rig.probe("%s.map(n => Format.size(n, Format.%s))" % (json.dumps(sizes), way))
        assert got == lines, (way, got)
    # a file's with no way said; no unit under the least; nothing, or no size
    # at all, is none
    assert rig.probe("[Format.size(1500), Format.size(1500, Format.memoryShort, 'M'), Format.size(-1), Format.size(NaN), Drives.size(0)]") == ["1.5 KB", "0M", "0 B", "0 B", ""]


def _paths(home):
    """[a path, how it is shown] ..."""
    return [[home, "~"], [home + "/", "~/"], [home + "/a b/c", "~/a b/c"], [home + "2", home + "2"], [home + "2/x", home + "2/x"],
            ["/srv" + home + "/x", "/srv" + home + "/x"], ["/", "/"], ["", ""], ["trash:", "trash:"], ["~/x", "~/x"]]


def check_home_is_a_tilde(rig):
    """A path under the home folder is shown from ~, the home folder itself
    as ~, and another whose name begins the same whole, by every part of the
    shell that has a word of its own for it."""
    paths = _paths(rig.home)
    rig.ipc("files", "open", rig.home)
    try:
        rig.wait_probe("!!Files.pane?.here", True, 10)
        for fn in ("Format.tilde", "Assistant.tilde", "Procedures.tilde", "FilePicker.tilde", "Files.pane.here.shortDir"):
            got = rig.probe("%s.map(p => [p, %s(p)])" % (json.dumps([p for p, _ in paths]), fn))
            assert got == paths, (fn, got)
    finally:
        rig.ipc("files", "close")


def check_apps_of_their_own_have_both(rig):
    """The editor and the grapher, each a process of its own, write a path
    and a size as the core does."""
    paths = _paths(rig.home)
    ask = "[%s.map(p => [p, Format.tilde(p)]), Format.size(1500), Format.size(1500, Format.fuel)]" % json.dumps([p for p, _ in paths])
    app = ground._move(rig)
    try:
        ground._open(rig)
        assert app.probe("Role.app && Role.name") == "grapher"
        assert app.probe(ask) == [paths, "1.5 KB", "1.5 K"], app.probe(ask)
    finally:
        ground._shut(rig)
    try:
        _, app = editor._open(rig, editor._file(rig, "sized/note.txt"))
        assert app.probe("Role.app && Role.name") == "editor"
        assert app.probe(ask) == [paths, "1.5 KB", "1.5 K"], app.probe(ask)
        assert app.probe("[Procedures.tilde('%s/sized'), Files.size(1500)]" % rig.home) == ["~/sized", "1.5 K"]
    finally:
        editor._end(rig)


# a list of units to go through, and a path with its beginning made a ~
UNITS = re.compile(r"""\[\s*["']B["'],\s*["']Ki?B?["']""")
HOME = re.compile(r"""["'`]~["'`]\s*\+\s*\w+\.(slice|substring)\(|\.replace\([^)\n]*[hH](?:ome|OME)\b[^)\n]*,\s*["']~["']\)""")


@static
def check_no_part_has_its_own():
    """No QML or JavaScript file but config/Format.qml goes through the
    units of a size, or puts ~ for the home folder."""
    files = subprocess.run(["git", "-C", REPO, "ls-files", "*.qml", "*.js"], stdout=subprocess.PIPE, text=True, check=True).stdout.split("\n")
    own = []
    for name in files:
        path = os.path.join(REPO, name)
        if name in ("", "config/Format.qml") or os.path.islink(path) or not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8") as f:
            for n, line in enumerate(f, 1):
                if UNITS.search(line) or HOME.search(line):
                    own.append("%s:%d: %s" % (name, n, line.strip()[:120]))
    assert not own, "written by a function of their own, not config/Format.qml's:\n" + "\n".join(own)
