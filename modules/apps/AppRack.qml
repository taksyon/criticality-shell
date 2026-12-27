// modules/apps/AppRack.qml
import QtQuick
import qs.config
import qs.services

// The apparatus: every one of the shell's own apps and instruments, as the
// rack (Apparatus.qml) and the launcher's APPARATUS tab show them, which
// ones a search line finds, and how each is started. Not drawn: whoever
// shows the keys (RackKeys) holds one of these.
QtObject {
    id: root

    // the search line
    property string query: ""
    // keys left off by whoever shows them
    property var omit: []

    // The apps on the rack, in its order (services/ShellApps.qml; not
    // the dashboard, the launcher or the simulator, which have their own
    // ways in). `on` says whether it's there at all (its part of the shell
    // turned on); `words` are more names to find it by; `about` says what
    // it is, in a line (the rack's list shows it).
    readonly property var apps: ShellApps.onRack

    // every key that can stand: turned on and not left off (the rack's
    // plate keeps the height of all of these while a search thins them)
    readonly property var available: apps.filter(a => a.on && !omit.includes(a.key))

    // those in the order the rack is set to (RackState.sort): the rack's
    // own, by name either way, the most started first or the last started
    // first (the rack's order among equals, and for those never started)
    readonly property var sorted: {
        const by = RackState.sort;
        if (by === "rack")
            return available;
        const counts = RackState.counts, last = RackState.last;
        const cmp = by === "az" ? (x, y) => x.a.name.localeCompare(y.a.name) : by === "za" ? (x, y) => y.a.name.localeCompare(x.a.name) : by === "used" ? (x, y) => (counts[y.a.key] ?? 0) - (counts[x.a.key] ?? 0) : (x, y) => (last[y.a.key] ?? 0) - (last[x.a.key] ?? 0);
        return available.map((a, i) => ({
                    a: a,
                    i: i
                })).sort((x, y) => cmp(x, y) || x.i - y.i).map(m => m.a);
    }

    // How well an app answers what's typed, lower is better, -1 not at all:
    // 0 the name, 1 the name's start, 2 a word of the name's start, 3 the
    // name's initials ("sl" SHIFT LOG), 4 the key's start, 5 the start of
    // one of the other names (each word typed), 6 every word typed
    // somewhere in the names. Enter starts the first, so the name you can
    // see beats a name you can't ("log": SHIFT LOG before JOURNAL).
    function rank(a: var, q: string, typed: var): int {
        const name = a.name.toLowerCase();
        const parts = name.split(/\s+/);
        const others = (a.key + " " + a.words).toLowerCase().split(/\s+/);
        const all = parts.concat(others);
        if (name === q)
            return 0;
        if (name.startsWith(q))
            return 1;
        if (name.includes(" " + q))
            return 2;
        const bare = q.replace(/\s+/g, "");
        if (bare.length >= 2 && parts.length >= bare.length && parts.map(p => p[0]).join("").startsWith(bare))
            return 3;
        if (a.key.startsWith(q))
            return 4;
        if (typed.every(w => all.some(p => p.startsWith(w))))
            return 5;
        const hay = name + " " + a.key + " " + a.words.toLowerCase();
        if (typed.every(w => hay.includes(w)))
            return 6;
        return -1;
    }

    // the keys standing: turned on and answering what's typed, the best
    // answers first and the set order among equals (nothing typed: the
    // set order)
    readonly property var shown: {
        const typed = query.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        if (typed.length === 0)
            return sorted;
        const q = typed.join(" ");
        return sorted.map((a, i) => ({
                    a: a,
                    i: i,
                    r: rank(a, q, typed)
                })).filter(m => m.r >= 0).sort((x, y) => x.r - y.r || x.i - y.i).map(m => m.a);
    }
    // start an app (whoever shows the keys puts itself away first)
    function launch(key: string): void {
        RackState.used(key);
        const app = ShellApps.find(key);
        if (app?.plate)
            app.open();
        else
            ShellState.toolRunRequested(key, Tokens.anim.retract + 120);
    }
}
