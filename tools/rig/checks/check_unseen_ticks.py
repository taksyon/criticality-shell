# tools/rig/checks/check_unseen_ticks.py
"""What the services do while nobody looks: the shared ambient tick stops
with the bar hidden, the screens off or no reader; the radiation monitor
steps only while a view shows it and makes up the dose when one comes
back; toasts that stay until put away, or are held, are not counted down;
the emoji tables are read the first time the picker opens, not at the
start; and the default settings are parsed once, not at every save."""

import time

RIG = {}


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
