# tools/rig/checks/check_hardware.py
"""The penetrations, the hardware window: the survey is read when the
window opens and on REFRESH, never while it is shut, and its helper reads
ports and their abilities out of sysfs."""

import json
import os
import subprocess
import sys
import tempfile
import time

RIG = {"group": "hardware", "timeout": 120}

TITLE = "Penetrations"
PANE = "Hardware.pane"
HELPER = os.path.join(os.path.dirname(__file__), "..", "..", "..", "services", "hardware-survey.py")
GROUPS = ["usb", "typec", "display", "audio", "storage", "camera", "network", "power", "pci", "board"]


def _rect(rig):
    """The window's rect, read twice alike (sway lists a new window first
    without its title bar)."""
    last = [None]

    def still():
        found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
        now = found[0] if found else None
        same = now is not None and now == last[0]
        last[0] = now
        if not same:
            time.sleep(0.2)
        return same

    rig.wait_for(still, 10, what="the window still")
    return last[0]


def _click(rig, text):
    at = rig.spot("text", text, top=PANE)
    assert at, "no %r in the window" % text
    rect = _rect(rig)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))


def check_survey_on_open_and_refresh_only(rig):
    """Shut, nothing is read; opened, every bus is read and shown; the
    REFRESH key reads again; a bus picked shows its cards; shut again, it
    is let go and nothing more is read."""
    mark = rig.mark()
    before = rig.probe("Hardware.surveys")
    assert rig.probe("Hardware.open") is False
    assert rig.probe("Hardware.groups.length") == 0
    rig.ipc("hardware", "open")
    try:
        rig.wait_probe("Hardware.open", True)
        rig.wait_probe(PANE + " !== null", True)
        rig.wait_probe("Hardware.surveys > %d" % before, True, 20)
        assert rig.probe("Hardware.groups.map(g => g.key)") == GROUPS, rig.probe("Hardware.groups.map(g => g.key)")
        assert rig.probe("Hardware.error") == ""
        # the board is on every machine, the rig's too
        board = rig.probe("Hardware.groups.find(g => g.key === 'board').cards.map(c => c.title)")
        assert "Board and firmware" in board, board
        rig.wait_for(lambda: rig.spot("text", "PENETRATIONS", top=PANE), 10, what="the window's name")
        # (sway gives a window the clicks after the first: one on its header)
        rect = _rect(rig)
        rig.click(rect[0] + rect[2] // 2, rect[1] + 40)
        rig.settle(0.3)
        _click(rig, "BOARD")
        rig.wait_probe(PANE + ".picked", "board")
        rig.wait_for(lambda: rig.spot("text", "Board and firmware", top=PANE), 10, what="the board's card")
        n = rig.probe("Hardware.surveys")
        _click(rig, "REFRESH")
        rig.wait_probe("Hardware.surveys > %d" % n, True, 20)
        # nothing of the window's own: Escape leaves it open
        rig.key("Escape")
        rig.settle(0.3)
        assert rig.probe("Hardware.open") is True
    finally:
        rig.ipc("hardware", "close")
    rig.wait_probe("Hardware.open", False)
    rig.wait_probe("Hardware.groups.length", 0)
    n = rig.probe("Hardware.surveys")
    rig.settle(2.0)
    assert rig.probe("Hardware.surveys") == n, "a survey ran with the window shut"
    assert not rig.log_errors(since=mark)


def _write(root, path, text):
    full = os.path.join(root, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, "w") as f:
        f.write(text)


def check_helper_reads_a_made_up_machine(rig):
    """The helper on a sysfs of its own: a USB-C port with a charger on it
    and DisplayPort, a USB 3 socket holding a drive, a worn battery, a
    screen named in its EDID. Each said in plain words, and the worn
    battery marked for a look."""
    with tempfile.TemporaryDirectory() as root:
        t = "sys/class/typec/port0/"
        for f, v in {"power_role": "[source] sink", "data_role": "[host] device", "usb_capability": "usb2 [usb3]",
                     "usb_power_delivery_revision": "3.0", "power_operation_mode": "usb_power_delivery",
                     "port0.0/svid": "ff01", "port0.0/active": "yes"}.items():
            _write(root, t + f, v)
        _write(root, "sys/class/typec/port0-partner/supports_usb_power_delivery", "yes")
        hub = "sys/bus/usb/devices/usb2/"
        _write(root, hub + "speed", "10000")
        _write(root, hub + "maxchild", "2")
        _write(root, hub + "2-0:1.0/usb2-port1/connect_type", "hotplug")
        _write(root, hub + "2-0:1.0/usb2-port2/connect_type", "not used")
        dev = "sys/bus/usb/devices/2-1/"
        for f, v in {"product": "Rig Stick", "speed": "5000", "bDeviceClass": "00", "bMaxPower": "896mA",
                     "2-1:1.0/bInterfaceClass": "08"}.items():
            _write(root, dev + f, v)
        _write(root, "sys/class/power_supply/BAT0/uevent",
               "POWER_SUPPLY_TYPE=Battery\nPOWER_SUPPLY_STATUS=Discharging\nPOWER_SUPPLY_CAPACITY=40\n"
               "POWER_SUPPLY_ENERGY_FULL=30000000\nPOWER_SUPPLY_ENERGY_FULL_DESIGN=60000000\n")
        edid = bytearray(128)
        edid[8:10] = b"\x10\xac"
        edid[54:72] = b"\0\0\0\xfc\0RIG PANEL\n     "
        os.makedirs(os.path.join(root, "sys/class/drm/card0-HDMI-A-1"))
        _write(root, "sys/class/drm/card0-HDMI-A-1/status", "connected")
        _write(root, "sys/class/drm/card0-HDMI-A-1/modes", "3840x2160\n1920x1080\n")
        with open(os.path.join(root, "sys/class/drm/card0-HDMI-A-1/edid"), "wb") as f:
            f.write(edid)
        out = subprocess.run([sys.executable, "-I", HELPER, "--root", root], capture_output=True, text=True, timeout=20)
    assert out.returncode == 0, out.stderr
    groups = {g["key"]: g["cards"] for g in json.loads(out.stdout)["groups"]}
    assert [k for k in groups] == GROUPS, list(groups)
    errors = [c for cs in groups.values() for c in cs if c["tag"] == "ERROR"]
    assert not errors, errors
    c = groups["typec"][0]
    assert c["state"] == "live" and "power delivery 3.0" in c["line"] and "DisplayPort" in c["line"], c
    assert "power a device" in c["line"], c
    ports = [c for c in groups["usb"] if c["tag"] == "PORT"]
    assert len(ports) == 1, ports
    assert ports[0]["state"] == "live" and "10 Gb/s" in ports[0]["line"], ports
    assert ["HOLDS", "Rig Stick"] in ports[0]["rows"], ports
    stick = [c for c in groups["usb"] if c["title"] == "Rig Stick"][0]
    assert "mass storage" in stick["line"] and "5 Gb/s" in stick["line"], stick
    bat = groups["power"][0]
    assert bat["state"] == "warn" and "holds 50%" in bat["line"], bat
    hdmi = groups["display"][0]
    assert hdmi["state"] == "live" and "an HDMI output" in hdmi["line"] and "3840x2160" in hdmi["line"], hdmi
    assert ["SCREEN", "RIG PANEL"] in hdmi["rows"], hdmi
