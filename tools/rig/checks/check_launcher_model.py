# tools/rig/checks/check_launcher_model.py
"""The launcher's results as a C++ model (plugin/src/launchermodel.h) over
a catalogue of 1,500 desktop entries: the apps are ranked as the old
JavaScript ranked them (kept here as the reference), for typed lines and
for every order with nothing typed; a keystroke that keeps a row keeps
its delegate (rows move, come and go, the list is not reset); and what a
keystroke costs, with files coming in after it, is measured and said."""

import os
import statistics

# A rig of its own: 1,500 desktop entries, written as the first check
# starts and left for the rest (the rig makes the folder before the shell
# starts, and Quickshell reads what comes into it).
WORDS = ("Firefly Archive Atlas Beacon Cobalt Delta Ember Falcon Glacier Harbor Iris Juniper Kestrel Lumen Marble "
         "Nebula Onyx Prism Quartz Raven Sable Tundra Umber Vertex Willow Xenon Yarrow Zephyr Amber Basalt "
         "Cinder Dune Echo Fjord Garnet Heron Indigo Jasper Kelp Lotus").split()
KINDS = ("Text Editor", "Web Browser", "File Manager", "Image Viewer", "Music Player", "Terminal Emulator",
         "Mail Client", "Office Suite", "Disk Utility", "Network Tool")
ENTRIES = {}
for _i in range(1500):
    _a, _b = WORDS[_i % len(WORDS)], WORDS[(_i * 7 + _i // len(WORDS) + 1) % len(WORDS)]
    _k = KINDS[_i % len(KINDS)]
    ENTRIES["rigmodel/%04d.desktop" % _i] = (
        "[Desktop Entry]\nType=Application\nName=%s %s %d\nGenericName=%s\nKeywords=%s;%s;\n"
        "Comment=A %s for the rig, number %d\nExec=rigmodelprog %d\n%s"
        % (_a, _b, _i, _k, _b.lower(), "tool" if _i % 3 else "suite", _k.lower(), _i, _i,
           "Terminal=true\n" if _i % 97 == 0 else ""))
# the names people know, for the branches of the ranking: an exact name,
# one by its id, a subsequence over word starts, a non-ASCII name
for _id, _name, _generic in (("rigmodel-firefox", "Firefox", "Web Browser"),
                             ("org.rigmodel.Nautilus", "Files", "File Manager"),
                             ("rigmodel-gimp", "GNU Image Manipulation Program", "Image Editor"),
                             ("rigmodel-editeur", "Éditeur Zéphyr", "Text Editor")):
    ENTRIES["%s.desktop" % _id] = (
        "[Desktop Entry]\nType=Application\nName=%s\nGenericName=%s\nExec=rigmodelprog\n" % (_name, _generic))

RIG = {"group": "launcher-model", "timeout": 240}

L = "root.panel('launcher', '')"
LINE = "root.find(%s, 'objectName', 'launcherLine')" % L
# root.find, passing over the rows the list has set aside for reuse
# (pooled: index -1, left where they were drawn)
FIND = """((top, key, value) => {
    const walk = i => {
        if (!i || i.visible === false || i.pooled === true)
            return null;
        if (i[key] === value)
            return i;
        const kids = Array.from(i.children || []);
        if (i.contentItem && i.contentItem !== i && !kids.includes(i.contentItem))
            kids.push(i.contentItem);
        for (const k of kids) {
            const found = walk(k);
            if (found)
                return found;
        }
        return null;
    };
    return walk(top);
})"""
# the result list (found by a row of it on a launcher from before the
# model, which named no list)
LIST = "(root.find(%s, 'objectName', 'launcherList') ?? %s(%s, 'kind', 'app')?.parent?.parent)" % (L, FIND, L)
MINE = "Apps.entries.filter(e => e.id.startsWith('rigmodel-') || e.id.startsWith('org.rigmodel.')).length"

# Apps.query as it was in JavaScript (services/Apps.qml before the C++
# model): the reference the C++ ranking is held to, word for word.
REFERENCE = r"""
(entries, counts, last, sort, text) => {
    function usage(e) {
        const n = counts[e.id] ?? 0;
        return Math.min(160, 32 * Math.log2(1 + n));
    }
    function subsequence(name, w) {
        if (w.length < 2)
            return 0;
        let i = 0, score = 0, last = -2;
        for (let j = 0; j < name.length && i < w.length; j++) {
            if (name[j] !== w[i])
                continue;
            const wordStart = j === 0 || /[\s\-_.]/.test(name[j - 1]);
            score += wordStart ? 12 : j === last + 1 ? 8 : 2;
            last = j;
            i++;
        }
        return i === w.length ? score : 0;
    }
    function scoreWord(e, w) {
        const name = (e.name ?? "").toLowerCase();
        if (name === w) return 1000;
        if (name.startsWith(w)) return 800;
        const nameWords = name.split(/[\s\-_.:]+/);
        if (nameWords.some(n => n.startsWith(w))) return 650;
        if (name.includes(w)) return 500;
        const generic = (e.genericName ?? "").toLowerCase();
        if (generic.split(/[\s\-_.]+/).some(n => n.startsWith(w))) return 380;
        if ((e.keywords ?? []).some(k => k.toLowerCase().startsWith(w))) return 340;
        if ((e.id ?? "").toLowerCase().includes(w)) return 300;
        if (generic.includes(w)) return 250;
        const sub = subsequence(name, w);
        if (sub > 0) return 100 + sub;
        if ((e.comment ?? "").toLowerCase().includes(w)) return 60;
        return 0;
    }
    function sorted() {
        const list = [...entries];
        const by = v => (a, b) => (v[b.id] ?? 0) - (v[a.id] ?? 0) || a.name.localeCompare(b.name);
        if (sort === "za") return list.reverse();
        if (sort === "az") return list;
        return list.sort(sort === "recent" ? by(last) : by(counts));
    }
    const words = text.toLowerCase().split(/\s+/).filter(w => w.length > 0);
    if (words.length === 0)
        return sorted().map(e => e.id);
    const scored = [];
    for (const e of entries) {
        let s = 0;
        for (const w of words) {
            const ws = scoreWord(e, w);
            if (ws <= 0) { s = -1; break; }
            s += ws;
        }
        if (s < 0) continue;
        scored.push({ entry: e, score: s + usage(e) });
    }
    scored.sort((a, b) => b.score - a.score || a.entry.name.localeCompare(b.entry.name));
    return scored.map(x => x.entry.id);
}
"""

# lines that reach every branch of the ranking, and none
QUERIES = ["f", "fi", "firefox", "Firefox", "files", "nautilus", "gimp", "gmp", "imp", "image", "browser", "web b",
           "zephyr", "zéphyr", "éditeur", "suite", "tool", "rig", "number 7", "number 1499", "glacier ember",
           "editor text", "o", "ar", "-", "xyzzy", "  delta   ", "manip prog", "kelp 40"]


# what changes as the entries come in: Quickshell's list (once an entry),
# Apps' list and the music players' list made from it
COUNTER = """root.make('import QtQuick\\nimport Quickshell\\nimport qs.services\\nQtObject { id: c; objectName: "rigmodelCounter";'
  + ' property int values: 0; property int apps: 0; property int players: 0; property real first: 0; property real last: 0;'
  + ' property Connections a: Connections { target: DesktopEntries.applications;'
  + ' function onValuesChanged() { c.first = c.first || Date.now(); c.values++; } }'
  + ' property Connections b: Connections { target: Apps; function onEntriesChanged() { c.apps++; c.last = Date.now(); } }'
  + ' property Connections p: Connections { target: Players; function onAppsChanged() { c.players++; } } }')"""
COUNTED = "(c => [c.values, c.apps, c.players, c.last - c.first])(root.made.find(o => o.objectName === 'rigmodelCounter'))"


def _ready(rig):
    """The entries installed, once. The numbered ones come in a folder of
    their own (ids rigmodel-NNNN), moved in whole: one change to the
    folder Quickshell watches, not 1,500."""
    apps = os.path.join(rig.dir, "data", "applications")
    if not os.path.isdir(os.path.join(apps, "rigmodel")):
        staged = os.path.join(rig.work_dir, "rigmodel")
        os.makedirs(staged, exist_ok=True)
        for name, text in ENTRIES.items():
            with open(os.path.join(apps if "/" not in name else rig.work_dir, name), "w") as f:
                f.write(text)
        os.rename(staged, os.path.join(apps, "rigmodel"))
    rig.wait_probe(MINE, len(ENTRIES), 60)


def _open(rig):
    if not rig.probe("ShellState.launcherOpen"):
        rig.ipc("launcher", "open")
    rig.wait_probe("ShellState.launcherOpen", True)
    rig.settle(0.8)


def _away(rig):
    rig.probe(LINE + ".text = ''")
    rig.ipc("launcher", "close")
    rig.wait_probe("ShellState.launcherOpen", False)
    rig.probe(L + ".forget()")


def check_a_scan_is_taken_in_once(rig):
    """1,500 entries that come in at once (one scan of Quickshell's, which
    tells of each one) are put in order once: Apps' list, and the music
    players' list made from it, change once or twice, not once an entry,
    and the shell has them all in a moment."""
    rig.probe("(%s) !== null" % COUNTER)
    _ready(rig)
    values, apps, players, took = rig.probe(COUNTED)
    assert values >= len(ENTRIES), values
    assert apps <= 2 and players <= 2, (values, apps, players)
    return "%d entries in: Quickshell's list changed %d times, Apps' %d, the players' %d, in %d ms" % (
        len(ENTRIES), values, apps, players, took)


def check_ranking_is_the_old_one(rig):
    """Apps.query ranks the apps as the JavaScript did, for each typed line
    and for every order with nothing typed, with launches counted."""
    _ready(rig)
    for ident, n in (("rigmodel-0003", 5), ("rigmodel-0010", 2), ("rigmodel-firefox", 1), ("rigmodel-0041", 9)):
        for _ in range(n):
            assert rig.ipc("launcher", "launched", ident) == ident
    was = rig.probe("Apps.sort")
    try:
        bad = []
        for sort in ("used", "recent", "az", "za"):
            assert rig.ipc("launcher", "sort", sort) == "ok"
            for q in ([""] if sort != "used" else [""] + QUERIES):
                got, want = rig.probe("(ref => [Apps.query(%r).map(e => e.id), ref(Apps.entries, Apps.counts, Apps.last, Apps.sort, %r)])(%s)"
                                      % (q, q, REFERENCE))
                if got != want:
                    first = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
                    bad.append((sort, q, len(got), len(want), got[first:first + 3], want[first:first + 3]))
        assert not bad, bad
    finally:
        rig.ipc("launcher", "sort", was)


def check_a_keystroke_keeps_the_rows_it_keeps(rig):
    """A letter more that leaves the first row first keeps that row's
    delegate (the same item), and so does the web row at the end; the rows
    are those the line asks for, in order, and the keys go down them; each
    kind of row shows its own words, and nothing is logged against them."""
    _ready(rig)
    mark = rig.mark()
    try:
        _open(rig)
        same = rig.probe("""(() => {
            const line = %s;
            line.text = 'zeph';
            const list = %s;
            list.forceLayout();
            const first = list.itemAtIndex(0), key = %s.results.get(0)?.key;
            line.text = 'zephy';
            list.forceLayout();
            return [key, %s.results.get(0)?.key, list.itemAtIndex(0) === first];
        })()""" % (LINE, LIST, L, L))
        assert same[0] == same[1] and same[2] is True, same
        # one row at a time down, and the footer's kind follows
        rig.probe(LINE + ".text = 'firefox'")
        rows = rig.probe(L + ".results.list().map(r => r.key)")
        assert rows[0] == "app:rigmodel-firefox", rows
        assert rows[-1] == "web", rows
        rig.probe(L + ".move(1)")
        assert rig.probe(LIST + ".currentIndex") == 1
        assert rig.probe(L + ".currentKind") == rig.probe(L + ".results.get(1).kind")
        rig.probe(L + ".move(99)")
        assert rig.probe(LIST + ".currentIndex") == len(rows) - 1
        assert rig.probe(L + ".currentKind") == "web"
        assert rig.probe(L + ".hits") == len(rows) - 1
        # what each row shows: an app's name and kind, a sum, a file, the web
        shown = "(list => (list.forceLayout(), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map(i => list.itemAtIndex(i))" \
                ".filter(r => r).map(r => [r.kind, r.shownTitle, r.shownDetail, r.badge])))(%s)" % LIST
        assert rig.probe(shown)[0] == ["app", "Firefox", "Web Browser", ""], rig.probe(shown)
        assert rig.probe(shown)[-1] == ["web", "firefox", "SEARCH " + rig.probe("Finder.webName"), "WEB"], rig.probe(shown)
        rig.probe(LINE + ".text = '6*7'")
        assert rig.probe(shown)[0] == ["calc", "= 42", "6*7", "SUM"], rig.probe(shown)
        assert rig.probe("%s(%s, 'text', '= 42') !== null" % (FIND, LIST)) is True
        rig.probe(LINE + ".text = 'rigdoc'")
        rig.probe("(Finder.filesFor = 'rigdoc', Finder.files = [{ kind: 'file', path: '/rig/docs/rigdoc.txt', name: 'rigdoc.txt', dir: '~/docs' }])")
        assert ["file", "rigdoc.txt", "~/docs", "FILE"] in rig.probe(shown), rig.probe(shown)
        # a window of the fake desktop's (nvim, on workspace 2)
        rig.probe(LINE + ".text = 'nvim'")
        windows = [r for r in rig.probe(shown) if r[0] == "window"]
        assert windows and windows[0][2].endswith("WORKSPACE 2") and windows[0][3] == "WINDOW", rig.probe(shown)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(Finder.files = [], Finder.filesFor = '')")
        _away(rig)


def check_set_aside_rows_are_hidden(rig):
    """Rows the list sets aside for reuse (index -1) are not on show: from
    every entry listed down to two rows, the rows left drawn are the two."""
    _ready(rig)
    try:
        _open(rig)
        stale = rig.probe("""(() => {
            const line = %s;
            const list = %s;
            line.text = '';
            list.forceLayout();
            const all = list.count;
            line.text = 'gnu image';
            list.forceLayout();
            const rows = Array.from(list.contentItem.children).filter(r => r.shownTitle !== undefined && r.visible);
            return [all, list.count, rows.filter(r => r.index < 0).length, rows.map(r => r.index)];
        })()""" % (LINE, LIST))
        assert stale[0] > 1000 and stale[1] == 2, stale
        assert stale[2] == 0, stale
    finally:
        _away(rig)


# A keystroke as typing makes it: the line set (its handler builds the
# rows), the list laid out at once (its delegates made, as the next frame
# would); then the files found for it coming in (six, as Finder keeps).
MEASURE = """(() => {
    const line = %s;
    const list = %s;
    const seq = ['f', 'fi', 'fir', 'fire', 'firef', 'firefo', 'firefox', 'firefo', 'firef', 'fire', 'fir', 'fi', 'f'];
    const files = q => [0, 1, 2, 3, 4, 5].map(i => ({ kind: 'file', path: '/rig/docs/' + q + i + '.txt',
        name: q + i + '.txt', dir: '~/docs', rank: i }));
    const typed = [], came = [], cleared = [];
    for (let rep = 0; rep < %d; rep++) {
        for (const q of seq) {
            let t = Date.now();
            line.text = q;
            list.forceLayout();
            typed.push(Date.now() - t);
            t = Date.now();
            Finder.filesFor = q;
            Finder.files = files(q);
            list.forceLayout();
            came.push(Date.now() - t);
        }
        const t = Date.now();
        line.text = '';
        list.forceLayout();
        cleared.push(Date.now() - t);
    }
    return [typed, came, cleared, Apps.entries.length];
})()"""


def check_keystroke_cost(rig):
    """What a keystroke costs on the GUI thread with 1,500 entries and
    more (said, not judged: the CPU rig judges; this is for a change to
    the ranking or the list)."""
    _ready(rig)
    try:
        _open(rig)
        # (a first pass to warm the caches: icons looked up, code compiled)
        rig.probe(MEASURE % (LINE, LIST, 1))
        typed, came, cleared, n = rig.probe(MEASURE % (LINE, LIST, 6))
    finally:
        rig.probe("(Finder.files = [], Finder.filesFor = '')")
        _away(rig)
    med = statistics.median
    return ("%d entries: a keystroke %.1f ms (median of %d; mean %.1f), its files in %.1f ms, "
            "the line cleared (every entry listed) %.1f ms"
            % (n, med(typed), len(typed), statistics.mean(typed), med(came), med(cleared)))
