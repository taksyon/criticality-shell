// services/Players.qml
pragma Singleton

import QtQuick
import Criticality
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs.config

// Media players (MPRIS). `active` is the one the deck shows: the one you
// picked (select(), or a source on the deck's selector), while it's still
// around; else whichever is playing (the first of dashboard.media.preferred
// among several); else the first of those preferred that is running; else
// the first. The pick is kept by app, across restarts
// ($XDG_STATE_HOME/criticality/media.json), so a choice of Cider over
// Spotify holds while Cider is running.
//
// `sources` is what the deck's SOURCE selector lists: every player (less
// dashboard.media.hidden), then the music apps that aren't running
// (dashboard.media.apps, or the installed ones that look like music
// players), which start when picked and take the deck once they appear.
//   crit-shell ipc call media sources | source <name> | next | prev
//   crit-shell ipc call media playlists | playlist <name>
Singleton {
    id: root

    // (playerctld is a stand-in for whichever player was last used, and
    // goes on naming it after it has quit: never a source of its own)
    // A player's cover as the deck may load it: a file, a picture
    // Quickshell holds, or one off the web (Cider, Spotify and web players
    // only ever name covers by https address). Any other scheme is refused.
    // Unlike a notification's icon (Notifs.iconSource), a cover is fetched
    // from the network: a player, a web page's media session too, can make
    // the shell call out to the address it names, when the deck shows it.
    function artSource(url: var): string {
        const u = String(url ?? "");
        // (a local path is the player's to name: a pipe or a device
        // would hold the picture loader for good, so only a regular file)
        if (u.startsWith("/"))
            return FileFacts.plainSize(u) >= 0 ? "file://" + u : "";
        if (/^file:/i.test(u))
            return FileFacts.plainSize(u) >= 0 ? u : "";
        return /^(image|qrc|https?):/i.test(u) ? u : "";
    }

    readonly property var all: Mpris.players.values.filter(p => !/\.playerctld$/.test(String(p.dbusName ?? "")))
    // the players on offer, less the hidden ones (a browser tab, VS Code)
    readonly property var list: all.filter(p => !matchesAny(p, Config.dashboard.media.hidden))
    property MprisPlayer picked: null
    // the app picked, by key: the player for it is picked once it appears
    property string pickedApp: ""
    readonly property MprisPlayer active: {
        if (picked && list.includes(picked))
            return picked;
        if (pickedApp) {
            const p = list.find(q => appKey(q) === pickedApp);
            if (p)
                return p;
        }
        const pref = Config.dashboard.media.preferred;
        const playing = list.filter(p => p.isPlaying);
        if (playing.length > 0)
            return byPreference(playing, pref);
        return list.length > 0 ? byPreference(list, pref) : null;
    }
    readonly property int index: active ? list.indexOf(active) : -1
    readonly property bool playing: !!active?.isPlaying

    // the app a player belongs to: its desktop entry, else its name
    function appKey(p: MprisPlayer): string {
        return String(p?.desktopEntry || p?.identity || p?.dbusName || "").toLowerCase();
    }
    // a player against a name from the settings: its name, its desktop
    // entry or its bus name, any part of it, any case
    function matches(p: MprisPlayer, name: string): bool {
        const n = String(name).toLowerCase().trim();
        if (!n || !p)
            return false;
        return [p.identity, p.desktopEntry, p.dbusName].some(s => String(s ?? "").toLowerCase().includes(n));
    }
    function matchesAny(p: MprisPlayer, names: var): bool {
        for (const n of names ?? [])
            if (matches(p, n))
                return true;
        return false;
    }
    // the first player that the earliest name in `pref` fits; else the first
    function byPreference(players: var, pref: var): MprisPlayer {
        for (const n of pref ?? []) {
            const p = players.find(q => matches(q, n));
            if (p)
                return p;
        }
        return players[0] ?? null;
    }

    // ---- the selector's sources ------------------------------------------

    // Music apps that look like players: in the Music category, or Audio
    // players that aren't for video, or one of the usual names (Cider and
    // Spotify file themselves as Audio alone)
    readonly property var knownApps: /cider|applesauce|spotify|tidal|deezer|qobuz|amberol|rhythmbox|lollypop|elisa|strawberry|clementine|audacious|quodlibet|feishin|sublime-music|youtube-?music|nuclear|g4music|gapless|cmus|ncspot|psst|spot\b|harmonoid|musikcube|euphonica|tauon|mousai|plexamp|jellyfin.*(music|media)|navidrome|supersonic/i
    function isMusicApp(e: DesktopEntry): bool {
        if (!e || e.noDisplay)
            return false;
        const c = e.categories ?? [];
        if (c.includes("Music"))
            return true;
        if (c.includes("Audio") && c.includes("Player") && !c.includes("Video"))
            return true;
        return knownApps.test(e.id ?? "") || knownApps.test(e.name ?? "");
    }
    readonly property var apps: {
        const named = Config.dashboard.media.apps;
        if (named.length > 0)
            return named.map(n => DesktopEntries.byId(n) ?? DesktopEntries.heuristicLookup(n)).filter(e => !!e);
        // (Apps' list: already by name, and changed once for a scan, not
        // once for every entry it brings)
        return Apps.entries.filter(e => isMusicApp(e));
    }
    // a desktop entry against a player: the same app?
    function sameApp(e: DesktopEntry, p: MprisPlayer): bool {
        const id = String(e?.id ?? "").toLowerCase().replace(/\.desktop$/, "");
        const name = String(e?.name ?? "").toLowerCase();
        const de = String(p?.desktopEntry ?? "").toLowerCase();
        const who = String(p?.identity ?? "").toLowerCase();
        return (de !== "" && (de === id || id.endsWith("." + de) || de.endsWith("." + id))) || (who !== "" && who === name);
    }
    function entryFor(p: MprisPlayer): DesktopEntry {
        if (!p)
            return null;
        if (p.desktopEntry) {
            const e = DesktopEntries.byId(p.desktopEntry);
            if (e)
                return e;
        }
        return DesktopEntries.heuristicLookup(p.identity ?? "") ?? null;
    }
    // [{ key, name, icon, player, entry, running }]: the players first (by
    // preference), then the apps that could be started
    readonly property var sources: {
        const pref = Config.dashboard.media.preferred;
        const rank = p => {
            const i = pref.findIndex(n => matches(p, n));
            return i < 0 ? pref.length : i;
        };
        const players = list.slice().sort((a, b) => rank(a) - rank(b)).map(p => {
            const e = entryFor(p);
            return {
                key: appKey(p),
                name: String(p.identity || e?.name || p.dbusName),
                icon: e?.icon ?? "",
                player: p,
                entry: e,
                running: true
            };
        });
        const offline = apps.filter(e => !list.some(p => sameApp(e, p))).map(e => ({
                    key: String(e.id).toLowerCase(),
                    name: e.name,
                    icon: e.icon ?? "",
                    player: null,
                    entry: e,
                    running: false
                }));
        return players.concat(offline);
    }
    // an app being started from the selector: its name, until it appears
    property string starting: ""

    // Put a source on the deck: a running player at once; an app that
    // isn't running is started, and taken once its player appears.
    function choose(src: var): void {
        if (!src)
            return;
        if (src.player) {
            picked = src.player;
            pickedApp = appKey(src.player);
            starting = "";
        } else if (src.entry) {
            picked = null;
            pickedApp = String(src.entry.id ?? "").toLowerCase().replace(/\.desktop$/, "");
            starting = src.entry.name;
            startTimeout.restart();
            // on its own special workspace, out of the way of the tiles
            const ws = Config.dashboard.media.workspace.trim();
            Apps.launchOn(src.entry, ws ? "special:" + ws : "");
            if (ws && Hypr.available) {
                const e = src.entry;
                awaiting = {
                    workspace: "special:" + ws,
                    keys: [e.startupClass, String(e.id ?? "").replace(/\.desktop$/, "").split(".").pop(), e.name].map(k => String(k ?? "").toLowerCase().trim()).filter(k => k.length >= 3),
                    until: Date.now() + 40000
                };
            }
        }
        save();
    }

    // a source by name, for IPC: the first whose name or app fits
    function sourceNamed(name: string): var {
        const n = String(name).toLowerCase();
        return sources.find(s => s.name.toLowerCase() === n || s.key === n) ?? sources.find(s => s.name.toLowerCase().includes(n) || s.key.includes(n)) ?? null;
    }

    function select(step: int): void {
        if (list.length === 0)
            return;
        picked = list[(Math.max(0, index) + step + list.length) % list.length];
        pickedApp = appKey(picked);
        save();
    }

    // an app started from the selector: once its player turns up, it is
    // the pick (its key may differ from the desktop entry's id)
    onListChanged: {
        if (!starting)
            return;
        const e = DesktopEntries.heuristicLookup(starting);
        const p = list.find(q => (e && sameApp(e, q)) || String(q.identity).toLowerCase() === starting.toLowerCase());
        if (p) {
            picked = p;
            pickedApp = appKey(p);
            starting = "";
            save();
        }
    }
    Timer {
        id: startTimeout

        // an app that never shows a player (or failed to start)
        interval: 30000
        onTriggered: root.starting = ""
    }

    // ---- the started app's window ----------------------------------------

    // An app started from the selector is put on the music workspace by
    // Hyprland as it starts, but the rule goes by the process started, and
    // some apps hand over to another (a wrapper, one already half up). So
    // its window is looked for by class: once up it is moved there if it
    // came up elsewhere, and the view goes to it.
    // { workspace, keys, until }
    property var awaiting: null

    function seeWindows(text: string): void {
        const a = awaiting;
        if (!a)
            return;
        let clients = [], monitors = [];
        try {
            const parts = text.split("\n@@\n");
            clients = JSON.parse(parts[0]);
            monitors = JSON.parse(parts[1] ?? "[]");
        } catch (e) {
            return;
        }
        const c = clients.find(w => w.mapped !== false && [w.class, w.initialClass].some(n => {
                const k = String(n ?? "").toLowerCase();
                return k.length > 0 && a.keys.some(key => k === key || k.includes(key));
            }));
        if (!c)
            return;
        awaiting = null;
        const addr = String(c.address);
        // (no workspace named: it is only being shown, where it is)
        const home = a.workspace || String(c.workspace?.name ?? "");
        if (a.workspace && c.workspace?.name !== a.workspace)
            Hypr.dispatch(Hyprland.usingLua ? `hl.dsp.window.move({ window = ${Hypr.lua("address:" + addr)}, workspace = ${Hypr.lua(a.workspace)}, follow = false })` : `movetoworkspacesilent ${a.workspace},address:${addr}`);
        // out with a special workspace, unless it is the one showing
        const shown = monitors.find(m => m.focused)?.specialWorkspace?.name ?? "";
        if (home.startsWith("special:") && shown !== home)
            Hypr.toggleSpecial(Hypr.trimSpecial(home));
        Hypr.focusWindow(addr);
    }

    // Bring the app of the source on the deck into view: its window,
    // wherever it is (the music workspace comes out for it); a player
    // that can raise itself is asked to as well (one hidden in the tray).
    function reveal(): void {
        const p = active;
        if (!p)
            return;
        if (p.canRaise)
            p.raise();
        if (!Hypr.available)
            return;
        const e = entryFor(p);
        awaiting = {
            workspace: "",
            keys: [e?.startupClass, String(e?.id ?? "").replace(/\.desktop$/, "").split(".").pop(), e?.name, p.desktopEntry, p.identity].map(k => String(k ?? "").toLowerCase().trim()).filter(k => k.length >= 3),
            until: Date.now() + 3000
        };
    }

    // ---- the extras of Cider and applesauce ----------------------------------

    // What a player's own local API knows and MPRIS doesn't, for the deck's
    // keys: { favorite, library, autoplay }, or null for a source with no
    // such API (or one that won't answer). Cider has it, and applesauce the
    // same one in Cider's shapes, with no token (playlists.py, `speaks`).
    // Read while the deck is in view (`watched`), at each track, and after
    // each key.
    property var extras: null
    property bool watched: false
    readonly property bool hasApi: /cider|applesauce/i.test(String(active?.dbusName ?? ""))

    function readExtras(action: string): void {
        const bus = String(active?.dbusName ?? "");
        if (!hasApi || !bus) {
            extras = null;
            return;
        }
        if (extra.running) {
            if (action)
                extraNext = extraNext.concat([action]);
            return;
        }
        extra.command = ["setpriv", "--pdeathsig", "TERM", Quickshell.env("CRITICALITY_PYTHON") || "python3", helper].concat(action ? ["do", bus, action] : ["state", bus]);
        extra.running = true;
    }
    function extraDo(action: string): void {
        // the lamp follows the key at once; the player's answer corrects it
        if (extras) {
            const e = Object.assign({}, extras);
            if (action === "favorite" || action === "unfavorite")
                e.favorite = action === "favorite";
            else if (action === "library")
                e.library = true;
            else if (action === "autoplay")
                e.autoplay = !e.autoplay;
            extras = e;
        }
        readExtras(action);
    }
    // the keys pressed while the one before was still on its way, in order
    // (one kept alone, a second press in that time lost the first)
    property var extraNext: []

    Process {
        id: extra

        environment: root.helperEnv
        stdout: StdioCollector {
            onStreamFinished: {
                let got = null;
                try {
                    got = JSON.parse(text);
                } catch (e) {}
                // (only a changed answer is set: the poll mostly reads the
                // same one, and a new object re-runs every key's lamp)
                if (got?.ok) {
                    const was = root.extras;
                    if (!was || was.favorite !== got.favorite || was.library !== got.library || was.autoplay !== got.autoplay)
                        root.extras = got;
                } else if (!root.extras || !root.hasApi)
                    root.extras = null;
                const next = root.extraNext[0] ?? "";
                root.extraNext = root.extraNext.slice(1);
                if (next)
                    Qt.callLater(() => root.readExtras(next));
            }
        }
    }
    Timer {
        interval: 6000
        repeat: true
        triggeredOnStart: true
        running: root.watched && root.hasApi
        onTriggered: root.readExtras("")
    }
    onHasApiChanged: if (!hasApi)
        extras = null

    Process {
        id: windows

        command: ["sh", "-c", "hyprctl clients -j; printf '\\n@@\\n'; hyprctl monitors -j"]
        stdout: StdioCollector {
            onStreamFinished: root.seeWindows(text)
        }
    }
    Timer {
        interval: 600
        repeat: true
        running: !!root.awaiting
        onTriggered: {
            if (Date.now() > root.awaiting.until)
                root.awaiting = null;
            else if (!windows.running)
                windows.running = true;
        }
    }

    // ---- playlists ---------------------------------------------------------

    // What the source on the deck offers as playlists (playlists.py, beside
    // this file: the standard MPRIS interface, or Cider's own API), read
    // when the deck asks: [{ id, name }]. `playlistsNote` says why there
    // are none.
    property var playlists: []
    property string playlistsNote: ""
    property string playlistsFor: ""
    readonly property bool playlistsBusy: lister.running
    readonly property string helper: Quickshell.shellDir + "/services/playlists.py"
    readonly property var helperEnv: ({
            CRITICALITY_CIDER_TOKEN: Config.dashboard.media.ciderToken,
            CRITICALITY_APPLESAUCE_PORT: String(Config.dashboard.media.applesaucePort)
        })

    function loadPlaylists(): void {
        const bus = String(active?.dbusName ?? "");
        if (!bus) {
            playlists = [];
            playlistsNote = "NO SOURCE";
            return;
        }
        if (lister.running)
            return;
        if (playlistsFor !== bus)
            playlists = [];
        playlistsFor = bus;
        playlistsNote = "";
        lister.command = ["setpriv", "--pdeathsig", "TERM", Quickshell.env("CRITICALITY_PYTHON") || "python3", helper, "list", bus];
        lister.running = true;
    }
    function playPlaylist(id: string): void {
        const bus = String(active?.dbusName ?? "");
        if (bus && id)
            Quickshell.execDetached({
                command: [Quickshell.env("CRITICALITY_PYTHON") || "python3", helper, "play", bus, id],
                environment: helperEnv
            });
    }
    function playlistNamed(name: string): var {
        const n = String(name).toLowerCase();
        return playlists.find(p => p.name.toLowerCase() === n) ?? playlists.find(p => p.name.toLowerCase().includes(n)) ?? null;
    }

    Process {
        id: lister

        environment: root.helperEnv
        stdout: StdioCollector {
            onStreamFinished: {
                let got = null;
                try {
                    got = JSON.parse(text);
                } catch (e) {}
                if (root.playlistsFor !== String(root.active?.dbusName ?? ""))
                    return;
                root.playlists = got?.ok ? got.playlists : [];
                root.playlistsNote = got?.ok ? (got.playlists.length === 0 ? "NO PLAYLISTS" : "") : String(got?.reason ?? "THIS SOURCE LISTS NO PLAYLISTS");
            }
        }
    }

    function save(): void {
        store.save({
            source: root.pickedApp
        });
    }

    StateFile {
        id: store

        name: "media.json"
        tag: "media"
        onTaken: value => root.pickedApp = String(value?.source ?? "")
    }

    IpcHandler {
        target: "media"

        // the tape deck's sources, the one on the deck marked *
        function sources(): string {
            return root.sources.map(s => (s.player && s.player === root.active ? "* " : "  ") + s.name + (s.player ? (s.player.isPlaying ? "  playing" : "  " + (s.player.playbackState === MprisPlaybackState.Paused ? "paused" : "stopped")) : "  not running") + "  [" + s.key + "]").join("\n") || "no players and no music apps";
        }
        // put a player on the deck, or start the app and put it on
        function source(name: string): string {
            const s = root.sourceNamed(name);
            if (!s)
                return "no source called " + name;
            root.choose(s);
            return s.player ? "on the deck: " + s.name : "starting " + s.name;
        }
        // the playlists of the source on the deck
        function playlists(): string {
            // (the playlists read last: the deck's PLAYLISTS key reads them,
            // and so does this, for the next call)
            root.loadPlaylists();
            return root.playlists.map(p => p.name).join("\n") || root.playlistsNote || "reading: ask again";
        }
        // play one of them, by its name
        function playlist(name: string): string {
            const p = root.playlistNamed(name);
            if (!p)
                return "no playlist called " + name + " (run playlists first)";
            root.playPlaylist(p.id);
            return "playing " + p.name;
        }
        // the next or previous source
        function next(): void {
            root.select(1);
        }
        function prev(): void {
            root.select(-1);
        }
        // play or pause what's on the deck
        function toggle(): void {
            root.active?.togglePlaying();
        }
    }

    // The source's own clock, in seconds. Quickshell only re-reads the
    // position when asked to (the timer below).
    readonly property real rawPosition: active?.position ?? 0
    readonly property real rawLength: active?.lengthSupported ? active.length : 0

    // Where the current track starts on that clock. Normally 0, but some
    // web players run every track through one media element, so the
    // position and length Firefox passes on count from the start of the
    // session (Apple Music's site: a 4 minute song at 33:02 of 35:00). When
    // the track changes we see where the clock was and count from there.
    property real trackStart: 0
    property real trackChangedAt: 0

    readonly property real position: Math.max(0, rawPosition - trackStart)
    readonly property real length: Math.max(0, rawLength - trackStart)
    // The position this instant, not as of the last tick (`position` is
    // read anew only then): for what must know when a moment of the track
    // comes (services/Lyrics.qml).
    function positionNow(): real {
        return Math.max(0, (active?.position ?? 0) - trackStart);
    }
    // Some sources have no timecode: Firefox, for a site that doesn't tell
    // it, reports position 0 and no length. For those the counter runs on
    // our own count (elapsed), the length shows --:--, and there's no seek.
    readonly property bool timecode: length > 0 && !!active?.positionSupported
    readonly property bool seekable: timecode && !!active?.canSeek
    readonly property real progress: timecode ? Math.max(0, Math.min(1, position / length)) : 0

    function seekTo(fraction: real): void {
        if (seekable)
            active.position = trackStart + Math.max(0, Math.min(1, fraction)) * length;
    }

    onActiveChanged: {
        playlists = [];
        playlistsNote = "";
        playlistsFor = "";
        trackStart = 0;
        startedBlind = false;
        elapsed = 0;
        elapsedTick = Date.now();
    }
    // (what played up to the pause is counted: the tick may not have run)
    onPlayingChanged: {
        if (!playing)
            fold();
        elapsedTick = Date.now();
    }

    // A source can start giving a timecode part-way through a track (Apple
    // Music's site does after a seek), on its session clock. If we saw the
    // track start without one, our own count says how far in it is, which
    // gives where the track starts on that clock.
    property bool startedBlind: false
    onRawLengthChanged: {
        if (!startedBlind || rawLength <= 0 || trackStart > 0)
            return;
        startedBlind = false;
        if (playing)
            fold();
        const start = rawPosition - elapsed;
        if (start > 3 && rawLength - start >= 20)
            trackStart = start;
    }

    Connections {
        target: root.active

        function onPostTrackChanged(): void {
            if (root.watched)
                extraSettle.restart();
            root.trackStart = 0;
            root.elapsed = 0;
            root.elapsedTick = Date.now();
            root.trackChangedAt = Date.now();
            root.startedBlind = false;
            settle.restart();
        }
    }

    Timer {
        id: extraSettle

        interval: 900
        onTriggered: root.readExtras("")
    }

    // a moment after a track change, once the position has caught up: if
    // the clock didn't go back to zero, the track starts where it was
    Timer {
        id: settle

        interval: 1200
        onTriggered: {
            const p = root.active;
            if (!p)
                return;
            if (root.rawLength <= 0) {
                root.startedBlind = true;
                return;
            }
            const played = p.isPlaying ? (Date.now() - root.trackChangedAt) / 1000 * (p.rate || 1) : 0;
            const start = p.position - played;
            // only a clear offset that leaves a plausible track after it
            root.trackStart = start > 3 && root.rawLength - start >= 20 ? start : 0;
        }
    }

    // With no timecode, count it ourselves: how long this track has been
    // playing, from its start (or from when we first saw it), paused time
    // left out. It can't see a seek made in the player itself.
    property real elapsed: 0
    property real elapsedTick: 0

    // the position and length as the counters show them
    readonly property string positionText: clock(timecode ? position : elapsed)
    readonly property string lengthText: timecode ? clock(length) : "--:--"

    // "4:07", "1:02:33"
    function clock(seconds: real): string {
        const s = Math.max(0, Math.floor(seconds));
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), ss = s % 60;
        const pad = n => (n < 10 ? "0" : "") + n;
        return h > 0 ? `${h}:${pad(m)}:${pad(ss)}` : `${m}:${pad(ss)}`;
    }

    // The counters are on the screen: the deck (`watched`, MediaPage) or
    // the dashboard's first page (`glanced`, OverviewPage). The position is
    // read again only then; the count is kept by timestamps, so it is
    // right the moment either comes up.
    property bool glanced: false
    readonly property bool seen: watched || glanced
    onSeenChanged: if (seen)
        tick()

    // what has played since the count last moved, added to it
    function fold(): void {
        const now = Date.now();
        elapsed += (now - elapsedTick) / 1000 * (active?.rate || 1);
        elapsedTick = now;
    }
    function tick(): void {
        if (playing)
            fold();
        else
            elapsedTick = Date.now();
        active?.positionChanged();
        // the clock went back below the track start (a stale position
        // was read, or the source reset): it has no offset after all
        if (trackStart > 0 && rawPosition < trackStart - 1)
            trackStart = 0;
    }

    Timer {
        // (the rig counts its runs by it)
        objectName: "positionTick"
        interval: 500
        repeat: true
        running: root.playing && root.seen
        onTriggered: root.tick()
    }
}
