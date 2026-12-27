// services/Alarms.qml
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Criticality
import qs.config

// The annunciator: alarm windows for what nothing else on the bar watches,
// run as a control room's are (ISA 18.1, manual reset with first-out).
//
//   a window trips      it flashes, fast if it was the first to go since
//                       the board was last quiet, slowly if others were
//                       already flashing; a toast says what
//   ACK                 every flashing window goes steady
//   the cause clears    an acknowledged window dims, and waits
//   RESET               dimmed windows go dark
//   TEST                every window lights while held, and every lamp on
//                       the bar with them (`lampTest`)
//
// A window that comes back within five minutes of clearing only goes steady
// again (a temperature hovering at its limit would otherwise ring all
// day); one that gets worse after ACK (another unit fails) trips afresh.
// What has been acknowledged is kept in
// $XDG_STATE_HOME/criticality/alarms.json, so a restart doesn't ring
// standing alarms again.
//
// Every turn of a window is written down (`history`, kept in
// alarm-history.json beside it, the last alarms.history of them): a trip
// with what it said and its whole report, ACK, the cause clearing, a
// return inside the five minutes, RESET. The alarm history window
// (modules/annunciator) reads it.
//
// The windows (`key`, for alarms.disabled):
//   outlet     CPU over Plant.tempWarn (plant.tempWarn, or set by the sensor)
//   pressure   memory over alarms.memoryPercent
//   load       the 5 minute load average over the core count
//   battery    on battery, at or under the first of battery.warnLevels
//   charger    plugged in, and the battery still running down (or the
//              charger offering under alarms.chargerWatts)
//   dispatch   the laptop's power-mode key changed the firmware's power
//              profile and the power-profiles daemon wouldn't follow
//   units      failed systemd units
//   userUnits  failed units of the user's own manager
//   journal    journal messages at alarms.journalPriority or worse
//   trip       this session came up after an unplanned shutdown
//   volume     a filesystem over alarms.diskPercent
//   drive      a drive reporting SMART trouble (through UDisks)
//   burnup     the flake.lock pin older than alarms.flakeDays
//   restart    NixOS: the running kernel isn't the installed system's
//   vpn        a VPN dropped without the lever (network.vpn.alarm)
//   netmon     the effluent monitor's red marks (netmon.watch)
//   ids        the packet detector's alerts (netmon.ids; red at severity
//              1, amber otherwise)
//   firewall   a burst of connections the firewall refused from one
//              source (netmon.firewall)
//
// And six windows for scripts (`aux`): a backup that failed, a VPN that
// dropped, a CI run gone red. `alarms trip <key> <legend> <text>` trips one
// (red; `alarms warn` for amber), `alarms clear <key>` clears it, and it
// runs as the rest do (ACK, RESET puts it out and frees the window). The
// first two take the board's spare windows; a third opens an AUXILIARY
// column. What scripts have tripped is kept in scripts.json beside
// alarms.json, so a restart of the shell still shows it.
//
//   crit-shell ipc call alarms ack | reset | test | list | history [n]
//   crit-shell ipc call alarms trip backup "BACKUP|FAILED" "restic exited 1"
//   crit-shell ipc call alarms clear backup
Singleton {
    id: root

    readonly property bool armed: true
    // every lamp lights: the board's TEST key, held
    property bool lampTest: false

    readonly property var tiles: [outlet, pressure, load, battery, charger, dispatch, units, userUnits, journal, trip, volume, drive, burnup, restart, vpn, netmon, ids, firewall, aux0, aux1, aux2, aux3, aux4, aux5]
    // the windows scripts trip, in the order they are handed out
    readonly property var aux: [aux0, aux1, aux2, aux3, aux4, aux5]
    readonly property var builtIn: ["outlet", "pressure", "load", "battery", "charger", "dispatch", "units", "userUnits", "journal", "trip", "volume", "drive", "burnup", "restart", "vpn", "netmon", "ids", "firewall"]

    // The board as it is laid out: a column to a system, four windows
    // down. `null` is a spare window, blank until something wants it: the
    // two spares go to the first scripts' windows, and the AUXILIARY column
    // is there only while a third (or later) one is in use.
    readonly property var board: {
        const cols = [
            {
                title: "PRIMARY",
                tiles: [outlet, pressure, load, aux0.key ? aux0 : null]
            },
            {
                title: "ELECTRICAL",
                tiles: [battery, charger, dispatch, trip]
            },
            {
                title: "SYSTEMS",
                tiles: [units, userUnits, journal, restart]
            },
            {
                title: "STORAGE",
                tiles: [aux1.key ? aux1 : null, volume, drive, burnup]
            }
        ];
        // the VPN window (network.vpn.alarm), the effluent monitor's
        // (netmon.watch) and the perimeter's (netmon.ids, netmon.firewall) take the AUXILIARY column's top windows; the
        // scripts' last ones then spill into a column of their own
        const all = [vpn, netmon, ids, firewall].filter(t => t.fitted).concat([aux2, aux3, aux4, aux5]);
        for (let i = 0; i < all.length; i += 4) {
            const more = all.slice(i, i + 4);
            while (more.length < 4)
                more.push(null);
            if (more.some(t => t && t.key && t.fitted))
                cols.push({
                    title: "AUXILIARY",
                    tiles: more.map(t => t && t.key && t.fitted ? t : null)
                });
        }
        return cols;
    }

    readonly property int unacked: tiles.filter(t => t.latched && !t.acked).length
    readonly property int standing: tiles.filter(t => t.latched && t.on).length
    readonly property int cleared: tiles.filter(t => t.latched && t.acked && !t.on).length
    // something flashing is a full alarm, not only a warning
    readonly property bool severe: tiles.some(t => t.latched && !t.acked && !t.warn)

    // The flashing, timed to the horn: once round the horn's loop is a
    // flash, lit while its first sound plays (a beep, against the gap
    // after it; the bundled horn's first note, against its second).
    // `beat` is that, for the master alarm lamp; `fast` and `slow` are the
    // windows' two rates, first out and the rest: fast is the flash cut
    // into as many as make it about 0.4 s, slow is a flash every 0.9 s or
    // so (every other beep of a quick horn). The clock starts with the
    // horn, so they keep step with it; it doesn't hear the output, so an
    // output slow to wake puts the horn behind by that much.
    property bool beat: true
    property bool fast: true
    property bool slow: true
    property real flashFrom: 0
    property real flashCycle: 1.04
    property real flashLit: 0.52

    function flashStart(): void {
        const cycle = Sounds.hornCycle();
        flashCycle = cycle > 0.1 ? cycle : 1.04;
        const lit = Sounds.hornLit();
        flashLit = lit > 0.02 && lit < flashCycle ? lit : flashCycle / 2;
        flashFrom = Date.now();
        flashTick();
    }

    // periodic: [period, lit] in seconds; on now, and ms to its next change
    function wave(t: real, period: real, lit: real): var {
        const at = t % period;
        return at < lit ? [true, (lit - at) * 1000] : [false, (period - at) * 1000];
    }

    function flashTick(): void {
        if (unacked === 0) {
            beat = fast = slow = true;
            flashClock.stop();
            return;
        }
        const t = (Date.now() - flashFrom) / 1000;
        const c = flashCycle;
        const k = Math.max(1, Math.round(c / 0.4));
        const m = Math.max(1, Math.round(0.9 / c));
        const b = wave(t, c, flashLit);
        const f = k === 1 ? b : wave(t, c / k, c / k / 2);
        const s = m === 1 ? b : wave(t, c * m, flashLit);
        beat = b[0];
        fast = f[0];
        slow = s[0];
        flashClock.interval = Math.max(10, Math.ceil(Math.min(b[1], f[1], s[1])) + 1);
        flashClock.restart();
    }

    Timer {
        id: flashClock

        onTriggered: root.flashTick()
    }

    onUnackedChanged: {
        if (unacked > 0 && !flashClock.running)
            flashStart();
        else if (unacked === 0)
            flashTick();
    }
    Component.onCompleted: if (unacked > 0)
        flashStart()

    // the acknowledged alarms as last saved: { key: { level, since } }
    property var known: ({})
    property bool ready: false
    // every check has reported once: `known` has nothing more to say
    property bool settled: false

    component Tile: QtObject {
        id: tile

        required property string key
        // two lines, as engraved on the window
        property string legend
        // what it means, in plain words
        property string what
        // amber: wants a look. Otherwise red: wants doing
        property bool warn: false
        // there is something to read it from
        property bool fitted: true

        // the condition, and how bad (a count, where there is one)
        property bool active: false
        property int level: active ? 1 : 0
        property string detail
        // the whole of it, a line apiece (every journal message, every
        // failed unit): the annunciator's report tray. Empty: the detail.
        property var report: []
        // opens what the window names (the units window on a failed unit,
        // the spent fuel pool on a full one), given a report line; null for none
        property var open: null
        // the last of each that had something to say. A cause that clears
        // (or a journal message once acknowledged) empties them, and the
        // window still has to answer for itself until RESET puts it out
        property string heldDetail
        property var heldReport: []
        readonly property string say: detail || (latched ? heldDetail : "")
        readonly property var pages: report.length > 0 ? report : latched ? heldReport : []

        onDetailChanged: if (detail)
            heldDetail = detail
        onReportChanged: if (report.length > 0)
            heldReport = report

        property bool latched: false
        property bool acked: false
        property bool firstOut: false
        property int ackedLevel: 0
        property real since: 0
        property real clearedAt: 0

        // for a window that reports something that happened, not something
        // that is: seen is over, so RESET can follow ACK at once
        signal acknowledged
        readonly property bool inService: fitted && Config.alarms.enabled && !Config.alarms.disabled.includes(key)
        readonly property bool on: inService && active
        // 0 dark · 1 flashing fast (first out) · 2 flashing · 3 steady · 4 cleared, waiting for RESET
        readonly property int stage: !latched ? 0 : !acked ? (firstOut ? 1 : 2) : on ? 3 : 4

        onOnChanged: root.evaluate(tile, true)
        onLevelChanged: root.evaluate(tile, false)
    }

    function evaluate(t: var, edge: bool): void {
        if (!ready)
            return;
        if (!t.on) {
            if (edge && t.latched) {
                t.clearedAt = Date.now();
                record(t, "clear");
            }
            return;
        }
        if (!t.latched) {
            const k = known[t.key];
            if (k && t.level <= (k.level ?? 1)) {
                // standing, and acknowledged before the shell restarted
                t.latched = true;
                t.acked = true;
                t.ackedLevel = k.level ?? 1;
                t.since = k.since ?? Date.now();
            } else {
                raise(t);
            }
        } else if (t.acked && edge && Date.now() - t.clearedAt > 300000) {
            raise(t);
        } else if (t.acked && t.level > t.ackedLevel) {
            raise(t);
        } else if (edge) {
            // back before RESET (inside the five minutes, once
            // acknowledged): not rung again
            Qt.callLater(() => root.record(t, "back"));
        }
    }

    function raise(t: var): void {
        t.firstOut = !tiles.some(x => x !== t && x.latched && !x.acked);
        t.latched = true;
        t.acked = false;
        t.since = Date.now();
        // the horn for an alarm, a chime for a warning; either stands in
        // for the toast's note
        if (t.warn) {
            Sounds.over("advisory");
        } else {
            // the lamps keep step with the horn from its start
            if (Sounds.horn())
                flashStart();
        }
        // once the bindings have settled: the detail may trail the condition.
        // (A function of its own each time: callLater runs one function once
        // a turn, so of two windows tripping together only the last would
        // be announced)
        Qt.callLater(() => root.announce(t));
        save();
    }

    function announce(t: var): void {
        record(t, "trip");
        const name = t.legend.replace("\n", " ");
        Logger.info("alarm", `${name}: ${t.what}${t.detail ? " (" + t.detail + ")" : ""}`);
        if (!Config.alarms.toast)
            return;
        const level = t.warn ? "warn" : "error";
        const up = Toasts.show(name, t.detail ? `${t.what} · ${t.detail}` : t.what, "warning", level, Toasts.keyedStay, "panel:alarms");
        if (!up)
            return;
        // its ACK key, for this trip and no other: a window that trips
        // again (or a spare that another script took since) has a toast of
        // its own to answer for it
        const trip = t.since;
        up.ack = () => root.ackOne(t);
        up.canAck = Qt.binding(() => t.latched && !t.acked && t.since === trip);
    }

    // every window that is flashing (the board's key, the bar's lamp), or
    // one of them (the key on its toast)
    function ack(): int {
        return ackThese(tiles);
    }
    function ackOne(t: var): int {
        return ackThese([t]);
    }

    function ackThese(some: var): int {
        let n = 0;
        for (const t of some) {
            if (!t.latched || t.acked)
                continue;
            record(t, "ack");
            t.acked = true;
            t.firstOut = false;
            t.ackedLevel = t.level;
            t.acknowledged();
            if (!t.on && t.clearedAt <= 0)
                t.clearedAt = Date.now();
            n++;
        }
        if (n > 0) {
            // (the horn is the red ones': it sounds on while one is left)
            if (!severe)
                Sounds.silence();
            Sounds.play("ack");
            save();
        }
        return n;
    }

    function reset(): int {
        let n = 0;
        const k = Object.assign({}, known);
        for (const t of tiles) {
            if (!t.latched || !t.acked || t.on)
                continue;
            record(t, "reset");
            t.latched = false;
            t.acked = false;
            t.heldDetail = "";
            t.heldReport = [];
            delete k[t.key];
            // a script's window, cleared and put out: free for the next
            if (aux.includes(t) && !t.active)
                freeAux(t);
            n++;
        }
        known = k;
        if (n > 0) {
            Sounds.play("reset");
            save();
        }
        return n;
    }

    function save(): void {
        const out = settled ? {} : Object.assign({}, known);
        for (const t of tiles) {
            if (t.latched && t.acked && t.on)
                out[t.key] = {
                    level: t.ackedLevel,
                    since: t.since
                };
            else if (t.latched)
                delete out[t.key];
        }
        // (kept with them: the journal messages already acknowledged, so a
        // restart of the shell doesn't ring them again)
        const seen = Object.keys(journalSeen);
        if (seen.length > 0)
            out.journalSeen = seen;
        else
            delete out.journalSeen;
        known = out;
        store.save(known);
    }

    // once the three files are read (each hands its first read over on
    // the same turn, one after the other)
    function tryStart(): void {
        if (!ready && store.ready && historyFile.ready && scriptsFile.ready)
            start();
    }
    function start(): void {
        restoreScripts(scriptsFile.value);
        ready = true;
        for (const t of tiles)
            evaluate(t, true);
        journalProbe.go();
    }

    function pulseTest(): void {
        lampTest = true;
        Sounds.stop("lamp-test");
        Sounds.play("lamp-test");
        testOff.restart();
    }

    Timer {
        id: testOff

        interval: 2500
        onTriggered: root.lampTest = false
    }

    // ---- the history ------------------------------------------------------

    // oldest first: { at, key, legend, what, ev, warn, first, level,
    // detail, report }. ev: trip, ack, clear, back, reset. A trip carries
    // the window's report as it stood; the others only its detail.
    property var history: []
    readonly property string historyPath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/criticality/alarm-history.json"

    function record(t: var, ev: string): void {
        const keep = Math.max(0, Config.alarms.history);
        if (keep === 0)
            return;
        const trip = ev === "trip";
        // (long reports are cut: a journal flood mustn't bloat the file)
        const report = trip ? t.pages.slice(0, 40).map(l => l.length > 400 ? l.slice(0, 399) + "…" : l) : [];
        const entry = {
            at: Date.now(),
            key: t.key,
            legend: t.legend.replace("\n", " "),
            what: t.what,
            ev: ev,
            warn: t.warn,
            first: trip && t.firstOut,
            level: t.level,
            detail: t.say,
            report: report
        };
        const h = history.concat([entry]);
        history = h.length > keep ? h.slice(h.length - keep) : h;
        historyFile.save(history);
    }

    function clearHistory(): void {
        history = [];
        historyFile.save(history);
    }

    // (the shell's own: read at the start only, and taken again once it
    // reads if it couldn't be read; written 1.5 s after the last turn of a
    // window)
    StateFile {
        id: historyFile

        name: "alarm-history.json"
        shape: "array"
        tag: "alarm"
        follow: false
        delay: 1500
        onTaken: (value, outside) => {
            // (mended after it couldn't be read: the file's history)
            if (outside) {
                root.history = Array.isArray(value) ? value : [];
                return;
            }
            // (what was written down before the file was handed over is
            // kept after what it holds)
            const early = root.history;
            root.history = (Array.isArray(value) ? value : []).concat(early);
            if (early.length > 0)
                historyFile.save(root.history);
            root.tryStart();
        }
    }

    // ---- the windows ------------------------------------------------------

    Tile {
        id: outlet

        key: "outlet"
        legend: "CORE OUTLET\nTEMP HI"
        what: "CPU temperature over the limit"
        fitted: Plant.hasTemperature
        active: Plant.overTemp
        detail: active ? Math.round(Plant.temperature) + " °C" : ""
    }
    Tile {
        id: pressure

        key: "pressure"
        legend: "PRIMARY\nPRESS HI"
        what: "Memory nearly full"
        active: Plant.pressure * 100 >= Config.alarms.memoryPercent
        detail: active ? Math.round(Plant.pressure * 100) + "% in use" : ""
    }
    Tile {
        id: load

        key: "load"
        legend: "NEUTRON FLUX\nSUSTAINED HI"
        what: "Load average over the core count (times alarms.loadPerCore)"
        warn: true
        active: Plant.monitor.coreCount > 0 && Plant.monitor.load5 >= Plant.monitor.coreCount * Math.max(0.1, Config.alarms.loadPerCore)
        detail: active ? `load ${Plant.monitor.load5.toFixed(1)} on ${Plant.monitor.coreCount} cores` : ""
    }
    Tile {
        id: battery

        readonly property UPowerDevice dev: UPower.displayDevice
        readonly property int percent: Math.round((dev?.percentage ?? 0) * 100)

        key: "battery"
        legend: "STATION\nBATTERY LO"
        what: "Running on a low battery"
        warn: true
        fitted: !!dev?.isLaptopBattery
        active: fitted && UPower.onBattery && percent <= Math.max(0, ...Array.from(Config.battery.warnLevels))
        detail: active ? percent + "%" : ""
    }
    Tile {
        id: charger

        readonly property UPowerDevice dev: UPower.displayDevice
        // plugged in, and the battery running down all the same
        readonly property bool draining: !UPower.onBattery && dev?.state === UPowerDeviceState.Discharging && Math.abs(dev.changeRate) >= 1
        // ... for long enough that it isn't the moment of plugging in
        property bool sustained: false
        // what the charger offers, where the port says (USB-C); 0 unknown
        readonly property real watts: Charger.watts
        readonly property bool small: !UPower.onBattery && watts > 0 && watts < Config.alarms.chargerWatts

        key: "charger"
        legend: "OFFSITE POWER\nDEGRADED"
        what: "The charger can't keep up"
        warn: true
        fitted: !!dev?.isLaptopBattery
        active: fitted && (sustained || small)
        detail: !active ? "" : sustained ? `battery draining at ${Math.abs(dev?.changeRate ?? 0).toFixed(0)} W while plugged in` : `${Math.round(watts)} W charger, under ${Config.alarms.chargerWatts} W`
        onDrainingChanged: if (!draining)
            sustained = false
    }
    Tile {
        id: dispatch

        key: "dispatch"
        legend: "LOAD DISPATCH\nMISMATCH"
        what: "The power mode didn't follow the power-mode key"
        warn: true
        fitted: PowerMode.platform.length > 0
        active: PowerMode.refused && PowerMode.apart
        detail: active ? `firmware at ${PowerMode.platform}, the rest still ${PowerMode.name(PowerProfiles.profile)}` : ""
        report: active ? [`The firmware's power profile is ${PowerMode.platform}.`, `The power-profiles daemon was asked ${PowerMode.attempts} times to follow and still has ${PowerMode.name(PowerProfiles.profile)}.`, "Pick a mode on the power supply panel, or check the daemon (TLP's tlp-pd, or power-profiles-daemon)."] : []
    }
    Timer {
        running: charger.draining && !charger.sustained
        interval: 90000
        onTriggered: charger.sustained = true
    }
    Tile {
        id: units

        key: "units"
        legend: "SAFETY SYSTEM\nFAULT"
        what: "Failed system units"
        open: line => Units.show(String(line).trim().split(/\s+/)[0], false)
    }
    Tile {
        id: userUnits

        key: "userUnits"
        legend: "AUX SYSTEM\nFAULT"
        what: "Failed user units"
        open: line => Units.show(String(line).trim().split(/\s+/)[0], true)
        warn: true
    }
    Tile {
        id: journal

        key: "journal"
        legend: "PLANT COMPUTER\nCRITICAL"
        what: "Critical messages in the journal"
        // Messages are things that happened, not a state that stands: once
        // seen (ACK) they are done with, so the window clears and RESET
        // can follow at once, instead of standing until they are
        // alarms.journalMinutes old. The same message logged again later
        // is a new one.
        onAcknowledged: {
            const seen = Object.assign({}, root.journalSeen);
            for (const k of root.journalKeys)
                seen[k] = true;
            root.journalSeen = seen;
            // (any new one is news, however soon after)
            journal.ackedLevel = 0;
            root.save();
            journalProbe.go();
        }
    }
    Tile {
        id: trip

        key: "trip"
        legend: "UNPLANNED\nSHUTDOWN"
        what: "The machine went down without shutting down"
        active: Safety.tripped
        onAcknowledged: Safety.tripped = false
        detail: active && Safety.lastTrip > 0 ? "last seen " + Qt.formatDateTime(new Date(Safety.lastTrip), "d MMM hh:mm") : ""
    }
    Tile {
        id: volume

        key: "volume"
        legend: "STORAGE POOL\nLEVEL HI"
        what: "A filesystem is nearly full"
        // a report line is "<mount> <pct>%": the pool window on that mount
        open: line => {
            const l = String(line);
            Storage.show(l.includes(" ") ? l.slice(0, l.lastIndexOf(" ")) : l);
        }
        warn: true
    }
    Tile {
        id: drive

        key: "drive"
        legend: "STORAGE POOL\nINTEGRITY"
        what: "A drive reports SMART trouble"
    }
    Tile {
        id: burnup

        key: "burnup"
        legend: "FUEL BURNUP\nHI"
        what: "The flake's pin is getting old"
        warn: true
        fitted: false
    }
    Tile {
        id: restart

        key: "restart"
        legend: "RESTART\nREQUIRED"
        what: "The running kernel isn't the installed one"
        warn: true
    }
    Tile {
        id: vpn

        key: "vpn"
        legend: "CONTAINMENT\nVPN LOST"
        what: "A VPN went down without the lever"
        warn: true
        fitted: Config.network.vpn.alarm
        active: Network.vpnDropped
        detail: active ? Network.vpnDroppedName + " dropped" : ""
        report: active ? [`${Network.vpnDroppedName} went down without the VPN lever and didn't come back within 10 seconds.`, "Bring it up again with the VPN lever on the network panel, or `crit-shell ipc call vpn up`."] : []
    }
    Tile {
        id: netmon

        key: "netmon"
        legend: "EFFLUENT\nRADIATION HI"
        what: "Suspicious network traffic"
        fitted: Config.netmon.watch
        active: NetMon.redCount > 0
        // a new red trust key rings it again after ACK, not one more socket
        level: NetMon.redKeys
        detail: active ? NetMon.alarmLines[0] + (NetMon.redCount > 1 ? ` (+${NetMon.redCount - 1})` : "") : ""
        report: NetMon.alarmLines
        // the effluent monitor, on the socket the line is about
        open: line => NetMon.show(NetMon.marks.find(m => m.line === line)?.id ?? "")
    }

    Tile {
        id: ids

        key: "ids"
        legend: "PERIMETER\nINTRUSION"
        what: "The packet detector raised an alert"
        // severity 1 is an alarm; the rest only want a look
        warn: !Perimeter.idsRed
        fitted: Config.netmon.ids.enabled
        active: Perimeter.idsOpen.length > 0
        level: Perimeter.idsOpen.length
        // (from the lines themselves: they empty before `active` follows)
        detail: Perimeter.idsLines.length > 0 ? Perimeter.idsLines[0] + (Perimeter.idsOpen.length > 1 ? ` (+${Perimeter.idsOpen.length - 1})` : "") : ""
        report: Perimeter.idsLines
        open: line => NetMon.show("")
        // alerts are things that happened: once seen, done with (the
        // same signature and address ring again after netmon.ids.hold)
        onAcknowledged: {
            Perimeter.ackIds();
            ids.ackedLevel = 0;
        }
    }
    Tile {
        id: firewall

        key: "firewall"
        legend: "CONTAINMENT\nPRESSURE HI"
        what: "The firewall refused a burst of connections from one source"
        warn: true
        fitted: Config.netmon.firewall.enabled
        active: Perimeter.fwOpen.length > 0
        level: Perimeter.fwOpen.length
        // (from the lines themselves: they empty before `active` follows)
        detail: Perimeter.fwLines.length > 0 ? Perimeter.fwLines[0] + (Perimeter.fwOpen.length > 1 ? ` (+${Perimeter.fwOpen.length - 1})` : "") : ""
        report: Perimeter.fwLines
        open: line => NetMon.show("")
        onAcknowledged: {
            Perimeter.ackFw();
            firewall.ackedLevel = 0;
        }
    }

    // ---- the windows scripts trip -------------------------------------------

    // what scripts have tripped and not cleared: { key: { legend, text, warn, at } }
    property var scripted: ({})

    // "BACKUP|FAILED" or "backup failed": two lines of at most 16, capitals
    function legendFrom(s: string): string {
        let lines = String(s).toUpperCase().split(/\s*(?:\||\\n|\n)\s*/).filter(l => l.length > 0);
        if (lines.length === 1 && lines[0].length > 16) {
            // too long for one line: break it at the space nearest the middle
            const w = lines[0];
            let at = -1;
            for (let i = 0; i < w.length; i++)
                if (w[i] === " " && (at < 0 || Math.abs(i - w.length / 2) < Math.abs(at - w.length / 2)))
                    at = i;
            if (at > 0)
                lines = [w.slice(0, at), w.slice(at + 1)];
        }
        return lines.slice(0, 2).map(l => l.length > 16 ? l.slice(0, 15) + "…" : l).join("\n") || "AUXILIARY\nALARM";
    }

    // trip (or update) a script's window; "" when it is up, else why not
    // (refused while scripts.json can't be read: it says so)
    function scriptTrip(key: string, legend: string, text: string, warn: bool): string {
        if (!/^[A-Za-z0-9][\w.-]{0,31}$/.test(key))
            return "a key is a word: letters, digits, _ . -";
        if (builtIn.includes(key))
            return key + " is one of the board's own windows";
        if (!scriptsFile.canChange())
            return scriptsFile.refusal;
        const t = aux.find(x => x.key === key) ?? aux.find(x => x.key === "");
        if (!t)
            return "every auxiliary window is in use: clear one first";
        // the window before the condition, so it trips as itself
        t.key = key;
        t.legend = legendFrom(legend || key);
        t.what = "Tripped by a script (" + key + ")";
        t.warn = warn;
        t.detail = text;
        t.report = text ? [text] : [];
        t.active = true;
        const s = Object.assign({}, scripted);
        s[key] = {
            legend: t.legend,
            text: text,
            warn: warn,
            at: s[key]?.at ?? Date.now()
        };
        scripted = s;
        scriptsFile.save(scripted);
        return "";
    }

    // false too while scripts.json can't be read (refused)
    function scriptClear(key: string): bool {
        const t = aux.find(x => x.key === key && key !== "");
        if (!t || !scriptsFile.canChange())
            return false;
        t.active = false;
        t.detail = "";
        t.report = [];
        // never latched (the board off, or the window disabled): nothing
        // to put out
        if (!t.latched)
            freeAux(t);
        const s = Object.assign({}, scripted);
        delete s[key];
        scripted = s;
        scriptsFile.save(scripted);
        return true;
    }

    function freeAux(t: var): void {
        t.active = false;
        t.key = "";
        t.legend = "";
        t.what = "";
        t.detail = "";
        t.report = [];
        t.heldDetail = "";
        t.heldReport = [];
        t.warn = false;
    }

    // what was tripped before the shell started: up again before the
    // board's first evaluation, so `known` decides what rings
    function restoreScripts(file: var): void {
        const s = file && typeof file === "object" ? file : {};
        for (const key in s)
            if (!scripted[key] && scriptTrip(key, s[key]?.legend ?? key, s[key]?.text ?? "", !!s[key]?.warn) !== "")
                Logger.warn("alarm", `script window ${key} not restored`);
    }

    // scripts.json read again once it could be read again: its windows are
    // the ones up (one up that it hasn't is cleared, one it has comes up)
    function takeScripts(file: var): void {
        const s = file && typeof file === "object" ? file : {};
        for (const key in scripted)
            if (!(key in s))
                scriptClear(key);
        restoreScripts(s);
    }

    // (the shell's own: read at the start only, and taken again once it
    // reads if it couldn't be read)
    StateFile {
        id: scriptsFile

        name: "scripts.json"
        tag: "alarm"
        follow: false
        delay: 500
        onTaken: (value, outside) => {
            if (outside && root.ready)
                root.takeScripts(value);
            else
                root.tryStart();
        }
    }

    Tile {
        id: aux0

        key: ""
        fitted: key !== ""
    }
    Tile {
        id: aux1

        key: ""
        fitted: key !== ""
    }
    Tile {
        id: aux2

        key: ""
        fitted: key !== ""
    }
    Tile {
        id: aux3

        key: ""
        fitted: key !== ""
    }
    Tile {
        id: aux4

        key: ""
        fitted: key !== ""
    }
    Tile {
        id: aux5

        key: ""
        fitted: key !== ""
    }

    // ---- the checks that have to ask ---------------------------------------

    component Probe: Process {
        id: probe

        signal done(string text, int code)

        function go(): void {
            if (!running)
                running = true;
        }

        stdout: StdioCollector {
            id: collected
        }
        onExited: code => probe.done(collected.text, code)
    }

    // the journal messages on the board now, and the ones acknowledged
    // (each as "time message")
    property var journalKeys: []
    property var journalSeen: ({})

    function failedUnits(t: var, text: string, code: int): void {
        const names = text.split("\n").map(l => l.trim().split(/\s+/)[0]).filter(n => n.length > 0);
        t.fitted = code === 0;
        t.detail = names.slice(0, 3).join(", ") + (names.length > 3 ? ` +${names.length - 3}` : "");
        t.report = names;
        t.level = names.length;
        t.active = code === 0 && names.length > 0;
    }

    Probe {
        id: unitsProbe

        command: ["systemctl", "--failed", "--no-legend", "--plain", "--no-pager"]
        onDone: (text, code) => root.failedUnits(units, text, code)
    }
    Probe {
        id: userUnitsProbe

        command: ["systemctl", "--user", "--failed", "--no-legend", "--plain", "--no-pager"]
        onDone: (text, code) => root.failedUnits(userUnits, text, code)
    }
    Probe {
        id: journalProbe

        // The line between the messages and those of them that are passed
        // over: crashes of processes whose core limit is 1, which is how a
        // test that crashes one on purpose marks it (no_core in
        // tools/rig/rig.py). Any other crash is news.
        readonly property string planned: "-- planned --"

        // (short-unix: each line's time is what tells one occurrence of a
        // message from the next. The planned ones are asked for second, so
        // that one logged in between is not missed there.)
        command: ["sh", "-c", 'journalctl "$@"; code=$?; echo "$0"; journalctl "$@" COREDUMP_RLIMIT=1; exit $code', planned, "-b", "-q", "--no-pager", "-o", "short-unix", "-n", "200", "-p", String(Math.max(0, Math.min(7, Config.alarms.journalPriority))), "--since=-" + Math.max(1, Config.alarms.journalMinutes) + "min"]
        onDone: (said, code) => {
            const [text, crashed] = said.split(planned + "\n");
            const passed = new Set((crashed ?? "").split("\n"));
            const ignore = Array.from(Config.alarms.journalIgnore).filter(s => s.length > 0);
            // not before the acknowledged ones are read back (start() asks
            // again)
            if (!root.ready)
                return;
            const seen = new Set();
            const keys = [];
            const still = {};
            for (const line of text.split("\n")) {
                // "1797428012.136000 host ident[pid]: message"
                const m = line.match(/^(\d+\.\d+) \S+ (?:[^:]*?: )?(.*)$/);
                const message = (m ? m[2] : line).trim();
                if (message.length === 0 || passed.has(line) || ignore.some(s => line.includes(s)))
                    continue;
                const key = (m ? m[1] : "") + " " + message;
                if (root.journalSeen[key]) {
                    still[key] = true;
                    continue;
                }
                keys.push(key);
                seen.add(message);
            }
            // (what has aged out of the window needn't be remembered)
            root.journalSeen = still;
            root.journalKeys = keys;
            const first = seen.values().next().value ?? "";
            journal.fitted = code === 0;
            journal.detail = seen.size > 0 ? (first.length > 64 ? first.slice(0, 63) + "…" : first) + (seen.size > 1 ? ` +${seen.size - 1}` : "") : "";
            journal.report = Array.from(seen);
            journal.level = seen.size;
            journal.active = code === 0 && seen.size > 0;
        }
    }
    Probe {
        id: volumeProbe

        // GNU df; one line per device, so a btrfs or bind mount counts once
        command: ["df", "--output=source,pcent,target", "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs", "-x", "overlay", "-x", "squashfs", "-x", "iso9660", "-x", "ramfs"]
        onDone: (text, code) => {
            const seen = new Set();
            const full = [];
            for (const line of text.split("\n").slice(1)) {
                const m = line.trim().match(/^(\S+)\s+(\d+)%\s+(.+)$/);
                if (!m || seen.has(m[1]))
                    continue;
                seen.add(m[1]);
                if (Number(m[2]) >= Config.alarms.diskPercent)
                    full.push(`${m[3]} ${m[2]}%`);
            }
            volume.fitted = code === 0 || seen.size > 0;
            volume.detail = full.slice(0, 3).join(", ");
            volume.report = full;
            volume.level = full.length;
            volume.active = full.length > 0;
        }
    }
    Probe {
        id: driveProbe

        // UDisks keeps each drive's SMART state; reading it wakes nothing
        command: ["busctl", "--system", "--json=short", "call", "org.freedesktop.UDisks2", "/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"]
        onDone: (text, code) => {
            const bad = [];
            let drives = 0;
            try {
                const objects = JSON.parse(text).data[0];
                for (const path in objects) {
                    const o = objects[path];
                    const name = o["org.freedesktop.UDisks2.Drive"]?.Model?.data || path.split("/").pop();
                    const ata = o["org.freedesktop.UDisks2.Drive.Ata"];
                    const nvme = o["org.freedesktop.UDisks2.NVMe.Controller"];
                    if (ata?.SmartSupported?.data && ata?.SmartEnabled?.data) {
                        drives++;
                        if (ata.SmartFailing?.data)
                            bad.push(name + " failing");
                    }
                    if (nvme) {
                        drives++;
                        const warnings = nvme.SmartCriticalWarning?.data ?? [];
                        const worn = nvme.SmartPercentageUsed?.data ?? 0;
                        if (warnings.length > 0)
                            bad.push(`${name} ${warnings.join(" ")}`);
                        else if (worn >= 95)
                            bad.push(`${name} ${worn}% worn`);
                    }
                }
            } catch (err) {}
            drive.fitted = drives > 0;
            drive.detail = bad.slice(0, 2).join(", ");
            drive.report = bad;
            drive.level = bad.length;
            drive.active = bad.length > 0;
        }
    }
    Probe {
        id: restartProbe

        // NixOS: the system booted against the one switched to since
        command: ["sh", "-c", "for s in booted current; do for l in kernel initrd kernel-modules; do readlink /run/$s-system/$l || exit 3; done; echo --; done"]
        onDone: (text, code) => {
            const halves = text.split("--\n");
            restart.fitted = code === 0 && halves.length >= 2;
            const stale = restart.fitted && halves[0] !== halves[1];
            restart.detail = stale ? "reboot to run the new kernel" : "";
            restart.active = stale;
        }
    }

    // the flake's pin: how long ago the watched input was last updated
    readonly property string flakePath: {
        const p = Config.alarms.flakeLock;
        if (!p)
            return "/etc/nixos/flake.lock";
        return p.startsWith("~") ? Quickshell.env("HOME") + p.slice(1) : p;
    }
    // when the pin was made, seconds since the epoch; 0 unknown
    property real pinned: 0

    function checkPin(): void {
        const days = pinned > 0 ? Math.floor((Date.now() / 1000 - pinned) / 86400) : 0;
        burnup.fitted = pinned > 0 && Config.alarms.flakeDays > 0;
        const old = burnup.fitted && days >= Config.alarms.flakeDays;
        burnup.detail = old ? `${Config.alarms.flakeInput} pinned ${days} days ago` : "";
        burnup.active = old;
    }

    FileView {
        path: root.flakePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let when = 0;
            try {
                const lock = JSON.parse(text());
                let node = lock.nodes?.[lock.root ?? "root"]?.inputs?.[Config.alarms.flakeInput];
                if (Array.isArray(node))
                    node = node[0];
                when = Number(lock.nodes?.[node]?.locked?.lastModified) || 0;
            } catch (err) {}
            root.pinned = when;
            root.checkPin();
        }
        onLoadFailed: {
            root.pinned = 0;
            root.checkPin();
        }
    }

    property int rounds: 0

    Timer {
        running: Config.alarms.enabled && root.ready
        interval: Math.max(10, Config.alarms.interval) * 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            unitsProbe.go();
            userUnitsProbe.go();
            journalProbe.go();
            volumeProbe.go();
            // the running system changes only with a switch, and the
            // reboot it asks for is no hurry: every tenth round
            if (root.rounds % 10 === 0)
                restartProbe.go();
            // SMART moves slowly: every thirtieth round
            if (root.rounds % 30 === 0)
                driveProbe.go();
            root.checkPin();
            root.rounds++;
            if (root.rounds === 2) {
                root.settled = true;
                root.save();
            }
        }
    }

    // what alarms.json holds: the acknowledged windows, and the journal
    // messages already seen
    function takeKnown(file: var): void {
        known = file && typeof file === "object" ? file : {};
        const seen = {};
        for (const k of known.journalSeen ?? [])
            seen[k] = true;
        journalSeen = seen;
    }

    // (the shell's own: read at the start only, and taken again once it
    // reads if it couldn't be read. The board goes on meanwhile: a window
    // is still acknowledged and reset, only not written down)
    StateFile {
        id: store

        name: "alarms.json"
        tag: "alarm"
        follow: false
        onTaken: (value, outside) => {
            if (value && typeof value === "object")
                root.takeKnown(value);
            if (!outside)
                root.tryStart();
        }
    }

    IpcHandler {
        target: "alarms"

        // every annunciator window and its state
        function list(): string {
            const stages = ["clear", "ALARM (first out)", "ALARM", "standing", "cleared"];
            return root.tiles.filter(t => t.key).map(t => `${t.key.padEnd(10)} ${(t.inService ? stages[t.stage] : "not fitted").padEnd(18)} ${t.say}`).join("\n");
        }
        // acknowledge what is flashing
        function ack(): string {
            return root.ack() + " acknowledged";
        }
        // clear what has been acknowledged and is over
        function reset(): string {
            return root.reset() + " reset";
        }
        // the lamp test
        function test(): void {
            root.pulseTest();
        }
        // the last turns of the windows (trips, ACK, clears, RESET), oldest
        // first
        function history(count: int): string {
            const h = root.history.slice(-Math.max(1, count > 0 ? count : 20));
            if (h.length === 0)
                return "nothing on record";
            return h.map(e => `${Qt.formatDateTime(new Date(e.at), "yyyy-MM-dd HH:mm:ss")}  ${(e.first ? "FIRST OUT" : e.ev.toUpperCase()).padEnd(9)}  ${e.key.padEnd(10)} ${e.detail || e.what}`).join("\n");
        }
        // light a spare window for a script: key its own name, legend's two
        // lines split at | ("BACKUP|FAILED"), text what it says
        function trip(key: string, legend: string, text: string): string {
            return root.scriptTrip(key, legend, text, false) || "tripped " + key;
        }
        // the same, amber
        function warn(key: string, legend: string, text: string): string {
            return root.scriptTrip(key, legend, text, true) || "tripped " + key + " (warning)";
        }
        // the script's cause is gone
        function clear(key: string): string {
            if (!scriptsFile.canChange())
                return scriptsFile.refusal;
            return root.scriptClear(key) ? "cleared " + key : "no script window " + key;
        }
    }
}
