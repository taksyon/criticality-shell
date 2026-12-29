# tools/rig/checks/check_format.py
"""How the shell writes a size (config/Format.qml): what each part of it
shows, held against the function it had of its own before there was one for
all, over many sizes, and by a table to read."""

import json
import random

RIG = {"group": "format"}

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


def _sizes():
    """From nothing to a few PB: round every place where a unit, a tenth or
    a rounding changes, and a scatter over the rest."""
    out = {0, 1, 0.4, 0.5, 0.6, 1.5, 512, 7e15}
    for base in (1000, 1024):
        for power in range(1, 6):
            unit = base ** power
            for by in (0.5, 0.95, 0.9994, 0.9995, 1, 1.04, 1.05, 1.25, 9.94, 9.95, 9.96, 10, 10.5, 99.4, 99.94, 99.95, 100, 100.5, 999.4, 999.5, 999.95):
                out |= {unit * by, round(unit * by) - 1, round(unit * by), round(unit * by) + 1}
    dice = random.Random(12)
    out |= {10 ** dice.uniform(0, 15.8) for _ in range(1500)}
    return sorted(out)


def check_sizes_are_written_as_before(rig):
    """Every part of the shell with a function for sizes writes each as it
    did with its own: the disks' in 1000s, memory's, the network's and the
    file manager's in 1024s."""
    rig.probe("root.make('import qs.modules.dashboard; PerformancePage { visible: false }') && 0")
    sizes = _sizes()
    whole = sorted({round(n) for n in sizes})
    for now, old in OLD.items():
        apart = rig.probe("(function(old, all) { const out = []; for (const n of all) { const a = old(n), b = %s(n); if (a !== b && out.length < 5) out.push([n, a, b]); } return out; })(%s, %s)"
                          % (now, old, json.dumps(whole if now in WHOLE else sizes)))
        assert apart == [], "%s: [size, before, now] %s" % (now, apart)
    return "%d sizes, %d functions" % (len(sizes), len(OLD))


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
