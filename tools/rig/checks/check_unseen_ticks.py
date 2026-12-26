# tools/rig/checks/check_unseen_ticks.py
"""What the services do while nobody looks: the shared ambient tick stops
with the bar hidden, the screens off or no reader; the radiation monitor
steps only while a view shows it and makes up the dose when one comes
back; toasts that stay until put away, or are held, are not counted down;
the emoji tables are read the first time the picker opens, not at the
start; the default settings are parsed once, not at every save; the clock
goes by the second only for whoever shows the seconds; the plant is sampled
slower with nobody at the machine; what was left open stops behind dark
screens; the clock is right again after a sleep; the core monitor redraws
the frame a few times a second at most, and the dashboard no other window;
and the lock steps once a second while it is left alone, and not at all
with the screens off."""

import os
import time

from check_cpu import Wire, _wakeups, screens_off
from rig import on_rig

RIG = {}


def _commits(rig, wire, surface, seconds):
    """The commits a second of that surface, off the protocol log."""
    wire.read_to(os.path.getsize(rig.shell_log))
    began = time.monotonic()
    time.sleep(seconds)
    counts = wire.read_to(os.path.getsize(rig.shell_log))
    assert wire.name, "no surface in the shell's log: is WAYLAND_DEBUG=client still what libwayland reads?"
    return counts.get(surface, 0) / (time.monotonic() - began)


def check_pulse_stops_unseen(rig):
    """The bar's core keeps the tick going; the bar hidden or the screens
    off stop it, and it comes back with them."""
    # a hidden bar still shows under a pointer left at its edge by the
    # check before, and a bar that shows keeps the tick
    w, h = rig.size
    rig.move(w // 2, h // 2)
    rig.wait_probe("Pulse.ticking", True, 10)
    rig.ipc("bar", "toggle")
    try:
        rig.wait_probe("Pulse.ticking", False, 10)
        assert rig.probe("Pulse.running"), "Pulse.running is the permission flag and must stay true"
    finally:
        rig.ipc("bar", "toggle")
    rig.wait_probe("Pulse.ticking", True, 10)
    rig.probe("Idle.screensOff = true")
    try:
        rig.wait_probe("Pulse.ticking", False, 5)
        t = rig.probe("Pulse.time")
        time.sleep(1)
        assert rig.probe("Pulse.time") == t, "the tick went on with the screens off"
    finally:
        rig.probe("Idle.screensOff = false")
    rig.wait_probe("Pulse.ticking", True, 5)


def check_radiation_steps_only_watched(rig):
    """Unwatched, the tube is not stepped; the operator page makes it count
    once a second and catches the dose up the moment it shows."""
    assert not rig.probe("Radiation.ticking"), "the radiation monitor ticks with nothing on show"
    # (the rate held: it follows the load, and a sample taken between the
    # catching up and the look at it would be compared with another's dose)
    rig.probe("Plant.monitor.running = false")
    # an hour unseen: the dose for it is added when a view comes back
    rig.probe("Radiation.lastTick = Date.now() - 3600000")
    before = rig.probe("Radiation.shiftDose")
    rig.ipc("dashboard", "open", "operator")
    try:
        rig.wait_probe("Radiation.ticking", True, 10)
        rate = rig.probe("Radiation.trueRate")
        got = rig.probe("Radiation.shiftDose") - before
        assert got >= rate * 0.99, "the hour unseen added %s µSv, not about %s" % (got, rate)
        assert rig.probe("Radiation.trace.length") > 0, "the trend came back empty"
    finally:
        rig.probe("Plant.monitor.running = true")
        rig.ipc("dashboard", "close")
        rig.wait_plate("dashboard", False)
    rig.wait_probe("Radiation.ticking", False, 10)
    # unseen again, the meter reads its mean: left at its last reading, the
    # alarm would be taken from that for a moment as the next view opened
    off = rig.probe("Math.abs(Radiation.cps - Radiation.trueRate * Radiation.sensitivity)")
    assert off < 1e-9, "the unseen meter is %s counts a second off its mean" % off


def check_sticky_toast_not_counted(rig):
    """A toast up until put away, or one held under the pointer, needs no
    countdown; a timed one does, and still goes when its time is up."""
    try:
        rig.probe('Toasts.show("Rig sticky", "", "info", "info", 0)')
        rig.wait_probe("Toasts.toasts.length", 1, 5)
        assert rig.probe("Toasts.counting") == 0, "a sticky toast is counted down"
        rig.probe('Toasts.show("Rig timed", "", "info", "info", 1500)')
        rig.wait_probe("Toasts.counting", 1, 5)
        rig.probe("Toasts.toasts[1].held = true")
        rig.wait_probe("Toasts.counting", 0, 5)
        rig.probe("Toasts.toasts[1].held = false")
        rig.wait_probe("Toasts.counting", 1, 5)
        rig.wait_probe("Toasts.toasts.length", 1, 6)
        assert rig.probe("Toasts.toasts[0].title") == "Rig sticky"
    finally:
        rig.probe("Toasts.toasts = []")


def check_emoji_tables_read_on_open(rig):
    """No table is read until the picker opens, and then only its own."""
    assert rig.probe("Emoji.emoji.table.path") == "", "the emoji table was read at the start"
    assert rig.probe("Emoji.nerd.entries.length") == 0
    rig.ipc("emoji", "open")
    try:
        rig.wait_probe("Emoji.register(Emoji.mode).entries.length > 0", True, 10)
    finally:
        rig.ipc("emoji", "close")
        rig.wait_plate("emoji", False)
    assert rig.probe("Emoji.mode") == "nerd" or rig.probe("Emoji.nerd.entries.length") == 0, "the nerd table was read unasked"


def check_defaults_parsed_once(rig):
    """A save of shell.json takes the defaults from the parse already made."""
    rig.write_config({"bar": {"clock": {"showSeconds": True}}})
    rig.wait_probe("Config.defaultsRead.doc !== undefined", True, 10)
    rig.probe("Config.defaultsRead.doc.rigMark = 1")
    rig.write_config({"bar": {"clock": {"showSeconds": False}}})
    rig.wait_probe("Config.bar.clock.showSeconds", False, 10)
    time.sleep(0.5)
    assert rig.probe("Config.defaultsRead.doc.rigMark") == 1, "the defaults were parsed again"


def check_clock_goes_by_the_minute(rig):
    """Nothing shows the seconds, or the screens are off: the clock wakes
    once a minute. A view of them has it right at once, and `now` never
    changes with the second."""
    rig.write_config({"bar": {"clock": {"showSeconds": False}}})
    try:
        rig.wait_probe("Time.ticking", False, 10)
        assert rig.probe("Time.seconds") == "00", "the clock goes by the second for nobody"
        rig.write_config({"bar": {"clock": {"showSeconds": True}}})
        rig.wait_probe("Time.ticking", True, 10)
        for _ in range(3):
            # (either side of a second's turn)
            off = rig.probe("((new Date().getSeconds() - Number(Time.seconds)) + 60) % 60")
            assert off in (0, 1), "the seconds are %s behind" % off
            time.sleep(0.4)
        assert rig.probe("Time.now.getSeconds()") == 0, "Time.now goes by the second"
        rig.probe("Idle.screensOff = true")
        rig.wait_probe("Time.ticking", False, 5)
        rig.probe("Idle.screensOff = false")
        # in one go with the screens coming on, not a second after
        off = rig.probe("(() => { Idle.screensOff = true; Idle.screensOff = false; return ((new Date().getSeconds() - Number(Time.seconds)) + 60) % 60; })()")
        assert off in (0, 1), "the seconds are %s behind as the screens come on" % off
    finally:
        rig.probe("Idle.screensOff = false")
        rig.write_config({"bar": {"clock": {"showSeconds": True}}})


def check_clock_right_after_a_sleep(rig):
    """The clock's timer stands still while the machine sleeps: it looks at
    the time as logind says it is awake, with the lock turned off too. (No
    logind in a rig: the clock is stopped, and the signal given by hand.)"""
    rig.write_config({"lock": {"enabled": False}, "bar": {"clock": {"showSeconds": True}}})
    behind = "((new Date().getSeconds() - Number(Time.seconds)) + 60) % 60"
    try:
        rig.wait_probe("[root.lock.item === null, Time.ticking]", [True, True], 10)
        rig.probe("Time.source.enabled = false")
        time.sleep(3)
        assert rig.probe(behind) >= 2, "the clock went on though it was stopped"
        off = rig.probe("(() => { WakeAlarms.logind.prepareForSleep(false); return %s; })()" % behind)
        assert off in (0, 1), "awake again, the clock is %s s behind" % off
    finally:
        rig.probe("Time.source.enabled = true")
        rig.write_config({"lock": {"enabled": True}})


def check_energy_over_a_long_wait(rig):
    """The energy meter counts the whole of the wait between two samples,
    at a long plant.interval with the screens off too (five intervals), and
    not the hours of a sleep."""
    rig.write_config({"plant": {"interval": 20000, "tempWarn": 500}})
    span = "(() => { const was = [Generator.lastSample, Generator.lastPace]; const now = Date.now(); " \
           "Generator.lastSample = now - %d; Generator.lastPace = %s; const s = Generator.span(now); " \
           "Generator.lastSample = was[0]; Generator.lastPace = was[1]; return Math.round(s); })()"
    try:
        rig.wait_probe("Generator.meter.interval", 20000, 10)
        assert rig.probe(span % (20000, "Plant.pace")) == 20
        rig.probe("Idle.screensOff = true")
        rig.wait_probe("Generator.meter.interval", 100000, 5)
        got = rig.probe(span % (100000, "Plant.pace"))
        assert got == 100, "a sample of 100 s with the screens off is metered as %s s" % got
        # the screens gone off in the middle of a wait: that and a slow one
        assert rig.probe(span % (118000, "20000")) == 118
        assert rig.probe(span % (3600000, "Plant.pace")) == 150, "an hour asleep is metered"
        # back on: the wait that ends now was a slow one
        rig.probe("Idle.screensOff = false")
        rig.wait_probe("Generator.meter.interval", 20000, 5)
        assert rig.probe(span % (95000, "100000")) == 95
        # the usual pace: half a minute at most, as ever
        rig.write_config({"plant": {"interval": 2000}})
        rig.wait_probe("Generator.meter.interval", 2000, 10)
        assert rig.probe(span % (3600000, "Plant.pace")) == 30
        # and it is what the meter goes by
        rig.probe("Generator.meter.refresh()")
        assert rig.probe("Generator.lastPace") == 2000
    finally:
        rig.probe("Idle.screensOff = false")
        rig.write_config({"plant": {"interval": 2000, "tempWarn": 0}})


def check_plant_slower_unattended(rig):
    """With the screens off the plant (which the alarms go by) is sampled
    every fifth beat, at the full pace again near the outlet's limit, and
    at once when somebody is back; the trace keeps its time."""
    # (a limit this machine is nowhere near, whatever else it is doing)
    rig.write_config({"plant": {"tempWarn": 500}})
    try:
        rig.wait_probe("Plant.tempWarn", 500, 10)
        full = rig.probe("Config.plant.interval")
        assert rig.probe("[Plant.monitor.interval, Generator.meter.interval]") == [full, full]
        rig.probe("Idle.screensOff = true")
        rig.wait_probe("[Plant.monitor.interval, Generator.meter.interval]", [5 * full, 5 * full], 5)
        assert rig.probe("Plant.monitor.running"), "the alarms go by the plant's readings: it has to go on"
        # a sample that stands for five beats is five points of the trace
        before = rig.probe("Plant.flux.length")
        rig.probe("(() => { Plant.sampledAt = Date.now() - 5 * Config.plant.interval; Plant.monitor.refresh(); return true; })()")
        assert rig.probe("Plant.flux.length") == min(rig.probe("Plant.fluxCapacity"), before + 5)
        if rig.probe("Plant.hasTemperature"):
            rig.write_config({"plant": {"tempWarn": 1}})
            rig.wait_probe("Plant.monitor.interval", full, 10)
        rig.probe("Plant.sampledAt = 1000")
        rig.probe("Idle.screensOff = false")
        rig.wait_probe("Plant.monitor.interval", full, 5)
        assert rig.probe("Date.now() - Plant.sampledAt") < 1500, "no sample as somebody came back"
    finally:
        rig.probe("Idle.screensOff = false")
        rig.write_config({"plant": {"tempWarn": 0}})


def check_open_panels_stop_unseen(rig):
    """A panel or page left open stops with the screens off, and goes on
    with them: the core monitor's tube, the dashboard's first page, and the
    stopwatch's figures (its count goes on)."""
    rig.ipc("bar", "open", "core")
    try:
        rig.wait_probe("Radiation.ticking", True, 10)
        rig.probe("Idle.screensOff = true")
        rig.wait_probe("Radiation.ticking", False, 5)
        assert rig.probe("Radiation.listeners") == 1, "the panel was to be left open"
        rig.probe("Idle.screensOff = false")
        rig.wait_probe("Radiation.ticking", True, 5)
    finally:
        rig.probe("Idle.screensOff = false")
        rig.ipc("bar", "close")
    rig.ipc("dashboard", "open", "dashboard")
    try:
        rig.wait_probe("Players.glanced", True, 10)
        rig.probe("Idle.screensOff = true")
        rig.wait_probe("Players.glanced", False, 5)
        rig.probe("Idle.screensOff = false")
        rig.wait_probe("Players.glanced", True, 5)
    finally:
        rig.probe("Idle.screensOff = false")
        rig.ipc("dashboard", "close")
        rig.wait_plate("dashboard", False)
    rig.probe("(() => { Chrono.watchers++; Chrono.swToggle(); return true; })()")
    try:
        rig.wait_probe("Chrono.elapsed > 0", True, 5)
        rig.probe("Idle.screensOff = true")
        shown = rig.probe("Chrono.elapsed")
        time.sleep(1)
        assert rig.probe("Chrono.elapsed") == shown, "the stopwatch's figures go on with the screens off"
        rig.probe("Idle.screensOff = false")
        rig.wait_probe("Chrono.elapsed >= %d" % (shown + 1000), True, 1)
    finally:
        rig.probe("Idle.screensOff = false")
        rig.probe("(() => { Chrono.watchers--; Chrono.swToggle(); return true; })()")


def check_open_lists_stop_unseen(rig):
    """The lists that are read again and again while they are open are not
    read with the screens off, and are again as those come on: the fuel
    channels, every process, the units and the drives."""
    def stops(what, reads):
        rig.wait_probe(reads, True, 10)
        rig.probe("Idle.screensOff = true")
        try:
            assert rig.probe(reads) is False, "%s read with the screens off" % what
        finally:
            rig.probe("Idle.screensOff = false")
        assert rig.probe(reads) is True, "%s not read again with the screens on" % what
    for panel, what, reads in (("channels", "the fuel channels are", "Channels.reader.running"), ("drives", "the drives are", "Drives.poll.running")):
        rig.ipc("bar", "open", panel)
        try:
            stops(what, reads)
        finally:
            rig.ipc("bar", "close")
        rig.wait_probe(reads, False, 10)
    for window, what, reads in (("processes", "the processes are", "Processes.reader.running"), ("units", "the units are", "Units.poll.running")):
        rig.ipc(window, "open")
        try:
            stops(what, reads)
        finally:
            rig.ipc(window, "close")
        rig.wait_probe(reads, False, 10)


# the battery's rod in the bar, there whether it shows or not
ROD = """(function () {
    const walk = o => {
        if (!o || (o.chargeSweep !== undefined && o.flash !== undefined))
            return o;
        const kids = o.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = walk(kids[i]);
            if (f)
                return f;
        }
        return null;
    };
    return walk(root.frame('').contentItem);
})()"""


def check_low_battery_rests_unseen(rig):
    """A battery nearly empty flashes its rod in the bar, and not with the
    screens off. (A rig has no battery, which reads as an empty one.)"""
    assert rig.probe(ROD + "?.low") is True, "the rod does not read as low: this check wants another way to make it"

    def seen():
        got = set()
        for _ in range(12):
            got.add(rig.probe(ROD + ".flash"))
            time.sleep(0.13)
        return got
    assert seen() == {True, False}, "a low battery does not flash"
    rig.probe("Idle.screensOff = true")
    try:
        assert seen() == {True}, "a low battery flashes with the screens off"
    finally:
        rig.probe("Idle.screensOff = false")


@on_rig(group="unseen-lock", env={"WAYLAND_DEBUG": "client"},
        config={"appearance": {"ambientFps": 5}, "plant": {"tempWarn": 500}, "lock": {"fingerprint": False, "face": False}})
def check_dashboard_redraws_no_other_window(rig):
    """The dashboard down on its first page: a sample of the plant starts no
    animation, there or on the pages slid out of view (their dials swung,
    unseen, for 0.7 s of every two). Each has the frame redrawn at the full
    rate and, as it starts, every other window of the shell once: the
    wallpaper and the edges' own."""
    wire = Wire(rig.shell_log)
    rig.ipc("dashboard", "open", "dashboard")
    try:
        rig.wait_plate("dashboard", True)
        time.sleep(3)
        for _ in range(3):
            wire.read_to(os.path.getsize(rig.shell_log))
            time.sleep(7)
            counts = wire.read_to(os.path.getsize(rig.shell_log))
            others = counts.get("criticality-wallpaper", 0) + counts.get("criticality-exclusion", 0)
            if others == 0:
                break
    finally:
        rig.ipc("dashboard", "close")
        rig.wait_plate("dashboard", False)
    assert others == 0, "in seven seconds of the dashboard the wallpaper and the edges commit %d times: %s" % (others, counts)
    return "the frame commits %.1f times a second" % (counts.get("criticality-shell", 0) / 7)


@on_rig(group="unseen-lock", env={"WAYLAND_DEBUG": "client"},
        config={"appearance": {"ambientFps": 5}, "plant": {"tempWarn": 500}, "lock": {"fingerprint": False, "face": False}})
def check_core_monitor_redraws_little(rig):
    """The core monitor open: its core turns in a window of its own, and
    the readings have the frame window drawn again some seven times a
    second (34 while the needles eased by the frame and the tube's figures
    changed at every step)."""
    wire = Wire(rig.shell_log)
    rig.ipc("bar", "open", "core")
    try:
        rig.wait_plate("core", True)
        time.sleep(3)
        rate = min(_commits(rig, wire, "criticality-shell", 4) for _ in range(2))
        assert rate < 15, "the frame window commits %.1f times a second under the core monitor" % rate
    finally:
        rig.ipc("bar", "close")
    return "%.1f commits a second" % rate


@on_rig(group="unseen-lock", env={"WAYLAND_DEBUG": "client"},
        config={"appearance": {"ambientFps": 5}, "plant": {"tempWarn": 500}, "lock": {"fingerprint": False, "face": False}})
def check_lock_rests(rig):
    """Left alone the lock steps once a second, all of it in the one
    redraw; somebody at it has it move at the ambient rate at once; with the
    screens off nothing of it ticks, and the clock is right as they come
    on. (Last: a locked rig stays locked, and no key is ever sent to it.)"""
    wire = Wire(rig.shell_log)
    rig.ipc("lock", "lock")
    rig.wait_for(lambda: rig.ipc("lock", "isLocked") == "true", 10, what="the lock")
    rig.wait_probe("[Pulse.resting, Pulse.ticking, Time.ticking]", [True, True, True], 10)
    time.sleep(3)
    # (a sample of the plant, every ten seconds, is a redraw of its own)
    alone = min(_commits(rig, wire, "the lock", 4) for _ in range(2))
    assert 0.5 <= alone <= 2, "left alone, the lock commits %.1f times a second (one is wanted: its clock)" % alone
    # a hand at it (what a key, a click or the pointer calls): every step
    # at once, then alone again
    rig.probe("(() => { root.lock.item.touched(); return true; })()")
    assert rig.probe("[Pulse.resting, Plant.slow]") == [False, False], "the lock does not wake to a hand"
    attended = _commits(rig, wire, "the lock", 3)
    assert attended > 3, "with somebody at it the lock commits %.1f times a second" % attended
    rig.wait_probe("Pulse.resting", True, 20)
    # so does a finger that is not known (no key goes with one): its lamp
    # lights at once, not at the next second
    rig.probe("(() => { root.lock.item.auth.rejected(); return true; })()")
    assert rig.probe("Pulse.resting") is False, "the lock does not wake to a rejected finger"
    rig.wait_probe("Pulse.resting", True, 20)
    with screens_off(rig):
        rig.wait_probe("[Pulse.ticking, Time.ticking]", [False, False], 5)
        time.sleep(1)
        beat = rig.probe("Pulse.beat")
        rate = _commits(rig, wire, "the lock", 3)
        assert rate == 0 and rig.probe("Pulse.beat") == beat, "with the screens off the lock commits %.1f times a second" % rate
        # and nothing wakes the main thread by the frame: an animation left
        # running does, some 60 times a second
        woken = min(_woken(rig, 2) for _ in range(3))
        assert woken < 30, "with the screens off and locked, the main thread wakes %.0f times a second" % woken
        off = rig.probe("(() => { Idle.screensOff = false; return ((new Date().getSeconds() - Number(Time.seconds)) + 60) % 60; })()")
        assert off in (0, 1), "the lock's clock is %s s behind as the screens come on" % off
    return "%.1f commits a second alone, %.1f attended; %.0f wakeups a second with the screens off" % (alone, attended, woken)


def _woken(rig, seconds):
    a = _wakeups(rig.shell_pid())
    time.sleep(seconds)
    return (_wakeups(rig.shell_pid()) - a) / seconds
