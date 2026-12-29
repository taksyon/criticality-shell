# tools/rig/checks/check_power_switches.py
"""The power supply panel's switches (services/PowerSwitches.qml, the
BatteryPanel row): ALWAYS-ON USB and TURBO read and write their sysfs
files (here a stand-in tree under the rig's dir), TURBO the right way
round for intel_pstate's no_turbo and for cpufreq's boost; a file the
shell can't write is shown read-only, naming the NixOS option, and a
click leaves it as it was; each switch has its name on a label plate
over it and what it does on hover; AUTO SAVER (`power saver on|off`) writes
battery.autoSaver to shell.json. At the charger (PowerMode.charger, as
UPower's change calls it) the auto saver asks for power saver, keeping the
mode it was over; not before the shell is armed, not without a laptop
battery, not after a mode picked by hand; TLP's own firmware change in
its hold isn't taken for the power-mode key's, and the firmware is
followed once the hold is over. The rig has no
battery or power-profiles daemon: neither AUTO SAVER nor CONSERVATION
shows here, no profile is ever taken, and the way back on the charger
(which needs power saver to have been taken) is left untested."""

import os
import time

RIG = {"group": "power-switches"}

USB = "bus/platform/drivers/ideapad_acpi/VPC2004:00/usb_charging"
NO_TURBO = "devices/system/cpu/intel_pstate/no_turbo"
BOOST = "devices/system/cpu/cpufreq/boost"
TILE = "root.find(null, 'objectName', %r)"


def _tree(rig, name, files, mode=0o644):
    """A stand-in sysfs under the rig's dir, and the shell pointed at it."""
    top = os.path.join(rig.dir, name)
    for path, text in files.items():
        full = os.path.join(top, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        if os.path.exists(full):
            os.chmod(full, 0o644)
        with open(full, "w") as f:
            f.write(text)
        os.chmod(full, mode)
    rig.probe("PowerSwitches.error = ''")
    rig.probe("PowerSwitches.sys = %r" % top)
    rig.probe("PowerSwitches.read()")
    return top


def _file(top, path):
    with open(os.path.join(top, path)) as f:
        return f.read().strip()


def _open(rig):
    rig.ipc("bar", "open", "battery")
    rig.wait_plate("battery", True, 5)
    rig.wait_probe("!!%s" % (TILE % "switchTurbo") + " || !!%s" % (TILE % "switchUsb"), True, 5)
    rig.settle()


def _shown(rig, name):
    """Whether that switch is on show (root.find skips what isn't)."""
    return rig.probe("!!%s" % (TILE % name))


def _close(rig):
    rig.ipc("bar", "close")
    rig.wait_plate("battery", False, 5)


def _lever(rig, name):
    """The middle of a switch's lever (the tile's second item: its name, then the lever)."""
    at = rig.probe("root.spot(%s.children[1])" % (TILE % name))
    assert at, "no %s on show" % name
    return at


def check_switches_show_where_the_files_are(rig):
    """With both files there, ALWAYS-ON USB and TURBO show, each with its
    name over it, as they stand; without them, neither does."""
    _tree(rig, "sys-a", {USB: "1\n", NO_TURBO: "1\n"})
    rig.wait_probe("[PowerSwitches.hasUsb, PowerSwitches.usbOn, PowerSwitches.hasTurbo, PowerSwitches.turboOn, PowerSwitches.turboKind]",
                   [True, True, True, False, "no_turbo"], 5)
    _open(rig)
    try:
        for name, title, on in (("switchUsb", "ALWAYS-ON USB", True), ("switchTurbo", "TURBO", False)):
            assert _shown(rig, name), name
            assert rig.probe("%s.children[0].text" % (TILE % name)) == title
            assert rig.probe("%s.children[1].checked" % (TILE % name)) is on, name
            # the name over the lever
            ty = rig.probe("%s.children[0].y" % (TILE % name))
            ly = rig.probe("%s.children[1].y" % (TILE % name))
            assert ty < ly, (name, ty, ly)
        # no battery in the rig: no auto saver, no conservation
        assert not _shown(rig, "switchSaver")
        assert not _shown(rig, "switchConservation")
        assert not rig.probe("!!root.find(null, 'objectName', 'switchNote')")
    finally:
        _close(rig)
    _tree(rig, "sys-none", {"devices/system/cpu/online": "0-3\n"})
    rig.wait_probe("[PowerSwitches.hasUsb, PowerSwitches.hasTurbo]", [False, False], 5)


def check_label_plates(rig):
    """The switches' names are on label plates of one height and width,
    each whole inside its plate, the levers in a line under them; each is
    lit in a colour of its own while it is on. At the user's text size and
    a large one, all four switches made to show (the rig has no battery)."""
    _tree(rig, "sys-p", {USB: "1\n", NO_TURBO: "0\n"})
    rig.wait_probe("[PowerSwitches.hasUsb, PowerSwitches.hasTurbo]", [True, True], 5)
    try:
        for scale in (1.1, 1.35):
            rig.write_config({"appearance": {"fontScale": scale}})
            rig.wait_probe("Config.appearance.fontScale", scale, 15)
            _open(rig)
            row = "Array.from(%s.parent.children).filter(c => c.objectName.startsWith('switch'))" % (TILE % "switchTurbo")
            rig.probe("%s.forEach(s => { s.visible = true; s.checked = true; })" % row)
            rig.settle(0.6)
            if os.environ.get("RIG_KEEP_SHOTS") == "1":
                rig.shot("power-switches-%s" % scale)
            got = rig.probe("%s.map(s => { const p = s.children[0], t = Array.from(p.children).find(c => c.text === p.text), l = s.children[1];"
                            " return [s.objectName, p.width, p.height, p.mapToItem(null, 0, 0).y, l.mapToItem(null, 0, 0).y,"
                            " t.paintedWidth <= p.width - 10 && t.paintedHeight <= p.height, !t.truncated, p.y + p.height < l.y]; })" % row)
            assert [g[0] for g in got] == ["switchUsb", "switchSaver", "switchTurbo", "switchConservation"], got
            assert max(g[1] for g in got) - min(g[1] for g in got) <= 1, got
            for i in (2, 3, 4):
                assert len({g[i] for g in got}) == 1, got
            assert all(all(g[5:]) for g in got), got
            for role, name in (("hazard", "switchUsb"), ("uranium", "switchSaver"), ("coolant", "switchTurbo"), ("ion", "switchConservation")):
                assert rig.probe("%s.find(s => s.objectName === %r).colour.toString() === Colours.%s.toString()" % (row, name, role)) is True, (name, role)
            _close(rig)
    finally:
        _close(rig)
        rig.write_config({"appearance": {"fontScale": 1}})
        rig.wait_probe("Config.appearance.fontScale", 1, 15)


def check_clicks_write_the_files(rig):
    """A click throws the lever and writes the file; no_turbo is written
    the other way round (1 is turbo off)."""
    top = _tree(rig, "sys-b", {USB: "0\n", NO_TURBO: "0\n"})
    rig.wait_probe("[PowerSwitches.usbOn, PowerSwitches.turboOn]", [False, True], 5)
    _open(rig)
    try:
        rig.click(*_lever(rig, "switchUsb"))
        rig.wait_for(lambda: _file(top, USB) == "1", 5, what="usb_charging to be 1")
        rig.wait_probe("PowerSwitches.usbOn", True, 5)
        rig.wait_probe("PowerSwitches.writing", "", 5)
        rig.click(*_lever(rig, "switchTurbo"))
        rig.wait_for(lambda: _file(top, NO_TURBO) == "1", 5, what="no_turbo to be 1")
        rig.wait_probe("PowerSwitches.turboOn", False, 5)
        assert rig.probe("%s.children[1].checked" % (TILE % "switchTurbo")) is False
        rig.wait_probe("PowerSwitches.writing", "", 5)
        rig.click(*_lever(rig, "switchTurbo"))
        rig.wait_for(lambda: _file(top, NO_TURBO) == "0", 5, what="no_turbo to be 0")
        rig.wait_probe("PowerSwitches.turboOn", True, 5)
        assert rig.probe("PowerSwitches.error") == ""
    finally:
        _close(rig)


def check_boost_is_the_right_way_round(rig):
    """Without intel_pstate, cpufreq's boost: 1 is turbo on. Over IPC."""
    top = _tree(rig, "sys-c", {BOOST: "1\n"})
    rig.wait_probe("[PowerSwitches.turboKind, PowerSwitches.turboOn]", ["boost", True], 5)
    assert rig.ipc("power", "turbo", "off") == "writing turbo off"
    rig.wait_for(lambda: _file(top, BOOST) == "0", 5, what="boost to be 0")
    rig.wait_probe("[PowerSwitches.turboOn, PowerSwitches.writing]", [False, ""], 5)
    status = rig.ipc("power", "status")
    assert "turbo off" in status and "no always-on USB here" in status, status


def check_read_only_files_say_so(rig):
    """A file the shell can't write: the note under the row names the
    option that opens it, and a click writes nothing and says why."""
    if os.geteuid() == 0:
        return
    top = _tree(rig, "sys-d", {USB: "1\n", NO_TURBO: "0\n"}, mode=0o444)
    rig.wait_probe("[PowerSwitches.hasUsb, PowerSwitches.usbWritable, PowerSwitches.turboWritable]", [True, False, False], 5)
    _open(rig)
    try:
        note = "root.find(null, 'objectName', 'switchNote')"
        rig.wait_probe("!!%s" % note, True, 5)
        text = rig.probe("%s.text" % note)
        assert "chargeLimit.enable" in text and "turbo.enable" in text, text
        rig.click(*_lever(rig, "switchTurbo"))
        rig.wait_probe("PowerSwitches.error", "NOT WRITABLE: SET programs.criticality-shell.turbo.enable", 5)
        assert rig.probe("%s.text" % note).startswith("NOT WRITABLE")
        time.sleep(0.5)
        assert _file(top, NO_TURBO) == "0"
        assert rig.probe("[PowerSwitches.turboOn, %s.children[1].checked]" % (TILE % "switchTurbo")) == [True, True]
        assert _file(top, USB) == "1"
    finally:
        _close(rig)
        rig.probe("PowerSwitches.error = ''")


def check_hover_says_what_a_switch_does(rig):
    """Held over a switch, the pointer brings up what it does."""
    _tree(rig, "sys-e", {USB: "0\n", NO_TURBO: "0\n"})
    rig.wait_probe("PowerSwitches.hasTurbo", True, 5)
    _open(rig)
    tip = "Array.from(%s.data).find(o => String(o).includes('SetTip'))" % (TILE % "switchTurbo")
    try:
        assert rig.probe("%s.visible" % tip) is False
        rig.move(*_lever(rig, "switchTurbo"))
        rig.wait_probe("%s.visible" % tip, True, 5)
        assert "base clock" in rig.probe("%s.text" % tip)
        rig.move(5, 5)
        rig.wait_probe("%s.visible" % tip, False, 5)
    finally:
        rig.move(5, 5)
        _close(rig)


def check_auto_saver_is_a_setting(rig):
    """`power saver on|off` writes battery.autoSaver, and the shell
    follows the file."""
    try:
        assert rig.probe("PowerMode.autoSaver") is False
        assert rig.ipc("power", "saver", "on") == "auto saver on"
        rig.wait_for(lambda: rig.read_config()["battery"]["autoSaver"] is True, 5, what="autoSaver in shell.json")
        rig.wait_probe("PowerMode.autoSaver", True, 5)
        assert "auto saver on" in rig.ipc("power", "status")
    finally:
        rig.ipc("power", "saver", "off")
    rig.wait_probe("PowerMode.autoSaver", False, 5)
    assert rig.read_config()["battery"]["autoSaver"] is False


# PowerProfile's values and the daemon's profile, from a context that imports them
PROFILES = ('root.make("import QtQuick\\nimport Quickshell.Services.UPower\\n'
            'QtObject { function t() { return [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfiles.profile] } }").t()')


def _calm(rig):
    """No mode on its way to the daemon (in the rig none is ever taken:
    the third try gives up a few seconds on)."""
    rig.wait_probe("PowerMode.pending", -1, 8)


def check_auto_saver_at_the_charger(rig):
    """Off the charger the auto saver asks for power saver a moment
    later, keeping the mode it was over; back on, that is let go."""
    saver, balanced, now = rig.probe(PROFILES)
    # (the key is followed here, as on a laptop: the rig turns it off)
    rig.write_config({"battery": {"autoSaver": True, "followPlatformProfile": True}})
    try:
        rig.wait_probe("Config.battery.followPlatformProfile", True, 5)
        rig.wait_probe("PowerMode.autoSaver", True, 5)
        rig.wait_probe("PowerMode.armed", True, 10)
        _calm(rig)
        # not before the shell is armed (UPower coming up as it starts)
        rig.probe("PowerMode.armed = false")
        rig.probe("PowerMode.charger(true, true)")
        time.sleep(3.2)
        assert rig.probe("[PowerMode.pending, PowerMode.savedFrom]") == [-1, -1]
        rig.probe("PowerMode.armed = true")
        # not without a laptop battery
        rig.probe("PowerMode.charger(true, false)")
        time.sleep(3.2)
        assert rig.probe("[PowerMode.pending, PowerMode.savedFrom]") == [-1, -1]
        # unplugged: power saver, a moment later
        rig.probe("PowerMode.charger(true, true)")
        assert rig.probe("PowerMode.pending") == -1
        rig.wait_probe("PowerMode.pending", saver, 5)
        assert rig.probe("PowerMode.savedFrom") == now
        assert rig.probe("PowerMode.savingUntil > Date.now()") is True
        # TLP's firmware change in the window is not the key's
        rig.probe('PowerMode.platform = "low-power"')
        rig.probe('PowerMode.read("balanced")')
        assert rig.probe("PowerMode.pending") == saver
        # the key, pressed in the hold, is followed once it is over: the
        # firmware's low-power and the daemon's balanced stand apart
        rig.probe('PowerMode.read("low-power")')
        _calm(rig)
        assert rig.probe("PowerMode.apart") is True
        rig.wait_probe("PowerMode.pending", saver, 8)
        _calm(rig)
        # plugged in: what it kept is let go
        rig.probe("PowerMode.charger(false, true)")
        rig.wait_probe("PowerMode.savedFrom", -1, 5)
        assert rig.probe("PowerMode.savingUntil") == 0
    finally:
        rig.probe("PowerMode.armed = true")
        rig.probe('PowerMode.platform = ""')
        rig.write_config({"battery": {"autoSaver": False, "followPlatformProfile": False}})
        rig.wait_probe("PowerMode.autoSaver", False, 5)
        _calm(rig)


def check_auto_saver_keeps_a_hand_pick(rig):
    """A mode picked by hand on battery ends the auto saver's hold, and
    turning it off lets go of what it kept."""
    saver, balanced, now = rig.probe(PROFILES)
    rig.write_config({"battery": {"autoSaver": True}})
    try:
        rig.wait_probe("PowerMode.autoSaver", True, 5)
        rig.wait_probe("PowerMode.armed", True, 10)
        _calm(rig)
        rig.probe("PowerMode.charger(true, true)")
        rig.wait_probe("PowerMode.pending", saver, 5)
        rig.probe("PowerMode.choose(%d)" % balanced)
        assert rig.probe("[PowerMode.pending, PowerMode.savedFrom, PowerMode.savingUntil]") == [balanced, -1, 0]
        _calm(rig)
        # (nothing asks for power saver again)
        time.sleep(3)
        assert rig.probe("PowerMode.pending") == -1
        # turned off on battery: what it kept is let go
        rig.probe("PowerMode.charger(true, true)")
        rig.wait_probe("PowerMode.savedFrom", lambda v: v >= 0, 5)
        rig.write_config({"battery": {"autoSaver": False}})
        rig.wait_probe("PowerMode.savedFrom", -1, 5)
        assert rig.probe("PowerMode.savingUntil") == 0
    finally:
        rig.write_config({"battery": {"autoSaver": False}})
        rig.wait_probe("PowerMode.autoSaver", False, 5)
        rig.probe("PowerMode.charger(false, true)")
        _calm(rig)


def check_the_time_left_is_worked_out_again(rig):
    """The key beside the battery's time works the time out at once, from
    what the battery holds and the power drawn now (a battery that counts
    amps too), and keeps the figure on show when the battery has no
    answer; UPower's next word takes its place. (The rig has no battery:
    the meter reads a stand-in sysfs, and the battery's row is made to
    show.)"""
    bat = "class/power_supply/BAT7/"
    watts = {"type": "Battery\n", "status": "Discharging\n", "energy_now": "40000000\n", "energy_full": "70000000\n", "power_now": "10000000\n"}
    amps = {"type": "Battery\n", "status": "Discharging\n", "charge_now": "3000000\n", "charge_full": "6000000\n", "current_now": "2000000\n", "voltage_now": "8000000\n"}
    key = "root.find(null, 'objectName', 'batteryAgain')"

    def tree(name, files):
        top = os.path.join(rig.dir, name)
        for f, text in files.items():
            os.makedirs(os.path.join(top, bat), exist_ok=True)
            with open(os.path.join(top, bat, f), "w") as out:
                out.write(text)
        return top

    def press(says):
        at = rig.wait_for(lambda: rig.spot("objectName", "batteryAgain"), 5, what="the key")
        # (it goes by a reading of the last half second, if there is one)
        rig.settle(0.6)
        rig.click(*at)
        rig.wait_probe("root.find(null, 'objectName', 'batteryTime').text", says, 5)

    mark = rig.mark()
    try:
        rig.probe("Generator.meter.sys = %r" % tree("bat-w", watts))
        assert rig.probe("[Generator.meter.energy, Generator.meter.energyFull, Generator.meter.watts]") == [40, 70, 10]
        _open(rig)
        assert rig.probe("!!%s" % key) is False, "a time to work out again with no battery"
        rig.probe("(function w(i) { if (i.objectName === 'batteryAgain') { i.parent.visible = true; return true; } return Array.from(i.children ?? []).some(w); })(%s.parent.parent)" % (TILE % "switchTurbo"))
        rig.settle(0.5)
        press("4 h 00 min LEFT")
        tree("bat-w", {"power_now": "20040000\n"})
        press("2 h 00 min LEFT")
        rig.shot("power-time-again")
        # nothing drawn that it knows of: the figure stays
        tree("bat-w", {"power_now": "0\n"})
        press("2 h 00 min LEFT")
        assert rig.probe("Generator.reckon()") is False
        rig.probe("Generator.meter.sys = %r" % tree("bat-a", amps))
        press("1 h 30 min LEFT")
        # UPower's next word
        rig.probe("Generator.battery.energyChanged()")
        rig.wait_probe("root.find(null, 'objectName', 'batteryTime').text", "— LEFT", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("(Generator.meter.sys = '/sys', Generator.reckoned = -1, 1)")
        _close(rig)
