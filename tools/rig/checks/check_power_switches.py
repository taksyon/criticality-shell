# tools/rig/checks/check_power_switches.py
"""The power supply panel's switches (services/PowerSwitches.qml, the
BatteryPanel row): ALWAYS-ON USB and TURBO read and write their sysfs
files (here a stand-in tree under the rig's dir), TURBO the right way
round for intel_pstate's no_turbo and for cpufreq's boost; a file the
shell can't write is shown read-only, naming the NixOS option, and a
click leaves it as it was; each switch has its name over it and what it
does on hover; AUTO SAVER (`power saver on|off`) writes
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
