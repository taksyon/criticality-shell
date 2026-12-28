// services/Maps.qml
pragma Singleton

import QtQuick
import Quickshell
import qs.config

// SITE SURVEY, the maps (modules/maps): the places you saved, the view and
// the colours it was left in (maps.json in the shell's state directory), the
// mark on the map, and the search for a place by name. The map itself is the
// plugin's (MapView). A name is looked up with Open-Meteo's geocoder, as the
// weather's is, and only on Enter; a pair of coordinates goes nowhere.
// Nothing here asks the network by itself.
//   crit-shell ipc call maps toggle | open | close
Singleton {
    id: root

    property bool windowOpen: false
    // the pane on show (MapsPane.qml says so), for the rig's probe
    property Item pane: null

    // go there: the pane's to do
    signal went(real lat, real lon, real zoom)

    // two numbers that are a latitude and a longitude
    function valid(p: var): bool {
        return !!p && typeof p.lat === "number" && typeof p.lon === "number" && isFinite(p.lat) && isFinite(p.lon) && Math.abs(p.lat) <= 90 && Math.abs(p.lon) <= 180;
    }
    // ("51.5, -0.12": null for anything else)
    function coordinates(text: string): var {
        const m = text.trim().match(/^([-+]?\d+(?:\.\d+)?)\s*[,; ]\s*([-+]?\d+(?:\.\d+)?)$/);
        const p = m ? {
            lat: Number(m[1]),
            lon: Number(m[2])
        } : null;
        return valid(p) ? p : null;
    }
    // five places: a metre on the ground
    function written(lat: real, lon: real): string {
        return lat.toFixed(5) + ", " + lon.toFixed(5);
    }

    // ---- what is kept --------------------------------------------------
    // the file was read: what it holds is here
    property bool loaded: false
    // as in the file, those that make no sense too (they stay in it)
    property var places: []
    // those on the list: { at (in `places`), name, lat, lon, zoom }
    readonly property var list: places.map((p, i) => ({
                at: i,
                name: String(p?.name ?? "").slice(0, 200),
                lat: p?.lat,
                lon: p?.lon,
                zoom: typeof p?.zoom === "number" ? p.zoom : 13
            })).filter(valid)
    // { lat, lon, zoom }, or null
    property var view: null
    // the tiles in their own colours
    property bool plain: false
    // the place taken off the list last, for putting it back: { at, place }
    property var removed: null

    StateFile {
        id: store

        name: "maps.json"
        indent: 2
        newline: true
        onTaken: value => {
            const v = value ?? {};
            root.places = Array.isArray(v.places) ? v.places : [];
            root.view = root.valid(v.view) ? v.view : null;
            root.plain = v.plain === true;
            root.loaded = true;
        }
    }
    function keep(): void {
        store.save(Object.assign({}, store.value ?? {}, {
            view: view,
            plain: plain,
            places: places
        }));
    }
    function keepView(lat: real, lon: real, zoom: real): void {
        if (!loaded || !store.canWrite())
            return;
        const near = n => Math.round(n * 1e6) / 1e6;
        const v = {
            lat: near(lat),
            lon: near(lon),
            zoom: Math.round(zoom * 100) / 100
        };
        if (view && view.lat === v.lat && view.lon === v.lon && view.zoom === v.zoom)
            return;
        view = v;
        keep();
    }
    // (the shell or the window is going)
    function flush(): void {
        store.flush();
    }
    function setPlain(on: bool): void {
        const may = store.canWrite();
        plain = on;
        if (may)
            keep();
    }

    // Its place in `places` once the file was looked at again (another
    // shell may have changed it), or -1.
    function whereIs(p: var): int {
        const same = q => q && q.name === p.name && q.lat === p.lat && q.lon === p.lon;
        return same(places[p.at]) ? p.at : places.findIndex(same);
    }
    // the place's number in `places`, or -1 where it can't be kept
    function add(name: string, lat: real, lon: real, zoom: real): int {
        if (!store.canChange())
            return -1;
        const near = n => Math.round(n * 1e6) / 1e6;
        places = places.concat([
            {
                name: name.trim() || written(lat, lon),
                lat: near(lat),
                lon: near(lon),
                zoom: Math.round(zoom * 100) / 100
            }
        ]);
        keep();
        return places.length - 1;
    }
    function rename(p: var, name: string): void {
        if (!name.trim() || name.trim() === p.name || !store.canChange())
            return;
        const at = whereIs(p);
        if (at < 0)
            return;
        places = places.map((q, i) => i === at ? Object.assign({}, q, {
                name: name.trim().slice(0, 200)
            }) : q);
        keep();
    }
    function remove(p: var): void {
        if (!store.canChange())
            return;
        const at = whereIs(p);
        if (at < 0)
            return;
        removed = {
            at: at,
            place: places[at]
        };
        places = places.filter((q, i) => i !== at);
        keep();
    }
    function putBack(): void {
        if (!removed || !store.canChange())
            return;
        const all = places.slice();
        all.splice(Math.min(removed.at, all.length), 0, removed.place);
        places = all;
        removed = null;
        keep();
    }

    // ---- the mark ------------------------------------------------------
    // { lat, lon, name }, or null
    property var mark: null

    function setMark(lat: real, lon: real, name: string): void {
        mark = {
            lat: lat,
            lon: lon,
            name: name
        };
    }
    // marked, and in the middle
    function go(p: var): void {
        setMark(p.lat, p.lon, p.name);
        went(p.lat, p.lon, p.zoom);
    }

    // ---- home: where the weather is for --------------------------------
    readonly property string weatherPlace: Config.dashboard.weather.location.trim()
    // known without asking anybody: { lat, lon, name }, or null
    readonly property var home: {
        if (isFinite(Weather.lat) && isFinite(Weather.lon))
            return {
                lat: Weather.lat,
                lon: Weather.lon,
                name: Weather.place
            };
        const c = coordinates(weatherPlace);
        return c ? {
            lat: c.lat,
            lon: c.lon,
            name: ""
        } : null;
    }
    // (a place name in the weather's setting can be looked up)
    readonly property bool homeKnown: home !== null || weatherPlace !== ""

    function goHome(): void {
        if (home)
            went(home.lat, home.lon, 12);
        else if (weatherPlace !== "")
            ask(weatherPlace, 1, found => {
                if (found.length > 0)
                    root.went(found[0].lat, found[0].lon, 12);
                else
                    root.said = "NO SUCH PLACE AS THE WEATHER'S";
            });
    }

    // ---- searching -----------------------------------------------------
    property string geocoder: "https://geocoding-api.open-meteo.com/v1/search"
    // what was asked for last, and what came: { name, detail, lat, lon, zoom }
    property string asked: ""
    property var hits: []
    property bool searching: false
    // why there is nothing to show
    property string said: ""
    property int turn: 0

    function clear(): void {
        turn++;
        asked = "";
        hits = [];
        said = "";
        searching = false;
    }
    function find(text: string): void {
        clear();
        const name = text.trim();
        if (name === "")
            return;
        asked = name;
        const c = coordinates(name);
        if (c)
            return go({
                lat: c.lat,
                lon: c.lon,
                name: "",
                zoom: 14
            });
        ask(name, 10, found => {
            root.hits = found;
            if (found.length === 0)
                root.said = "NOTHING BY THAT NAME";
        });
    }
    function ask(name: string, count: int, done: var): void {
        const now = ++turn;
        searching = true;
        said = "";
        const xhr = new XMLHttpRequest();
        xhr.timeout = 12000;
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || now !== root.turn)
                return;
            root.searching = false;
            if (xhr.status !== 200) {
                root.said = xhr.status ? "THE SEARCH FAILED (HTTP " + xhr.status + ")" : "NO LINK TO THE SEARCH";
                return;
            }
            let found = [];
            try {
                found = root.sorted(JSON.parse(xhr.responseText).results ?? []);
            } catch (e) {
                root.said = "GARBLED ANSWER TO THE SEARCH";
                return;
            }
            done(found);
        };
        xhr.open("GET", geocoder + "?count=" + count + "&format=json&name=" + encodeURIComponent(name));
        xhr.send();
    }
    // The answer is the network's: only what is a place is taken, and names
    // of a name's length. How near to look goes by what it is.
    function sorted(results: var): var {
        const line = s => String(s ?? "").slice(0, 80);
        return results.map(r => ({
                    name: line(r?.name),
                    detail: [line(r?.admin1), line(r?.country)].filter(s => s && s !== r?.name).join(", "),
                    lat: r?.latitude,
                    lon: r?.longitude,
                    zoom: nearness(String(r?.feature_code ?? ""), Number(r?.population) || 0)
                })).filter(p => valid(p) && p.name !== "").slice(0, 10);
    }
    function nearness(code: string, people: real): int {
        if (code === "CONT")
            return 3;
        if (code.startsWith("PCL"))
            return 5;
        if (code === "ADM1")
            return 7;
        if (code.startsWith("ADM"))
            return 9;
        return people > 500000 ? 11 : people > 50000 ? 12 : 13;
    }

    // ---- out of the window ---------------------------------------------
    function copy(lat: real, lon: real): void {
        Quickshell.execDetached(["wl-copy", "--", written(lat, lon)]);
        Toasts.show("Copied", written(lat, lon), "content_copy", "ok", -1);
    }
    function browse(lat: real, lon: real, zoom: real): void {
        const a = lat.toFixed(5), b = lon.toFixed(5);
        visit(`https://www.openstreetmap.org/?mlat=${a}&mlon=${b}#map=${Math.round(zoom)}/${a}/${b}`);
    }
    function visit(url: string): void {
        Quickshell.execDetached(["xdg-open", url]);
    }
}
